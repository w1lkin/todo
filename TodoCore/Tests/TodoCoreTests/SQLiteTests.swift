@testable import TodoCore
import XCTest

final class SQLiteTests: XCTestCase {
    private func tempDBPath() -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("todo-test-\(UUID().uuidString).sqlite").path
    }

    func testSchemaCreatesTablesAndVersion() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        XCTAssertEqual(try db.userVersion(), Schema.version)
        let tables = try db.query("SELECT name FROM sqlite_master WHERE type='table';")
            .compactMap { $0["name"] as? String }
        for expected in ["lists", "tasks", "steps", "attachments", "tags", "task_tags", "settings", "list_groups"] {
            XCTAssertTrue(tables.contains(expected), "缺少表 \(expected)")
        }
        let columns = try db.query("PRAGMA table_info(lists);").compactMap { $0["name"] as? String }
        XCTAssertTrue(columns.contains("group_id"))
        XCTAssertTrue(columns.contains("icon"))
        try Schema.migrate(db)
    }

    func testMigratesV1DatabaseToCurrentPreservingData() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try db.transaction {
            for sql in Schema.v1Statements { try db.execute(sql) }
            try db.setUserVersion(1)
        }
        try db.execute("""
            INSERT INTO lists(id, name, theme_color, theme_background, position, sort_order, sort_direction,
            show_completed, is_default, created_at, updated_at) VALUES('l1','旧列表','blue','mountain','V','position','asc',1,1,'2026-01-01T00:00:00.000','2026-01-01T00:00:00.000');
            """)
        try Schema.migrate(db)
        XCTAssertEqual(try db.userVersion(), Schema.version)
        let lists = try ListRepository(db: db).all()
        XCTAssertEqual(lists.map(\.name), ["旧列表"])
        XCTAssertEqual(lists.first?.icon, "")
        XCTAssertNil(lists.first?.groupId)
        XCTAssertEqual(try ListRepository(db: db).createGroup(name: "分组").name, "分组")
    }

    func testMigratesV2DatabaseAndSplitsEmojiListName() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try db.transaction {
            for sql in Schema.v1Statements { try db.execute(sql) }
            for sql in Schema.v2Statements { try db.execute(sql) }
            try db.setUserVersion(2)
        }
        try db.execute("""
            INSERT INTO lists(id, name, theme_color, theme_background, position, sort_order, sort_direction,
            show_completed, is_default, created_at, updated_at) VALUES('l1','📁 项目','green','mountain','V','position','asc',1,1,'2026-01-01T00:00:00.000','2026-01-01T00:00:00.000');
            """)
        try db.execute("""
            INSERT INTO lists(id, name, theme_color, theme_background, position, sort_order, sort_direction,
            show_completed, is_default, created_at, updated_at) VALUES('l2','普通列表','blue','mountain','W','position','asc',1,0,'2026-01-01T00:00:00.000','2026-01-01T00:00:00.000');
            """)
        try Schema.migrate(db)
        XCTAssertEqual(try db.userVersion(), Schema.version)
        let lists = try ListRepository(db: db).all()
        XCTAssertEqual(lists.map(\.name), ["项目", "普通列表"])
        XCTAssertEqual(lists.map(\.icon), ["📁", ""])
    }

    func testUnsupportedSchemaVersionThrows() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try db.setUserVersion(99)
        XCTAssertThrowsError(try Schema.migrate(db)) { error in
            XCTAssertEqual(error as? DBError, .unsupportedSchemaVersion(99))
        }
    }

    func testTransactionRollsBack() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        XCTAssertThrowsError(try db.transaction {
            try db.execute("INSERT INTO settings(key, value) VALUES(?, ?);", ["k", "v"])
            throw DBError.step("boom")
        })
        XCTAssertNil(try SettingsRepository(db: db).string(for: "k"))
    }

    func testNestedTransactionUsesSavepoint() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        try db.transaction {
            try db.execute("INSERT INTO settings(key, value) VALUES(?, ?);", ["outer", "1"])
            try db.transaction {
                try db.execute("INSERT INTO settings(key, value) VALUES(?, ?);", ["inner", "2"])
            }
        }
        let repo = SettingsRepository(db: db)
        XCTAssertEqual(try repo.string(for: "outer"), "1")
        XCTAssertEqual(try repo.string(for: "inner"), "2")
        XCTAssertThrowsError(try db.transaction {
            try db.execute("INSERT INTO settings(key, value) VALUES(?, ?);", ["rolled", "3"])
            throw DBError.step("boom")
        })
        XCTAssertNil(try repo.string(for: "rolled"))
    }

    func testSettingsRoundTrip() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        let repo = SettingsRepository(db: db)
        try repo.setString("dark", for: "appearance")
        XCTAssertEqual(try repo.string(for: "appearance"), "dark")
        try repo.setString("light", for: "appearance")
        XCTAssertEqual(try repo.string(for: "appearance"), "light")
        try repo.setInt(7, for: "n")
        XCTAssertEqual(try repo.int(for: "n"), 7)
        let d = Date(timeIntervalSince1970: 1_800_000_000)
        try repo.setDate(d, for: "last")
        XCTAssertEqual(try repo.date(for: "last")?.timeIntervalSince1970 ?? 0, d.timeIntervalSince1970, accuracy: 0.01)
        try repo.remove("n")
        XCTAssertNil(try repo.int(for: "n"))
    }
}
