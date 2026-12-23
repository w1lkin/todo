import TodoCore
import SwiftUI

@main
struct TodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Todo") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1020, minHeight: 640)
                .task { await model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            AppCommands(model: model)
        }
        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
