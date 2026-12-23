import SwiftUI
import TodoCore

private struct IOSListTaskGroup: Identifiable {
    let id: String
    let name: String
    let icon: String
    let tasks: [TaskItem]
}

struct TaskAreaView: View {
    @Environment(IOSAppModel.self) private var model
    let onOpenSidebar: () -> Void
    let onOpenTask: (String) -> Void
    let onOpenSettings: () -> Void

    @State private var newTaskTitle = ""
    @FocusState private var addFocused: Bool
    @State private var selecting = false
    @State private var showCompletedExpanded = true
    @State private var hideMyDayCompleted = false
    @State private var showSuggestions = true
    @State private var suggestionsExpanded = true

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                content
            }
        }
        .navigationTitle(model.title)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomArea }
    }

    // MARK: 衍生状态

    private var isThemedList: Bool {
        guard !model.isSearching else { return false }
        switch model.selection {
        case .myDay, .list:
            return true
        default:
            return false
        }
    }

    private var headerTint: Color {
        isThemedList ? .white : Color.accentColor
    }

    private var themeColorName: String {
        if let list = selectedList { return list.themeColor }
        if model.selection == .myDay { return model.myDayThemeColor }
        return "blue"
    }

    private var titleColor: Color {
        isThemedList ? .white : Color.primary
    }

    private var showsAddField: Bool {
        guard !model.isSearching else { return false }
        switch model.selection {
        case .planned, .completed:
            return false
        default:
            return true
        }
    }

    private var showsListNameInRows: Bool {
        if case .list = model.selection { return false }
        return true
    }

    private var hasSelectableRows: Bool {
        if model.isSearching { return !model.searchResults.isEmpty }
        switch model.selection {
        case .planned: return !model.tasks.isEmpty
        case .completed: return !model.completedTasks.isEmpty
        default: return !model.tasks.isEmpty || !model.completedTasks.isEmpty
        }
    }

    private var selectedList: TaskList? { model.selectedList }

    private var subtitleText: String? {
        guard !model.isSearching, case .myDay = model.selection else { return nil }
        return IOSText.headerDate(Date())
    }

    // MARK: 顶部标题栏

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                IOSBackButton(title: "列表", tint: headerTint) {
                    onOpenSidebar()
                }

                Spacer(minLength: 0)

                if selecting {
                    Button("取消") {
                        selecting = false
                        model.clearChecked()
                    }
                    .font(.system(size: 17))
                    .foregroundStyle(headerTint)
                } else if model.isSearching {
                    Button("取消") {
                        model.clearSearch()
                    }
                    .font(.system(size: 17))
                    .foregroundStyle(headerTint)
                } else {
                    if model.selection == .myDay {
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                showSuggestions.toggle()
                            }
                        } label: {
                            Image(systemName: "lightbulb")
                                .font(.system(size: 19))
                                .foregroundStyle(headerTint)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showSuggestions ? "隐藏建议任务" : "显示建议任务")
                        Menu {
                            ForEach(IOSThemeColors.palette, id: \.key) { item in
                                Button {
                                    model.setMyDayThemeColor(item.key)
                                } label: {
                                    Label(item.label,
                                          systemImage: model.myDayThemeColor == item.key ? "checkmark" : "")
                                }
                            }
                        } label: {
                            Image(systemName: "sun.max")
                                .font(.system(size: 19))
                                .foregroundStyle(headerTint)
                                .frame(width: 30, height: 30)
                        }
                        .accessibilityLabel("更改主题")
                    }
                    Menu {
                        overflowMenu
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(headerTint)
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel("更多")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let subtitleText {
                    Text(subtitleText)
                        .font(.system(size: 15))
                        .foregroundStyle(isThemedList ? Color.white.opacity(0.92) : Color.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            if model.isSearching {
                searchFieldRow
            }
        }
    }

    @ViewBuilder
    private var overflowMenu: some View {
        if let list = selectedList {
            Picker("排序方式", selection: Binding(
                get: { list.sortOrder },
                set: { value in model.updateList(id: list.id) { $0.sortOrder = value } }
            )) {
                ForEach(ListSortOrder.allCases) { order in
                    Text(order.sortTitle).tag(order)
                }
            }
            Picker("排序方向", selection: Binding(
                get: { list.sortDirection },
                set: { value in model.updateList(id: list.id) { $0.sortDirection = value } }
            )) {
                Text("升序").tag(SortDirection.asc)
                Text("降序").tag(SortDirection.desc)
            }
            Divider()
            Button(list.showCompleted ? "隐藏已完成" : "显示已完成") {
                model.updateList(id: list.id) { $0.showCompleted.toggle() }
            }
            Divider()
        }
        if model.selection == .myDay {
            Menu("更改主题…") {
                ForEach(IOSThemeColors.palette, id: \.key) { item in
                    Button {
                        model.setMyDayThemeColor(item.key)
                    } label: {
                        Label(item.label,
                              systemImage: model.myDayThemeColor == item.key ? "checkmark" : "")
                    }
                }
            }
            Button(hideMyDayCompleted ? "显示已完成任务" : "隐藏已完成任务") {
                withAnimation(.easeInOut(duration: 0.16)) { hideMyDayCompleted.toggle() }
            }
            Divider()
        }
        if hasSelectableRows {
            Button("选择任务") { selecting = true }
        }
        Button("设置") { onOpenSettings() }
    }

    private var searchFieldRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            TextField("搜索任务", text: Binding(
                get: { model.searchText },
                set: { model.searchText = $0; model.reload() }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            if !model.searchText.isEmpty || model.tagFilter != nil {
                Button {
                    model.searchText = ""
                    model.tagFilter = nil
                    model.reload()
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

    // MARK: 背景与主内容

    private var background: some View {
        Group {
            if isThemedList {
                IOSListBackgroundView(color: themeColorName)
            } else {
                Color(.systemBackground).ignoresSafeArea()
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var content: some View {
        if model.isSearching {
            searchContent
        } else {
            switch model.selection {
            case .planned:
                plannedContent
            case .completed:
                completedContent
            default:
                regularContent
            }
        }
    }

    private var regularEmpty: Bool {
        if !model.suggestions.isEmpty, showSuggestions { return false }
        return model.tasks.isEmpty && model.completedTasks.isEmpty
    }

    @ViewBuilder
    private var regularContent: some View {
        if regularEmpty {
            IOSEmptyStateView(
                icon: "checklist",
                title: "暂无任务",
                subtitle: showsAddField ? "在下方输入内容开始添加" : nil,
                onDark: isThemedList
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if let list = selectedList, list.sortOrder != .position {
                    sortChipRow(list)
                }
                if model.selection == .myDay, showSuggestions, !model.suggestions.isEmpty {
                    suggestionsSection
                }
                if !model.tasks.isEmpty {
                    Section {
                        ForEach(model.tasks) { task in
                            taskRow(task, showsListName: showsListNameInRows,
                                    reorderable: model.canReorderTasks && !selecting)
                        }
                    }
                }
                if !model.completedTasks.isEmpty && !(model.selection == .myDay && hideMyDayCompleted) {
                    completedSection
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var plannedContent: some View {
        if model.plannedGroups.isEmpty {
            IOSEmptyStateView(
                icon: "calendar",
                title: "没有已计划的任务",
                subtitle: "为任务设置截止日期或提醒后会显示在这里"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(model.plannedGroups, id: \.title) { group in
                    Section {
                        ForEach(group.tasks) { task in
                            taskRow(task, showsListName: true)
                        }
                    } header: {
                        HStack {
                            Text(group.title)
                            Spacer()
                            Text("\(group.tasks.count)")
                                .monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var completedByList: [IOSListTaskGroup] {
        model.lists.compactMap { list in
            let items = model.completedTasks.filter { $0.listId == list.id }
            guard !items.isEmpty else { return nil }
            return IOSListTaskGroup(id: list.id, name: list.name, icon: list.displayIcon, tasks: items)
        }
    }

    private func groupSectionHeader(_ group: IOSListTaskGroup, showsIcon: Bool) -> some View {
        HStack(spacing: 6) {
            if showsIcon {
                Text(group.icon)
            }
            Text(group.name)
            Spacer()
            Text("\(group.tasks.count)")
                .monospacedDigit()
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .textCase(nil)
    }

    @ViewBuilder
    private var completedContent: some View {
        if model.completedTasks.isEmpty {
            IOSEmptyStateView(icon: "checkmark.circle", title: "暂无已完成任务")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(completedByList) { group in
                    Section {
                        ForEach(group.tasks) { task in
                            taskRow(task, showsListName: false)
                        }
                    } header: {
                        groupSectionHeader(group, showsIcon: true)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var searchByList: [IOSListTaskGroup] {
        model.lists.compactMap { list in
            let items = model.searchResults.filter { $0.listId == list.id }
            guard !items.isEmpty else { return nil }
            return IOSListTaskGroup(id: list.id, name: list.name, icon: list.displayIcon, tasks: items)
        }
    }

    @ViewBuilder
    private var searchContent: some View {
        VStack(spacing: 0) {
            if !model.allTags.isEmpty {
                tagChips
            }
            if model.searchResults.isEmpty {
                IOSEmptyStateView(
                    icon: "magnifyingglass",
                    title: "没有匹配的任务",
                    subtitle: "试试其他关键词或标签"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(searchByList) { group in
                        Section {
                            ForEach(group.tasks) { task in
                                taskRow(task, showsListName: false)
                            }
                        } header: {
                            groupSectionHeader(group, showsIcon: true)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tagChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.allTags, id: \.self) { tag in
                    let selected = model.tagFilter == tag
                    Button {
                        model.tagFilter = selected ? nil : tag
                        model.reload()
                    } label: {
                        Text("#\(tag)")
                            .font(.callout)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(selected ? Color.accentColor : Color(.secondarySystemFill)))
                            .foregroundStyle(selected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
                if model.tagFilter != nil {
                    Button("清除标签") {
                        model.tagFilter = nil
                        model.reload()
                    }
                    .font(.callout)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    // MARK: 行包装与分区

    private var themedRowInsets: EdgeInsets {
        if isThemedList {
            return EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14)
        }
        return EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)
    }

    private func rowChrome<S: View>(_ view: S) -> some View {
        view
            .listRowBackground(Color.clear)
            .listRowSeparator(isThemedList ? .hidden : .visible)
            .listRowInsets(themedRowInsets)
    }

    private func sortChipRow(_ list: TaskList) -> some View {
        HStack(spacing: 8) {
            Menu {
                Picker("排序方式", selection: Binding(
                    get: { list.sortOrder },
                    set: { value in model.updateList(id: list.id) { $0.sortOrder = value } }
                )) {
                    ForEach(ListSortOrder.allCases) { order in
                        Text(order.sortTitle).tag(order)
                    }
                }
                Divider()
                Picker("排序方向", selection: Binding(
                    get: { list.sortDirection },
                    set: { value in model.updateList(id: list.id) { $0.sortDirection = value } }
                )) {
                    Text("升序").tag(SortDirection.asc)
                    Text("降序").tag(SortDirection.desc)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text("按\(list.sortOrder.sortTitle)排列")
                    Image(systemName: "chevron.down").font(.system(size: 9))
                }
                .font(.footnote)
                .foregroundStyle(isThemedList ? Color.white.opacity(0.9) : Color.secondary)
            }
            Button {
                model.updateList(id: list.id) {
                    $0.sortOrder = .position
                    $0.sortDirection = .asc
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11))
                    .foregroundStyle(isThemedList ? Color.white.opacity(0.85) : Color.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("重置为自定义顺序")
            Spacer(minLength: 0)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
    }

    private var sectionHeaderColor: Color {
        isThemedList ? Color.white.opacity(0.9) : Color.secondary
    }

    private var suggestionsSection: some View {
        Section {
            if suggestionsExpanded {
                ForEach(model.suggestions) { task in
                    rowChrome(
                        IOSSuggestionRow(task: task, cardStyle: isThemedList, onOpen: { onOpenTask(task.id) })
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        swipeActions(for: task)
                    }
                }
            }
        } header: {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { suggestionsExpanded.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: suggestionsExpanded ? "chevron.down" : "chevron.right")
                    Text("建议任务 \(model.suggestions.count)")
                }
                .font(.footnote)
                .foregroundStyle(sectionHeaderColor)
            }
            .buttonStyle(.plain)
            .textCase(nil)
        }
    }

    private var completedSection: some View {
        Section {
            if showCompletedExpanded {
                ForEach(model.completedTasks) { task in
                    taskRow(task, showsListName: showsListNameInRows)
                }
            }
        } header: {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { showCompletedExpanded.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: showCompletedExpanded ? "chevron.down" : "chevron.right")
                    Text("已完成 \(model.completedTasks.count)")
                }
                .font(.footnote)
                .foregroundStyle(sectionHeaderColor)
            }
            .buttonStyle(.plain)
            .textCase(nil)
        }
    }

    private func taskRow(
        _ task: TaskItem,
        showsListName: Bool,
        reorderable: Bool = false
    ) -> some View {
        reorderableRow(
            rowChrome(
                IOSTaskRow(
                    task: task,
                    showsListName: showsListName,
                    isSelecting: selecting,
                    isChecked: model.checkedIds.contains(task.id),
                    cardStyle: isThemedList,
                    onOpen: { onOpenTask(task.id) },
                    onToggleSelect: { model.toggleChecked(taskId: task.id) }
                )
            )
            .contentShape(Rectangle())
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                swipeActions(for: task)
            },
            reorderable: reorderable,
            id: task.id
        )
    }

    @ViewBuilder
    private func reorderableRow<Content: View>(
        _ content: Content,
        reorderable: Bool,
        id: String
    ) -> some View {
        if reorderable {
            content
                .draggable(id)
                .dropDestination(for: String.self) { items, _ in
                    guard let moving = items.first, moving != id,
                          model.tasks.contains(where: { $0.id == moving }) else { return false }
                    model.reorderTasks(movingId: moving, targetId: id)
                    return true
                }
        } else {
            content
        }
    }

    @ViewBuilder
    private func swipeActions(for task: TaskItem) -> some View {
        Button(role: .destructive) {
            model.deleteTasks([task.id], label: "任务已删除")
        } label: {
            Label("删除", systemImage: "trash")
        }
        Button {
            model.toggleMyDay(taskId: task.id)
        } label: {
            Label(myDayLabel(task), systemImage: "sun.max")
        }
        .tint(.orange)
    }

    private func myDayLabel(_ task: TaskItem) -> String {
        task.myDayDate == DateCodec.day(Date()) ? "移出我的一天" : "我的一天"
    }

    // MARK: 底部栏

    @ViewBuilder
    private var bottomArea: some View {
        VStack(spacing: 0) {
            if let undo = model.undo {
                undoBar(undo)
            }
            if model.checkedIds.count > 1 {
                batchBar
            }
            if showsAddField {
                addBar
            }
        }
    }

    private func undoBar(_ undo: IOSUndoState) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(undo.label)
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button("撤销") { model.undoDelete() }
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var batchBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                Text("已选 \(model.checkedIds.count) 项")
                    .font(.footnote.weight(.semibold))
                Button {
                    model.batchComplete()
                    selecting = false
                } label: {
                    Label("完成", systemImage: "checkmark.circle")
                }
                Button {
                    model.batchAddToMyDay()
                    selecting = false
                } label: {
                    Label("我的一天", systemImage: "sun.max")
                }
                Menu {
                    ForEach(model.lists) { list in
                        Button(list.name) {
                            model.batchMove(toListId: list.id)
                            selecting = false
                        }
                    }
                } label: {
                    Label("移动", systemImage: "folder")
                }
                Button(role: .destructive) {
                    model.batchDelete()
                    selecting = false
                } label: {
                    Label("删除", systemImage: "trash")
                }
                Button("取消选择") {
                    model.clearChecked()
                    selecting = false
                }
            }
            .font(.footnote)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var addBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: 20))
                .foregroundStyle(isThemedList ? Color.white.opacity(0.92) : Color.secondary)
            TextField(
                "",
                text: $newTaskTitle,
                prompt: Text("添加任务")
                    .foregroundStyle(isThemedList ? Color.white.opacity(0.9) : Color.secondary)
            )
            .focused($addFocused)
            .font(.system(size: 17))
            .foregroundStyle(isThemedList ? Color.white : Color.primary)
            .tint(isThemedList ? Color.white : Color.accentColor)
            .submitLabel(.done)
            .onSubmit { submitAdd() }
            if !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("添加") { submitAdd() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isThemedList ? Color.white : Color.accentColor)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .background {
            if isThemedList {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.24))
                }
            } else {
                RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemFill))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private func submitAdd() {
        let text = newTaskTitle
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        newTaskTitle = ""
        model.addTask(title: text)
        addFocused = true
    }
}

// MARK: 任务行

struct IOSTaskRow: View {
    @Environment(IOSAppModel.self) private var model
    let task: TaskItem
    let showsListName: Bool
    let isSelecting: Bool
    let isChecked: Bool
    let cardStyle: Bool
    let onOpen: () -> Void
    let onToggleSelect: () -> Void

    @State private var showRename = false
    @State private var renameDraft = ""

    private var inMyDay: Bool {
        task.myDayDate == DateCodec.day(Date())
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                model.toggleCompleted(taskId: task.id)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23, weight: .light))
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)
            .disabled(isSelecting)
            .opacity(isSelecting ? 0.4 : 1)

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.system(size: 17))
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? Color.secondary : Color.primary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasBadges {
                    IOSTaskBadges(task: task, showsListName: showsListName)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if isSelecting {
                    onToggleSelect()
                } else {
                    onOpen()
                }
            }

            if isSelecting {
                Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21))
                    .foregroundStyle(isChecked ? Color.accentColor : Color.secondary)
                    .frame(width: 28, height: 28)
            } else {
                Button {
                    model.toggleImportant(taskId: task.id)
                } label: {
                    Image(systemName: task.isImportant ? "star.fill" : "star")
                        .font(.system(size: 17))
                        .foregroundStyle(task.isImportant ? Color.yellow : Color.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(task.isImportant ? "取消重要" : "标记为重要")
            }
        }
        .padding(.vertical, cardStyle ? 12 : 2)
        .padding(.horizontal, cardStyle ? 14 : 0)
        .background(
            cardStyle ? Color(.systemBackground) : Color.clear,
            in: RoundedRectangle(cornerRadius: 12)
        )
        .contextMenu {
            Button {
                model.toggleCompleted(taskId: task.id)
            } label: {
                Label(task.isCompleted ? "标记为未完成" : "标记为已完成",
                      systemImage: task.isCompleted ? "circle" : "checkmark.circle")
            }
            Button {
                model.toggleMyDay(taskId: task.id)
            } label: {
                Label(inMyDay ? "移出我的一天" : "加入我的一天", systemImage: "sun.max")
            }
            Button {
                model.toggleImportant(taskId: task.id)
            } label: {
                Label(task.isImportant ? "取消重要" : "标记为重要", systemImage: "star")
            }
            Button {
                renameDraft = task.title
                showRename = true
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            Menu {
                ForEach(model.lists.filter { $0.id != task.listId }) { list in
                    Button(list.name) { model.moveTask(taskId: task.id, toListId: list.id) }
                }
            } label: {
                Label("移动到", systemImage: "folder")
            }
            Divider()
            Button(role: .destructive) {
                model.deleteTasks([task.id], label: "任务已删除")
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .alert("重命名任务", isPresented: $showRename) {
            TextField("任务标题", text: $renameDraft)
            Button("确定") { commitRename() }
            Button("取消", role: .cancel) {}
        }
    }

    private var hasBadges: Bool {
        task.dueDate != nil || task.reminderAt != nil || task.recurrence.isActive
            || (model.taskMeta[task.id]?.stepsTotal ?? 0) > 0
            || (model.taskMeta[task.id]?.attachmentCount ?? 0) > 0
            || showsListName
    }

    private func commitRename() {
        let trimmed = String(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !trimmed.isEmpty, trimmed != task.title else { return }
        model.updateTaskTitle(taskId: task.id, title: trimmed)
    }
}

// MARK: 徽标

private struct IOSBadgeData: Identifiable {
    let id: String
    let icon: String?
    let emoji: String?
    let text: String?
    let color: Color
}

struct IOSTaskBadges: View {
    @Environment(IOSAppModel.self) private var model
    let task: TaskItem
    let showsListName: Bool

    private var badges: [IOSBadgeData] {
        var items: [IOSBadgeData] = []
        if showsListName, let list = model.lists.first(where: { $0.id == task.listId }) {
            items.append(IOSBadgeData(id: "list", icon: nil, emoji: list.displayIcon,
                                      text: list.name, color: .secondary))
        }
        if let due = task.dueDate {
            items.append(IOSBadgeData(id: "due", icon: "calendar", emoji: nil,
                                      text: IOSText.dayText(due), color: IOSText.dueColor(due)))
        }
        if let reminder = task.reminderAt {
            items.append(IOSBadgeData(id: "reminder", icon: "bell", emoji: nil,
                                      text: IOSText.reminderText(reminder), color: .secondary))
        }
        if task.recurrence.isActive {
            items.append(IOSBadgeData(id: "repeat", icon: "arrow.triangle.2.circlepath", emoji: nil,
                                      text: IOSText.recurrenceSummary(task.recurrence), color: .secondary))
        }
        if let meta = model.taskMeta[task.id], meta.stepsTotal > 0 {
            items.append(IOSBadgeData(id: "steps",
                                      icon: meta.stepsDone == meta.stepsTotal ? "checklist.checked" : "checklist",
                                      emoji: nil, text: "\(meta.stepsDone)/\(meta.stepsTotal)", color: .secondary))
        }
        if let meta = model.taskMeta[task.id], meta.attachmentCount > 0 {
            items.append(IOSBadgeData(id: "attachment", icon: "paperclip", emoji: nil,
                                      text: "\(meta.attachmentCount)", color: .secondary))
        }
        return items
    }

    var body: some View {
        let items = badges
        HStack(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, badge in
                if index > 0 {
                    Text("·")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    if let emoji = badge.emoji {
                        Text(emoji)
                    }
                    if let icon = badge.icon {
                        Image(systemName: icon)
                    }
                    if let text = badge.text {
                        Text(text)
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(badge.color)
            }
        }
        .lineLimit(1)
    }
}

// MARK: 建议任务行

struct IOSSuggestionRow: View {
    @Environment(IOSAppModel.self) private var model
    let task: TaskItem
    let cardStyle: Bool
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                model.toggleMyDay(taskId: task.id)
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 23, weight: .light))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("加入我的一天")

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.system(size: 17))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    if let due = task.dueDate {
                        HStack(spacing: 3) {
                            Image(systemName: "calendar")
                            Text(IOSText.dayText(due))
                        }
                        .foregroundStyle(IOSText.dueColor(due))
                    }
                    if let reminder = task.reminderAt {
                        HStack(spacing: 3) {
                            Image(systemName: "bell")
                            Text(IOSText.reminderText(reminder))
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 13))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { onOpen() }

            Button {
                model.toggleImportant(taskId: task.id)
            } label: {
                Image(systemName: task.isImportant ? "star.fill" : "star")
                    .font(.system(size: 17))
                    .foregroundStyle(task.isImportant ? Color.yellow : Color.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.isImportant ? "取消重要" : "标记为重要")
        }
        .padding(.vertical, cardStyle ? 12 : 2)
        .padding(.horizontal, cardStyle ? 14 : 0)
        .background(
            cardStyle ? Color(.systemBackground) : Color.clear,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }
}
