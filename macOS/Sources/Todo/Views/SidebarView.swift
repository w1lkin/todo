import TodoCore
import SwiftUI
import AppKit

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var newListName = ""
    @State private var isAddingList = false
    @FocusState private var newListFocused: Bool
    @State private var newGroupName = ""
    @State private var isAddingGroup = false
    @FocusState private var newGroupFocused: Bool
    @State private var renamingId: String?
    @State private var renameText = ""
    @FocusState private var renameFocused: Bool
    @State private var deleteCandidate: TaskList?
    @State private var deleteGroupCandidate: ListGroup?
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

    private var ungroupedLists: [TaskList] {
        visibleUserLists.filter { $0.groupId == nil }
    }

    private func lists(in group: ListGroup) -> [TaskList] {
        visibleUserLists.filter { $0.groupId == group.id }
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
                        smartRow("所有", icon: "infinity", selection: .all)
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
                    ForEach(ungroupedLists) { list in
                        listRow(list)
                            .tag(SidebarSelection.list(list.id))
                            .contextMenu { listMenu(list) }
                            .draggable(list.id)
                            .dropDestination(for: String.self) { items, _ in
                                guard let moving = items.first, moving != list.id,
                                      model.lists.contains(where: { $0.id == moving }) else { return false }
                                model.reorderList(movingId: moving, targetId: list.id)
                                return true
                            }
                    }

                    ForEach(model.groups) { group in
                        groupHeader(group)
                        if !group.collapsed {
                            ForEach(lists(in: group)) { list in
                                listRow(list, indented: true)
                                    .tag(SidebarSelection.list(list.id))
                                    .contextMenu { listMenu(list) }
                            }
                        }
                    }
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
        .confirmationDialog(
            "删除分组「\(deleteGroupCandidate?.name ?? "")」？",
            isPresented: Binding(get: { deleteGroupCandidate != nil }, set: { if !$0 { deleteGroupCandidate = nil } }),
            presenting: deleteGroupCandidate
        ) { group in
            Button("删除分组（列表保留）", role: .destructive) {
                model.deleteGroup(id: group.id)
                deleteGroupCandidate = nil
            }
            Button("取消", role: .cancel) { deleteGroupCandidate = nil }
        } message: { _ in
            Text("分组内的列表会移出分组，不会被删除。")
        }
    }

    private var accountRow: some View {
        HStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [
                        Color(red: 0.48, green: 0.50, blue: 0.54),
                        Color(red: 0.66, green: 0.68, blue: 0.72)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text("Todo")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text("本地待办")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("设置")
        }
        .padding(.horizontal, 14)
        .padding(.top, 36)
        .padding(.bottom, 10)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("搜索", text: Binding(
                get: { model.searchText },
                set: { model.searchText = $0; model.reload() }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .focused($searchFocus)
            .onExitCommand { model.clearSearch() }
            if !model.searchText.isEmpty || model.searched {
                Button { model.clearSearch() } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("清除搜索")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color(nsColor: .textBackgroundColor)))
        .overlay(Capsule().stroke(Color.primary.opacity(0.07), lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 9)
    }

    private func smartRow(_ title: String, icon: String, selection: SidebarSelection) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(title)
                .font(.system(size: 12))
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .listRowInsets(rowInsets)
        .tag(selection)
    }

    @ViewBuilder
    private func defaultListRow(_ list: TaskList) -> some View {
        HStack(spacing: 7) {
            Text(list.displayIcon)
                .font(.system(size: 13))
                .frame(width: 20)
            if renamingId == list.id {
                TextField("列表名称", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($renameFocused)
                    .onSubmit { commitRename(list) }
                    .onExitCommand { renamingId = nil }
            } else {
                Text(list.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .listRowInsets(rowInsets)
    }

    @ViewBuilder
    private func listRow(_ list: TaskList, indented: Bool = false) -> some View {
        HStack(spacing: 7) {
            Text(list.displayIcon)
                .font(.system(size: 13))
                .frame(width: 20)
            if renamingId == list.id {
                TextField("列表名称", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($renameFocused)
                    .onSubmit { commitRename(list) }
                    .onExitCommand { renamingId = nil }
            } else {
                Text(list.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text("\(model.listCounts[list.id] ?? 0)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.leading, indented ? 11 : 0)
        .padding(.vertical, 5)
        .listRowInsets(rowInsets)
    }

    private func groupHeader(_ group: ListGroup) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(group.collapsed ? 0 : 90))
                .animation(.easeInOut(duration: 0.15), value: group.collapsed)
            Text(group.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .padding(.leading, 6)
        .listRowInsets(rowInsets)
        .selectionDisabled(true)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.16)) {
                model.toggleGroupCollapsed(id: group.id)
            }
        }
        .contextMenu {
            Button("重命名分组") { renameGroupPrompt(group) }
            Divider()
            Button("删除分组", role: .destructive) { deleteGroupCandidate = group }
        }
    }

    @ViewBuilder
    private func listMenu(_ list: TaskList) -> some View {
        Button("重命名") { beginRename(list) }
        Menu("更改图标") {
            ForEach(ListIcon.presets) { preset in
                Button {
                    model.updateList(id: list.id) { $0.icon = preset.icon }
                } label: {
                    Label("\(preset.icon)  \(preset.title)",
                          systemImage: list.icon == preset.icon ? "checkmark.circle.fill" : "circle")
                }
            }
            Divider()
            Button("自定义图标…") { changeIconPrompt(list) }
            Button("恢复默认图标") {
                model.updateList(id: list.id) { $0.icon = ListIcon.defaultIcon }
            }
        }
        Menu("更改颜色") {
            ForEach(ThemeColors.palette, id: \.key) { item in
                Button {
                    model.updateList(id: list.id) { $0.themeColor = item.key }
                } label: {
                    Label(item.label, systemImage: list.themeColor == item.key ? "checkmark.circle.fill" : "circle")
                }
            }
        }
        Menu("移动到分组") {
            Button("无分组") { model.setListGroup(listId: list.id, groupId: nil) }
                .disabled(list.groupId == nil)
            ForEach(model.groups) { group in
                Button(group.name) { model.setListGroup(listId: list.id, groupId: group.id) }
                    .disabled(list.groupId == group.id)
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
            .padding(.vertical, 9)
        } else if isAddingGroup {
            HStack(spacing: 6) {
                TextField("分组名称", text: $newGroupName)
                    .textFieldStyle(.roundedBorder)
                    .focused($newGroupFocused)
                    .onSubmit(addGroup)
                    .onExitCommand { cancelAddGroup() }
                Button(action: addGroup) {
                    Image(systemName: "checkmark")
                }
                .buttonStyle(.borderless)
                .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(action: cancelAddGroup) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        } else {
            HStack(spacing: 8) {
                Button { beginAddList() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .medium))
                        Text("新建列表")
                            .font(.system(size: 12))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button { beginAddGroup() } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("新建分组")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    private func beginAddList() {
        isAddingGroup = false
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

    private func beginAddGroup() {
        isAddingList = false
        isAddingGroup = true
        DispatchQueue.main.async { newGroupFocused = true }
    }

    private func cancelAddGroup() {
        isAddingGroup = false
        newGroupName = ""
    }

    private func addGroup() {
        let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            cancelAddGroup()
            return
        }
        newGroupName = ""
        isAddingGroup = false
        model.createGroup(name: name)
    }

    private func renameGroupPrompt(_ group: ListGroup) {
        let alert = NSAlert()
        alert.messageText = "重命名分组"
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = group.name
        alert.accessoryView = field
        if alert.runModal() == .alertFirstButtonReturn {
            model.renameGroup(id: group.id, name: field.stringValue)
        }
    }

    private func changeIconPrompt(_ list: TaskList) {
        let alert = NSAlert()
        alert.messageText = "更改列表图标"
        alert.informativeText = "输入一个 emoji 作为列表图标，留空则恢复默认图标。"
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 180, height: 24))
        field.stringValue = list.displayIcon
        alert.accessoryView = field
        if alert.runModal() == .alertFirstButtonReturn {
            guard let icon = ListIcon.parseCustomInput(field.stringValue) else { return }
            model.updateList(id: list.id) { $0.icon = icon }
        }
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
