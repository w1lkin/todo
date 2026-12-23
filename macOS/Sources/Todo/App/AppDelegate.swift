import TodoCore
import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NotificationService.shared.registerCategories()
        NSApp.setActivationPolicy(.regular)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let taskId = response.notification.request.content.userInfo["taskId"] as? String ?? ""
        let action: NotificationAction?
        switch response.actionIdentifier {
        case NotificationPlanner.completeAction: action = .complete
        case NotificationPlanner.snoozeHourAction: action = .snoozeHour
        case NotificationPlanner.snoozeMorningAction: action = .snoozeMorning
        default: action = nil
        }
        if let action {
            NotificationEventBus.shared.emit(action, taskId: taskId)
        }
    }
}
