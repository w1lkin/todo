import SwiftUI
import AppKit

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var newListName = ""
    @State private var isAddingList = false
    @FocusState private var newListFocused: Bool
    @State private var renamingId: String?
    @State private var renameText = ""
    @FocusState private var renameFocused: Bool
    @State private var deleteCandidate: TaskList?
    @FocusState private var searchFocus: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            searchBar
            List(selection: Binding(
                get: { Optional(model.selection) },
                set: { if let value = $0 { model.select(value) } }
            )) {
                Section("智能列表") {
                    smartRow("我的一天", icon: "sun.max.fill", color: .todoTheme("orange"), selection: .myDay)
                    smartRow("重要", icon: "star.fill", color: Color(red: 0.95, green: 0.42, blue: 0.24), selection: .important)
                    smartRow("计划", icon: "calendar", color: .todoTheme("blue"), selection: .planned)
                    smartRow("所有", icon: "tray.full.fill", color: .todoTheme("teal"), selection: .all)
                    smartRow("已完成", icon: "checkmark.circle.fill", color: .todoTheme("green"), selection: .completed)
                }
                Section("列表") {
                    ForEach(model.lists) { list in
                        listRow(list)
                            .tag(SidebarSelection.list(list.id))
                            .contextMenu { listMenu(list) }
                    }
                    .onMove { from, to in model.moveList(fromOffsets: from, toOffset: to) }
                }
            }
            .listStyle(.sidebar)

            Divider()

            if isAddingList {
                addListField
            } else {
                Button { beginAddList() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text("新建列表")
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            Divider()

            HStack {
                SettingsLink {
                    Label("设置", systemImage: "gearshape")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searchFocus = true }
        .onReceive(NotificationCenter.default.publisher(for: .newList)) { _ in beginAddList() }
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

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("搜索", text: Binding(
                get: { model.searchText },
                set: { model.searchText = $0; model.reload() }
            ))
            .textFieldStyle(.plain)
            .focused($searchFocus)
            if !model.searchText.isEmpty || model.searched {
                Button { model.clearSearch() } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("清除搜索")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func smartRow(_ title: String, icon: String, color: Color, selection: SidebarSelection) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 20)
            Text(title)
        }
        .tag(selection)
    }

    @ViewBuilder
    private func listRow(_ list: TaskList) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color.todoTheme(list.themeColor))
                .frame(width: 20)
            if renamingId == list.id {
                TextField("列表名称", text: $renameText)
                    .textFieldStyle(.plain)
                    .focused($renameFocused)
                    .onSubmit { commitRename(list) }
                    .onExitCommand { renamingId = nil }
            } else {
                Text(list.name)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func listMenu(_ list: TaskList) -> some View {
        Button("重命名") { beginRename(list) }
        Menu("主题色") {
            ForEach(ThemeColors.listThemes, id: \.self) { color in
                Button {
                    model.updateList(id: list.id) { $0.themeColor = color }
                } label: {
                    Label(ThemeColors.displayName(color), systemImage: list.themeColor == color ? "checkmark.circle.fill" : "circle")
                }
            }
        }
        Button(list.showCompleted ? "隐藏已完成" : "显示已完成") {
            model.updateList(id: list.id) { $0.showCompleted.toggle() }
        }
        Divider()
        Button("删除列表…", role: .destructive) { deleteCandidate = list }
    }

    private var addListField: some View {
        HStack(spacing: 6) {
            TextField("列表名称", text: $newListName)
                .textFieldStyle(.roundedBorder)
                .focused($newListFocused)
                .onSubmit(addList)
                .onExitCommand { cancelAddList() }
            Button(action: addList) {
                Image(systemName: "checkmark")
            }
            .buttonStyle(.borderless)
            .disabled(newListName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(action: cancelAddList) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func beginAddList() {
        isAddingList = true
        DispatchQueue.main.async { newListFocused = true }
    }

    private func cancelAddList() {
        isAddingList = false
        newListName = ""
    }

    private func addList() {
        let name = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            cancelAddList()
            return
        }
        newListName = ""
        isAddingList = false
        model.createList(name: name)
    }

    private func beginRename(_ list: TaskList) {
        renamingId = list.id
        renameText = list.name
        DispatchQueue.main.async { renameFocused = true }
    }

    private func commitRename(_ list: TaskList) {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renamingId = nil
        guard !name.isEmpty, name != list.name else { return }
        model.updateList(id: list.id) { $0.name = name }
    }
}
