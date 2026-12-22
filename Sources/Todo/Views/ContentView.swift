import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .frame(minWidth: 220)
        } content: {
            VStack(spacing: 8) {
                Text(currentTitle).font(.title2).bold()
                Text("选择或新建任务").foregroundStyle(.secondary)
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        } detail: {
            Text("选择任务查看详情")
                .foregroundStyle(.secondary)
                .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(colorScheme)
        .alert("出错了", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var currentTitle: String {
        switch model.selection {
        case .myDay: return "我的一天"
        case .important: return "重要"
        case .planned: return "计划"
        case .all: return "所有"
        case .completed: return "已完成"
        case .list(let id): return model.lists.first { $0.id == id }?.name ?? "列表"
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
