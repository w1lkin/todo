@testable import TodoCore
import XCTest

final class SyncStoreTests: XCTestCase {
    private func makeDB() throws -> SQLiteDB {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("sync-store-\(UUID().uuidString).sqlite").path
        let db = try SQLiteDB(path: path)
        try Schema.migrate(db)
        return db
    }

    func testSchemaV4CreatesSyncTables() throws {
        let db = try makeDB()
        XCTAssertEqual(try db.userVersion(), 4)
        let tables = try db.query("SELECT name FROM sqlite_master WHERE type='table';")
            .compactMap { $0["name"] as? String }
        for expected in ["sync_spaces", "crdt_fields", "outbox", "sync_meta", "list_space", "list_group_space"] {
            XCTAssertTrue(tables.contains(expected), "缺少表 \(expected)")
        }
    }

    func testMigratesV3DatabasePreservingData() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("sync-v3-\(UUID().uuidString).sqlite").path
        let db = try SQLiteDB(path: path)
        try db.transaction {
            for sql in Schema.v1Statements { try db.execute(sql) }
            for sql in Schema.v2Statements { try db.execute(sql) }
            for sql in Schema.v3Statements { try db.execute(sql) }
            try db.setUserVersion(3)
        }
        try db.execute("""
            INSERT INTO lists(id, name, icon, theme_color, theme_background, position, sort_order, sort_direction,
            show_completed, is_default, created_at, updated_at) VALUES('l1','旧列表','📋','blue','mountain','V','position','asc',1,1,'2026-01-01T00:00:00.000','2026-01-01T00:00:00.000');
            """)
        try Schema.migrate(db)
        XCTAssertEqual(try db.userVersion(), 4)
        XCTAssertEqual(try ListRepository(db: db).all().map(\.name), ["旧列表"])
        let tables = try db.query("SELECT name FROM sqlite_master WHERE type='table';")
            .compactMap { $0["name"] as? String }
        XCTAssertTrue(tables.contains("crdt_fields"))
        XCTAssertTrue(tables.contains("outbox"))
    }

    func testSpacesLifecycleAndLastSeq() throws {
        let store = SyncStore(db: try makeDB())
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        try store.addSpace(spaceId: "sp1", kind: .personal, alias: "", joinedAt: t0)
        try store.addSpace(spaceId: "sp2", kind: .shared, alias: "家庭", joinedAt: t0.addingTimeInterval(1))

        XCTAssertEqual(try store.spaces().map(\.spaceId), ["sp1", "sp2"])
        XCTAssertEqual(try store.spaces().map(\.kind), [.personal, .shared])
        XCTAssertEqual(try store.space(id: "sp2")?.alias, "家庭")
        XCTAssertNil(try store.space(id: "missing"))

        try store.updateSpaceAlias(spaceId: "sp2", alias: "家")
        XCTAssertEqual(try store.space(id: "sp2")?.alias, "家")

        try store.setLastSeq(spaceId: "sp1", seq: 42)
        XCTAssertEqual(try store.lastSeq(spaceId: "sp1"), 42)
        XCTAssertEqual(try store.lastSeq(spaceId: "sp2"), 0)

        // Adding an existing space only updates its alias, keeping last_seq.
        try store.addSpace(spaceId: "sp1", kind: .personal, alias: "我", joinedAt: t0)
        XCTAssertEqual(try store.space(id: "sp1")?.lastSeq, 42)
        XCTAssertEqual(try store.space(id: "sp1")?.alias, "我")

        try store.upsertField(spaceId: "sp1", entity: "list", entityId: "l1", field: "name", valueJSON: "\"a\"", stamp: "s1")
        try store.enqueue(op: SpaceOp(opId: "dev:1", spaceId: "sp1", entity: "list", entityId: "l1",
                                      stamp: "s1", payloadJSON: "{}"))
        try store.setListSpace(listId: "l1", spaceId: "sp1", ownerStamp: "s1")
        try store.removeSpace(id: "sp1")
        XCTAssertNil(try store.space(id: "sp1"))
        XCTAssertEqual(try store.fields(spaceId: "sp1", entity: "list", entityId: "l1").count, 0)
        XCTAssertEqual(try store.outboxCount(spaceId: "sp1"), 0)
        XCTAssertNil(try store.listSpace(listId: "l1"))
    }

    func testCrdtFieldsUpsertPerSpace() throws {
        let store = SyncStore(db: try makeDB())
        try store.upsertField(spaceId: "sp1", entity: "task", entityId: "t1", field: "title",
                              valueJSON: "\"A\"", stamp: "0001.00000.devA")
        XCTAssertEqual(try store.stamp(spaceId: "sp1", entity: "task", entityId: "t1", field: "title"),
                       "0001.00000.devA")

        try store.upsertField(spaceId: "sp1", entity: "task", entityId: "t1", field: "title",
                              valueJSON: "\"B\"", stamp: "0002.00000.devB")
        try store.upsertField(spaceId: "sp1", entity: "task", entityId: "t1", field: "completedAt",
                              valueJSON: nil, stamp: "0002.00000.devB")
        // Same entity id in another space is isolated.
        try store.upsertField(spaceId: "sp2", entity: "task", entityId: "t1", field: "title",
                              valueJSON: "\"C\"", stamp: "0003.00000.devC")

        let fields1 = try store.fields(spaceId: "sp1", entity: "task", entityId: "t1")
        XCTAssertEqual(fields1["title"], FieldStamp(valueJSON: "\"B\"", stamp: "0002.00000.devB"))
        XCTAssertEqual(fields1["completedAt"], FieldStamp(valueJSON: nil, stamp: "0002.00000.devB"))
        let fields2 = try store.fields(spaceId: "sp2", entity: "task", entityId: "t1")
        XCTAssertEqual(fields2["title"]?.valueJSON, "\"C\"")
    }

    func testOutboxOrderingLimitAndDeletion() throws {
        let store = SyncStore(db: try makeDB())
        for i in 1...3 {
            try store.enqueue(op: SpaceOp(opId: "dev:\(i)", spaceId: "sp1", entity: "task", entityId: "t\(i)",
                                          stamp: "s\(i)", payloadJSON: "{\"n\":\(i)}"))
        }
        try store.enqueue(op: SpaceOp(opId: "other:1", spaceId: "sp2", entity: "task", entityId: "t9",
                                      stamp: "s9", payloadJSON: "{}"))

        XCTAssertEqual(try store.outboxCount(spaceId: "sp1"), 3)
        let firstTwo = try store.pendingOps(spaceId: "sp1", limit: 2)
        XCTAssertEqual(firstTwo.map(\.opId), ["dev:1", "dev:2"])
        XCTAssertEqual(firstTwo.map(\.payloadJSON), ["{\"n\":1}", "{\"n\":2}"])

        try store.deleteOutbox(opIds: ["dev:1", "dev:2"])
        XCTAssertEqual(try store.pendingOps(spaceId: "sp1", limit: 10).map(\.opId), ["dev:3"])

        let requeued = SpaceOp(opId: "dev:3b", spaceId: "sp1", entity: "task", entityId: "t3",
                               stamp: "s3b", payloadJSON: "{\"n\":3}")
        try store.requeue(op: try store.pendingOps(spaceId: "sp1", limit: 1)[0], newOpId: requeued.opId,
                          newStamp: requeued.stamp)
        let after = try store.pendingOps(spaceId: "sp1", limit: 10)
        XCTAssertEqual(after.map(\.opId), ["dev:3b"])
        XCTAssertEqual(after.map(\.stamp), ["s3b"])
    }

    func testListAndGroupSpaceMapping() throws {
        let store = SyncStore(db: try makeDB())
        try store.setListSpace(listId: "l1", spaceId: "sp1", ownerStamp: "s1")
        try store.setListSpace(listId: "l1", spaceId: "sp2", ownerStamp: "s2")
        XCTAssertEqual(try store.listSpace(listId: "l1"), EntitySpace(spaceId: "sp2", ownerStamp: "s2"))

        try store.setListGroupSpace(groupId: "g1", spaceId: "sp1", ownerStamp: "s1")
        XCTAssertEqual(try store.allListSpaces()["l1"]?.spaceId, "sp2")
        XCTAssertEqual(try store.allListGroupSpaces()["g1"]?.spaceId, "sp1")

        try store.deleteListSpace(listId: "l1")
        try store.deleteListGroupSpace(groupId: "g1")
        XCTAssertNil(try store.listSpace(listId: "l1"))
        XCTAssertNil(try store.listGroupSpace(groupId: "g1"))
    }

    func testMetaKeyValue() throws {
        let store = SyncStore(db: try makeDB())
        XCTAssertNil(try store.meta("device_id"))
        try store.setMeta("devA", for: "device_id")
        try store.setMeta("devB", for: "device_id")
        XCTAssertEqual(try store.meta("device_id"), "devB")
        try store.deleteMeta("device_id")
        XCTAssertNil(try store.meta("device_id"))
    }
}
