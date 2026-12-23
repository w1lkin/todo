@testable import TodoCore
import XCTest

final class NotificationPlannerTests: XCTestCase {
    private func makeTask(id: String, reminder: Date?, completedAt: Date? = nil, deletedAt: Date? = nil) -> TaskItem {
        TaskItem(id: id, listId: "L1", title: "买牛奶", notes: "", completedAt: completedAt, dueDate: nil,
                 importance: 0, reminderAt: reminder, recurrence: .none, myDayDate: nil, myDayPosition: nil,
                 position: "V", source: "manual", createdAt: Date(timeIntervalSince1970: 0),
                 updatedAt: Date(timeIntervalSince1970: 0), deletedAt: deletedAt)
    }

    func testPlansFiltersPastCompletedDeletedAndSortsByFireDate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let soon = now.addingTimeInterval(60)
        let later = now.addingTimeInterval(3600)
        let tasks = [
            makeTask(id: "past", reminder: now.addingTimeInterval(-1)),
            makeTask(id: "done", reminder: soon, completedAt: now),
            makeTask(id: "deleted", reminder: soon, deletedAt: now),
            makeTask(id: "none", reminder: nil),
            makeTask(id: "b", reminder: later),
            makeTask(id: "a", reminder: soon)
        ]
        let plans = NotificationPlanner.plans(tasks: tasks, listNames: ["L1": "工作"], now: now)
        XCTAssertEqual(plans.map(\.taskId), ["a", "b"])
        XCTAssertEqual(plans[0].identifier, "task.a")
        XCTAssertEqual(plans[0].title, "买牛奶")
        XCTAssertEqual(plans[0].body, "工作")
        XCTAssertEqual(plans[0].fireDate, soon)
    }

    func testIdentifierRoundTripAndInvalid() {
        XCTAssertEqual(NotificationPlanner.identifier(taskId: "abc"), "task.abc")
        XCTAssertEqual(NotificationPlanner.taskId(fromIdentifier: "task.abc"), "abc")
        XCTAssertNil(NotificationPlanner.taskId(fromIdentifier: "other.abc"))
    }

    func testTomorrowMorningIsNextDayAtNine() throws {
        let calendar = DateCodec.calendar
        let base = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 23, minute: 10)))
        let result = NotificationPlanner.tomorrowMorning(from: base, calendar: calendar)
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: result)
        XCTAssertEqual(c.year, 2026)
        XCTAssertEqual(c.month, 12)
        XCTAssertEqual(c.day, 23)
        XCTAssertEqual(c.hour, 9)
        XCTAssertEqual(c.minute, 0)
    }
}
