import SwiftUI
import AppKit

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var newListName = ""
    @FocusState private var newListFocused: Bool
    @State private var deleteCandidate: TaskList?
    @FocusState private var searchFocus: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索", text: Binding(get: { model.searchText }, set: { model.searchText = $0; model.reload() }))
                    .textFieldStyle(.plain)
                    .focused($searchFocus)
                if model.searched {
                    Button { model.clearSearch() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)

            List(selection: Binding(
                get: { Optional(model.selection) },
                set: { if let value = $0 { model.select(value) } }
            )) {
                Section("智能列表") {
                    Label("我的一天", systemImage: "sun.max.fill").foregroundStyle(.orange).tag(SidebarSelection.myDay)
                    Label("重要", systemImage: "star.fill").foregroundStyle(.yellow).tag(SidebarSelection.important)
                    Label("计划", systemImage: "calendar").foregroundStyle(.blue).tag(SidebarSelection.planned)
                    Label("所有", systemImage: "tray.full").tag(SidebarSelection.all)
                    Label("已完成", systemImage: "checkmark.circle").foregroundStyle(.green).tag(SidebarSelection.completed)
                }
                Section("列表") {
                    ForEach(model.lists) { list in
                        Label(list.name, systemImage: "circle.fill")
                            .foregroundStyle(Color.todoTheme(list.themeColor))
                            .tag(SidebarSelection.list(list.id))
                            .contextMenu {
                                Button("重命名") { rename(list) }
                                Menu("主题色") {
                                    ForEach(ThemeColors.listThemes, id: \.self) { color in
                                        Button(color) {
                                            model.updateList(id: list.id) { $0.themeColor = color }
                                        }
                                    }
                                }
                                Button("切换显示已完成") {
                                    model.updateList(id: list.id) { $0.showCompleted.toggle() }
                                }
                                Divider()
                                Button("删除列表…", role: .destructive) { deleteCandidate = list }
                            }
                    }
                    .onMove { from, to in model.moveList(fromOffsets: from, toOffset: to) }
                }
            }
            .listStyle(.sidebar)

            HStack {
                SettingsLink { Label("设置", systemImage: "gearshape") }
                    .buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)

            HStack(spacing: 6) {
                TextField("新建列表", text: $newListName)
                    .textFieldStyle(.roundedBorder)
                    .focused($newListFocused)
                    .onSubmit(addList)
                Button(action: addList) {
                    Image(systemName: "plus")
                }
                .disabled(newListName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(8)
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searchFocus = true }
        .onReceive(NotificationCenter.default.publisher(for: .newList)) { _ in newListFocused = true }
        .confirmationDialog(
            "删除列表「\(deleteCandidate?.name ?? "")」？",
            isPresented: Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } }),
            presenting: deleteCandidate
        ) { list in
            Button("仅删除列表（未完成任务移入默认列表）") {
                model.deleteList(id: list.id, deleteTasks: false)
                deleteCandidate = nil
            }
            Button("连同任务一起删除", role: .destructive) {
                model.deleteList(id: list.id, deleteTasks: true)
                deleteCandidate = nil
            }
            Button("取消", role: .cancel) { deleteCandidate = nil }
        }
    }

    private func addList() {
        let name = newListName
        newListName = ""
        model.createList(name: name)
    }

    private func rename(_ list: TaskList) {
        let alert = NSAlert()
        alert.messageText = "重命名列表"
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = list.name
        alert.accessoryView = field
        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                model.updateList(id: list.id) { $0.name = name }
            }
        }
    }
}
