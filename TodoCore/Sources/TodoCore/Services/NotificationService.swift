import Foundation
import UserNotifications

public final class NotificationService {
    public static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()

    private init() {}

    public func registerCategories() {
        let complete = UNNotificationAction(identifier: NotificationPlanner.completeAction, title: "完成")
        let hour = UNNotificationAction(identifier: NotificationPlanner.snoozeHourAction, title: "延后 1 小时")
        let morning = UNNotificationAction(identifier: NotificationPlanner.snoozeMorningAction, title: "延后到明天上午")
        let category = UNNotificationCategory(identifier: NotificationPlanner.categoryIdentifier,
                                              actions: [complete, hour, morning], intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    public func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    public func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    public func reschedule(tasks: [TaskItem], listNames: [String: String]) async {
        let plans = NotificationPlanner.plans(tasks: tasks, listNames: listNames)
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map(\.identifier).filter { $0.hasPrefix(NotificationPlanner.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for plan in plans {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.sound = .default
            content.categoryIdentifier = NotificationPlanner.categoryIdentifier
            content.userInfo = ["taskId": plan.taskId]
            let comps = DateCodec.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: plan.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: plan.identifier, content: content, trigger: trigger))
        }
    }

    public func sendTestNotification() async {
        let content = UNMutableNotificationContent()
        content.title = "Todo 测试通知"
        content.body = "本地通知可用。"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "test.\(UUID().uuidString)", content: content, trigger: trigger))
    }
}

public final class NotificationEventBus {
    public static let shared = NotificationEventBus()
    public var onAction: ((NotificationAction, String) -> Void)?
    private init() {}

    public func emit(_ action: NotificationAction, taskId: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onAction?(action, taskId)
        }
    }
}
