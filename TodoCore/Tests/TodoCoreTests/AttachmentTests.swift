@testable import TodoCore
import XCTest

final class AttachmentTests: XCTestCase {
    private var temp: URL!
    private var db: SQLiteDB!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("attach-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        db = try SQLiteDB(path: temp.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temp)
    }

    func testStepCRUDAndMove() throws {
        let repo = StepRepository(db: db)
        let a = try repo.add(title: "A", to: "t1")
        let b = try repo.add(title: "B", to: "t1")
        XCTAssertLessThan(a.position, b.position)
        try repo.move(id: b.id, after: nil, before: a.id)
        XCTAssertEqual(try repo.steps(for: "t1").map(\.title), ["B", "A"])
        try repo.rename(id: b.id, title: "B2")
        try repo.setCompleted(id: b.id, completed: true)
        XCTAssertEqual(try repo.steps(for: "t1").first?.completed, true)
        try repo.delete(id: b.id, now: Date())
        XCTAssertEqual(try repo.steps(for: "t1").map(\.title), ["A"])
    }

    func testAttachmentStoreCopiesRenamesAndRejectsTraversal() throws {
        let store = AttachmentStore(dataDir: temp)
        let srcDir = temp.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let src = srcDir.appendingPathComponent("note.txt")
        try "hello".write(to: src, atomically: true, encoding: .utf8)
        let one = try store.storeFile(from: src, attachmentId: "id1")
        XCTAssertEqual(one.displayName, "note.txt")
        XCTAssertEqual(one.kind, .file)
        XCTAssertEqual(one.size, 5)
        let copy = try store.storeFile(from: src, attachmentId: "id1")
        XCTAssertEqual(copy.displayName, "note (2).txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.absoluteURL(forStoredPath: one.storedPath)!.path))
        let img = try store.storeImageData(Data([0x89, 0x50]), name: "shot.png", attachmentId: "id2")
        XCTAssertEqual(img.kind, .image)
        XCTAssertNil(store.absoluteURL(forStoredPath: "../escape.txt"))
        store.removeFile(at: one.storedPath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.absoluteURL(forStoredPath: one.storedPath)!.path))
    }

    func testAttachmentRepositoryPurgeReturnsOrphans() throws {
        let repo = AttachmentRepository(db: db)
        let old = Date().addingTimeInterval(-40 * 86400)
        let a = Attachment(id: "a1", taskId: "t1", kind: .file, displayName: "a.txt",
                           storedPath: "id1/a.txt", webLink: nil, mime: "text/plain", size: 1,
                           createdAt: old, deletedAt: nil)
        try repo.insert(a)
        try repo.delete(id: a.id, now: old)
        XCTAssertEqual(try repo.purge(olderThan: Date()), ["id1/a.txt"])
        XCTAssertNil(try repo.find(id: "a1"))
        var a2 = a; a2.id = "a2"; a2.storedPath = "id2/b.txt"
        try repo.insert(a2)
        try repo.delete(id: a2.id, now: old)
        var a3 = a; a3.id = "a3"; a3.storedPath = "id2/b.txt"
        try repo.insert(a3)
        XCTAssertTrue(try repo.purge(olderThan: Date()).isEmpty)
    }
}
