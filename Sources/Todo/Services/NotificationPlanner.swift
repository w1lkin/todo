import Foundation

struct NotificationPlan: Equatable {
    let identifier: String
    let taskId: String
    let title: String
    let body: String
    let fireDate: Date
}

enum NotificationAction: String {
    case complete
    case snoozeHour
    case snoozeMorning
}

enum NotificationPlanner {
    static let prefix = "task."
    static let categoryIdentifier = "TASK"
    static let completeAction = "TODO_COMPLETE"
    static let snoozeHourAction = "TODO_SNOOZE_1H"
    static let snoozeMorningAction = "TODO_SNOOZE_MORNING"

    static func identifier(taskId: String) -> String { prefix + taskId }

    static func taskId(fromIdentifier identifier: String) -> String? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return String(identifier.dropFirst(prefix.count))
    }

    static func plans(tasks: [TaskItem], listNames: [String: String], now: Date = Date()) -> [NotificationPlan] {
        tasks.filter { $0.deletedAt == nil && $0.completedAt == nil }
            .compactMap { task in
                guard let reminder = task.reminderAt, reminder > now else { return nil }
                let title = task.title.isEmpty ? "未命名任务" : task.title
                let body = listNames[task.listId] ?? "Todo"
                return NotificationPlan(identifier: identifier(taskId: task.id), taskId: task.id,
                                        title: title, body: body, fireDate: reminder)
            }
            .sorted { $0.fireDate < $1.fireDate }
    }

    static func tomorrowMorning(from date: Date, calendar: Calendar = DateCodec.calendar) -> Date {
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: nextDay) ?? nextDay
    }

    static func snoozeOneHour(from date: Date) -> Date { date.addingTimeInterval(3600) }
}
