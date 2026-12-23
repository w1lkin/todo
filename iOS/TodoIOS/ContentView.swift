import SwiftUI
import TodoCore

enum IOSRoute: Hashable {
    case task(String)
    case settings
}

struct ContentView: View {
    @Environment(IOSAppModel.self) private var model
    @State private var path: [IOSRoute] = []
    @State private var showSidebar = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                NavigationStack(path: $path) {
                    Group {
                        if !model.isLoaded {
                            ProgressView("正在加载…")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            TaskAreaView(
                                onOpenSidebar: { openSidebar() },
                                onOpenTask: { id in path.append(.task(id)) },
                                onOpenSettings: { path.append(.settings) }
                            )
                        }
                    }
                    .navigationDestination(for: IOSRoute.self) { route in
                        switch route {
                        case .task(let id):
                            TaskDetailView(taskId: id)
                        case .settings:
                            SettingsView()
                        }
                    }
                }

                if showSidebar {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { closeSidebar() }
                        .transition(.opacity)

                    HStack(spacing: 0) {
                        IOSSidebarView(onClose: { closeSidebar() })
                            .frame(width: min(320, geo.size.width * 0.86))
                            .background(Color(.systemBackground).ignoresSafeArea())
                            .contentShape(Rectangle())
                            .onTapGesture {}
                        Spacer(minLength: 0)
                    }
                    .transition(.move(edge: .leading))
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showSidebar)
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

    private func openSidebar() {
        showSidebar = true
    }

    private func closeSidebar() {
        showSidebar = false
    }
}
