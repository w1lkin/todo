import SwiftUI

@main
struct TodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Todo") {
            Text("Todo")
                .frame(minWidth: 900, minHeight: 560)
                .task {
                    if CommandLine.arguments.contains("--notify-spike") {
                        if await NotificationService.shared.requestAuthorization() {
                            await NotificationService.shared.sendTestNotification()
                        }
                    }
                }
        }
    }
}
