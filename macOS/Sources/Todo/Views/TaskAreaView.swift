import AppKit
import TodoCore
import SwiftUI

private struct TaskAreaInteractiveFramesKey: PreferenceKey {
    static var defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

private extension View {
    func taskAreaInteractive() -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(
                key: TaskAreaInteractiveFramesKey.self,
                value: [proxy.frame(in: .named("taskArea"))]
            )
        })
    }
}

struct TaskAreaView: View {
    @Environment(AppModel.self) private var model
    @State private var newTaskTitle = ""
    @FocusState private var addFocused: Bool
    @State private var interactiveFrames: [CGRect] = []

    private var isThemedList: Bool {
        if model.searched { return false }
        switch model.selection {
        case .myDay, .list: return true
        default: return false
        }
    }

    var body: some View {
        ZStack {
            if isThemedList {
                ListBackgroundView(color: themeColorName)
            } else {
                Color(nsColor: .windowBackgroundColor)
                    .ignoresSafeArea()
            }
            VStack(spacing: 0) {
                if model.searched {
                    header
                    SearchResultsView()
                } else {
                    header
                    switch model.selection {
                    case .planned:
                        PlannedListView()
                    case .myDay:
                        MyDaySuggestionsView(onDark: isThemedList)
                        TaskListView()
                    case .completed:
                        CompletedGroupedView()
                    default:
                        TaskListView()
                    }
                    BatchToolbar()
                    if showsAddField { addField }
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isThemedList)
        .coordinateSpace(name: "taskArea")
        .onPreferenceChange(TaskAreaInteractiveFramesKey.self) { interactiveFrames = $0 }
        .simultaneousGesture(
            SpatialTapGesture(coordinateSpace: .named("taskArea"))
                .onEnded { value in
                    let hitInteractive = interactiveFrames.contains {
                        $0.insetBy(dx: -2, dy: -2).contains(value.location)
                    }
                    if !hitInteractive { model.showDetail = false }
                }
        )
        .onReceive(NotificationCenter.default.publisher(for: .focusQuickAdd)) { _ in focusQuickAdd() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                if let icon = headerIcon {
                    Text(icon)
                        .font(.system(size: 20))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(isThemedList ? Color.white : Color.primary)
                        .shadow(color: isThemedList ? .black.opacity(0.25) : .clear, radius: 2, y: 1)
                        .lineLimit(1)
                    if case .myDay = model.selection, !model.searched {
                        Text(Self.headerDateText(Date()))
                            .font(.system(size: 12))
                            .foregroundStyle(isThemedList ? Color.white.opacity(0.9) : Color.secondary)
                            .shadow(color: isThemedList ? .black.opacity(0.2) : .clear, radius: 1, y: 1)
                    }
                }
                Spacer(minLength: 8)
                if let list = listForSelection {
                    headerMenu(list)
                } else if case .myDay = model.selection {
                    myDayThemeMenu
                    myDayMoreMenu
                }
            }
            if let list = listForSelection, list.sortOrder != .position {
                sortChip(list)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 28)
        .padding(.bottom, 9)
        .taskAreaInteractive()
    }

    private var listForSelection: TaskList? {
        if case .list(let id) = model.selection {
            return model.lists.first { $0.id == id }
        }
        return nil
    }

    private static func headerDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        return formatter.string(from: date)
    }

    private var themeColorName: String {
        if let list = listForSelection { return list.themeColor }
        if case .myDay = model.selection { return model.myDayThemeColor }
        return "blue"
    }

    private func headerIconStyle(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(isThemedList ? Color.white : Color.secondary)
            .frame(width: 30, height: 25)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isThemedList ? Color.black.opacity(0.38) : Color.primary.opacity(0.06))
            )
    }

    private var myDayThemeMenu: some View {
        Menu {
            ForEach(ThemeColors.palette, id: \.key) { item in
                Button {
                    model.setMyDayThemeColor(item.key)
                } label: {
                    Label(item.label, systemImage: model.myDayThemeColor == item.key ? "checkmark" : "")
                }
            }
        } label: {
            headerIconStyle("sun.max")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更改主题")
    }

    private var myDayMoreMenu: some View {
        Menu {
            Menu("更改主题…") {
                ForEach(ThemeColors.palette, id: \.key) { item in
                    Button {
                        model.setMyDayThemeColor(item.key)
                    } label: {
                        Label(item.label, systemImage: model.myDayThemeColor == item.key ? "checkmark" : "")
                    }
                }
            }
            Button(model.hideMyDayCompleted ? "显示已完成任务" : "隐藏已完成任务") {
                model.hideMyDayCompleted.toggle()
            }
            Divider()
            Button("打印此列表") { Self.printWindow() }
        } label: {
            headerIconStyle("ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("我的一天选项")
    }

    private static func printWindow() {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView else { return }
        let operation = NSPrintOperation(view: view, printInfo: NSPrintInfo.shared)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.run()
    }

    private var headerIcon: String? {
        if let list = listForSelection {
            return list.displayIcon
        }
        switch model.selection {
        case .myDay: return nil
        case .important: return nil
        case .planned: return nil
        case .all: return nil
        case .completed: return nil
        case .list: return nil
        }
    }

    private func headerMenu(_ list: TaskList) -> some View {
        Menu {
            Picker("排序方式", selection: Binding(
                get: { list.sortOrder },
                set: { newOrder in model.updateList(id: list.id) { $0.sortOrder = newOrder } }
            )) {
                ForEach(ListSortOrder.allCases) { order in
                    Text(order.sortTitle).tag(order)
                }
            }
            Picker("排序方向", selection: Binding(
                get: { list.sortDirection },
                set: { newDirection in model.updateList(id: list.id) { $0.sortDirection = newDirection } }
            )) {
                Text("升序").tag(SortDirection.asc)
                Text("降序").tag(SortDirection.desc)
            }
            Divider()
            Button(list.showCompleted ? "隐藏已完成" : "显示已完成") {
                model.updateList(id: list.id) { $0.showCompleted.toggle() }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isThemedList ? Color.white : Color.secondary)
                .frame(width: 30, height: 25)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isThemedList ? Color.black.opacity(0.38) : Color.primary.opacity(0.06))
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("列表选项")
    }

    private func sortChip(_ list: TaskList) -> some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(ListSortOrder.allCases) { order in
                    Button {
                        model.updateList(id: list.id) { $0.sortOrder = order }
                    } label: {
                        Label(order.sortTitle, systemImage: list.sortOrder == order ? "checkmark" : "")
                    }
                }
                Divider()
                Button("升序") { model.updateList(id: list.id) { $0.sortDirection = .asc } }
                Button("降序") { model.updateList(id: list.id) { $0.sortDirection = .desc } }
            } label: {
                HStack(spacing: 4) {
                    Text("按\(list.sortOrder.sortTitle)排列")
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.36)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Button {
                model.updateList(id: list.id) {
                    $0.sortOrder = .position
                    $0.sortDirection = .asc
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.black.opacity(0.36)))
            }
            .buttonStyle(.plain)
            .help("恢复自定义顺序")
        }
    }

    private var title: String {
        if model.searched { return "搜索" }
        switch model.selection {
        case .myDay: return "我的一天"
        case .important: return "重要"
        case .planned: return "计划"
        case .all: return "所有"
        case .completed: return "已完成"
        case .list(let id): return model.lists.first { $0.id == id }?.name ?? "列表"
        }
    }

    private var showsAddField: Bool {
        if model.searched { return false }
        switch model.selection {
        case .planned, .completed: return false
        default: return true
        }
    }

    private var addField: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isThemedList ? Color.white : Color.secondary)
            TextField("", text: $newTaskTitle, prompt: Text("添加任务")
                .foregroundStyle(isThemedList ? Color.white.opacity(0.85) : Color.secondary))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(isThemedList ? Color.white : Color.primary)
                .focused($addFocused)
                .onSubmit(submit)
            if !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("添加", action: submit)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isThemedList ? Color.white : Color.accentColor)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: isThemedList ? 4 : 8)
                .fill(isThemedList ? Color.black.opacity(0.40) : Color.primary.opacity(0.05))
        )
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, isThemedList ? 16 : 12)
        .taskAreaInteractive()
    }

    private func focusQuickAdd() {
        if !showsAddField {
            if let defaultList = model.lists.first(where: { $0.isDefault }) ?? model.lists.first {
                model.select(.list(defaultList.id))
            }
        }
        if model.searched { model.clearSearch() }
        DispatchQueue.main.async { addFocused = true }
    }

    private func submit() {
        let text = newTaskTitle
        newTaskTitle = ""
        model.addTask(title: text)
        addFocused = true
    }
}

