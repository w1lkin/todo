@testable import TodoCore
import XCTest
@testable import Todo

final class BackupServiceTests: XCTestCase {
    private var temp: URL!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temp)
    }

    private func makeDataDir() throws -> URL {
        let dir = temp.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        _ = try ListRepository(db: db).ensureDefaultList()
        let src = temp.appendingPathComponent("a.txt")
        try "abc".write(to: src, atomically: true, encoding: .utf8)
        let info = try AttachmentStore(dataDir: dir).storeFile(from: src, attachmentId: "att-1")
        XCTAssertFalse(info.storedPath.isEmpty)
        return dir
    }

    func testBackupAndRestoreRoundTrip() throws {
        let dir = try makeDataDir()
        let db = try SQLiteDB(path: dir.appendingPathComponent("todo.sqlite").path)
        let service = BackupService(dataDir: dir)
        let archive = temp.appendingPathComponent("backup.zip")
        let manifest = try service.backup(to: archive, db: db)
        XCTAssertEqual(manifest.formatVersion, BackupService.formatVersion)
        XCTAssertEqual(try BackupService.readManifest(from: archive).app, "Todo")

        let list = try XCTUnwrap(try ListRepository(db: db).defaultList())
        _ = try TaskRepository(db: db).create(title: "备份后新增", listId: list.id)
        try FileManager.default.removeItem(at: dir.appendingPathComponent("attachments"))

        let restored = try service.restore(from: archive)
        XCTAssertEqual(restored.formatVersion, BackupService.formatVersion)
        let reopened = try SQLiteDB(path: dir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(reopened)
        XCTAssertTrue(try TaskRepository(db: reopened).allActiveTasks().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("attachments/att-1/a.txt").path))
    }

    func testRestoreRejectsTooNewManifest() throws {
        let dir = temp.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fake = BackupManifest(formatVersion: 99, schemaVersion: 1, app: "Todo", exportedAt: DateCodec.stamp(Date()))
        try JSONEncoder().encode(fake).write(to: dir.appendingPathComponent("manifest.json"))
        let archive = temp.appendingPathComponent("bad.zip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--norsrc", dir.path, archive.path]
        try p.run(); p.waitUntilExit()
        let dataDir = temp.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        XCTAssertThrowsError(try BackupService(dataDir: dataDir).restore(from: archive)) { error in
            XCTAssertEqual(error as? BackupError, .manifestTooNew(99))
        }
    }
}
