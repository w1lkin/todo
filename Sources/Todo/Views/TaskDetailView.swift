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
                    VStack(alignment: .leading, spacing: 16) {
                        titleSection(task)
                        stepsSection(task)
                        notesSection(task)
                        if !model.attachments.isEmpty {
                            attachmentsSection
                        }
                    }
                    .padding(EdgeInsets(top: 26, leading: 16, bottom: 16, trailing: 16))
                }
                Divider()
                actionBar(task)
            }
            .background(Color(nsColor: .windowBackgroundColor))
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

    // MARK: 标题与列表

    private func titleSection(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Button { model.toggleCompleted(taskId: task.id) } label: {
                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(task.isCompleted ? "取消完成" : "完成")
                .padding(.top, 2)

                TextField("任务标题", text: Binding(
                    get: { task.title },
                    set: { newValue in model.updateSelectedTask { t in t.title = newValue } }
                ), axis: .vertical)
                .font(.system(size: 19, weight: .semibold))
                .textFieldStyle(.plain)
            }

            if let list = model.lists.first(where: { $0.id == task.listId }) {
                HStack(spacing: 5) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(Color.todoTheme(list.themeColor))
                    Text(list.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if task.isCompleted, let completedAt = task.completedAt {
                        Text("· 完成于 \(Self.dateTimeText(completedAt))")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.leading, 28)
            }
        }
    }

    // MARK: 步骤

    private func stepsSection(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("步骤")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.steps.isEmpty {
                    Text("\(model.steps.filter(\.completed).count)/\(model.steps.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(model.steps) { step in
                StepRowView(step: step)
            }
            HStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .foregroundStyle(Color.accentColor)
                TextField("添加步骤", text: $newStep)
                    .textFieldStyle(.plain)
                    .focused($stepFocused)
                    .onSubmit(addStep)
            }
            .padding(.vertical, 3)
        }
    }

    // MARK: 备注

    private func notesSection(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("备注")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            ZStack(alignment: .topLeading) {
                if task.notes.isEmpty {
                    Text("添加备注")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }
                TextEditor(text: Binding(
                    get: { task.notes },
                    set: { newValue in model.updateSelectedTask { t in t.notes = newValue } }
                ))
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(minHeight: 90, maxHeight: 180)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        }
    }

    // MARK: 附件

    private var attachmentsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("附件")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(model.attachments.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 2) {
                ForEach(model.attachments) { item in
                    attachmentRow(item)
                }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            .onDrop(of: [UTType.fileURL.identifier], isTargeted: nil) { providers in
                handleDrop(providers)
            }
        }
    }

    private func attachmentRow(_ item: Attachment) -> some View {
        HStack(spacing: 8) {
            Group {
                if item.kind == .image,
                   let url = model.env?.store.absoluteURL(forStoredPath: item.storedPath),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: item.kind == .link ? "link" : (item.kind == .image ? "photo" : "doc"))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 30, height: 30)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))

            VStack(alignment: .leading, spacing: 1) {
                Button(item.displayName) { model.openAttachment(id: item.id) }
                    .buttonStyle(.plain)
                    .lineLimit(1)
                    .help("打开")
                if item.kind == .link, let webLink = item.webLink {
                    Text(webLink)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if item.kind != .link {
                Button { model.revealAttachment(id: item.id) } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("在访达中显示")
            }
            Button { model.removeAttachment(id: item.id) } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("删除附件")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let value = item as? URL { url = value }
                if let url {
                    Task { @MainActor in model.addAttachmentFiles([url]) }
                }
            }
        }
        return true
    }

    // MARK: 底部操作栏

    private func actionBar(_ task: TaskItem) -> some View {
        HStack(spacing: 2) {
            Button { openDuePopover(task) } label: {
                actionIcon("calendar", active: task.dueDate != nil)
            }
            .buttonStyle(.plain)
            .help(task.dueDate == nil ? "添加截止日期" : "截止日期：\(TaskRowView.dayText(task.dueDate!))")
            .popover(isPresented: $showDuePopover, arrowEdge: .bottom) { duePopover }

            Button { openReminderPopover(task) } label: {
                actionIcon("bell", active: task.reminderAt != nil)
            }
            .buttonStyle(.plain)
            .help(task.reminderAt == nil ? "添加提醒" : "提醒：\(TaskRowView.reminderText(task.reminderAt!))")
            .popover(isPresented: $showReminderPopover, arrowEdge: .bottom) { reminderPopover }

            Button { showRepeatPopover.toggle() } label: {
                actionIcon("repeat", active: task.recurrence.isActive)
            }
            .buttonStyle(.plain)
            .help(task.recurrence.isActive ? "重复：\(task.recurrence.type.label)" : "设置重复")
            .popover(isPresented: $showRepeatPopover, arrowEdge: .bottom) { repeatPopover }

            Button { model.updateTaskImportance(taskId: task.id) } label: {
                actionIcon("star", active: task.isImportant, activeColor: Color.todoTheme("yellow"))
            }
            .buttonStyle(.plain)
            .help(task.isImportant ? "取消重要" : "标记重要")

            Button { model.toggleMyDay(taskId: task.id) } label: {
                actionIcon("sun.max", active: task.myDayDate == DateCodec.day(Date()), activeColor: Color.todoTheme("orange"))
            }
            .buttonStyle(.plain)
            .help(task.myDayDate == DateCodec.day(Date()) ? "移出我的一天" : "加入我的一天")

            Spacer(minLength: 4)

            Menu {
                ForEach(model.lists) { list in
                    Button {
                        model.moveTask(taskId: task.id, toListId: list.id)
                    } label: {
                        Label(list.name, systemImage: list.id == task.listId ? "checkmark" : "list.bullet")
                    }
                    .disabled(list.id == task.listId)
                }
            } label: {
                actionIcon("list.bullet", active: false)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("移动到列表")

            Menu {
                Button("添加文件…") { model.pickAttachmentFiles() }
                Button("粘贴图片") { model.pasteImageFromPasteboard() }
                Button("添加链接…") {
                    linkURL = ""; linkName = ""
                    showLinkSheet = true
                }
            } label: {
                actionIcon("paperclip", active: !model.attachments.isEmpty)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("添加附件")

            Button { model.deleteTask(taskId: task.id) } label: {
                Image(systemName: "trash")
                    .font(.system(size: 14))
                    .frame(width: 30, height: 26)
                    .foregroundStyle(.red.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("删除任务")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func actionIcon(_ name: String, active: Bool, activeColor: Color = .accentColor) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .medium))
            .frame(width: 30, height: 26)
            .foregroundStyle(active ? activeColor : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(active ? activeColor.opacity(0.12) : Color.clear)
            )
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

    private static func dateTimeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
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
                    .font(.system(size: 15))
                    .foregroundStyle(step.completed ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)

            if editing {
                TextField("步骤", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { editing = false }
                Button("完成") { commit() }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
            } else {
                Text(step.title)
                    .strikethrough(step.completed)
                    .foregroundStyle(step.completed ? .secondary : .primary)
                    .onTapGesture(count: 2) { beginEdit() }
                Spacer(minLength: 0)
                Button { model.deleteStep(id: step.id) } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary.opacity(0.7))
                .help("删除步骤")
            }
        }
        .padding(.vertical, 2)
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
