import SwiftUI
import UIKit
import UserNotifications
import TodoCore

final class TodoIOSAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationService.shared.registerCategories()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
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

@main
struct TodoIOSApp: App {
    @UIApplicationDelegateAdaptor(TodoIOSAppDelegate.self) private var appDelegate
    @State private var model = IOSAppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .task { await model.start() }
        }
    }
}
