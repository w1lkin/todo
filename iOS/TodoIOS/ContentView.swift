import SwiftUI
import TodoCore

struct ContentView: View {
    @Environment(IOSAppModel.self) private var model
    @State private var newTaskTitle = ""
    @State private var showingNewList = false
    @State private var newListName = ""
    @FocusState private var addFocused: Bool

    var body: some View {
        @Bindable var bindable = model
        NavigationStack {
            Group {
                if !model.isLoaded {
                    ProgressView("正在加载…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    taskList
                }
            }
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    listMenu
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { addFocused = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("添加任务")
                }
            }
            .searchable(text: $bindable.searchText, prompt: "搜索任务")
            .onChange(of: model.searchText) { _, _ in
                model.reload()
            }
            .alert("新建列表", isPresented: $showingNewList) {
                TextField("列表名称", text: $newListName)
                Button("创建") {
                    let name = newListName
                    newListName = ""
                    model.createList(name: name)
                }
                Button("取消", role: .cancel) { newListName = "" }
            } message: {
                Text("可在名称前加 emoji 设置图标，例如「📁 工作」")
            }
            .alert("出错了", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
    }

    private var taskList: some View {
        List {
            if !model.tasks.isEmpty {
                Section {
                    ForEach(model.tasks) { task in
                        taskRow(task)
                    }
                }
            }
            if !model.completedTasks.isEmpty {
                Section("已完成") {
                    ForEach(model.completedTasks) { task in
                        taskRow(task)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if model.tasks.isEmpty && model.completedTasks.isEmpty {
                ContentUnavailableView(
                    "暂无任务",
                    systemImage: "checklist",
                    description: Text(model.isSearching ? "试试其他关键词" : "在下方输入内容添加任务")
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            addBar
        }
    }

    private var listMenu: some View {
        Menu {
            Button {
                model.select(.myDay)
            } label: {
                HStack {
                    Label("我的一天", systemImage: "sun.max")
                    if model.selection == .myDay { Spacer(); Image(systemName: "checkmark") }
                }
            }
            Divider()
            ForEach(model.lists) { list in
                Button {
                    model.select(.list(list.id))
                } label: {
                    HStack {
                        Text("\(list.displayIcon)  \(list.name)  (\(model.counts[list.id] ?? 0))")
                        if model.selectedList?.id == list.id {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            Divider()
            Button {
                showingNewList = true
            } label: {
                Label("新建列表…", systemImage: "folder.badge.plus")
            }
        } label: {
            Image(systemName: "list.bullet")
        }
        .accessibilityLabel("切换列表")
    }

    private func taskRow(_ task: TaskItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                model.toggleCompleted(taskId: task.id)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .padding(.top, 1)

            NavigationLink {
                TaskDetailView(taskId: task.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title.isEmpty ? "未命名任务" : task.title)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? Color.secondary : Color.primary)
                        .lineLimit(3)
                    taskBadges(task)
                }
            }

            Spacer(minLength: 0)

            Button {
                model.toggleImportant(taskId: task.id)
            } label: {
                Image(systemName: task.isImportant ? "star.fill" : "star")
                    .foregroundStyle(task.isImportant ? Color.yellow : Color.secondary.opacity(0.65))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isImportant ? "取消重要" : "标记重要")
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                model.deleteTask(taskId: task.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                model.toggleMyDay(taskId: task.id)
            } label: {
                Label(task.myDayDate == DateCodec.day(Date()) ? "移出我的一天" : "加入我的一天",
                      systemImage: "sun.max")
            }
            .tint(.orange)
        }
    }

    @ViewBuilder
    private func taskBadges(_ task: TaskItem) -> some View {
        let list = model.lists.first { $0.id == task.listId }
        let showList = selectionShowsList && list != nil
        if task.dueDate != nil || task.reminderAt != nil || showList {
            HStack(spacing: 8) {
                if let due = task.dueDate {
                    Label(Self.dayText(due), systemImage: "calendar")
                }
                if let reminder = task.reminderAt {
                    Label(Self.reminderText(reminder), systemImage: "bell.fill")
                }
                if showList, let list {
                    Text("\(list.displayIcon) \(list.name)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private var selectionShowsList: Bool {
        if model.isSearching { return true }
        if model.selection == .myDay { return true }
        return false
    }

    private var addBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .foregroundStyle(.secondary)
            TextField("添加任务", text: $newTaskTitle)
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(addTask)
            if !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("添加", action: addTask)
                    .fontWeight(.semibold)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func addTask() {
        let title = newTaskTitle
        newTaskTitle = ""
        model.addTask(title: title)
        addFocused = true
    }

    private static func dayText(_ date: Date) -> String {
        let calendar = DateCodec.calendar
        let today = calendar.startOfDay(for: Date())
        let day = calendar.startOfDay(for: date)
        if day == today { return "今天" }
        if day == DateCodec.addDays(1, to: today) { return "明天" }
        if day == DateCodec.addDays(-1, to: today) { return "昨天" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = calendar.component(.year, from: day) == calendar.component(.year, from: today)
            ? "M月d日" : "yyyy年M月d日"
        return f.string(from: day)
    }

    private static func reminderText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = DateCodec.calendar.isDateInToday(date) ? "HH:mm" : "M月d日 HH:mm"
        return f.string(from: date)
    }
}
