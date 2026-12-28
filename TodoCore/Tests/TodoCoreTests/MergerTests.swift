@testable import TodoCore
import XCTest

final class MergerTests: XCTestCase {
    private let baseMs: Int64 = 1_800_000_000_000
    private let createdWire = "2026-12-24T08:00:00.000Z"

    private struct Env {
        let db: SQLiteDB
        let merger: Merger
        let store: SyncStore
        let lists: ListRepository
        let tasks: TaskRepository
        let steps: StepRepository
    }

    private func newEnv(spaces: [(String, SyncSpaceKind)] = [("sp", .personal)]) throws -> Env {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("merger-\(UUID().uuidString).sqlite").path
        let db = try SQLiteDB(path: path)
        try Schema.migrate(db)
        let store = SyncStore(db: db)
        for (spaceId, kind) in spaces {
            try store.addSpace(spaceId: spaceId, kind: kind, alias: "")
        }
        return Env(db: db, merger: Merger(db: db), store: store,
                   lists: ListRepository(db: db), tasks: TaskRepository(db: db), steps: StepRepository(db: db))
    }

    private func stamp(_ ms: Int64, _ counter: Int = 0, _ device: String = "devA") -> String {
        Stamp.format(ms: ms, counter: counter, deviceId: device)
    }

    private func op(_ opId: String, _ entity: SyncEntity, _ id: String, _ stamp: String,
                    _ fields: [String: JSONValue]) -> WireOp {
        WireOp(opId: opId, entity: entity.rawValue, entityId: id, stamp: stamp, fields: fields)
    }

    private func sequenced(_ ops: [WireOp], space: String = "sp", env: Env, startSeq: Int = 1) throws -> Int {
        let seqOps = ops.enumerated().map { SequencedOp(seq: startSeq + $0.offset, op: $0.element) }
        return try env.merger.apply(spaceId: space, ops: seqOps)
    }

    private func listFields(_ name: String) -> [String: JSONValue] {
        [
            "name": .string(name), "icon": .string("📋"), "themeColor": .string("blue"),
            "themeBackground": .string("mountain"), "position": .string("V"), "sortOrder": .string("position"),
            "sortDirection": .string("asc"), "showCompleted": .bool(true), "isDefault": .bool(false),
            "groupId": .null, "deletedAt": .null, "createdAt": .string(createdWire),
        ]
    }

    private func taskFields(listId: String, title: String) -> [String: JSONValue] {
        [
            "listId": .string(listId), "title": .string(title), "notes": .string(""),
            "completedAt": .null, "dueDate": .null, "importance": .int(0), "reminderAt": .null,
            "recurrence": WireMapping.recurrenceValue(.none), "myDayDate": .null, "myDayPosition": .null,
            "position": .string("V"), "source": .string("manual"), "deletedAt": .null,
            "createdAt": .string(createdWire),
        ]
    }

    private func stepFields(taskId: String, title: String) -> [String: JSONValue] {
        [
            "taskId": .string(taskId), "title": .string(title), "completed": .bool(false),
            "position": .string("V"), "deletedAt": .null, "createdAt": .string(createdWire),
        ]
    }

    // MARK: Tests

    func testFieldLevelMergeAndLastSeq() throws {
        let env = try newEnv()
        let ops = [
            op("a:1", .list, "l1", stamp(baseMs), listFields("L")),
            op("a:2", .task, "t1", stamp(baseMs, 1), taskFields(listId: "l1", title: "A")),
            op("b:1", .task, "t1", stamp(baseMs + 1000, 0, "devB"), ["dueDate": .string("2026-12-25")]),
        ]
        XCTAssertEqual(try sequenced(ops, env: env), 3)

        let task = try XCTUnwrap(try env.tasks.find(id: "t1"))
        XCTAssertEqual(task.title, "A")
        XCTAssertEqual(task.dueDate.map(DateCodec.day), "2026-12-25")
        XCTAssertEqual(try env.store.lastSeq(spaceId: "sp"), 3)
        XCTAssertEqual(try env.store.listSpace(listId: "l1")?.spaceId, "sp")
        XCTAssertEqual(try env.store.stamp(spaceId: "sp", entity: "task", entityId: "t1", field: "title"),
                       stamp(baseMs, 1))
        XCTAssertEqual(try env.store.stamp(spaceId: "sp", entity: "task", entityId: "t1", field: "dueDate"),
                       stamp(baseMs + 1000, 0, "devB"))

        // Applying an older batch never lowers last_seq.
        let oldBatch = [SequencedOp(seq: 1, op: op("a:1", .list, "l1", stamp(baseMs), listFields("L")))]
        XCTAssertEqual(try env.merger.apply(spaceId: "sp", ops: oldBatch), 3)
        XCTAssertEqual(try env.store.lastSeq(spaceId: "sp"), 3)
        // Empty batch returns current last_seq.
        XCTAssertEqual(try env.merger.apply(spaceId: "sp", ops: []), 3)
    }

