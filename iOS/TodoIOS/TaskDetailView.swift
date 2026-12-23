import SwiftUI
import TodoCore

struct TaskDetailView: View {
    @Environment(IOSAppModel.self) private var model
    let taskId: String

    @State private var task: TaskItem?
    @State private var steps: [Step] = []
    @State private var titleDraft = ""
    @State private var notesDraft = ""
    @State private var hasDueDate = false
    @State private var dueDate = Date()
    @State private var hasReminder = false
    @State private var reminderDate = Date()
    @State private var newStep = ""

    var body: some View {
        Group {
            if let task {
                Form {
                    Section {
                        TextField("标题", text: $titleDraft, axis: .vertical)
                            .font(.headline)
                    }

                    Section {
                        Button {
                            model.toggleCompleted(taskId: taskId)
                            refreshFromModel()
                        } label: {
                            Label(task.isCompleted ? "标记为未完成" : "标记为已完成",
                                  systemImage: task.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle")
                        }
                        Button {
                            model.toggleImportant(taskId: taskId)
                            refreshFromModel()
                        } label: {
                            Label(task.isImportant ? "取消重要" : "标记为重要",
                                  systemImage: task.isImportant ? "star.slash" : "star")
                        }
                        Button {
                            model.toggleMyDay(taskId: taskId)
                            refreshFromModel()
                        } label: {
                            Label(isInMyDay(task) ? "移出我的一天" : "加入我的一天", systemImage: "sun.max")
                        }
                    }

                    Section("备注") {
                        TextEditor(text: $notesDraft)
                            .frame(minHeight: 96)
                    }

                    Section("日期与提醒") {
                        Toggle("截止日期", isOn: $hasDueDate)
                        if hasDueDate {
                            DatePicker("截止日期", selection: $dueDate, displayedComponents: .date)
                        }
                        Toggle("提醒", isOn: $hasReminder)
                        if hasReminder {
                            DatePicker("提醒时间", selection: $reminderDate,
                                       displayedComponents: [.date, .hourAndMinute])
                        }
                    }

                    Section("步骤") {
                        ForEach(steps) { step in
                            HStack(spacing: 10) {
                                Button {
                                    model.toggleStep(id: step.id, completed: !step.completed)
                                    refreshSteps()
                                } label: {
                                    Image(systemName: step.completed ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(step.completed ? Color.accentColor : Color.secondary)
                                }
                                .buttonStyle(.plain)
                                Text(step.title)
                                    .strikethrough(step.completed)
                                    .foregroundStyle(step.completed ? Color.secondary : Color.primary)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    model.deleteStep(id: step.id)
                                    refreshSteps()
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                        HStack(spacing: 10) {
                            Image(systemName: "plus")
                                .foregroundStyle(.secondary)
                            TextField("添加步骤", text: $newStep)
                                .submitLabel(.done)
                                .onSubmit(addStep)
                            if !newStep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button("添加", action: addStep)
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                }
                .navigationTitle("任务详情")
                .navigationBarTitleDisplayMode(.inline)
            } else {
                ContentUnavailableView("任务不存在", systemImage: "questionmark.circle")
            }
        }
        .onAppear(perform: load)
        .onDisappear(perform: saveFields)
    }

    private func load() {
        guard let loaded = model.task(id: taskId) else {
            task = nil
            return
        }
        task = loaded
        titleDraft = loaded.title
        notesDraft = loaded.notes
        hasDueDate = loaded.dueDate != nil
        dueDate = loaded.dueDate ?? Date()
        hasReminder = loaded.reminderAt != nil
        reminderDate = loaded.reminderAt ?? Date().addingTimeInterval(3600)
        refreshSteps()
    }

    private func refreshFromModel() {
        if let updated = model.task(id: taskId) {
            task = updated
            hasDueDate = updated.dueDate != nil
            dueDate = updated.dueDate ?? dueDate
            hasReminder = updated.reminderAt != nil
            reminderDate = updated.reminderAt ?? reminderDate
        }
    }

    private func refreshSteps() {
        steps = model.steps(for: taskId)
    }

    private func addStep() {
        let title = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        newStep = ""
        model.addStep(taskId: taskId, title: title)
        refreshSteps()
    }

    private func saveFields() {
        guard var current = task else { return }
        let trimmed = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { current.title = trimmed }
        current.notes = notesDraft
        current.dueDate = hasDueDate ? DateCodec.startOfDay(dueDate) : nil
        current.reminderAt = hasReminder ? reminderDate : nil
        guard current.title != task?.title || current.notes != task?.notes
                || current.dueDate != task?.dueDate || current.reminderAt != task?.reminderAt else { return }
        model.updateTask(current)
    }

    private func isInMyDay(_ task: TaskItem) -> Bool {
        task.myDayDate == DateCodec.day(Date())
    }
}
