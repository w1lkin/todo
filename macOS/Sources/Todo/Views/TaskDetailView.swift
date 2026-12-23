import TodoCore
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    @State private var newStep = ""
    @FocusState private var stepFocused: Bool
    @State private var showLinkSheet = false
    @State private var linkURL = ""
    @State private var linkName = ""
    @State private var showDuePopover = false
    @State private var showReminderPopover = false
    @State private var showRepeatPopover = false

    var body: some View {
        if let task = model.detailTask {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        titleRow(task)
                        stepsSection(task)
                        Divider()
                            .padding(.vertical, 8)
                        actionRows(task)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 28)
                    .padding(.bottom, 14)
                }
                Divider()
                footer(task)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .alert("添加链接", isPresented: $showLinkSheet) {
                TextField("https://…", text: $linkURL)
                TextField("名称（可选）", text: $linkName)
                Button("添加") {
                    model.addLinkAttachment(urlText: linkURL, name: linkName)
                    linkURL = ""; linkName = ""
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("输入网页链接，可同时填写显示名称。")
            }
        }
    }

    // MARK: 标题

    private func titleRow(_ task: TaskItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button { model.toggleCompleted(taskId: task.id) } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(task.isCompleted ? "取消完成" : "完成")
            .padding(.top, 1)

            TextField("任务标题", text: Binding(
                get: { task.title },
                set: { newValue in model.updateSelectedTask { t in t.title = newValue } }
            ), axis: .vertical)
            .font(.system(size: 15.5, weight: .semibold))
            .textFieldStyle(.plain)

            Button { model.updateTaskImportance(taskId: task.id) } label: {
                Image(systemName: task.isImportant ? "star.fill" : "star")
                    .font(.system(size: 14))
                    .foregroundStyle(task.isImportant ? Color.todoTheme("yellow") : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(task.isImportant ? "取消重要" : "标记重要")
            .padding(.top, 2)
        }
        .padding(.bottom, 12)
    }

    // MARK: 步骤

    private func stepsSection(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(model.steps) { step in
                StepRowView(step: step)
            }
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 18)
                TextField("", text: $newStep, prompt: Text("添加步骤").foregroundStyle(Color.accentColor))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($stepFocused)
                    .onSubmit(addStep)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture { stepFocused = true }
        }
    }

    // MARK: 操作行

    @ViewBuilder
    private func actionRows(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            actionRow(icon: "sun.max",
                      title: isInMyDay(task) ? "从“我的一天”移除" : "添加到“我的一天”") {
                model.toggleMyDay(taskId: task.id)
            }

            actionRow(icon: "bell",
                      title: task.reminderAt == nil
                        ? "提醒我"
                        : "提醒我 · \(TaskRowView.reminderText(task.reminderAt!))") {
                openReminderPopover(task)
            }
            .popover(isPresented: $showReminderPopover, arrowEdge: .trailing) { reminderPopover }

            actionRow(icon: "calendar",
                      title: task.dueDate == nil
                        ? "添加截止日期"
                        : "截止日期 · \(TaskRowView.dayText(task.dueDate!))") {
                openDuePopover(task)
            }
            .popover(isPresented: $showDuePopover, arrowEdge: .trailing) { duePopover }

            actionRow(icon: "repeat",
                      title: task.recurrence.isActive
                        ? "重复 · \(recurrenceSummary(task.recurrence))"
                        : "重复") {
                showRepeatPopover.toggle()
            }
            .popover(isPresented: $showRepeatPopover, arrowEdge: .trailing) { repeatPopover }

            Divider()
                .padding(.vertical, 6)

            Menu {
                Button("添加文件…") { model.pickAttachmentFiles() }
                Button("粘贴图片") { model.pasteImageFromPasteboard() }
                Button("添加链接…") {
                    linkURL = ""; linkName = ""
                    showLinkSheet = true
                }
            } label: {
                rowLabel(icon: "paperclip", title: "添加文件")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("添加附件")

            ForEach(model.attachments) { item in
                attachmentRow(item)
            }

            TextField("", text: Binding(
                get: { model.detailTask?.notes ?? task.notes },
                set: { newValue in model.updateSelectedTask { t in t.notes = newValue } }
            ), prompt: Text("添加备注").foregroundStyle(.secondary), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .lineLimit(1...10)
            .padding(.vertical, 8)
            .padding(.horizontal, 2)
        }
    }

    private func actionRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowLabel(icon: icon, title: title)
        }
        .buttonStyle(.plain)
    }

    private func rowLabel(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func attachmentRow(_ item: Attachment) -> some View {
        HStack(spacing: 10) {
            Group {
                if item.kind == .image,
                   let url = model.env?.store.absoluteURL(forStoredPath: item.storedPath),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: item.kind == .link ? "link" : "doc")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 24, height: 24)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05)))

            VStack(alignment: .leading, spacing: 1) {
                Button(item.displayName) { model.openAttachment(id: item.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .help("打开")
                if item.kind == .link, let webLink = item.webLink {
                    Text(webLink)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if item.kind != .link {
                Button { model.revealAttachment(id: item.id) } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("在访达中显示")
            }
            Button { model.removeAttachment(id: item.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("删除附件")
        }
        .padding(.vertical, 5)
    }

    // MARK: 底栏

    private func footer(_ task: TaskItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("由 \(Self.userName) 创建 \(Self.dateText(task.createdAt))")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button { model.deleteTask(taskId: task.id) } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("删除任务")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    // MARK: 弹出面板

    private func openDuePopover(_ task: TaskItem) {
        showReminderPopover = false
        showRepeatPopover = false
        showDuePopover = true
    }

    private func openReminderPopover(_ task: TaskItem) {
        if task.reminderAt == nil {
            model.updateSelectedTask { t in t.reminderAt = Self.defaultReminder(for: task) }
        }
        showDuePopover = false
        showRepeatPopover = false
        showReminderPopover = true
    }

    private var duePopover: some View {
        let today = DateCodec.startOfDay(Date())
        return VStack(alignment: .leading, spacing: 10) {
            Text("截止日期").font(.headline)
            DatePicker("", selection: Binding(
                get: { model.detailTask?.dueDate ?? today },
                set: { value in model.updateSelectedTask { $0.dueDate = DateCodec.startOfDay(value) } }
            ), displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            HStack {
                Button("今天") { model.updateSelectedTask { $0.dueDate = today } }
                Button("明天") { model.updateSelectedTask { $0.dueDate = DateCodec.addDays(1, to: today) } }
                Spacer()
                if model.detailTask?.dueDate != nil {
                    Button("清除", role: .destructive) { model.updateSelectedTask { $0.dueDate = nil } }
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 280)
    }

    private var reminderPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("提醒").font(.headline)
            if model.detailTask?.reminderAt != nil {
                DatePicker("提醒时间", selection: Binding(
                    get: { model.detailTask?.reminderAt ?? Date() },
                    set: { value in model.updateSelectedTask { $0.reminderAt = value } }
                ), displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                HStack {
                    Button("清除提醒", role: .destructive) {
                        model.updateSelectedTask { $0.reminderAt = nil }
                        showReminderPopover = false
                    }
                    Spacer()
                    Button("完成") { showReminderPopover = false }
                }
                .controlSize(.small)
            } else {
                Button("添加提醒") {
                    if let task = model.detailTask {
                        model.updateSelectedTask { $0.reminderAt = Self.defaultReminder(for: task) }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    private var repeatPopover: some View {
        let rec = model.detailTask?.recurrence ?? .none
        return VStack(alignment: .leading, spacing: 10) {
            Text("重复").font(.headline)
            Picker("重复", selection: Binding(
                get: { rec.type },
                set: { newType in
                    model.updateSelectedTask { t in
                        t.recurrence.type = newType
                        if newType == .none {
                            t.recurrence.interval = 1
                            t.recurrence.daysOfWeek = []
                        }
                    }
                }
            )) {
                ForEach(RecurrenceType.allCases) { type in
                    Text(type.label).tag(type)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)

            if rec.type != .none {
                Stepper("间隔：每 \(rec.interval) \(unitLabel(rec.type))", value: Binding(
                    get: { rec.interval },
                    set: { value in model.updateSelectedTask { $0.recurrence.interval = max(1, value) } }
                ), in: 1...365)

                if rec.type == .weekly {
                    weekdayPicker(rec)
                }
                Button("不再重复", role: .destructive) {
                    model.updateSelectedTask { t in
                        t.recurrence.type = .none
                        t.recurrence.interval = 1
                        t.recurrence.daysOfWeek = []
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private func weekdayPicker(_ rec: Recurrence) -> some View {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let day = index + 1
                let selected = rec.daysOfWeek.contains(day)
                Button(labels[index]) {
                    model.updateSelectedTask { t in
                        if selected { t.recurrence.daysOfWeek.removeAll { $0 == day } }
                        else { t.recurrence.daysOfWeek = (t.recurrence.daysOfWeek + [day]).sorted() }
                    }
                }
                .buttonStyle(.bordered)
                .tint(selected ? Color.accentColor : Color.secondary)
                .controlSize(.small)
            }
        }
    }

    private func addStep() {
        let title = newStep
        newStep = ""
        model.addStep(title: title)
        stepFocused = true
    }

    private func isInMyDay(_ task: TaskItem) -> Bool {
        task.myDayDate == DateCodec.day(Date())
    }

    private func recurrenceSummary(_ recurrence: Recurrence) -> String {
        if recurrence.interval > 1 {
            return "每 \(recurrence.interval) \(unitLabel(recurrence.type))"
        }
        return recurrence.type.label
    }

    private func unitLabel(_ type: RecurrenceType) -> String {
        switch type {
        case .daily: return "天"
        case .weekly: return "周"
        case .monthly: return "月"
        case .yearly: return "年"
        case .none: return ""
        }
    }

    private static func defaultReminder(for task: TaskItem) -> Date {
        let calendar = DateCodec.calendar
        let base = task.dueDate ?? Date()
        var date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) ?? base
        if date <= Date() {
            date = calendar.date(byAdding: .day, value: 1, to: date) ?? Date().addingTimeInterval(3600)
        }
        return date
    }

    private static var userName: String {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return full.isEmpty ? "Todo" : full
    }

    private static func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f.string(from: date)
    }
}

struct StepRowView: View {
    @Environment(AppModel.self) private var model
    let step: Step
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button { model.toggleStep(id: step.id, completed: !step.completed) } label: {
                Image(systemName: step.completed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(step.completed ? Color.accentColor : Color.secondary)
                    .frame(width: 20)
            }
            .buttonStyle(.plain)

            if editing {
                TextField("步骤", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { editing = false }
                Button("完成") { commit() }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
            } else {
                Text(step.title)
                    .font(.system(size: 12))
                    .strikethrough(step.completed)
                    .foregroundStyle(step.completed ? .secondary : .primary)
                    .onTapGesture(count: 2) { beginEdit() }
                Spacer(minLength: 0)
                Button { model.deleteStep(id: step.id) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary.opacity(0.7))
                .help("删除步骤")
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .contextMenu {
            Button(step.completed ? "取消完成" : "完成") { model.toggleStep(id: step.id, completed: !step.completed) }
            Button("重命名") { beginEdit() }
            Divider()
            Button("删除", role: .destructive) { model.deleteStep(id: step.id) }
        }
    }

    private func beginEdit() {
        draft = step.title
        editing = true
        DispatchQueue.main.async { focused = true }
    }

    private func commit() {
        editing = false
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != step.title {
            model.renameStep(id: step.id, title: trimmed)
        }
    }
}
