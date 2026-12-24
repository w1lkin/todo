@testable import TodoCore
import XCTest

final class ChangeRecorderTests: XCTestCase {
    private var db: SQLiteDB!
    private var store: SyncStore!
    private var lists: ListRepository!
    private var tasks: TaskRepository!
    private var steps: StepRepository!

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-\(UUID().uuidString).sqlite").path
        db = try SQLiteDB(path: path)
        try Schema.migrate(db)
        store = SyncStore(db: db)
        lists = ListRepository(db: db)
        tasks = TaskRepository(db: db)
        steps = StepRepository(db: db)
    }

    private func enableSync(personalSpace: String = "sp-personal") throws {
        try SettingsRepository(db: db).setString("1", for: SettingsKey.syncEnabled)
        try store.setMeta(personalSpace, for: "personal_space_id")
        try store.addSpace(spaceId: personalSpace, kind: .personal, alias: "")
    }

    private func ops(spaceId: String = "sp-personal", limit: Int = 100) throws -> [SpaceOp] {
        try store.pendingOps(spaceId: spaceId, limit: limit)
    }

    private func payload(of op: SpaceOp) -> [String: JSONValue] {
        JSONCoding.decode([String: JSONValue].self, from: op.payloadJSON) ?? [:]
    }

    func testDisabledWritesNothing() throws {
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "A", listId: list.id)
        _ = try steps.add(title: "s1", to: task.id)
        XCTAssertTrue(try ops().isEmpty)
        XCTAssertEqual(try store.fields(spaceId: "sp-personal", entity: "task", entityId: task.id).count, 0)
    }

    func testCreateRecordsAllInitialFieldsAndIncrementsOpId() throws {
        try enableSync()
        let list = try lists.ensureDefaultList()
        let listOpCount = try ops().count
        let task = try tasks.create(title: "买牛奶", listId: list.id)

        let op1 = try XCTUnwrap(try ops().last)
        XCTAssertTrue(op1.opId.hasSuffix(":\(listOpCount + 1)"))
        XCTAssertEqual(op1.spaceId, "sp-personal")
        XCTAssertEqual(op1.entity, "task")
        XCTAssertEqual(op1.entityId, task.id)
        let fields = payload(of: op1)
        XCTAssertEqual(Set(fields.keys), WireMapping.fields(for: .task))
        XCTAssertEqual(fields["title"], .string("买牛奶"))
        XCTAssertEqual(fields["completedAt"], .null)
        XCTAssertEqual(fields["recurrence"], WireMapping.recurrenceValue(.none))

        let stored = try store.fields(spaceId: "sp-personal", entity: "task", entityId: task.id)
        XCTAssertEqual(Set(stored.keys), WireMapping.fields(for: .task))
        XCTAssertEqual(stored["title"]?.stamp, op1.stamp)
        XCTAssertNil(stored["completedAt"]?.valueJSON)

        // Next write gets the next op id and a newer stamp.
        let task2 = try tasks.create(title: "B", listId: list.id)
        let op2 = try XCTUnwrap(try ops().last)
        XCTAssertTrue(op2.opId.hasSuffix(":\(listOpCount + 2)"))
        XCTAssertTrue(Stamp.isNewer(op2.stamp, than: op1.stamp))
        XCTAssertEqual(op2.entityId, task2.id)
    }

    func testUpdateEmitsSingleOpWithOnlyChangedFields() throws {
        try enableSync()
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "A", listId: list.id)
        let before = try ops().count

        var updated = task
        updated.title = "B"
        updated.dueDate = Date(timeIntervalSince1970: 1_900_000_000) // far future: no my-day auto-enroll
        try tasks.update(updated)
        XCTAssertEqual(try ops().count, before + 1)

        let op = try XCTUnwrap(try ops().last)
        let fields = payload(of: op)
        XCTAssertEqual(Set(fields.keys), ["title", "dueDate"])
        XCTAssertEqual(fields["title"], .string("B"))
        XCTAssertEqual(fields["dueDate"], .string(DateCodec.day(updated.dueDate!)))
        XCTAssertEqual(try store.fields(spaceId: "sp-personal", entity: "task", entityId: task.id)["title"]?.stamp, op.stamp)
    }

    func testSetCompletedAndStepWritesAreRecorded() throws {
        try enableSync()
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "A", listId: list.id)
        let step = try steps.add(title: "step", to: task.id)

        var stepOp = try XCTUnwrap(try ops().last)
        XCTAssertEqual(stepOp.entity, "step")
        XCTAssertEqual(stepOp.entityId, step.id)
        XCTAssertEqual(payload(of: stepOp)["taskId"], .string(task.id))

        try steps.setCompleted(id: step.id, completed: true)
        stepOp = try XCTUnwrap(try ops().last)
        XCTAssertEqual(payload(of: stepOp), ["completed": .bool(true)])

        try steps.rename(id: step.id, title: "renamed")
        XCTAssertEqual(payload(of: try XCTUnwrap(try ops().last)), ["title": .string("renamed")])

        let now = Date(timeIntervalSince1970: 1_798_099_200)
        try tasks.setCompleted(id: task.id, completed: true, now: now)
        let completeOp = try XCTUnwrap(try ops().last)
        XCTAssertEqual(payload(of: completeOp)["completedAt"], .string(DateCodec.wireStamp(now)))
        XCTAssertEqual(Set(payload(of: completeOp).keys), ["completedAt"])
    }

    func testSharedListRoutesTaskAndStepOpsToSharedSpace() throws {
        try enableSync()
        let personalList = try lists.ensureDefaultList()
        let sharedList = try lists.create(name: "家庭")
        try store.addSpace(spaceId: "sp-shared", kind: .shared, alias: "家庭")
        try store.setListSpace(listId: sharedList.id, spaceId: "sp-shared", ownerStamp: "0001.00000.devA")

        let task = try tasks.create(title: "倒垃圾", listId: sharedList.id)
        let taskOp = try XCTUnwrap(try ops(spaceId: "sp-shared").last)
        XCTAssertEqual(taskOp.entity, "task")
        XCTAssertEqual(taskOp.entityId, task.id)

        let step = try steps.add(title: "s", to: task.id)
        let stepOp = try XCTUnwrap(try ops(spaceId: "sp-shared").last)
        XCTAssertEqual(stepOp.entity, "step")
        XCTAssertEqual(stepOp.entityId, step.id)

        // Personal list tasks still go to the personal space.
        let privateTask = try tasks.create(title: "私事", listId: personalList.id)
        XCTAssertEqual(try ops(spaceId: "sp-personal").last?.entityId, privateTask.id)
        XCTAssertFalse(try ops(spaceId: "sp-personal").contains { $0.entityId == task.id })
        XCTAssertFalse(try ops(spaceId: "sp-shared").contains { $0.entityId == privateTask.id })
    }

    func testDeleteListAndTaskProduceTombstoneOps() throws {
        try enableSync()
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "A", listId: list.id)
        _ = try steps.add(title: "s", to: task.id)
        let now = Date(timeIntervalSince1970: 1_798_099_200)
        let before = try ops().count

        try lists.delete(id: list.id, deleteTasks: true, now: now)
        let newOps = try ops().suffix(from: before)
        let taskDelete = try XCTUnwrap(newOps.first { $0.entity == "task" && $0.entityId == task.id })
        XCTAssertEqual(payload(of: taskDelete)["deletedAt"], .string(DateCodec.wireStamp(now)))
        XCTAssertEqual(Set(payload(of: taskDelete).keys), ["deletedAt"])
        let stepDelete = try XCTUnwrap(newOps.first { $0.entity == "step" })
        XCTAssertEqual(Set(payload(of: stepDelete).keys), ["deletedAt"])
        let listDelete = try XCTUnwrap(newOps.first { $0.entity == "list" && $0.entityId == list.id })
        XCTAssertEqual(Set(payload(of: listDelete).keys), ["deletedAt"])
        // A replacement default list was created and recorded as well.
        let created = try XCTUnwrap(newOps.first { $0.entity == "list" && $0.entityId != list.id })
        XCTAssertEqual(payload(of: created)["name"], .string("任务"))
    }

    func testRestoreTaskEmitsNullDeletedAt() throws {
        try enableSync()
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "A", listId: list.id)
        let now = Date(timeIntervalSince1970: 1_798_099_200)
        try tasks.delete(id: task.id, now: now)
        let before = try ops().count
        try tasks.restore(id: task.id, deletedAt: now)
        let restored = try XCTUnwrap(try ops().suffix(from: before).first { $0.entity == "task" })
        XCTAssertEqual(payload(of: restored), ["deletedAt": .null])
    }

    func testSuppressedRecordingProducingNoOps() throws {
        try enableSync()
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "A", listId: list.id)
        let before = try ops().count
        ChangeRecorder.withoutRecording {
            _ = try? tasks.create(title: "B", listId: list.id)
        }
        XCTAssertEqual(try ops().count, before)
    }

    func testBaselineFullSnapshotBypassesSwitch() throws {
        let list = try lists.ensureDefaultList()
        let fields = WireMapping.fields(of: list)
        let op = try XCTUnwrap(ChangeRecorder.recordFullSnapshot(
            db: db, spaceId: "sp-baseline", entity: .list, id: list.id, fields: fields))
        XCTAssertEqual(op.entity, "list")
        XCTAssertEqual(op.spaceId, "sp-baseline")
        XCTAssertEqual(Set(payload(of: op).keys), WireMapping.fields(for: .list))
        XCTAssertEqual(try store.fields(spaceId: "sp-baseline", entity: "list", entityId: list.id)["name"]?.valueJSON, "\"任务\"")
        XCTAssertEqual(try ops(spaceId: "sp-baseline").count, 1)
        // Baseline is explicit bookkeeping; it does not require sync_enabled.
        XCTAssertFalse(ChangeRecorder.isEnabled(db: db))
    }
}