struct TaskListView: View {
    @Environment(AppModel.self) private var model
    @State private var showCompletedSection = true

    private var isThemedList: Bool {
        if model.searched { return false }
        switch model.selection {
        case .myDay, .list: return true
        default: return false
        }
    }

    var body: some View {
        List {
            ForEach(model.tasks) { task in
                if model.canReorderCurrentList {
                    row(task)
                        .draggable(task.id)
                        .dropDestination(for: String.self) { items, _ in
                            guard let moving = items.first, moving != task.id,
                                  model.tasks.contains(where: { $0.id == moving }) else { return false }
                            model.reorderTask(movingId: moving, targetId: task.id)
                            return true
                        }
                } else {
                    row(task)
                }
            }

            if !model.completedTasks.isEmpty && !isMyDayCompletedHidden {
                Section {
                    if showCompletedSection {
                        ForEach(model.completedTasks) { task in
                            row(task)
                        }
                    }
                } header: {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { showCompletedSection.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showCompletedSection ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                            Text("已完成 \(model.completedTasks.count)")
                                .font(.system(size: 11, weight: .semibold))
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isThemedList ? Color.white.opacity(0.88) : Color.secondary)
                    .taskAreaInteractive()
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .animation(.easeInOut(duration: 0.18), value: model.tasks)
        .animation(.easeInOut(duration: 0.18), value: model.completedTasks)
        .overlay {
            if model.tasks.isEmpty && model.completedTasks.isEmpty {
                EmptyStateView(icon: "checklist",
                               title: "暂无任务",
                               subtitle: canAddHere ? "在下方输入内容开始添加" : nil,
                               onDark: isThemedList)
            }
        }
    }

    private func row(_ task: TaskItem) -> some View {
        TaskRowView(task: task, showsListName: showsListName)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 2.5, leading: 18, bottom: 2.5, trailing: 18))
    }

    private var showsListName: Bool {
        switch model.selection {
        case .list: return false
        default: return true
        }
    }

    private var canAddHere: Bool {
        switch model.selection {
        case .planned, .completed: return false
        default: return true
        }
    }

    private var isMyDayCompletedHidden: Bool {
        guard model.hideMyDayCompleted else { return false }
        if case .myDay = model.selection { return true }
        return false
    }
}

struct TaskRowView: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var showsListName: Bool = false
    @State private var editing = false
    @State private var draft = ""
    @State private var isHovered = false
    @FocusState private var focused: Bool

