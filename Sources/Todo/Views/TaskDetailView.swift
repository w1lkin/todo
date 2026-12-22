import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    @State private var newStep = ""
    @State private var showLinkSheet = false
    @State private var linkURL = ""
    @State private var linkName = ""

    var body: some View {
        if let task = model.detailTask {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    titleRow(task)
                    attributeRows(task)
                    notesSection(task)
                    stepsSection
                    attachmentsSection
                    Button("删除任务", role: .destructive) { model.deleteTask(taskId: task.id) }
                }
                .padding(14)
            }
            .alert("添加链接", isPresented: $showLinkSheet) {
                TextField("https://…", text: $linkURL)
                TextField("名称（可选）", text: $linkName)
                Button("添加") {
                    model.addLinkAttachment(urlText: linkURL, name: linkName)
                    linkURL = ""; linkName = ""
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func titleRow(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("标题", text: Binding(
                get: { task.title },
                set: { newValue in model.updateSelectedTask { t in t.title = newValue } }
            ), axis: .vertical)
            .font(.title3.bold())
            .textFieldStyle(.plain)

            HStack(spacing: 8) {
                Button { model.toggleCompleted(taskId: task.id) } label: {
                    Label(task.isCompleted ? "取消完成" : "完成", systemImage: task.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle")
                }
                Button { model.toggleMyDay(taskId: task.id) } label: {
                    Label(isInMyDay(task) ? "移出我的一天" : "加入我的一天", systemImage: "sun.max")
                }
                Button { model.updateTaskImportance(taskId: task.id) } label: {
                    Image(systemName: task.isImportant ? "star.fill" : "star")
                        .foregroundStyle(task.isImportant ? Color.yellow : Color.secondary)
                }
                .help(task.isImportant ? "取消重要" : "标记重要")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    @ViewBuilder private func attributeRows(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("截止日期", isOn: Binding(
                get: { task.dueDate != nil },
                set: { on in model.updateSelectedTask { t in t.dueDate = on ? DateCodec.startOfDay(Date()) : nil } }
            ))
            if let due = task.dueDate {
                DatePicker("日期", selection: Binding(
                    get: { due },
                    set: { value in model.updateSelectedTask { t in t.dueDate = DateCodec.startOfDay(value) } }
                ), displayedComponents: .date)
            }

            Toggle("提醒", isOn: Binding(
                get: { task.reminderAt != nil },
                set: { on in
                    let base = task.dueDate ?? DateCodec.startOfDay(Date())
                    model.updateSelectedTask { t in
                        t.reminderAt = on ? DateCodec.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) : nil
                    }
                }
            ))
            if let reminder = task.reminderAt {
                DatePicker("提醒时间", selection: Binding(
                    get: { reminder },
                    set: { value in model.updateSelectedTask { t in t.reminderAt = value } }
                ), displayedComponents: [.date, .hourAndMinute])
            }

            Picker("重复", selection: Binding(
                get: { task.recurrence.type },
                set: { type in model.updateSelectedTask { t in t.recurrence.type = type } }
            )) {
                ForEach(RecurrenceType.allCases) { type in Text(type.label).tag(type) }
            }
            if task.recurrence.type != .none {
                Stepper("每 \(task.recurrence.interval) \(unitLabel(task.recurrence.type))",
                        value: Binding(
                            get: { task.recurrence.interval },
                            set: { value in model.updateSelectedTask { t in t.recurrence.interval = max(1, value) } }
                        ), in: 1...365)
                if task.recurrence.type == .weekly {
                    weekdayPicker(task)
                }
            }

            Picker("列表", selection: Binding(
                get: { task.listId },
                set: { listId in model.updateSelectedTask { t in t.listId = listId } }
            )) {
                ForEach(model.lists) { list in Text(list.name).tag(list.id) }
            }
        }
    }

    private func weekdayPicker(_ task: TaskItem) -> some View {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let day = index + 1
                let selected = task.recurrence.daysOfWeek.contains(day)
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

    private func notesSection(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("备注").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: Binding(
                get: { task.notes },
                set: { newValue in model.updateSelectedTask { t in t.notes = newValue } }
            ))
            .font(.body)
            .frame(minHeight: 70, maxHeight: 140)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        }
    }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("步骤").font(.caption).foregroundStyle(.secondary)
            ForEach(model.steps) { step in
                HStack(spacing: 6) {
                    Button { model.toggleStep(id: step.id, completed: !step.completed) } label: {
                        Image(systemName: step.completed ? "checkmark.square.fill" : "square")
                    }
                    .buttonStyle(.plain)
                    TextField("步骤", text: Binding(
                        get: { step.title },
                        set: { newValue in model.renameStep(id: step.id, title: newValue) }
                    ))
                    .textFieldStyle(.plain)
                    .strikethrough(step.completed)
                    Button { model.deleteStep(id: step.id) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                TextField("添加步骤", text: $newStep)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addStep)
                Button("添加", action: addStep)
                    .disabled(newStep.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var attachmentsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("附件").font(.caption).foregroundStyle(.secondary)
            ForEach(model.attachments) { item in
                HStack(spacing: 6) {
                    if item.kind == .image,
                       let url = model.env?.store.absoluteURL(forStoredPath: item.storedPath),
                       let image = NSImage(contentsOf: url) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    Button(item.displayName) { model.openAttachment(id: item.id) }
                        .buttonStyle(.plain)
                        .lineLimit(1)
                    if item.kind == .link {
                        Image(systemName: "link").foregroundStyle(.secondary)
                    } else {
                        Button { model.revealAttachment(id: item.id) } label: { Image(systemName: "folder") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.removeAttachment(id: item.id) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("添加文件…") { model.pickAttachmentFiles() }
                Button("粘贴图片") { model.pasteImageFromPasteboard() }
                Button("添加链接…") { showLinkSheet = true }
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: nil) { providers in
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
    }

    private func addStep() {
        let title = newStep
        newStep = ""
        model.addStep(title: title)
    }

    private func isInMyDay(_ task: TaskItem) -> Bool {
        task.myDayDate == DateCodec.day(Date())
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
}
