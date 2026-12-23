import SwiftUI
import TodoCore

enum IOSRoute: Hashable {
    case sidebar
    case task(String)
    case settings
}

struct ContentView: View {
    @Environment(IOSAppModel.self) private var model
    @State private var path: [IOSRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !model.isLoaded {
                    ProgressView("正在加载…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    TaskAreaView(
                        onOpenSidebar: { path.append(.sidebar) },
                        onOpenTask: { id in path.append(.task(id)) },
                        onOpenSettings: { path.append(.settings) }
                    )
                }
            }
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .sidebar:
                    IOSSidebarView(
                        onClose: {
                            if !path.isEmpty { path.removeLast() }
                        },
                        onOpenSettings: { path.append(.settings) }
                    )
                case .task(let id):
                    TaskDetailView(taskId: id)
                case .settings:
                    SettingsView()
                }
            }
        }
        .preferredColorScheme(colorScheme)
        .alert("出错了", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var colorScheme: ColorScheme? {
        switch model.appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
