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

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 10)
    }

    private var defaultList: TaskList? {
        model.lists.first { $0.isDefault }
    }

    private var visibleUserLists: [TaskList] {
        model.lists.filter { !$0.isDefault && model.isSidebarItemVisible(SidebarVisibility.list($0.id)) }
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            accountRow
            searchBar
            List(selection: Binding(
                get: { Optional(model.selection) },
                set: { if let value = $0 { model.select(value) } }
            )) {
                Section {
                    if model.isSidebarItemVisible(SidebarVisibility.myDay) {
                        smartRow("我的一天", icon: "sun.max", selection: .myDay)
                    }
                    if model.isSidebarItemVisible(SidebarVisibility.important) {
                        smartRow("重要", icon: "star", selection: .important)
                    }
                    if model.isSidebarItemVisible(SidebarVisibility.planned) {
                        smartRow("计划", icon: "calendar", selection: .planned)
                    }
                    if model.isSidebarItemVisible(SidebarVisibility.all) {
                        smartRow("所有", icon: "tray.full", selection: .all)
                    }
                    if model.isSidebarItemVisible(SidebarVisibility.completed) {
                        smartRow("已完成", icon: "checkmark.circle", selection: .completed)
                    }
                    if let defaultList, model.isSidebarItemVisible(SidebarVisibility.list(defaultList.id)) {
                        defaultListRow(defaultList)
                            .tag(SidebarSelection.list(defaultList.id))
                            .contextMenu { listMenu(defaultList) }
                    }
                }
                Section {
                    Divider()
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowSeparator(.hidden)
                        .selectionDisabled(true)
                    ForEach(visibleUserLists) { list in
                        listRow(list)
                            .tag(SidebarSelection.list(list.id))
                            .contextMenu { listMenu(list) }
                    }
                    .onMove { from, to in model.moveList(fromOffsets: from, toOffset: to) }
                }
            }
            .listStyle(.sidebar)

            Divider()
            bottomBar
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

    private var accountRow: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [
                        Color(red: 0.48, green: 0.50, blue: 0.54),
                        Color(red: 0.66, green: 0.68, blue: 0.72)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 1) {
                Text(Self.userName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text("本地待办")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 38)
        .padding(.bottom, 12)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("搜索", text: Binding(
                get: { model.searchText },
                set: { model.searchText = $0; model.reload() }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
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
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color(nsColor: .textBackgroundColor)))
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private func smartRow(_ title: String, icon: String, selection: SidebarSelection) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(title)
                .font(.system(size: 13))
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .listRowInsets(rowInsets)
        .tag(selection)
    }

    @ViewBuilder
    private func defaultListRow(_ list: TaskList) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "house")
                .font(.system(size: 14))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22)
            if renamingId == list.id {
                TextField("列表名称", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($renameFocused)
                    .onSubmit { commitRename(list) }
                    .onExitCommand { renamingId = nil }
            } else {
                Text(list.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .listRowInsets(rowInsets)
    }

    @ViewBuilder
    private func listRow(_ list: TaskList) -> some View {
        HStack(spacing: 8) {
            Text(ThemeColors.icon(for: list.themeColor))
                .font(.system(size: 15))
                .frame(width: 22)
            if renamingId == list.id {
                TextField("列表名称", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($renameFocused)
                    .onSubmit { commitRename(list) }
                    .onExitCommand { renamingId = nil }
            } else {
                Text(list.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text("\(model.listCounts[list.id] ?? 0)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 5)
        .listRowInsets(rowInsets)
    }

    @ViewBuilder
    private func listMenu(_ list: TaskList) -> some View {
        Button("重命名") { beginRename(list) }
        Menu("图标与颜色") {
            ForEach(ThemeColors.listThemes, id: \.self) { color in
                Button {
                    model.updateList(id: list.id) { $0.themeColor = color }
                } label: {
                    Label("\(ThemeColors.icon(for: color)) \(ThemeColors.displayName(color))",
                          systemImage: list.themeColor == color ? "checkmark.circle.fill" : "circle")
                }
            }
        }
        Button(list.showCompleted ? "隐藏已完成" : "显示已完成") {
            model.updateList(id: list.id) { $0.showCompleted.toggle() }
        }
        Divider()
        Button("删除列表…", role: .destructive) { deleteCandidate = list }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if isAddingList {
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
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        } else {
            HStack(spacing: 8) {
                Button { beginAddList() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .medium))
                        Text("新建列表")
                            .font(.system(size: 13))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                SettingsLink {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("设置")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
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

    private static var userName: String {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return full.isEmpty ? "Todo" : full
    }
}
