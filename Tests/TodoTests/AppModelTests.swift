import XCTest
@testable import Todo

@MainActor
final class AppModelTests: XCTestCase {
    private func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("model-\(UUID().uuidString)", isDirectory: true)
    }

    func testStartCreatesDefaultListAndListOperations() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.lists.map(\.name), ["任务"])
        XCTAssertEqual(model.tasks, [])

        model.createList(name: "工作")
        XCTAssertEqual(model.lists.map(\.name), ["任务", "工作"])
        let work = try XCTUnwrap(model.lists.first { $0.name == "工作" })
        model.updateList(id: work.id) { $0.name = "工作2"; $0.themeColor = "red" }
        XCTAssertEqual(model.lists.first { $0.id == work.id }?.name, "工作2")
        XCTAssertEqual(model.lists.first { $0.id == work.id }?.themeColor, "red")

        model.deleteList(id: work.id, deleteTasks: false)
        XCTAssertEqual(model.lists.map(\.name), ["任务"])
    }

    func testBackupNowAndClearSearch() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        model.searchText = "abc"
        model.reload()
        XCTAssertTrue(model.searched)
        model.clearSearch()
        XCTAssertFalse(model.searched)
        XCTAssertEqual(model.searchText, "")

        let archive = dir.appendingPathComponent("manual.zip")
        model.backupNow(to: archive)
        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.path))
    }
}
