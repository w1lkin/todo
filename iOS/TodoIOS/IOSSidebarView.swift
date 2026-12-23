import SwiftUI
import TodoCore

private enum SidebarPrompt: Identifiable {
    case addList
    case addGroup
    case renameList(TaskList)
    case renameGroup(ListGroup)
    case customIcon(TaskList)

    var id: String {
        switch self {
        case .addList: return "addList"
        case .addGroup: return "addGroup"
        case .renameList(let list): return "renameList-\(list.id)"
        case .renameGroup(let group): return "renameGroup-\(group.id)"
        case .customIcon(let list): return "customIcon-\(list.id)"
        }
    }
}

private enum SidebarConfirm: Identifiable {
    case deleteList(TaskList)
    case deleteGroup(ListGroup)

    var id: String {
        switch self {
        case .deleteList(let list): return "deleteList-\(list.id)"
        case .deleteGroup(let group): return "deleteGroup-\(group.id)"
        }
    }
}

struct IOSSidebarView: View {
    @Environment(IOSAppModel.self) private var model
    let onClose: () -> Void
    var onOpenSettings: () -> Void = {}

    @State private var prompt: SidebarPrompt?
    @State private var promptText = ""
    @State private var confirm: SidebarConfirm?
    @State private var showSearchField = false
    @FocusState private var searchFocused: Bool

    private let selectedRowColor = Color(red: 0.91, green: 0.94, blue: 0.99)

    private var defaultList: TaskList? {
        model.lists.first { $0.isDefault }
    }

    private var visibleUserLists: [TaskList] {
        model.lists.filter {
            !$0.isDefault && model.isSidebarItemVisible(SidebarVisibility.list($0.id))
        }
    }

    private var ungroupedLists: [TaskList] {
        visibleUserLists.filter { $0.groupId == nil }
    }

    private func lists(in group: ListGroup) -> [TaskList] {
        visibleUserLists.filter { $0.groupId == group.id }
    }