    func testConflictingFieldConvergesInAnyOrderAndIsIdempotent() throws {
        let seed = [
            op("a:1", .list, "l1", stamp(baseMs), listFields("L")),
            op("a:2", .task, "t1", stamp(baseMs, 1), taskFields(listId: "l1", title: "init")),
        ]
        let titleOld = op("a:3", .task, "t1", stamp(baseMs, 1), ["title": .string("A")])
        // Same ms & counter as titleOld but device "devB" sorts after "devA", so it wins.
        let titleNew = op("b:1", .task, "t1", stamp(baseMs, 1, "devB"), ["title": .string("B")])

        for order in [[titleOld, titleNew], [titleNew, titleOld]] {
            let env = try newEnv()
            try sequenced(seed, env: env)
            try sequenced(order, env: env, startSeq: 3)
            XCTAssertEqual(try env.tasks.find(id: "t1")?.title, "B")

            // Idempotent re-apply.
            let snapshotBefore = try snapshot(env)
            try sequenced(order, env: env, startSeq: 3)
            XCTAssertEqual(try snapshot(env), snapshotBefore)

            // Losing op is still persisted in crdt_fields but does not overwrite the winner.
            XCTAssertEqual(try env.store.stamp(spaceId: "sp", entity: "task", entityId: "t1", field: "title"),
                           stamp(baseMs, 1, "devB"))
        }
    }

    func testDeleteAndEditAreIndependentFields() throws {
        let env = try newEnv()
        try sequenced([
            op("a:1", .list, "l1", stamp(baseMs), listFields("L")),
            op("a:2", .task, "t1", stamp(baseMs, 1), taskFields(listId: "l1", title: "A")),
        ], env: env)
        try sequenced([
            op("a:3", .task, "t1", stamp(baseMs + 1000), ["deletedAt": .string("2026-12-24T09:00:00.000Z")]),
            op("b:1", .task, "t1", stamp(baseMs + 1001, 0, "devB"), ["title": .string("B")]),
        ], env: env, startSeq: 3)

        XCTAssertNil(try env.tasks.find(id: "t1"))
        let row = try XCTUnwrap(try env.db.query("SELECT title, deleted_at FROM tasks WHERE id = 't1';").first)
        XCTAssertEqual(row["title"] as? String, "B")
        XCTAssertNotNil(row["deleted_at"])

        // Undo restores with a newer stamp, keeping the concurrent title edit.
        try sequenced([
            op("a:4", .task, "t1", stamp(baseMs + 2000), ["deletedAt": .null]),
        ], env: env, startSeq: 5)
        let restored = try XCTUnwrap(try env.tasks.find(id: "t1"))
        XCTAssertEqual(restored.title, "B")
    }

    func testCrossSpaceMigrationConvergesRegardlessOfOrder() throws {
        let personal = "spaceP"
        let shared = "spaceS"
        let pCreate = [
            op("a:1", .list, "l1", stamp(baseMs), listFields("家庭")),
            op("a:2", .task, "t1", stamp(baseMs, 1), taskFields(listId: "l1", title: "倒垃圾")),
            op("a:3", .step, "s1", stamp(baseMs, 2), stepFields(taskId: "t1", title: "s1")),
        ]
        let pDelete = [
            op("a:4", .list, "l1", stamp(baseMs + 100), ["deletedAt": .string("2026-12-24T10:00:00.000Z")]),
            op("a:5", .task, "t1", stamp(baseMs + 100), ["deletedAt": .string("2026-12-24T10:00:00.000Z")]),
            op("a:6", .step, "s1", stamp(baseMs + 100), ["deletedAt": .string("2026-12-24T10:00:00.000Z")]),
        ]
        let sCreate = [
            op("a:7", .list, "l1", stamp(baseMs + 200), listFields("家庭")),
            op("a:8", .task, "t1", stamp(baseMs + 200), taskFields(listId: "l1", title: "倒垃圾")),
            op("a:9", .step, "s1", stamp(baseMs + 200), stepFields(taskId: "t1", title: "s1")),
        ]

        let migrationSpaces: [(String, SyncSpaceKind)] = [(personal, .personal), (shared, .shared)]

        // Device B1: personal history then shared history.
        let b1 = try newEnv(spaces: migrationSpaces)
        try sequenced(pCreate, space: personal, env: b1)
        try sequenced(pDelete, space: personal, env: b1, startSeq: 4)
        try sequenced(sCreate, space: shared, env: b1, startSeq: 7)
        assertMigratedListAlive(b1, sharedSpace: shared)

        // Device B2: shared history first, then personal history.
        let b2 = try newEnv(spaces: migrationSpaces)
        try sequenced(sCreate, space: shared, env: b2, startSeq: 1)
        try sequenced(pCreate, space: personal, env: b2, startSeq: 4)
        try sequenced(pDelete, space: personal, env: b2, startSeq: 7)
        assertMigratedListAlive(b2, sharedSpace: shared)

        XCTAssertEqual(try snapshot(b1), try snapshot(b2))
    }

