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
        .onReceive(NotificationCenter.default.publisher(for: .focusQuickAdd)) { _ in addFocused = true }
    }

    private var header: some View {
        HStack {
            Text(title).font(.title2).bold()
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var title: String {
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
            Image(systemName: "plus.circle").foregroundStyle(Color.accentColor)
            TextField("添加任务（可粘贴多行）", text: $newTaskTitle)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .onSubmit(submit)
            Button("添加", action: submit)
                .disabled(newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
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

    private var selectionBinding: Binding<Set<String>> {
        Binding(get: { model.checkedIds }, set: { newValue in
            let added = newValue.subtracting(model.checkedIds)
            model.checkedIds = newValue
            if newValue.count == 1, let id = added.first {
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
            }
            .onMove { from, to in model.moveTasks(fromOffsets: from, toOffset: to) }
            if !model.completedTasks.isEmpty {
                Section {
                    ForEach(model.completedTasks) { task in
                        TaskRowView(task: task, showsListName: showsListName)
                            .tag(task.id)
                    }
                } header: {
                    Text("已完成（\(model.completedTasks.count)）")
                }
            }
        }
        .overlay {
            if model.tasks.isEmpty && model.completedTasks.isEmpty {
                Text("暂无任务").foregroundStyle(.secondary)
            }
        }
    }

    private var showsListName: Bool {
        switch model.selection {
        case .list: return false
        default: return true
        }
    }
}

struct TaskRowView: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var showsListName: Bool = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.toggleCompleted(taskId: task.id) } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                    .font(.system(size: 16))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    TextField("标题", text: $draft)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(commit)
                        .onExitCommand { editing = false }
                } else {
                    Text(task.title.isEmpty ? "未命名任务" : task.title)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .onTapGesture(count: 2) {
                            draft = task.title
                            editing = true
                            focused = true
                        }
                }
                badges
            }
            Spacer(minLength: 0)
            if task.isImportant {
                Button { model.updateTaskImportance(taskId: task.id) } label: {
                    Image(systemName: "star.fill").foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .contextMenu {
            Button(task.isCompleted ? "取消完成" : "完成") { model.toggleCompleted(taskId: task.id) }
            Button("加入/移出我的一天") { model.toggleMyDay(taskId: task.id) }
            Button(task.isImportant ? "取消重要" : "标记重要") { model.updateTaskImportance(taskId: task.id) }
            Divider()
            Button("删除", role: .destructive) { model.deleteTask(taskId: task.id) }
        }
    }

    @ViewBuilder private var badges: some View {
        let meta = model.taskMeta[task.id]
        let hasDue = task.dueDate != nil
        let hasReminder = task.reminderAt != nil
        let hasSteps = (meta?.stepsTotal ?? 0) > 0
        let hasAttach = (meta?.attachmentCount ?? 0) > 0
        let listName = showsListName ? model.lists.first { $0.id == task.listId }?.name : nil
        if hasDue || hasReminder || hasSteps || hasAttach || listName != nil {
            HStack(spacing: 6) {
                if let due = task.dueDate { badge(Self.dayText(due), "calendar") }
                if let reminder = task.reminderAt { badge(Self.reminderText(reminder), "bell") }
                if hasSteps, let meta { badge("\(meta.stepsDone)/\(meta.stepsTotal)", "checklist") }
                if hasAttach, let meta { badge("\(meta.attachmentCount)", "paperclip") }
                if let listName { badge(listName, "list.bullet") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func badge(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon).labelStyle(.titleAndIcon)
    }

    private func commit() {
        editing = false
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != task.title {
            model.updateTaskTitle(taskId: task.id, title: trimmed)
        }
    }

    static func dayText(_ date: Date) -> String {
        let today = DateCodec.startOfDay(Date())
        if date == today { return "今天" }
        if date == DateCodec.addDays(1, to: today) { return "明天" }
        return DateCodec.day(date)
    }

    static func reminderText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f.string(from: date)
    }
}

struct BatchToolbar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.checkedIds.isEmpty {
            HStack(spacing: 10) {
                Text("已选 \(model.checkedIds.count) 项").font(.callout)
                Button("完成") { model.batchComplete() }
                Button("加入我的一天") { model.batchAddToMyDay() }
                Menu("移动到") {
                    ForEach(model.lists) { list in
                        Button(list.name) { model.batchMove(toListId: list.id) }
                    }
                }
                Button("删除", role: .destructive) { model.batchDelete() }
                Spacer()
                Button("取消选择") { model.checkedIds.removeAll() }
            }
            .padding(8)
            .background(.bar)
        }
    }
}

struct MyDaySuggestionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.suggestions.isEmpty {
            DisclosureGroup("建议（\(model.suggestions.count)）") {
                ForEach(model.suggestions) { task in
                    HStack {
                        Button { model.toggleMyDay(taskId: task.id) } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.plain)
                        Text(task.title)
                        Spacer()
                    }
                    .padding(.vertical, 2)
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
                Section(group.title) {
                    ForEach(group.tasks) { task in
                        TaskRowView(task: task, showsListName: true)
                    }
                }
            }
        }
        .overlay {
            if model.plannedGroups.isEmpty {
                Text("没有已计划的任务").foregroundStyle(.secondary)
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
                    Section(list.name) {
                        ForEach(items) { task in
                            TaskRowView(task: task, showsListName: false)
                        }
                    }
                }
            }
        }
        .overlay {
            if model.completedTasks.isEmpty {
                Text("暂无已完成任务").foregroundStyle(.secondary)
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
                    HStack {
                        ForEach(model.allTags, id: \.self) { tag in
                            Button("#\(tag)") {
                                model.tagFilter = model.tagFilter == tag ? nil : tag
                                model.reload()
                            }
                            .buttonStyle(.bordered)
                            .tint(model.tagFilter == tag ? Color.accentColor : Color.secondary)
                        }
                    }
                    .padding(8)
                }
            }
            let grouped = Dictionary(grouping: model.searchResults, by: \.listId)
            List {
                ForEach(model.lists) { list in
                    if let items = grouped[list.id], !items.isEmpty {
                        Section(list.name) {
                            ForEach(items) { task in
                                TaskRowView(task: task, showsListName: false)
                            }
                        }
                    }
                }
            }
            .overlay {
                if model.searchResults.isEmpty {
                    Text("没有匹配的任务").foregroundStyle(.secondary)
                }
            }
        }
    }
}
