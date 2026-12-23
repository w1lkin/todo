@testable import TodoCore
import XCTest

final class RecurrenceServiceTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func testDailyWithInterval() {
        let due = date(2026, 12, 20)
        let now = date(2026, 12, 22)
        let rule = Recurrence(type: .daily, interval: 2)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: now, calendar: calendar), date(2026, 12, 24))
    }

    func testEarlyReminderFutureDueAdvancesOneInterval() {
        let due = date(2026, 12, 30)
        let now = date(2026, 12, 22)
        let rule = Recurrence(type: .daily, interval: 3)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: now, calendar: calendar), date(2027, 1, 2))
    }

    func testWeeklyOnSpecifiedWeekdays() {
        let due = date(2026, 12, 21)
        let now = date(2026, 12, 21)
        let rule = Recurrence(type: .weekly, interval: 1, daysOfWeek: [1, 3, 5])
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: now, calendar: calendar), date(2026, 12, 23))
        XCTAssertEqual(RecurrenceService.nextDueDate(after: date(2026, 12, 23), rule: rule, now: now, calendar: calendar), date(2026, 12, 25))
        XCTAssertEqual(RecurrenceService.nextDueDate(after: date(2026, 12, 25), rule: rule, now: now, calendar: calendar), date(2026, 12, 28))
    }

    func testWeeklyWithIntervalSkipsWeeks() {
        let due = date(2026, 12, 21)
        let rule = Recurrence(type: .weekly, interval: 2, daysOfWeek: [1])
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: due, calendar: calendar), date(2027, 1, 4))
    }

    func testMonthlyClampsToLastDay() {
        let due = date(2026, 1, 31)
        let rule = Recurrence(type: .monthly)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: due, calendar: calendar), date(2026, 2, 28))
    }

    func testYearlyClampsLeapDay() {
        let due = date(2024, 2, 29)
        let rule = Recurrence(type: .yearly)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: due, calendar: calendar), date(2025, 2, 28))
    }

    func testNextInstancePreservesOffsetAndClearsState() {
        let due = date(2026, 12, 22)
        let reminder = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: due)!
        var task = TaskItem(id: "old", listId: "L1", title: "周报", notes: "备注", completedAt: due, dueDate: due,
                            importance: 1, reminderAt: reminder,
                            recurrence: Recurrence(type: .daily, interval: 1),
                            myDayDate: "2026-12-22", myDayPosition: "V", position: "V", source: "manual",
                            createdAt: due, updatedAt: due, deletedAt: nil)
        task.completedAt = date(2026, 12, 22)
        let next = RecurrenceService.nextInstance(of: task, newId: "new", now: due, calendar: calendar)
        XCTAssertNotNil(next)
        XCTAssertEqual(next?.id, "new")
        XCTAssertNil(next?.completedAt)
        XCTAssertNil(next?.myDayDate)
        XCTAssertEqual(next?.dueDate, date(2026, 12, 23))
        XCTAssertEqual(next?.reminderAt, calendar.date(bySettingHour: 9, minute: 30, second: 0, of: date(2026, 12, 23)))
        XCTAssertEqual(next?.source, "recurrence")
        XCTAssertEqual(next?.recurrence, task.recurrence)
    }
}
