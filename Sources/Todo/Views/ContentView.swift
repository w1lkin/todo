import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showDetail = true

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .frame(minWidth: 220)
        } content: {
            TaskAreaView()
                .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if let undo = model.undo {
                        HStack {
                            Text(undo.label)
                            Spacer()
                            Button("撤销") { model.undoDelete() }
                        }
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding(10)
                    }
                }
        } detail: {
            if showDetail {
                if model.detailTask != nil {
                    TaskDetailView()
                        .frame(minWidth: 280)
                } else {
                    Text("选择任务查看详情")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .preferredColorScheme(colorScheme)
        .onReceive(NotificationCenter.default.publisher(for: .toggleDetailPane)) { _ in
            showDetail.toggle()
        }
        .alert("出错了", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好") { model.errorMessage = nil }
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
