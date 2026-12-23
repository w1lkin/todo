import SwiftUI
import UIKit
import QuickLook
import UniformTypeIdentifiers
import TodoCore

struct TaskDetailView: View {
    @Environment(IOSAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let taskId: String

    @State private var titleDraft = ""
    @FocusState private var titleFocused: Bool
    @State private var addingStep = false
    @State private var newStep = ""
    @FocusState private var stepFocused: Bool
    @State private var showDueSheet = false
    @State private var showReminderSheet = false
    @State private var showRepeatSheet = false
    @State private var showFileImporter = false
    @State private var showLinkAlert = false
    @State private var linkURL = ""
    @State private var linkName = ""
    @State private var previewURL: URL?
    @State private var showDeleteConfirm = false

    var body: some View {
        Group {
            if let task = model.detailTask {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        IOSBackButton(title: model.title) { dismiss() }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    detailContent(task)
                }
            } else {
                ContentUnavailableView("任务不存在", systemImage: "questionmark.folder")
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if model.detailTaskId != taskId || model.detailTask == nil {
                model.openTask(id: taskId)
            }
            titleDraft = model.detailTask?.title ?? ""
        }
        .onChange(of: model.detailTask?.id) { _, newId in
            if newId == taskId {
                titleDraft = model.detailTask?.title ?? ""
            }
        }
        .sheet(isPresented: $showDueSheet) {
            IOSDueSheet()
        }
        .sheet(isPresented: $showReminderSheet) {
            IOSReminderSheet()
        }
        .sheet(isPresented: $showRepeatSheet) {
            IOSRepeatSheet()
        }
        .alert("添加链接", isPresented: $showLinkAlert) {
            TextField("链接地址（https://…）", text: $linkURL)
            TextField("名称（可选）", text: $linkName)
            Button("添加") { submitLink() }
            Button("取消", role: .cancel) {
                linkURL = ""
                linkName = ""
            }
        } message: {
            Text("支持 http、https 等带协议的链接")
        }
        .confirmationDialog("删除任务？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除任务", role: .destructive) {
                model.deleteTasks([taskId], label: "任务已删除")
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("任务及其步骤、附件都会被删除，删除后可在列表中撤销。")
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                model.addAttachmentFiles(urls)
            case .failure(let error):
                model.errorMessage = error.localizedDescription
            }
        }
        .quickLookPreview($previewURL)
    }

