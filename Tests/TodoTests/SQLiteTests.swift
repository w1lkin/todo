import XCTest
@testable import Todo

final class SQLiteTests: XCTestCase {
    private func tempDBPath() -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("todo-test-\(UUID().uuidString).sqlite").path
    }

    func testSchemaCreatesTablesAndVersion() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        XCTAssertEqual(try db.userVersion(), 1)
        let tables = try db.query("SELECT name FROM sqlite_master WHERE type='table';")
            .compactMap { $0["name"] as? String }
        for expected in ["lists", "tasks", "steps", "attachments", "tags", "task_tags", "settings"] {
            XCTAssertTrue(tables.contains(expected), "缺少表 \(expected)")
        }
        try Schema.migrate(db)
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