    func testTaskArrivingBeforeListAndMidMigrationStatesConverge() throws {
        let personal = "spaceP"
        let shared = "spaceS"
        let env = try newEnv(spaces: [(personal, .personal), (shared, .shared)])
        try sequenced([
            op("a:1", .list, "l1", stamp(baseMs), listFields("家庭")),
            op("a:2", .task, "t1", stamp(baseMs, 1), taskFields(listId: "l1", title: "倒垃圾")),
            op("a:3", .step, "s1", stamp(baseMs, 2), stepFields(taskId: "t1", title: "s1")),
        ], space: personal, env: env)

        // Shared task+step ops arrive before their list create op.
        try sequenced([
            op("a:8", .task, "t1", stamp(baseMs + 200), taskFields(listId: "l1", title: "倒垃圾")),
            op("a:9", .step, "s1", stamp(baseMs + 200), stepFields(taskId: "t1", title: "s1")),
        ], space: shared, env: env, startSeq: 8)
        // Personal tombstones arrive.
        try sequenced([
            op("a:4", .list, "l1", stamp(baseMs + 100), ["deletedAt": .string("2026-12-24T10:00:00.000Z")]),
            op("a:5", .task, "t1", stamp(baseMs + 100), ["deletedAt": .string("2026-12-24T10:00:00.000Z")]),
            op("a:6", .step, "s1", stamp(baseMs + 100), ["deletedAt": .string("2026-12-24T10:00:00.000Z")]),
        ], space: personal, env: env, startSeq: 4)
        // Finally the shared list create arrives and triggers a rescan of deferred children.
        try sequenced([op("a:7", .list, "l1", stamp(baseMs + 200), listFields("家庭"))],
                      space: shared, env: env, startSeq: 7)

        assertMigratedListAlive(env, sharedSpace: shared)
    }

    private func assertMigratedListAlive(_ env: Env, sharedSpace: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotNil(try? env.lists.find(id: "l1"), file: file, line: line)
        let task = try? XCTUnwrap(env.tasks.find(id: "t1"))
        XCTAssertEqual(task?.title, "倒垃圾", file: file, line: line)
        XCTAssertEqual(try? env.steps.steps(for: "t1").count, 1, file: file, line: line)
        XCTAssertEqual(try? env.store.listSpace(listId: "l1")?.spaceId, sharedSpace, file: file, line: line)
    }

    // MARK: Convergence property test

    private struct LCG {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
        mutating func int(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
    }

    private func generateRandomOps(seed: UInt64, count: Int) -> [WireOp] {
        var rng = LCG(state: seed)
        var ops: [WireOp] = []
        let devices = ["devA", "devB", "devC"]
        let taskIds = ["t1", "t2", "t3"]
        let fieldNames = ["title", "notes", "dueDate", "completedAt", "deletedAt", "importance",
                          "position", "myDayDate", "myDayPosition"]
        var createdTask3 = false

        for i in 0..<count {
            let ms = baseMs + Int64(i + 1) * 10
            let device = devices[rng.int(devices.count)]
            let s = stamp(ms, rng.int(4), device)
            let opId = "gen:\(i)"

            if i == 0 {
                // Create task 3 somewhere in the middle of history.
                createdTask3 = true
                ops.append(op(opId, .task, "t3", s, taskFields(listId: "l2", title: "T3")))
                continue
            }
            let kind = rng.int(10)
            if kind < 6 {
                let taskId = taskIds[rng.int(createdTask3 ? 3 : 2)]
                let field = fieldNames[rng.int(fieldNames.count)]
                let value: JSONValue
                switch field {
                case "title": value = .string("T\(i)")
                case "notes": value = .string("N\(i)")
                case "dueDate": value = .string("2026-12-\(String(format: "%02d", 10 + (i % 18)))")
                case "completedAt", "deletedAt":
                    value = rng.int(2) == 0 ? .null : .string("2026-12-24T0\(rng.int(9)):00:00.000Z")
                case "importance": value = .int(Int64(rng.int(2)))
                case "position": value = .string(String(repeating: "0", count: rng.int(3)) + "V\(i)")
                case "myDayDate": value = rng.int(2) == 0 ? .null : .string("2026-12-24")
                default: value = rng.int(2) == 0 ? .null : .string("P\(i)")
                }
                ops.append(op(opId, .task, taskId, s, [field: value]))
            } else if kind < 8 {
                let stepId = ["s1", "s2", "s3"][rng.int(3)]
                let field = ["title", "completed", "deletedAt"][rng.int(3)]
                let value: JSONValue
                switch field {
                case "title": value = .string("S\(i)")
                case "completed": value = .bool(rng.int(2) == 0)
                default: value = rng.int(2) == 0 ? .null : .string("2026-12-24T05:00:00.000Z")
                }
                ops.append(op(opId, .step, stepId, s, [field: value]))
            } else {
                let listId = rng.int(2) == 0 ? "l1" : "l2"
                let field = ["name", "showCompleted", "position", "deletedAt"][rng.int(4)]
                let value: JSONValue
                switch field {
                case "name": value = .string("L\(i)")
                case "showCompleted": value = .bool(rng.int(2) == 0)
                case "position": value = .string("P\(i)")
                default: value = .null
                }
                ops.append(op(opId, .list, listId, s, [field: value]))
            }
        }
        return ops
    }

