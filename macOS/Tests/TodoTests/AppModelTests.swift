@testable import TodoCore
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

        model.createList(name: "📁 工作")
        XCTAssertEqual(model.lists.map(\.name), ["任务", "工作"])
        let work = try XCTUnwrap(model.lists.first { $0.name == "工作" })
        XCTAssertEqual(work.icon, "📁")
        model.updateList(id: work.id) { $0.name = "工作2"; $0.themeColor = "red"; $0.icon = "🎯" }
        XCTAssertEqual(model.lists.first { $0.id == work.id }?.name, "工作2")
        XCTAssertEqual(model.lists.first { $0.id == work.id }?.themeColor, "red")
        XCTAssertEqual(model.lists.first { $0.id == work.id }?.icon, "🎯")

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

    func testAddTaskToggleRecurringDeleteAndUndo() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        let list = try XCTUnwrap(model.lists.first)
        model.select(.list(list.id))
        model.addTask(title: "买牛奶\n买面包")
        XCTAssertEqual(model.tasks.map(\.title), ["买牛奶", "买面包"])

        let env = try XCTUnwrap(model.env)
        let first = try XCTUnwrap(model.tasks.first)
        var recurring = try XCTUnwrap(try env.tasks.find(id: first.id))
        recurring.dueDate = DateCodec.startOfDay(Date())
        recurring.recurrence = Recurrence(type: .daily, interval: 1)
        try env.tasks.update(recurring)
        model.reload()

        model.toggleCompleted(taskId: first.id)
        XCTAssertEqual(model.tasks.count, 2)
        XCTAssertTrue(model.tasks.contains { $0.source == "recurrence" && $0.title == "买牛奶" })
        XCTAssertEqual(model.completedTasks.count, 1)

        model.deleteTask(taskId: first.id)
        XCTAssertEqual(model.completedTasks.count, 0)
        XCTAssertNotNil(model.undo)
        model.undoDelete()
        XCTAssertEqual(model.completedTasks.count, 1)
        XCTAssertNil(model.undo)
    }

    func testStepsAndAttachmentsThroughModel() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        let list = try XCTUnwrap(model.lists.first)
        model.select(.list(list.id))
        model.addTask(title: "写方案")
        let task = try XCTUnwrap(model.tasks.first)
        model.selectedTaskId = task.id
        model.loadDetail()

        model.addStep(title: "步骤一")
        XCTAssertEqual(model.steps.map(\.title), ["步骤一"])
        model.addStep(title: "步骤二")
        let stepOne = try XCTUnwrap(model.steps.first)
        model.toggleStep(id: stepOne.id, completed: true)
        XCTAssertEqual(model.steps.first?.completed, true)
        model.reorderSteps(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(model.steps.map(\.title), ["步骤二", "步骤一"])
        model.renameStep(id: stepOne.id, title: "步骤一改")
        XCTAssertTrue(model.steps.contains { $0.title == "步骤一改" })
        model.deleteStep(id: stepOne.id)
        XCTAssertEqual(model.steps.count, 1)

        let file = dir.appendingPathComponent("attachment.txt")
        try "abc".write(to: file, atomically: true, encoding: .utf8)
        model.addAttachmentFiles([file])
        XCTAssertEqual(model.attachments.count, 1)
        XCTAssertEqual(model.attachments.first?.displayName, "attachment.txt")
        let stored = try XCTUnwrap(model.attachments.first)
        let storedURL = try XCTUnwrap(model.env?.store.absoluteURL(forStoredPath: stored.storedPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storedURL.path))
        model.removeAttachment(id: stored.id)
        XCTAssertTrue(model.attachments.isEmpty)
    }

    func testNewTaskAtBottomAndMoveTaskBetweenLists() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        let list = try XCTUnwrap(model.lists.first)
        model.select(.list(list.id))
        model.addTask(title: "已有任务")
        model.addTask(title: "最新任务")
        XCTAssertEqual(model.tasks.map(\.title), ["已有任务", "最新任务"])
        XCTAssertEqual(model.listCounts[list.id], 2)

        let latestId = try XCTUnwrap(model.tasks.last?.id)
        model.createList(name: "工作")
        let work = try XCTUnwrap(model.lists.first { $0.name == "工作" })
        XCTAssertEqual(model.selection, .list(work.id))
        model.moveTask(taskId: latestId, toListId: work.id)
        XCTAssertEqual(model.tasks.map(\.title), ["最新任务"])
        XCTAssertEqual(model.listCounts[work.id], 1)
        XCTAssertEqual(model.listCounts[list.id], 1)

        model.select(.list(list.id))
        XCTAssertEqual(model.tasks.map(\.title), ["已有任务"])
    }

    func testAddTaskAtBottomForDescendingPositionList() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        let list = try XCTUnwrap(model.lists.first)
        model.select(.list(list.id))
        model.updateList(id: list.id) { $0.sortDirection = .desc }
        model.addTask(title: "第一个")
        model.addTask(title: "第二个")
        XCTAssertEqual(model.tasks.map(\.title), ["第一个", "第二个"])
    }

    func testSidebarVisibilityDefaultsPersistenceAndSelectionFallback() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        XCTAssertTrue(model.isSidebarItemVisible(SidebarVisibility.myDay))
        XCTAssertFalse(model.isSidebarItemVisible(SidebarVisibility.important))
        XCTAssertFalse(model.isSidebarItemVisible(SidebarVisibility.planned))
        XCTAssertFalse(model.isSidebarItemVisible(SidebarVisibility.all))
        XCTAssertFalse(model.isSidebarItemVisible(SidebarVisibility.completed))

        let list = try XCTUnwrap(model.lists.first)
        XCTAssertTrue(model.isSidebarItemVisible(SidebarVisibility.list(list.id)))

        model.select(.important)
        model.setSidebarItemVisible(SidebarVisibility.important, false)
        XCTAssertEqual(model.selection, .myDay)

        model.setSidebarItemVisible(SidebarVisibility.important, true)
        model.setSidebarItemVisible(SidebarVisibility.list(list.id), false)
        XCTAssertFalse(model.isSidebarItemVisible(SidebarVisibility.list(list.id)))

        let reloaded = AppModel(dataDir: dir, notificationsEnabled: false)
        await reloaded.start()
        XCTAssertTrue(reloaded.isSidebarItemVisible(SidebarVisibility.important))
        XCTAssertFalse(reloaded.isSidebarItemVisible(SidebarVisibility.list(list.id)))
    }

    func testListGroupsCreateAssignCollapseRenameDelete() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        let list = try XCTUnwrap(model.lists.first)
        model.createGroup(name: "学习")
        let group = try XCTUnwrap(model.groups.first)
        XCTAssertEqual(group.name, "学习")
        XCTAssertFalse(group.collapsed)

        model.setListGroup(listId: list.id, groupId: group.id)
        XCTAssertEqual(model.lists.first { $0.id == list.id }?.groupId, group.id)

        model.toggleGroupCollapsed(id: group.id)
        XCTAssertEqual(model.groups.first?.collapsed, true)
        model.renameGroup(id: group.id, name: "学习资料")
        XCTAssertEqual(model.groups.first?.name, "学习资料")

        let reloaded = AppModel(dataDir: dir, notificationsEnabled: false)
        await reloaded.start()
        XCTAssertEqual(reloaded.groups.map(\.name), ["学习资料"])
        XCTAssertEqual(reloaded.groups.first?.collapsed, true)
        XCTAssertEqual(reloaded.lists.first { $0.id == list.id }?.groupId, group.id)

        reloaded.deleteGroup(id: group.id)
        XCTAssertTrue(reloaded.groups.isEmpty)
        XCTAssertNil(reloaded.lists.first { $0.id == list.id }?.groupId)
    }
}