    var body: some View {
        VStack(spacing: 0) {
            accountRow
            if showSearchField {
                searchRow
            }
            ScrollView {
                VStack(spacing: 0) {
                    smartSection
                    if defaultList != nil {
                        Divider().padding(.leading, 56)
                    }
                    listSection
                }
            }
            bottomBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.systemBackground).ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if model.searched {
                showSearchField = true
            }
        }
        .alert(promptTitle, isPresented: Binding(
            get: { prompt != nil },
            set: { if !$0 { prompt = nil } }
        )) {
            TextField(promptPlaceholder, text: $promptText)
            Button("确定") { submitPrompt() }
            Button("取消", role: .cancel) { prompt = nil }
        } message: {
            if let message = promptMessage {
                Text(message)
            }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(
            get: { confirm != nil },
            set: { if !$0 { confirm = nil } }
        ), titleVisibility: .visible, presenting: confirm) { item in
            switch item {
            case .deleteList(let list):
                Button("仅删除列表（未完成任务移入默认列表）") {
                    model.deleteList(id: list.id, deleteTasks: false)
                    confirm = nil
                }
                Button("连同任务一起删除", role: .destructive) {
                    model.deleteList(id: list.id, deleteTasks: true)
                    confirm = nil
                }
                Button("取消", role: .cancel) { confirm = nil }
            case .deleteGroup(let group):
                Button("删除分组（列表保留）", role: .destructive) {
                    model.deleteGroup(id: group.id)
                    confirm = nil
                }
                Button("取消", role: .cancel) { confirm = nil }
            }
        } message: { item in
            switch item {
            case .deleteList:
                Text("仅删除列表时未完成任务会移入默认列表；连同任务一起删除时，任务及其步骤、附件都会被删除。")
            case .deleteGroup:
                Text("分组内的列表会移出分组，不会被删除。")
            }
        }
    }

    // MARK: 顶部账户与搜索

    private var accountRow: some View {
        HStack(spacing: 12) {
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
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 1) {
                Text("Todo")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary)
                Text("本地待办")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("设置")
            Button {
                toggleSearch()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("搜索")
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    private func toggleSearch() {
        if showSearchField {
            showSearchField = false
            searchFocused = false
            if model.searched {
                model.clearSearch()
            }
        } else {
            showSearchField = true
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            TextField("搜索", text: Binding(
                get: { model.searchText },
                set: { model.searchText = $0; model.reload() }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .focused($searchFocused)
            .submitLabel(.search)
            .onSubmit { onClose() }
            if !model.searchText.isEmpty || model.searched {
                Button {
                    model.clearSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemFill)))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: 智能视图与默认列表

    @ViewBuilder
    private var smartSection: some View {
        ForEach(SidebarVisibility.smartItems, id: \.token) { item in
            if model.isSidebarItemVisible(item.token),
               let selection = selection(for: item.token) {
                sidebarRow(
                    icon: AnyView(
                        Image(systemName: smartIcon(item.token))
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                    ),
                    title: item.title,
                    count: model.smartCounts[item.token] ?? 0,
                    showCount: true,
                    active: !model.isSearching && model.selection == selection
                ) {
                    model.select(selection)
                    onClose()
                }
            }
        }
        if let defaultList,
           model.isSidebarItemVisible(SidebarVisibility.list(defaultList.id)) {
            sidebarRow(
                icon: AnyView(
                    Text(defaultList.displayIcon)
                        .font(.system(size: 18))
                ),
                title: defaultList.name,
                count: 0,
                showCount: false,
                active: !model.isSearching && model.selectedList?.id == defaultList.id
            ) {
                model.select(.list(defaultList.id))
                onClose()
            }
        }
    }

    private func selection(for token: String) -> IOSSelection? {
        switch token {
        case SidebarVisibility.myDay: return .myDay
        case SidebarVisibility.important: return .important
        case SidebarVisibility.planned: return .planned
        case SidebarVisibility.all: return .all
        case SidebarVisibility.completed: return .completed
        default: return nil
        }
    }

    private func smartIcon(_ token: String) -> String {
        switch token {
        case SidebarVisibility.myDay: return "sun.max"
        case SidebarVisibility.important: return "star"
        case SidebarVisibility.planned: return "calendar"
        case SidebarVisibility.all: return "infinity"
        case SidebarVisibility.completed: return "checkmark.circle"
        default: return "list.bullet"
        }
    }

    private func sidebarRow(
        icon: AnyView,
        title: String,
        count: Int,
        showCount: Bool,
        active: Bool,
        reserveTrailing: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon
                    .frame(width: 28, height: 28)
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if showCount, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, reserveTrailing ? 48 : 16)
            .frame(height: 52)
            .background(active ? selectedRowColor : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 用户列表与分组

    @ViewBuilder
    private var listSection: some View {
        ForEach(ungroupedLists) { list in
            listRow(list, indented: false)
        }
        ForEach(model.groups) { group in
            groupHeader(group)
            if !group.collapsed {
                ForEach(lists(in: group)) { list in
                    listRow(list, indented: true)
                }
            }
        }
    }

    @ViewBuilder
    private func listRow(_ list: TaskList, indented: Bool) -> some View {
        let active = model.selectedList?.id == list.id && !model.isSearching
        let reorderable = !list.isDefault && !indented && list.groupId == nil
        if reorderable {
            ZStack(alignment: .trailing) {
                sidebarRow(
                    icon: AnyView(
                        Text(list.displayIcon)
                            .font(.system(size: 21))
                    ),
                    title: list.name,
                    count: model.listCounts[list.id] ?? 0,
                    showCount: true,
                    active: active,
                    reserveTrailing: true
                ) {
                    model.select(.list(list.id))
                    onClose()
                }
                .draggable(list.id)
                .dropDestination(for: String.self) { items, _ in
                    guard let moving = items.first, moving != list.id,
                          model.lists.contains(where: { $0.id == moving }) else { return false }
                    model.reorderList(movingId: moving, targetId: list.id)
                    return true
                }

                Menu {
                    listMenu(list)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.trailing, 4)
            }
        } else {
            sidebarRow(
                icon: AnyView(
                    Text(list.displayIcon)
                        .font(.system(size: 21))
                ),
                title: list.name,
                count: model.listCounts[list.id] ?? 0,
                showCount: true,
                active: active
            ) {
                model.select(.list(list.id))
                onClose()
            }
            .padding(.leading, indented ? 20 : 0)
            .contextMenu { listMenu(list) }
        }
    }

    private func groupHeader(_ group: ListGroup) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                model.toggleGroupCollapsed(id: group.id)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: group.collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(group.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("重命名分组") {
                prompt = .renameGroup(group)
                promptText = group.name
            }
            Divider()
            Button("删除分组", role: .destructive) { confirm = .deleteGroup(group) }
        }
    }

    @ViewBuilder
    private func listMenu(_ list: TaskList) -> some View {
        Button("重命名") {
            prompt = .renameList(list)
            promptText = list.name
        }
        Menu("更改图标") {
            ForEach(ListIcon.presets) { preset in
                Button {
                    model.updateList(id: list.id) { $0.icon = preset.icon }
                } label: {
                    Label("\(preset.icon)  \(preset.title)",
                          systemImage: list.displayIcon == preset.icon ? "checkmark.circle.fill" : "circle")
                }
            }
            Divider()
            Button("自定义图标…") {
                prompt = .customIcon(list)
                promptText = list.displayIcon
            }
            Button("恢复默认图标") {
                model.updateList(id: list.id) { $0.icon = ListIcon.defaultIcon }
            }
        }
        Menu("更改颜色") {
            ForEach(IOSThemeColors.palette, id: \.key) { item in
                Button {
                    model.updateList(id: list.id) { $0.themeColor = item.key }
                } label: {
                    Label(item.label,
                          systemImage: list.themeColor == item.key ? "checkmark.circle.fill" : "circle")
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
        if !list.isDefault && list.groupId == nil {
            Divider()
            let index = ungroupedLists.firstIndex { $0.id == list.id } ?? 0
            Button("上移") { model.moveList(id: list.id, by: -1) }
                .disabled(index <= 0)
            Button("下移") { model.moveList(id: list.id, by: 1) }
                .disabled(index >= ungroupedLists.count - 1)
        }
        Divider()
        Button("删除列表…", role: .destructive) { confirm = .deleteList(list) }
    }

    // MARK: 底部新建

    private var bottomBar: some View {
        HStack(spacing: 14) {
            Button {
                prompt = .addList
                promptText = ""
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 21))
                    Text("新建列表")
                        .font(.system(size: 17))
                }
                .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            Spacer()
            Button {
                prompt = .addGroup
                promptText = ""
            } label: {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("新建分组")
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    // MARK: 弹窗

    private var promptTitle: String {
        switch prompt {
        case .addList: return "新建列表"
        case .addGroup: return "新建分组"
        case .renameList: return "重命名列表"
        case .renameGroup: return "重命名分组"
        case .customIcon: return "更改列表图标"
        case .none: return ""
        }
    }

    private var promptPlaceholder: String {
        switch prompt {
        case .addList: return "列表名称"
        case .addGroup: return "分组名称"
        case .renameList: return "列表名称"
        case .renameGroup: return "分组名称"
        case .customIcon: return "图标（emoji）"
        case .none: return ""
        }
    }

    private var promptMessage: String? {
        switch prompt {
        case .addList:
            return "可在名称前加 emoji 设置图标，例如「📁 工作」"
        case .customIcon:
            return "输入一个 emoji 作为列表图标，留空则恢复默认图标。"
        default:
            return nil
        }
    }

    private func submitPrompt() {
        guard let prompt else { return }
        let text = promptText
        self.prompt = nil
        switch prompt {
        case .addList:
            model.createList(name: text)
            onClose()
        case .addGroup:
            model.createGroup(name: text)
        case .renameList(let list):
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name != list.name else { return }
            model.updateList(id: list.id) { $0.name = name }
        case .renameGroup(let group):
            model.renameGroup(id: group.id, name: text)
        case .customIcon(let list):
            guard let icon = ListIcon.parseCustomInput(text) else { return }
            model.updateList(id: list.id) { $0.icon = icon }
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case .deleteList(let list): return "删除列表「\(list.name)」？"
        case .deleteGroup(let group): return "删除分组「\(group.name)」？"
        case .none: return ""
        }
    }
}
