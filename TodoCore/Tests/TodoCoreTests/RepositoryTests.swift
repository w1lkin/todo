@testable import TodoCore
import XCTest

final class RepositoryTests: XCTestCase {
    private var db: SQLiteDB!
    private var lists: ListRepository!
    private var tasks: TaskRepository!

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("repo-\(UUID().uuidString).sqlite").path
        db = try SQLiteDB(path: path)
        try Schema.migrate(db)
        lists = ListRepository(db: db)
        tasks = TaskRepository(db: db)
    }

    func testCreateListAndEnsureDefault() throws {
        XCTAssertNil(try lists.defaultList())
        let first = try lists.ensureDefaultList()
        XCTAssertTrue(first.isDefault)
        XCTAssertEqual(first.name, "任务")
        let second = try lists.create(name: "工作", themeColor: "green")
        XCTAssertFalse(second.isDefault)
        XCTAssertEqual(second.icon, ListIcon.defaultIcon)
        XCTAssertGreaterThan(second.position, first.position)
        XCTAssertEqual(try lists.all().map(\.name), ["任务", "工作"])
    }

    func testListIconParsesNamePrefixAndPersistsUpdates() throws {
        let defaultList = try lists.ensureDefaultList()
        XCTAssertEqual(defaultList.icon, ListIcon.defaultIcon)

        let created = try lists.create(name: "📁 工作")
        XCTAssertEqual(created.name, "工作")
        XCTAssertEqual(created.icon, "📁")

        var custom = created
        custom.icon = "🎯"
        try lists.update(custom)
        XCTAssertEqual(try lists.find(id: created.id)?.icon, "🎯")

        custom.name = "🚀 新工作"
        try lists.update(custom)
        let renamed = try XCTUnwrap(try lists.find(id: created.id))
        XCTAssertEqual(renamed.name, "新工作")
        XCTAssertEqual(renamed.icon, "🚀")
    }

    func testCreateTasksAndMove() throws {
        let list = try lists.ensureDefaultList()
        let a = try tasks.create(title: "A", listId: list.id)
        let b = try tasks.create(title: "B", listId: list.id)
        XCTAssertLessThan(a.position, b.position)
        try tasks.move(id: b.id, after: nil, before: a.id)
        let ordered = try tasks.incompleteTasks(inList: list.id)
        XCTAssertEqual(ordered.map(\.title), ["B", "A"])
    }

    func testUpdateSyncsTags() throws {
        let list = try lists.ensureDefaultList()
        var task = try tasks.create(title: "旧标题", listId: list.id)
        task.title = "新标题 #Work"
        task.notes = "备注 #生活"
        try tasks.update(task)
        XCTAssertEqual(Set(try tasks.tags(forTask: task.id)), ["work", "生活"])
        task.title = "无标签"
        task.notes = ""
        try tasks.update(task)
        XCTAssertEqual(try tasks.tags(forTask: task.id), [])
    }

    func testSoftDeleteRestoreAndPurge() throws {
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "待删除", listId: list.id)
        let deletedAt = Date()
        try tasks.delete(id: task.id, now: deletedAt)
        XCTAssertNil(try tasks.find(id: task.id))
        try tasks.restore(id: task.id, deletedAt: deletedAt)
        XCTAssertEqual(try tasks.find(id: task.id)?.title, "待删除")
        try tasks.delete(id: task.id, now: deletedAt)
        try tasks.purgeDeleted(olderThan: deletedAt.addingTimeInterval(31 * 86400))
        let rows = try db.query("SELECT * FROM tasks WHERE id = ?;", [task.id])
        XCTAssertTrue(rows.isEmpty)
    }

    func testDeleteListMovesIncompleteTasksAndSoftDeletesCompleted() throws {
        let keep = try lists.ensureDefaultList()
        let target = try lists.create(name: "临时")
        let open = try tasks.create(title: "未完成", listId: target.id)
        var done = try tasks.create(title: "已完成", listId: target.id)
        done.completedAt = Date()
        try tasks.update(done)
        try lists.delete(id: target.id, deleteTasks: false)
        XCTAssertEqual(try tasks.find(id: open.id)?.listId, keep.id)
        XCTAssertNil(try tasks.find(id: done.id))
    }

    func testDeleteListWithTasksSoftDeletesAllAndKeepsDefault() throws {
        let only = try lists.ensureDefaultList()
        let task = try tasks.create(title: "任务", listId: only.id)
        try lists.delete(id: only.id, deleteTasks: true)
        XCTAssertNil(try tasks.find(id: task.id))
        let remaining = try lists.all()
        XCTAssertEqual(remaining.count, 1)
        XCTAssertTrue(remaining[0].isDefault)
        XCTAssertEqual(remaining[0].name, "任务")
    }
}