    @ViewBuilder
    private func detailContent(_ task: TaskItem) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                titleRow(task)
                stepsBlock
                Divider().padding(.leading, 16)
                actionsBlock(task)
                Divider()
                filesBlock(task)
                Divider().padding(.leading, 16)
                notesBlock(task)
                Color.clear.frame(height: 24)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footerBar(task)
        }
    }

    // MARK: 标题

    private func titleRow(_ task: TaskItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                model.toggleCompleted(taskId: task.id)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.isCompleted ? "标记为未完成" : "标记为已完成")

            TextField("任务标题", text: $titleDraft)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(task.isCompleted ? Color.secondary : Color.primary)
                .focused($titleFocused)
                .submitLabel(.done)
                .onSubmit {
                    commitTitle(task)
                    titleFocused = false
                }
                .onChange(of: titleFocused) { _, focused in
                    if !focused { commitTitle(task) }
                }

            Button {
                model.toggleImportant(taskId: task.id)
            } label: {
                Image(systemName: task.isImportant ? "star.fill" : "star")
                    .font(.system(size: 21))
                    .foregroundStyle(task.isImportant ? Color.yellow : Color.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.isImportant ? "取消重要" : "标记为重要")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: 步骤

    @ViewBuilder
    private var stepsBlock: some View {
        ForEach(model.steps) { step in
            IOSStepRowView(step: step)
                .contentShape(Rectangle())
                .draggable(step.id)
                .dropDestination(for: String.self) { items, _ in
                    guard let moving = items.first, moving != step.id,
                          model.steps.contains(where: { $0.id == moving }) else { return false }
                    model.reorderStep(movingId: moving, targetId: step.id)
                    return true
                }
        }
        if addingStep {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30)
                TextField("步骤", text: $newStep)
                    .font(.system(size: 17))
                    .focused($stepFocused)
                    .submitLabel(.done)
                    .onSubmit { submitStep() }
                    .onChange(of: stepFocused) { _, focused in
                        if !focused, newStep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            addingStep = false
                        }
                    }
                Button("完成") {
                    addingStep = false
                    stepFocused = false
                    newStep = ""
                }
                .font(.system(size: 16))
                .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        } else {
            Button {
                addingStep = true
                DispatchQueue.main.async { stepFocused = true }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 30)
                    Text("添加步骤")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.accentColor)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        Color.clear.frame(height: 6)
    }

    // MARK: 操作行

    @ViewBuilder
    private func actionsBlock(_ task: TaskItem) -> some View {
        let myDayActive = inMyDay(task)
        actionRow(
            icon: "sun.max",
            title: myDayActive ? "从“我的一天”移除" : "添加到“我的一天”",
            subtitle: nil,
            active: myDayActive,
            clear: myDayActive ? { model.toggleMyDay(taskId: task.id) } : nil
        ) {
            model.toggleMyDay(taskId: task.id)
        }

        if let reminder = task.reminderAt {
            actionRow(
                icon: "bell",
                title: "提醒我 · \(IOSText.reminderText(reminder))",
                subtitle: nil,
                active: true,
                clear: { model.updateSelectedTask { $0.reminderAt = nil } }
            ) {
                showReminderSheet = true
            }
        } else {
            actionRow(icon: "bell", title: "提醒我", subtitle: nil, active: false) {
                showReminderSheet = true
            }
        }

        if let due = task.dueDate {
            actionRow(
                icon: "calendar",
                title: "截止日期 · \(IOSText.dayText(due))",
                subtitle: nil,
                active: true,
                clear: { model.updateSelectedTask { $0.dueDate = nil } }
            ) {
                showDueSheet = true
            }
        } else {
            actionRow(icon: "calendar", title: "添加截止日期", subtitle: nil, active: false) {
                showDueSheet = true
            }
        }

        let recurrence = task.recurrence
        actionRow(
            icon: "arrow.triangle.2.circlepath",
            title: recurrence.isActive ? "重复 · \(IOSText.recurrenceSummary(recurrence))" : "重复",
            subtitle: nil,
            active: recurrence.isActive
        ) {
            showRepeatSheet = true
        }
    }

    private func actionRow(
        icon: String,
        title: String,
        subtitle: String?,
        active: Bool,
        clear: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: action) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 19))
                        .foregroundStyle(active ? Color.accentColor : Color.secondary)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 17))
                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                            .multilineTextAlignment(.leading)
                        if let subtitle {
                            Text(subtitle)
                                .font(.system(size: 13))
                                .foregroundStyle(active ? Color.accentColor.opacity(0.85) : Color.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let clear {
                Button(action: clear) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("清除")
            } else {
                Color.clear.frame(width: 32, height: 32)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: 文件与附件

    @ViewBuilder
    private func filesBlock(_ task: TaskItem) -> some View {
        Menu {
            Button {
                showFileImporter = true
            } label: {
                Label("添加文件…", systemImage: "doc")
            }
            Button {
                pasteImage()
            } label: {
                Label("粘贴图片", systemImage: "photo.on.rectangle")
            }
            Button {
                linkURL = ""
                linkName = ""
                showLinkAlert = true
            } label: {
                Label("添加链接…", systemImage: "link")
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "paperclip")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .frame(width: 30)
                Text("添加文件")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        ForEach(model.attachments) { item in
            attachmentRow(item)
        }
        Color.clear.frame(height: 4)
    }

    private func attachmentRow(_ item: Attachment) -> some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: attachmentIcon(item))
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        openAttachment(item)
                    } label: {
                        Text(item.displayName)
                            .font(.system(size: 16))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    if let link = item.webLink {
                        Text(link)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            Button {
                model.removeAttachment(id: item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("删除附件")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }

    // MARK: 备注

    private func notesBlock(_ task: TaskItem) -> some View {
        ZStack(alignment: .topLeading) {
            if task.notes.isEmpty {
                Text("添加备注")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
            TextEditor(text: Binding(
                get: { task.notes },
                set: { value in model.updateSelectedTask { $0.notes = value } }
            ))
            .font(.system(size: 17))
            .frame(minHeight: 96)
            .scrollContentBackground(.hidden)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    // MARK: 底部栏

    private func footerBar(_ task: TaskItem) -> some View {
        ZStack {
            Text("由 Todo 创建 \(IOSText.createdText(task.createdAt))")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("删除任务")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color(.systemBackground).ignoresSafeArea(edges: .bottom))
    }

    // MARK: 动作

    private func submitStep() {
        let title = String(newStep.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !title.isEmpty else {
            addingStep = false
            stepFocused = false
            return
        }
        newStep = ""
        model.addStep(title: title)
        stepFocused = true
    }

    private func attachmentIcon(_ item: Attachment) -> String {
        switch item.kind {
        case .image: return "photo"
        case .link: return "link"
        case .file: return "doc"
        }
    }

    private func openAttachment(_ item: Attachment) {
        if item.kind == .link {
            if let link = item.webLink, let url = URL(string: link) {
                UIApplication.shared.open(url)
            }
            return
        }
        if let url = model.attachmentURL(item) {
            previewURL = url
        }
    }

    private func pasteImage() {
        guard let image = UIPasteboard.general.image, let data = image.pngData() else {
            model.errorMessage = "剪贴板中没有图片"
            return
        }
        model.addAttachmentImageData(data, name: "粘贴图片.png")
    }

    private func submitLink() {
        let trimmed = linkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = linkName
        linkURL = ""
        linkName = ""
        guard let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty else {
            model.errorMessage = "链接格式无效"
            return
        }
        model.addLinkAttachment(urlText: trimmed, name: name)
    }

    private func inMyDay(_ task: TaskItem) -> Bool {
        task.myDayDate == DateCodec.day(Date())
    }

    private func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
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
}

// MARK: 步骤行

struct IOSStepRowView: View {
    @Environment(IOSAppModel.self) private var model
    let step: Step

    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.toggleStep(id: step.id, completed: !step.completed)
            } label: {
                Image(systemName: step.completed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23, weight: .light))
                    .foregroundStyle(step.completed ? Color.accentColor : Color.secondary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)

            if editing {
                TextField("步骤", text: $draft)
                    .font(.system(size: 17))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit {
                        commit()
                        focused = false
                    }
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused, editing { commit() }
                    }
            } else {
                Text(step.title)
                    .font(.system(size: 17))
                    .strikethrough(step.completed)
                    .foregroundStyle(step.completed ? Color.secondary : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        draft = step.title
                        editing = true
                        DispatchQueue.main.async { focused = true }
                    }
                Button {
                    model.deleteStep(id: step.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("删除步骤")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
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

// MARK: 截止日期弹窗

struct IOSDueSheet: View {
    @Environment(IOSAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let task = model.detailTask {
                    Section {
                        DatePicker(
                            "截止日期",
                            selection: Binding(
                                get: { task.dueDate ?? Date() },
                                set: { newValue in
                                    let day = DateCodec.startOfDay(newValue)
                                    model.updateSelectedTask { $0.dueDate = day }
                                }
                            ),
                            displayedComponents: .date
                        )
                    }
                    Section {
                        Button("今天") {
                            model.updateSelectedTask { $0.dueDate = DateCodec.startOfDay(Date()) }
                            dismiss()
                        }
                        Button("明天") {
                            model.updateSelectedTask {
                                $0.dueDate = DateCodec.startOfDay(DateCodec.addDays(1, to: Date()))
                            }
                            dismiss()
                        }
                        Button("下周") {
                            model.updateSelectedTask {
                                $0.dueDate = DateCodec.startOfDay(IOSText.nextMondayMorning())
                            }
                            dismiss()
                        }
                        if task.dueDate != nil {
                            Button("清除截止日期", role: .destructive) {
                                model.updateSelectedTask { $0.dueDate = nil }
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("截止日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: 提醒弹窗

struct IOSReminderSheet: View {
    @Environment(IOSAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var pickerOpen = false

    private struct QuickOption: Identifiable {
        let id: String
        let title: String
        let date: Date
    }

    private var quickOptions: [QuickOption] {
        [
            QuickOption(id: "evening", title: "今晚些时候", date: IOSText.eveningReminder()),
            QuickOption(id: "tomorrow", title: "明天", date: IOSText.tomorrowMorning()),
            QuickOption(id: "nextWeek", title: "下周", date: IOSText.nextMondayMorning()),
        ]
    }

    var body: some View {
        NavigationStack {
            Form {
                if let task = model.detailTask {
                    Section {
                        ForEach(quickOptions) { option in
                            Button {
                                model.updateSelectedTask { $0.reminderAt = option.date }
                                dismiss()
                            } label: {
                                HStack {
                                    Text(option.title)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(IOSText.quickDateLabel(option.date))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Button {
                            if task.reminderAt == nil {
                                model.updateSelectedTask { $0.reminderAt = IOSText.eveningReminder() }
                            }
                            pickerOpen = true
                        } label: {
                            HStack {
                                Text("选择日期和时间")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "calendar")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if pickerOpen, let reminder = model.detailTask?.reminderAt {
                        Section("提醒时间") {
                            DatePicker(
                                "提醒时间",
                                selection: Binding(
                                    get: { reminder },
                                    set: { newValue in model.updateSelectedTask { $0.reminderAt = newValue } }
                                ),
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .labelsHidden()
                        }
                    }
                    if task.reminderAt != nil {
                        Section {
                            Button("清除提醒", role: .destructive) {
                                model.updateSelectedTask { $0.reminderAt = nil }
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("提醒我")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: 重复弹窗

struct IOSRepeatSheet: View {
    @Environment(IOSAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var customizing = false
    @State private var custom = Recurrence(type: .weekly, interval: 1, daysOfWeek: [])

    private struct RepeatPreset {
        let key: String
        let label: String
        let rule: Recurrence
    }

    private var presets: [RepeatPreset] {
        [
            RepeatPreset(key: "none", label: "不重复", rule: Recurrence(type: .none, interval: 1, daysOfWeek: [])),
            RepeatPreset(key: "daily", label: "每天", rule: Recurrence(type: .daily, interval: 1, daysOfWeek: [])),
            RepeatPreset(key: "weekly", label: "每周", rule: Recurrence(type: .weekly, interval: 1, daysOfWeek: [])),
            RepeatPreset(key: "workdays", label: "工作日", rule: Recurrence(type: .weekly, interval: 1, daysOfWeek: [1, 2, 3, 4, 5])),
            RepeatPreset(key: "monthly", label: "每月", rule: Recurrence(type: .monthly, interval: 1, daysOfWeek: [])),
            RepeatPreset(key: "yearly", label: "每年", rule: Recurrence(type: .yearly, interval: 1, daysOfWeek: []))
        ]
    }

    private func matches(_ rule: Recurrence, key: String) -> Bool {
        if key == "none" { return rule.type == .none }
        guard rule.type != .none, max(1, rule.interval) == 1 else { return false }
        if key == "workdays" { return IOSText.isWorkdays(rule) }
        guard rule.type.rawValue == key else { return false }
        return key != "weekly" || rule.daysOfWeek.isEmpty
    }

    private func circleLabel(_ day: Int) -> String {
        switch day {
        case 1: return "一"
        case 2: return "二"
        case 3: return "三"
        case 4: return "四"
        case 5: return "五"
        case 6: return "六"
        default: return "日"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if customizing {
                    customEditor
                } else {
                    presetList
                }
            }
            .navigationTitle(customizing ? "重复周期" : "重复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if customizing {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("取消") { customizing = false }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var presetList: some View {
        Form {
            if let task = model.detailTask {
                let recurrence = task.recurrence
                Section {
                    ForEach(presets, id: \.key) { preset in
                        Button {
                            model.updateSelectedTask { $0.recurrence = preset.rule }
                            dismiss()
                        } label: {
                            HStack {
                                Text(preset.label)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if matches(recurrence, key: preset.key) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                    Button {
                        custom = Recurrence(
                            type: recurrence.type == .none ? .weekly : recurrence.type,
                            interval: max(1, recurrence.interval),
                            daysOfWeek: recurrence.daysOfWeek.sorted()
                        )
                        customizing = true
                    } label: {
                        Text("自定义…")
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    private var customEditor: some View {
        Form {
            Section {
                Stepper(
                    value: Binding(
                        get: { max(1, custom.interval) },
                        set: { custom.interval = max(1, min(365, $0)) }
                    ),
                    in: 1...365
                ) {
                    Text("每 \(max(1, custom.interval)) \(IOSText.unitLabel(custom.type))")
                }
                Picker("重复单位", selection: Binding(
                    get: { custom.type },
                    set: { newType in
                        custom.type = newType
                        if newType != .weekly { custom.daysOfWeek = [] }
                    }
                )) {
                    Text("天").tag(RecurrenceType.daily)
                    Text("周").tag(RecurrenceType.weekly)
                    Text("月").tag(RecurrenceType.monthly)
                    Text("年").tag(RecurrenceType.yearly)
                }
            }
            if custom.type == .weekly {
                Section("每周重复日") {
                    HStack(spacing: 4) {
                        ForEach([7, 1, 2, 3, 4, 5, 6], id: \.self) { day in
                            let selected = custom.daysOfWeek.contains(day)
                            Button {
                                if selected {
                                    custom.daysOfWeek.removeAll { $0 == day }
                                } else {
                                    custom.daysOfWeek = (custom.daysOfWeek + [day]).sorted()
                                }
                            } label: {
                                Text("周\(circleLabel(day))")
                                    .font(.system(size: 12))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule().fill(selected ? Color.accentColor : Color(.secondarySystemFill))
                                    )
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            Section {
                Button {
                    var rule = custom
                    rule.interval = max(1, min(365, rule.interval))
                    rule.daysOfWeek = rule.type == .weekly ? rule.daysOfWeek.sorted() : []
                    model.updateSelectedTask { $0.recurrence = rule }
                    dismiss()
                } label: {
                    Text("完成")
                        .frame(maxWidth: .infinity)
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
