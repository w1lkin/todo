@testable import TodoCore
import XCTest

final class TaskQueriesTests: XCTestCase {
    private var db: SQLiteDB!
    private var lists: ListRepository!
    private var tasks: TaskRepository!
    private var listId: String!

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("queries-\(UUID().uuidString).sqlite").path
        db = try SQLiteDB(path: path)
        try Schema.migrate(db)
        lists = ListRepository(db: db)
        tasks = TaskRepository(db: db)
        listId = try lists.ensureDefaultList().id
    }

    func testSortOrders() throws {
        var list = try lists.ensureDefaultList()
        _ = try tasks.create(title: "B 任务", listId: list.id)
        var b = try tasks.create(title: "A 任务", listId: list.id)
        b.importance = 1
        try tasks.update(b)
        list.sortOrder = .alpha
        list.sortDirection = .asc
        try lists.update(list)
        XCTAssertEqual(try tasks.sortedIncompleteTasks(inList: list).map(\.title), ["A 任务", "B 任务"])
        list.sortOrder = .importance
        list.sortDirection = .desc
        try lists.update(list)
        XCTAssertEqual(try tasks.sortedIncompleteTasks(inList: list).map(\.title), ["A 任务", "B 任务"])
    }

    func testMyDayAndSuggestions() throws {
        let now = Date()
        let today = DateCodec.day(now)
        let yesterday = DateCodec.addDays(-1, to: now)
        let inMyDay = try tasks.create(title: "已在今天", listId: listId)
        try tasks.setMyDay(id: inMyDay.id, day: today)
        var dueToday = try tasks.create(title: "今天到期", listId: listId)
        dueToday.dueDate = DateCodec.startOfDay(now)
        try tasks.update(dueToday)
        var overdue = try tasks.create(title: "已过期", listId: listId)
        overdue.dueDate = DateCodec.startOfDay(yesterday)
        try tasks.update(overdue)
        let suggestionTitles = Set(try tasks.myDaySuggestions(now: now).map(\.title))
        XCTAssertFalse(suggestionTitles.contains("今天到期"))
        XCTAssertTrue(suggestionTitles.contains("已过期"))
        XCTAssertFalse(suggestionTitles.contains("已在今天"))
        XCTAssertEqual(Set(try tasks.myDayTasks(day: today).map(\.title)), ["已在今天", "今天到期"])
    }

    func testDueTodaySyncsIntoMyDayButNotOtherDays() throws {
        let now = Date()
        let today = DateCodec.day(now)
        let tomorrow = DateCodec.addDays(1, to: now)
        var dueToday = try tasks.create(title: "今天到期", listId: listId)
        dueToday.dueDate = DateCodec.startOfDay(now)
        try tasks.update(dueToday, now: now)
        XCTAssertEqual(try tasks.find(id: dueToday.id)?.myDayDate, today)

        var dueTomorrow = try tasks.create(title: "明天到期", listId: listId)
        dueTomorrow.dueDate = DateCodec.startOfDay(tomorrow)
        try tasks.update(dueTomorrow, now: now)
        XCTAssertNil(try tasks.find(id: dueTomorrow.id)?.myDayDate)

        var task = try tasks.create(title: "手动移除", listId: listId)
        try tasks.setMyDay(id: task.id, day: today, now: now)
        try tasks.setMyDay(id: task.id, day: nil, now: now)
        XCTAssertNil(try tasks.find(id: task.id)?.myDayDate)
    }

    func testReorderMyDayPersistsPositions() throws {
        let now = Date()
        let today = DateCodec.day(now)
        let a = try tasks.create(title: "A", listId: listId)
        let b = try tasks.create(title: "B", listId: listId)
        let c = try tasks.create(title: "C", listId: listId)
        try tasks.setMyDay(id: a.id, day: today, now: now)
        try tasks.setMyDay(id: b.id, day: today, now: now)
        try tasks.setMyDay(id: c.id, day: today, now: now)
        try tasks.reorderMyDay(day: today, ids: [c.id, a.id, b.id], now: now)
        XCTAssertEqual(try tasks.myDayTasks(day: today).map(\.id), [c.id, a.id, b.id])
    }

    func testSyncDueTodayIntoMyDayAddsExistingTasks() throws {
        let now = Date()
        let today = DateCodec.day(now)
        let dueToday = try tasks.create(title: "已有今天到期", listId: listId)
        try db.execute("UPDATE tasks SET due_date = ? WHERE id = ?;", [today, dueToday.id])
        try tasks.syncDueTodayIntoMyDay(now: now)
        XCTAssertEqual(try tasks.find(id: dueToday.id)?.myDayDate, today)
        XCTAssertNotNil(try tasks.find(id: dueToday.id)?.myDayPosition)
    }

    func testSearchTitleNotesStepsAndTag() throws {
        var a = try tasks.create(title: "写周报 #工作", listId: listId)
        a.notes = ""
        try tasks.update(a)
        var b = try tasks.create(title: "买牛奶", listId: listId)
        b.notes = "顺便买面包 #生活"
        try tasks.update(b)
        try db.execute("INSERT INTO steps(id, task_id, title, completed, position, created_at, deleted_at) VALUES(?,?,?,?,?,?,NULL);",
                       [UUID().uuidString, a.id, "整理数据", 0, "V", DateCodec.stamp(Date())])
        XCTAssertEqual(try tasks.search(query: "整理").map(\.title), ["写周报 #工作"])
        XCTAssertEqual(try tasks.search(query: "面包").map(\.title), ["买牛奶"])
        XCTAssertEqual(Set(try tasks.search(query: "工作").map(\.title)), ["写周报 #工作"])
        XCTAssertEqual(try tasks.search(query: "", tag: "生活").map(\.title), ["买牛奶"])
        XCTAssertTrue(try tasks.search(query: "   ").isEmpty)
        XCTAssertEqual(try tasks.allTagNames(), ["工作", "生活"])
    }

    func testAllTagNamesOnlyIncludesActiveTasks() throws {
        let active = try tasks.create(title: "保留 #保留", listId: listId)
        let removed = try tasks.create(title: "删除 #临时", listId: listId)
        _ = active
        try tasks.delete(id: removed.id, now: Date())
        XCTAssertEqual(try tasks.allTagNames(), ["保留"])
    }

    func testCompletedSectionAndAllOrdered() throws {
        var done = try tasks.create(title: "已办", listId: listId)
        done.completedAt = Date()
        try tasks.update(done)
        _ = try tasks.create(title: "待办", listId: listId)
        XCTAssertEqual(try tasks.allCompletedTasks().map(\.title), ["已办"])
        XCTAssertEqual(try tasks.allOpenTasksOrdered().map(\.title), ["待办"])
    }

    func testPlannedGrouperBuckets() throws {
        let calendar = DateCodec.calendar
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))!
        func task(_ id: String, dayOffset: Int) -> TaskItem {
            let due = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now))!
            return TaskItem(id: id, listId: "L", title: id, notes: "", completedAt: nil, dueDate: due, importance: 0,
                            reminderAt: nil, recurrence: .none, myDayDate: nil, myDayPosition: nil, position: id,
                            source: "manual", createdAt: now, updatedAt: now, deletedAt: nil)
        }
        let groups = PlannedGrouper.groups(tasks: [task("past", dayOffset: -1), task("today", dayOffset: 0),
                                                   task("tomorrow", dayOffset: 1), task("week", dayOffset: 3),
                                                   task("later", dayOffset: 10)], now: now, calendar: calendar)
        XCTAssertEqual(groups.map(\.title), ["已过期", "今天", "明天", "本周", "以后"])
        XCTAssertEqual(groups.map { $0.tasks.map(\.title) }, [["past"], ["today"], ["tomorrow"], ["week"], ["later"]])
    }
}
