import SwiftUI

struct TaskAreaView: View {
    @Environment(AppModel.self) private var model
    @State private var newTaskTitle = ""
    @FocusState private var addFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.searched {
                SearchResultsView()
            } else {
                if showsAddField { addField }
                switch model.selection {
                case .planned:
                    PlannedListView()
                case .myDay:
                    MyDaySuggestionsView()
                    TaskListView()
                case .completed:
                    CompletedGroupedView()
                default:
                    TaskListView()
                }
                BatchToolbar()
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: .focusQuickAdd)) { _ in focusQuickAdd() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.system(size: 24, weight: .bold))
                .lineLimit(1)
            Spacer()
            if case .list(let id) = model.selection,
               let list = model.lists.first(where: { $0.id == id }) {
                listMenu(list)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func listMenu(_ list: TaskList) -> some View {
        Menu {
            Picker("排序方式", selection: Binding(
                get: { list.sortOrder },
                set: { newOrder in model.updateList(id: list.id) { $0.sortOrder = newOrder } }
            )) {
                ForEach(ListSortOrder.allCases) { order in
                    Text(order.label).tag(order)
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
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("列表选项")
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
        switch model.selection {
        case .planned, .completed: return false
        default: return true
        }
    }

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 17))
                .foregroundStyle(Color.accentColor)
            TextField("添加任务", text: $newTaskTitle)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($addFocused)
                .onSubmit(submit)
            if !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("添加", action: submit)
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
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

    private var selectionBinding: Binding<Set<String>> {
        Binding(get: { model.checkedIds }, set: { newValue in
            model.checkedIds = newValue
            if newValue.count == 1, let id = newValue.first {
                model.selectedTaskId = id
                model.loadDetail()
            } else if newValue.isEmpty {
                model.selectedTaskId = nil
                model.loadDetail()
            }
        })
    }

    var body: some View {
        List(selection: selectionBinding) {
            ForEach(model.tasks) { task in
                TaskRowView(task: task, showsListName: showsListName)
                    .tag(task.id)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
            }
            .onMove { from, to in model.moveTasks(fromOffsets: from, toOffset: to) }
            if !model.completedTasks.isEmpty {
                Section {
                    if showCompletedSection {
                        ForEach(model.completedTasks) { task in
                            TaskRowView(task: task, showsListName: showsListName)
                                .tag(task.id)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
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
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if model.tasks.isEmpty && model.completedTasks.isEmpty {
                EmptyStateView(icon: "checklist",
                               title: "暂无任务",
                               subtitle: canAddHere ? "在上方输入内容开始添加" : nil)
            }
        }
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
}

struct TaskRowView: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var showsListName: Bool = false
    var selectsOnTap: Bool = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { model.toggleCompleted(taskId: task.id) } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                    .font(.system(size: 18, weight: .regular))
            }
            .buttonStyle(.plain)
            .help(task.isCompleted ? "取消完成" : "完成")

            VStack(alignment: .leading, spacing: 3) {
                if editing {
                    TextField("标题", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .focused($focused)
                        .onSubmit(commit)
                        .onExitCommand { editing = false }
                } else {
                    Text(task.title.isEmpty ? "未命名任务" : task.title)
                        .font(.body)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .lineLimit(3)
                        .onTapGesture(count: 2) { beginEdit() }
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
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if selectsOnTap {
                model.selectedTaskId = task.id
                model.loadDetail()
            }
        }
        .contextMenu {
            Button(task.isCompleted ? "取消完成" : "完成") { model.toggleCompleted(taskId: task.id) }
            Button(task.myDayDate == DateCodec.day(Date()) ? "移出我的一天" : "加入我的一天") {
                model.toggleMyDay(taskId: task.id)
            }
            Button(task.isImportant ? "取消重要" : "标记重要") { model.updateTaskImportance(taskId: task.id) }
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
    }

    @ViewBuilder private var badges: some View {
        let meta = model.taskMeta[task.id]
        let hasDue = task.dueDate != nil
        let hasReminder = task.reminderAt != nil
        let hasRepeat = task.recurrence.isActive
        let hasSteps = (meta?.stepsTotal ?? 0) > 0
        let hasAttach = (meta?.attachmentCount ?? 0) > 0
        let listName = showsListName ? model.lists.first { $0.id == task.listId }?.name : nil
        if hasDue || hasReminder || hasRepeat || hasSteps || hasAttach || listName != nil {
            HStack(spacing: 8) {
                if let due = task.dueDate { badge(Self.dayText(due), "calendar", color: Self.dueColor(due)) }
                if let reminder = task.reminderAt { badge(Self.reminderText(reminder), "bell.fill", color: nil) }
                if hasRepeat { badge("", "repeat", color: nil) }
                if hasSteps, let meta {
                    let progress = "\(meta.stepsDone)/\(meta.stepsTotal)"
                    badge(progress, meta.stepsDone == meta.stepsTotal ? "checklist.checked" : "checklist", color: nil)
                }
                if hasAttach, let meta { badge("\(meta.attachmentCount)", "paperclip", color: nil) }
                if let listName { badge(listName, "list.bullet", color: nil) }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
    }

    private func badge(_ text: String, _ icon: String, color: Color?) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
            if !text.isEmpty { Text(text).lineLimit(1) }
        }
        .foregroundStyle(color ?? .secondary)
    }

    private func beginEdit() {
        draft = task.title
        editing = true
        DispatchQueue.main.async { focused = true }
    }

    private func commit() {
        editing = false
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != task.title {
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
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }
}

struct MyDaySuggestionsView: View {
    @Environment(AppModel.self) private var model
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
                        Image(systemName: "sun.max.fill")
                            .foregroundStyle(Color.todoTheme("orange"))
                        Text("建议任务")
                            .font(.system(size: 13, weight: .semibold))
                        Text("\(model.suggestions.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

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
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.selectedTaskId = task.id
                                model.loadDetail()
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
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
                        TaskRowView(task: task, showsListName: true, selectsOnTap: true)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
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
                            TaskRowView(task: task, showsListName: false, selectsOnTap: true)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(Color.todoTheme(list.themeColor))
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
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
            let grouped = Dictionary(grouping: model.searchResults, by: \.listId)
            List {
                ForEach(model.lists) { list in
                    if let items = grouped[list.id], !items.isEmpty {
                        Section {
                            ForEach(items) { task in
                                TaskRowView(task: task, showsListName: false, selectsOnTap: true)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 8))
                                    .foregroundStyle(Color.todoTheme(list.themeColor))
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
            .overlay {
                if model.searchResults.isEmpty {
                    EmptyStateView(icon: "magnifyingglass", title: "没有匹配的任务", subtitle: "试试其他关键词或标签")
                }
            }
        }
    }
}