    func testConvergenceUnderArbitraryDeliveryOrder() throws {
        let baseline = [
            op("base:1", .list, "l1", stamp(baseMs - 1000), listFields("列表一")),
            op("base:2", .list, "l2", stamp(baseMs - 1000), listFields("列表二")),
            op("base:3", .task, "t1", stamp(baseMs - 900), taskFields(listId: "l1", title: "T1")),
            op("base:4", .task, "t2", stamp(baseMs - 900), taskFields(listId: "l2", title: "T2")),
            op("base:5", .step, "s1", stamp(baseMs - 800), stepFields(taskId: "t1", title: "S1")),
            op("base:6", .step, "s2", stamp(baseMs - 800), stepFields(taskId: "t2", title: "S2")),
            op("base:7", .step, "s3", stamp(baseMs - 800), stepFields(taskId: "t1", title: "S3")),
        ]
        let randomOps = generateRandomOps(seed: 42, count: 80)

        var orders: [[Int]] = []
        orders.append(Array(randomOps.indices))
        orders.append(Array(randomOps.indices.reversed()))
        for shuffleSeed in [7, 13, 99] {
            var rng = LCG(state: UInt64(shuffleSeed))
            var idx = Array(randomOps.indices)
            for i in stride(from: idx.count - 1, through: 1, by: -1) {
                let j = rng.int(i + 1)
                idx.swapAt(i, j)
            }
            orders.append(idx)
        }

        var snapshots: [String] = []
        for order in orders {
            let env = try newEnv()
            try sequenced(baseline, env: env)
            let permuted = order.map { randomOps[$0] }
            try sequenced(permuted, env: env, startSeq: baseline.count + 1)
            snapshots.append(try snapshot(env))
        }
        for (i, snap) in snapshots.enumerated() where i > 0 {
            XCTAssertEqual(snap, snapshots[0], "delivery order \(i) diverged")
        }
        XCTAssertFalse(snapshots.isEmpty)
    }

    // MARK: Snapshot

    private func snapshot(_ env: Env) throws -> String {
        let queries = [
            """
            SELECT id, name, icon, theme_color, theme_background, position, sort_order, sort_direction,
            show_completed, is_default, group_id, created_at, deleted_at FROM lists ORDER BY id;
            """,
            """
            SELECT id, list_id, title, notes, completed_at, due_date, importance, reminder_at,
            recurrence_type, recurrence_interval, recurrence_interval_type, recurrence_days_of_week,
            my_day_date, my_day_position, position, source, created_at, deleted_at FROM tasks ORDER BY id;
            """,
            """
            SELECT id, task_id, title, completed, position, created_at, deleted_at FROM steps ORDER BY id;
            """,
            """
            SELECT space_id, entity, entity_id, field, value, stamp FROM crdt_fields
            ORDER BY space_id, entity, entity_id, field;
            """,
            "SELECT list_id, space_id, owner_stamp FROM list_space ORDER BY list_id;",
            "SELECT group_id, space_id, owner_stamp FROM list_group_space ORDER BY group_id;",
        ]
        var lines: [String] = []
        for sql in queries {
            lines.append(sql)
            for row in try env.db.query(sql) {
                let cells = row.keys.sorted().map { key -> String in
                    let value = row[key] ?? nil
                    return "\(key)=\(value.map { String(describing: $0) } ?? "NULL")"
                }
                lines.append(cells.joined(separator: "\u{1F}"))
            }
        }
        return lines.joined(separator: "\n")
    }
}
