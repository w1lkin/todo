import Foundation

public struct NotificationPlan: Equatable {
    public let identifier: String
    public let taskId: String
    public let title: String
    public let body: String
    public let fireDate: Date

    public init(identifier: String, taskId: String, title: String, body: String, fireDate: Date) {
        self.identifier = identifier
        self.taskId = taskId
        self.title = title
        self.body = body
        self.fireDate = fireDate
    }
}

public enum NotificationAction: String {
    case complete
    case snoozeHour
    case snoozeMorning
}

public enum NotificationPlanner {
    public static let prefix = "task."
    public static let categoryIdentifier = "TASK"
    public static let completeAction = "TODO_COMPLETE"
    public static let snoozeHourAction = "TODO_SNOOZE_1H"
    public static let snoozeMorningAction = "TODO_SNOOZE_MORNING"

    public static func identifier(taskId: String) -> String { prefix + taskId }

    public static func taskId(fromIdentifier identifier: String) -> String? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return String(identifier.dropFirst(prefix.count))
    }

    public static func plans(tasks: [TaskItem], listNames: [String: String], now: Date = Date()) -> [NotificationPlan] {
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

    public static func tomorrowMorning(from date: Date, calendar: Calendar = DateCodec.calendar) -> Date {
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: nextDay) ?? nextDay
    }

    public static func snoozeOneHour(from date: Date) -> Date { date.addingTimeInterval(3600) }
}
