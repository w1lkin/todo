import TodoCore
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    @State private var newStep = ""
    @State private var titleDraft = ""
    @FocusState private var titleFocused: Bool
    @FocusState private var stepFocused: Bool
    @State private var showLinkSheet = false
    @State private var linkURL = ""
    @State private var linkName = ""
    @State private var showDuePopover = false
    @State private var showReminderPopover = false
    @State private var showRepeatPopover = false
    @State private var reminderPickerOpen = false
    @State private var repeatCustomizing = false
    @State private var customRepeat = Recurrence(type: .weekly, interval: 1, daysOfWeek: [])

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
            .onAppear { titleDraft = task.title }
            .onChange(of: task.id) { _, _ in titleDraft = task.title }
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

            TextField("任务标题", text: $titleDraft, axis: .vertical)
            .font(.system(size: 15.5, weight: .semibold))
            .textFieldStyle(.plain)
            .focused($titleFocused)
            .onSubmit { commitTitle(task) }
            .onChange(of: titleFocused) { _, focused in
                if !focused { commitTitle(task) }
            }
            .onExitCommand {
                titleDraft = task.title
                titleFocused = false
            }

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
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .draggable(step.id)
                    .dropDestination(for: String.self) { items, _ in
                        guard let moving = items.first, moving != step.id,
                              model.steps.contains(where: { $0.id == moving }) else { return false }
                        model.reorderStep(movingId: moving, targetId: step.id)
                        return true
                    }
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
                      title: isInMyDay(task) ? "从“我的一天”移除" : "添加到“我的一天”",
                      active: isInMyDay(task)) {
                model.toggleMyDay(taskId: task.id)
            }

            actionRow(icon: "bell",
                      title: task.reminderAt == nil
                        ? "提醒我"
                        : "提醒我 · \(TaskRowView.reminderText(task.reminderAt!))",
                      active: task.reminderAt != nil) {
                openReminderPopover(task)
            }
            .popover(isPresented: $showReminderPopover, arrowEdge: .trailing) { reminderPopover }

            actionRow(icon: "calendar",
                      title: task.dueDate == nil
                        ? "添加截止日期"
                        : "截止日期 · \(TaskRowView.dayText(task.dueDate!))",
                      active: task.dueDate != nil) {
                openDuePopover(task)
            }
            .popover(isPresented: $showDuePopover, arrowEdge: .trailing) { duePopover }

            actionRow(icon: "repeat",
                      title: task.recurrence.isActive
                        ? "重复 · \(recurrenceSummary(task.recurrence))"
                        : "重复",
                      active: task.recurrence.isActive) {
                showDuePopover = false
                showReminderPopover = false
                repeatCustomizing = false
                showRepeatPopover.toggle()
            }
            .popover(isPresented: $showRepeatPopover, arrowEdge: .trailing) { repeatPopover }
            .onChange(of: showRepeatPopover) { _, shown in
                if !shown { repeatCustomizing = false }
            }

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
                rowLabel(icon: "paperclip", title: "添加文件", active: !model.attachments.isEmpty)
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

    private func actionRow(icon: String, title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowLabel(icon: icon, title: title, active: active)
        }
        .buttonStyle(.plain)
    }

    private func rowLabel(icon: String, title: String, active: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(active ? Color.accentColor : Color.secondary)
                .frame(width: 18)
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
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
            Text("由 Todo 创建 \(Self.dateText(task.createdAt))")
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
        reminderPickerOpen = false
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
                Button("下周") {
                    model.updateSelectedTask { $0.dueDate = DateCodec.startOfDay(Self.nextMondayMorning()) }
                }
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
        VStack(alignment: .leading, spacing: 8) {
            Text("提醒").font(.headline)
            if reminderPickerOpen {
                if let reminder = model.detailTask?.reminderAt {
                    DatePicker("提醒时间", selection: Binding(
                        get: { reminder },
                        set: { value in model.updateSelectedTask { $0.reminderAt = value } }
                    ), displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    HStack {
                        Button("清除提醒", role: .destructive) {
                            model.updateSelectedTask { $0.reminderAt = nil }
                            reminderPickerOpen = false
                            showReminderPopover = false
                        }
                        Spacer()
                        Button("完成") {
                            reminderPickerOpen = false
                            showReminderPopover = false
                        }
                    }
                    .controlSize(.small)
                } else {
                    Button("添加提醒") {
                        if let task = model.detailTask {
                            model.updateSelectedTask { $0.reminderAt = Self.defaultReminder(for: task) }
                        }
                    }
                }
            } else {
                quickReminderRow("今晚些时候", date: Self.eveningReminder())
                quickReminderRow("明天", date: Self.tomorrowMorning())
                quickReminderRow("下周", date: Self.nextMondayMorning())
                Divider()
                quickOptionRow("选择日期和时间") {
                    if model.detailTask?.reminderAt == nil {
                        model.updateSelectedTask { $0.reminderAt = Self.eveningReminder() }
                    }
                    reminderPickerOpen = true
                }
                if model.detailTask?.reminderAt != nil {
                    Button("清除提醒", role: .destructive) {
                        model.updateSelectedTask { $0.reminderAt = nil }
                        showReminderPopover = false
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    private func quickReminderRow(_ title: String, date: Date) -> some View {
        Button {
            model.updateSelectedTask { $0.reminderAt = date }
            showReminderPopover = false
        } label: {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
                Text(Self.quickDateLabel(date))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func quickOptionRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var repeatPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            if repeatCustomizing {
                customRepeatEditor
            } else {
                Text("重复").font(.headline)
                let rec = model.detailTask?.recurrence ?? .none
                presetRow("不重复", active: rec.type == .none) {
                    applyRepeat(Recurrence(type: .none, interval: 1, daysOfWeek: []))
                }
                ForEach(Self.repeatPresets, id: \.key) { preset in
                    presetRow(preset.label, active: Self.matchesPreset(rec, key: preset.key)) {
                        applyRepeat(preset.rule)
                    }
                }
                Divider()
                presetRow("自定义…", active: Self.isCustomRepeat(rec)) {
                    customRepeat = Recurrence(
                        type: rec.type == .none ? .weekly : rec.type,
                        interval: max(1, rec.interval),
                        daysOfWeek: rec.daysOfWeek.sorted()
                    )
                    repeatCustomizing = true
                }
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private func presetRow(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(active ? 1 : 0)
                    .frame(width: 12)
                Text(title).font(.system(size: 12))
                Spacer(minLength: 0)
            }
            .foregroundStyle(active ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 5).fill(active ? Color.accentColor : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var customRepeatEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("重复周期…").font(.headline)
            HStack(spacing: 8) {
                Text("\(max(1, customRepeat.interval))")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: 30, alignment: .center)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
                Stepper("", value: Binding(
                    get: { max(1, customRepeat.interval) },
                    set: { customRepeat.interval = max(1, min(365, $0)) }
                ), in: 1...365)
                .labelsHidden()
                Spacer(minLength: 4)
                Picker("重复单位", selection: Binding(
                    get: { customRepeat.type },
                    set: { newType in
                        customRepeat.type = newType
                        if newType != .weekly { customRepeat.daysOfWeek = [] }
                    }
                )) {
                    Text("天").tag(RecurrenceType.daily)
                    Text("周").tag(RecurrenceType.weekly)
                    Text("月").tag(RecurrenceType.monthly)
                    Text("年").tag(RecurrenceType.yearly)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 72)
            }
            if customRepeat.type == .weekly {
                HStack(spacing: 4) {
                    ForEach(Self.circleWeekdays, id: \.day) { item in
                        weekdayCircle(day: item.day, label: item.label)
                    }
                }
            }
            HStack {
                Spacer()
                Button("取消") { repeatCustomizing = false }
                    .controlSize(.small)
                Button("完成") {
                    var rule = customRepeat
                    rule.interval = max(1, min(365, rule.interval))
                    rule.daysOfWeek = rule.type == .weekly ? rule.daysOfWeek.sorted() : []
                    applyRepeat(rule)
                }
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func weekdayCircle(day: Int, label: String) -> some View {
        let selected = customRepeat.daysOfWeek.contains(day)
        return Button {
            if selected {
                customRepeat.daysOfWeek.removeAll { $0 == day }
            } else {
                customRepeat.daysOfWeek = (customRepeat.daysOfWeek + [day]).sorted()
            }
        } label: {
            Text("周\(label)")
                .font(.system(size: 10))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(0.06)))
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func applyRepeat(_ rule: Recurrence) {
        model.updateSelectedTask { $0.recurrence = rule }
        repeatCustomizing = false
        showRepeatPopover = false
    }

    private struct RepeatPreset {
        let key: String
        let label: String
        let rule: Recurrence
    }

    private static let repeatPresets: [RepeatPreset] = [
        RepeatPreset(key: "daily", label: "每天", rule: Recurrence(type: .daily, interval: 1, daysOfWeek: [])),
        RepeatPreset(key: "weekly", label: "每周", rule: Recurrence(type: .weekly, interval: 1, daysOfWeek: [])),
        RepeatPreset(key: "workdays", label: "工作日", rule: Recurrence(type: .weekly, interval: 1, daysOfWeek: [1, 2, 3, 4, 5])),
        RepeatPreset(key: "monthly", label: "每月", rule: Recurrence(type: .monthly, interval: 1, daysOfWeek: [])),
        RepeatPreset(key: "yearly", label: "每年", rule: Recurrence(type: .yearly, interval: 1, daysOfWeek: []))
    ]

    private static let circleWeekdays: [(day: Int, label: String)] = [
        (7, "日"), (1, "一"), (2, "二"), (3, "三"), (4, "四"), (5, "五"), (6, "六")
    ]

    private static func isWorkdays(_ rule: Recurrence) -> Bool {
        rule.type == .weekly
            && max(1, rule.interval) == 1
            && rule.daysOfWeek.sorted() == [1, 2, 3, 4, 5]
    }

    private static func matchesPreset(_ rule: Recurrence, key: String) -> Bool {
        guard rule.type != .none, max(1, rule.interval) == 1 else { return false }
        if key == "workdays" { return isWorkdays(rule) }
        guard rule.type.rawValue == key else { return false }
        return key != "weekly" || rule.daysOfWeek.isEmpty
    }

    private static func isCustomRepeat(_ rule: Recurrence) -> Bool {
        guard rule.isActive else { return false }
        return !Self.repeatPresets.contains { matchesPreset(rule, key: $0.key) }
    }

    private static func eveningReminder(_ now: Date = Date()) -> Date {
        let calendar = DateCodec.calendar
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        if evening > now { return evening }
        let next = now.addingTimeInterval(3600)
        return calendar.date(from: calendar.dateComponents([.year, .month, .day, .hour], from: next)) ?? next
    }

    private static func tomorrowMorning(_ now: Date = Date()) -> Date {
        let calendar = DateCodec.calendar
        let tomorrow = DateCodec.addDays(1, to: calendar.startOfDay(for: now))
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    private static func nextMondayMorning(_ now: Date = Date()) -> Date {
        let calendar = DateCodec.calendar
        let today = calendar.startOfDay(for: now)
        let iso = (calendar.component(.weekday, from: today) + 5) % 7 + 1
        var ahead = (8 - iso) % 7
        if ahead == 0 { ahead = 7 }
        let day = DateCodec.addDays(ahead, to: today)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    private static func quickDateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE HH:mm"
        return formatter.string(from: date)
    }

    private func addStep() {
        let title = newStep
        newStep = ""
        model.addStep(title: title)
        stepFocused = true
    }

    private func commitTitle(_ task: TaskItem) {
        let trimmed = String(titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !trimmed.isEmpty else {
            titleDraft = task.title
            return
        }
        titleDraft = trimmed
        if trimmed != task.title {
            model.updateSelectedTask { $0.title = trimmed }
        }
    }

    private func isInMyDay(_ task: TaskItem) -> Bool {
        task.myDayDate == DateCodec.day(Date())
    }

    private func recurrenceSummary(_ recurrence: Recurrence) -> String {
        if Self.isWorkdays(recurrence) { return "工作日" }
        if recurrence.type == .weekly, max(1, recurrence.interval) == 1, !recurrence.daysOfWeek.isEmpty {
            return "每周"
        }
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
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused { commit() }
                    }
                    .onExitCommand {
                        draft = step.title
                        editing = false
                    }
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
        let trimmed = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !trimmed.isEmpty else {
            draft = step.title
            return
        }
        draft = trimmed
        if trimmed != step.title {
            model.renameStep(id: step.id, title: trimmed)
        }
    }
}