    private var isSelected: Bool { model.selectedTaskId == task.id }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.toggleCompleted(taskId: task.id) } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary.opacity(0.75))
                    .font(.system(size: 17, weight: .regular))
            }
            .buttonStyle(.plain)
            .help(task.isCompleted ? "取消完成" : "完成")
            .animation(.easeInOut(duration: 0.15), value: task.isCompleted)

            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    TextField("标题", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($focused)
                        .onSubmit(commit)
                        .onChange(of: focused) { _, isFocused in
                            if !isFocused { commit() }
                        }
                        .onExitCommand {
                            draft = task.title
                            editing = false
                        }
                } else {
                    Text(task.title.isEmpty ? "未命名任务" : task.title)
                        .font(.system(size: 13))
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .lineLimit(3)
                        .onTapGesture(count: 2) { beginEdit() }
                        .animation(.easeInOut(duration: 0.15), value: task.isCompleted)
                }
                badges
            }
            Spacer(minLength: 4)
            Button { model.updateTaskImportance(taskId: task.id) } label: {
                Image(systemName: task.isImportant ? "star.fill" : "star")
                    .font(.system(size: 14))
                    .foregroundStyle(task.isImportant ? Color.todoTheme("yellow") : Color.secondary.opacity(0.55))
            }
            .buttonStyle(.plain)
            .help(task.isImportant ? "取消重要" : "标记重要")
            .animation(.easeInOut(duration: 0.15), value: task.isImportant)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 11)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? Color.accentColor.opacity(0.55) : Color.black.opacity(isHovered ? 0.14 : 0.05),
                        lineWidth: isSelected ? 1.5 : 1)
        )
        .shadow(color: .black.opacity(isHovered ? 0.09 : 0.045), radius: isHovered ? 2 : 1, y: 0.5)
        .animation(.easeInOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
        .contentShape(Rectangle())
        .onTapGesture {
            model.handleTaskTap(taskId: task.id)
        }
        .contextMenu {
            Button(task.isCompleted ? "取消完成" : "完成") { model.toggleCompleted(taskId: task.id) }
            Button(task.myDayDate == DateCodec.day(Date()) ? "移出我的一天" : "加入我的一天") {
                model.toggleMyDay(taskId: task.id)
            }
            Button(task.isImportant ? "取消重要" : "标记重要") { model.updateTaskImportance(taskId: task.id) }
            Button("重命名") { beginEdit() }
            Menu("移动到") {
                ForEach(model.lists) { list in
                    Button {
                        model.moveTask(taskId: task.id, toListId: list.id)
                    } label: {
                        Label(list.name, systemImage: list.id == task.listId ? "checkmark" : "list.bullet")
                    }
                    .disabled(list.id == task.listId)
                }
            }
            Divider()
            Button("删除", role: .destructive) { model.deleteTask(taskId: task.id) }
        }
        .taskAreaInteractive()
    }

    private struct BadgeItem {
        let emoji: String?
        let icon: String?
        let text: String?
        let color: Color?
    }

    private var badgeItems: [BadgeItem] {
        let meta = model.taskMeta[task.id]
        var items: [BadgeItem] = []
        if showsListName, let list = model.lists.first(where: { $0.id == task.listId }) {
            items.append(BadgeItem(emoji: list.displayIcon, icon: nil, text: list.name, color: .secondary))
        }
        if let due = task.dueDate {
            items.append(BadgeItem(emoji: nil, icon: "calendar", text: Self.dayText(due), color: Self.dueColor(due)))
        }
        if let reminder = task.reminderAt {
            items.append(BadgeItem(emoji: nil, icon: "bell", text: Self.reminderText(reminder), color: .secondary))
        }
        if task.recurrence.isActive {
            items.append(BadgeItem(emoji: nil, icon: "repeat", text: Self.recurrenceBadgeText(task.recurrence), color: .secondary))
        }
        if let meta, meta.stepsTotal > 0 {
            items.append(BadgeItem(emoji: nil,
                                   icon: meta.stepsDone == meta.stepsTotal ? "checklist.checked" : "checklist",
                                   text: "\(meta.stepsDone)/\(meta.stepsTotal)",
                                   color: .secondary))
        }
        if let meta, meta.attachmentCount > 0 {
            items.append(BadgeItem(emoji: nil, icon: "paperclip", text: "\(meta.attachmentCount)", color: .secondary))
        }
        return items
    }

    @ViewBuilder private var badges: some View {
        let items = badgeItems
        if !items.isEmpty {
            HStack(spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Text("·").foregroundStyle(.secondary)
                    }
                    HStack(spacing: 3) {
                        if let emoji = item.emoji { Text(emoji) }
                        if let icon = item.icon { Image(systemName: icon) }
                        if let text = item.text { Text(text).lineLimit(1) }
                    }
                    .foregroundStyle(item.color ?? .secondary)
                }
            }
            .font(.system(size: 10))
        }
    }

    static func recurrenceBadgeText(_ recurrence: Recurrence) -> String {
        if recurrence.type == .weekly,
           max(1, recurrence.interval) == 1,
           recurrence.daysOfWeek.sorted() == [1, 2, 3, 4, 5] {
            return "工作日"
        }
        if recurrence.type == .weekly, max(1, recurrence.interval) == 1, !recurrence.daysOfWeek.isEmpty {
            return "每周"
        }
        if max(1, recurrence.interval) > 1 {
            let unit: String
            switch recurrence.type {
            case .daily: unit = "天"
            case .weekly: unit = "周"
            case .monthly: unit = "月"
            case .yearly: unit = "年"
            case .none: unit = ""
            }
            return "每 \(recurrence.interval) \(unit)"
        }
        return recurrence.type.label
    }

    private func beginEdit() {
        draft = task.title
        editing = true
        DispatchQueue.main.async { focused = true }
    }

    private func commit() {
        editing = false
        let trimmed = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !trimmed.isEmpty else {
            draft = task.title
            return
        }
        draft = trimmed
        if trimmed != task.title {
            model.updateTaskTitle(taskId: task.id, title: trimmed)
        }
    }

    static func dayText(_ date: Date) -> String {
        let calendar = DateCodec.calendar
        let today = calendar.startOfDay(for: Date())
        let day = calendar.startOfDay(for: date)
        if day == today { return "今天" }
        if day == DateCodec.addDays(1, to: today) { return "明天" }
        if day == DateCodec.addDays(-1, to: today) { return "昨天" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = calendar.component(.year, from: day) == calendar.component(.year, from: today) ? "M月d日" : "yyyy年M月d日"
        return f.string(from: day)
    }

    static func dueColor(_ date: Date) -> Color {
        let today = DateCodec.startOfDay(Date())
        let day = DateCodec.startOfDay(date)
        if day < today { return .red }
        if day == today { return .accentColor }
        return .secondary
    }

    static func reminderText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        if DateCodec.calendar.isDateInToday(date) {
            f.dateFormat = "HH:mm"
        } else {
            f.dateFormat = "M月d日 HH:mm"
        }
        return f.string(from: date)
    }
}

struct BatchToolbar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.checkedIds.count > 1 {
            HStack(spacing: 10) {
                Text("已选 \(model.checkedIds.count) 项")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("完成") { model.batchComplete() }
                Button("我的一天") { model.batchAddToMyDay() }
                Menu("移动") {
                    ForEach(model.lists) { list in
                        Button(list.name) { model.batchMove(toListId: list.id) }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Button("删除", role: .destructive) { model.batchDelete() }
                Button("取消选择") {
                    model.checkedIds.removeAll()
                    model.selectedTaskId = nil
                    model.loadDetail()
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider() }
            .padding(.horizontal, 18)
            .padding(.bottom, 4)
            .taskAreaInteractive()
        }
    }
}

struct MyDaySuggestionsView: View {
    @Environment(AppModel.self) private var model
    var onDark: Bool = false
    @State private var expanded = true

    var body: some View {
        if !model.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                        Text("建议任务")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(model.suggestions.count)")
                            .font(.caption)
                            .foregroundStyle(onDark ? Color.white.opacity(0.65) : Color.secondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(onDark ? Color.white.opacity(0.88) : Color.secondary)

                if expanded {
                    VStack(spacing: 2) {
                        ForEach(model.suggestions) { task in
                            HStack(spacing: 8) {
                                Button { model.toggleMyDay(taskId: task.id) } label: {
                                    Image(systemName: "plus.circle")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                                .help("加入我的一天")
                                Text(task.title)
                                    .lineLimit(1)
                                if let due = task.dueDate {
                                    Text(TaskRowView.dayText(due))
                                        .font(.caption)
                                        .foregroundStyle(TaskRowView.dueColor(due))
                                }
                                Spacer()
                                if task.isImportant {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color.todoTheme("yellow"))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.handleTaskTap(taskId: task.id)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .taskAreaInteractive()
        }
    }
}

struct PlannedListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.plannedGroups, id: \.title) { group in
                Section {
                    ForEach(group.tasks) { task in
                        TaskRowView(task: task, showsListName: true)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 3, leading: 18, bottom: 3, trailing: 18))
                    }
                } header: {
                    HStack {
                        Text(group.title)
                        Spacer()
                        Text("\(group.tasks.count)")
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12, weight: .semibold))
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.plannedGroups.isEmpty {
                EmptyStateView(icon: "calendar", title: "没有已计划的任务", subtitle: "为任务设置截止日期或提醒后会显示在这里")
            }
        }
    }
}

struct CompletedGroupedView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let grouped = Dictionary(grouping: model.completedTasks, by: \.listId)
        List {
            ForEach(model.lists) { list in
                if let items = grouped[list.id], !items.isEmpty {
                    Section {
                        ForEach(items) { task in
                            TaskRowView(task: task, showsListName: false)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets(top: 3, leading: 18, bottom: 3, trailing: 18))
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Text(list.displayIcon)
                                .font(.system(size: 12))
                            Text(list.name)
                            Spacer()
                            Text("\(items.count)")
                                .foregroundStyle(.secondary)
                        }
                        .font(.system(size: 12, weight: .semibold))
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.completedTasks.isEmpty {
                EmptyStateView(icon: "checkmark.circle", title: "暂无已完成任务")
            }
        }
    }
}

struct SearchResultsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if !model.allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.allTags, id: \.self) { tag in
                            Button("#\(tag)") {
                                model.tagFilter = model.tagFilter == tag ? nil : tag
                                model.reload()
                            }
                            .buttonStyle(.plain)
                            .font(.callout)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(model.tagFilter == tag
                                               ? Color.accentColor.opacity(0.18)
                                               : Color.primary.opacity(0.06))
                            )
                            .foregroundStyle(model.tagFilter == tag ? Color.accentColor : Color.primary)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                }
            }
            let grouped = Dictionary(grouping: model.searchResults, by: \.listId)
            List {
                ForEach(model.lists) { list in
                    if let items = grouped[list.id], !items.isEmpty {
                        Section {
                            ForEach(items) { task in
                                TaskRowView(task: task, showsListName: false)
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 3, leading: 18, bottom: 3, trailing: 18))
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Text(list.displayIcon)
                                    .font(.system(size: 12))
                                Text(list.name)
                                Spacer()
                                Text("\(items.count)")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.system(size: 12, weight: .semibold))
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay {
                if model.searchResults.isEmpty {
                    EmptyStateView(icon: "magnifyingglass", title: "没有匹配的任务", subtitle: "试试其他关键词或标签")
                }
            }
        }
    }
}
