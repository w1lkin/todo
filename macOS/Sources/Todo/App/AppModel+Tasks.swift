import TodoCore
import Foundation
import AppKit

extension SidebarSelection {
    var listId: String? {
        if case .list(let id) = self { return id }
        return nil
    }
}

extension AppModel {
    var canReorderCurrentList: Bool {
        if selection == .myDay { return true }
        guard let id = selection.listId, let list = lists.first(where: { $0.id == id }) else { return false }
        return list.sortOrder == .position
    }

    func addTask(title: String) {
        guard let env else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let targetList = try env.lists.defaultList() ?? env.lists.ensureDefaultList()
            var targetListId = targetList.id
            var addToMyDay = false
            if let id = selection.listId {
                targetListId = id
            } else if selection == .myDay {
                addToMyDay = true
            }
            let descending = (try? env.lists.find(id: targetListId))?.sortDirection == .desc
            let existing = try env.tasks.incompleteTasks(inList: targetListId)
            var created: [TaskItem] = []
            for line in trimmed.split(whereSeparator: \.isNewline).map(String.init) where !line.isEmpty {
                var task = try env.tasks.create(title: line, listId: targetListId)
                if addToMyDay {
                    try env.tasks.setMyDay(id: task.id, day: DateCodec.day(Date()))
                    task = try env.tasks.find(id: task.id) ?? task
                }
                created.append(task)
            }
            var anchor = descending ? existing.first?.position : existing.last?.position
            for var task in created {
                let position = descending
                    ? FractionalPosition.between(nil, anchor)
                    : FractionalPosition.between(anchor, nil)
                task.position = position
                try env.tasks.update(task)
                anchor = position
            }
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func toggleCompleted(taskId: String) {
        guard let env, let task = try? env.tasks.find(id: taskId) else { return }
        do {
            if task.completedAt == nil {
                try env.tasks.setCompleted(id: taskId, completed: true)
                if task.recurrence.isActive,
                   let next = RecurrenceService.nextInstance(of: task, newId: UUID().uuidString) {
                    var copy = next
                    let open = try env.tasks.incompleteTasks(inList: task.listId)
                    copy.position = FractionalPosition.between(open.last?.position, nil)
                    try env.tasks.insert(copy)
                    for step in try env.steps.steps(for: taskId) {
                        _ = try env.steps.add(title: step.title, to: copy.id)
                    }
                    for attachment in try env.attachments.attachments(for: taskId) {
                        var copied = attachment
                        copied.id = UUID().uuidString
                        copied.taskId = copy.id
                        copied.deletedAt = nil
                        if !attachment.storedPath.isEmpty,
                           let source = env.store.absoluteURL(forStoredPath: attachment.storedPath),
                           let info = try? env.store.copyStoredFile(from: source, attachmentId: copied.id) {
                            copied.storedPath = info.storedPath
                        }
                        try env.attachments.insert(copied)
                    }
                }
            } else {
                try env.tasks.setCompleted(id: taskId, completed: false)
            }
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func handleTaskTap(taskId: String) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) || flags.contains(.shift) {
            if checkedIds.contains(taskId) {
                checkedIds.remove(taskId)
            } else {
                checkedIds.insert(taskId)
            }
            if checkedIds.count == 1, let id = checkedIds.first {
                selectedTaskId = id
            } else if checkedIds.isEmpty {
                selectedTaskId = nil
            }
        } else {
            selectedTaskId = taskId
            checkedIds = [taskId]
        }
        showDetail = true
        loadDetail()
    }

    func updateTaskTitle(taskId: String, title: String) {
        guard let env, var task = try? env.tasks.find(id: taskId) else { return }
        task.title = title
        do {
            try env.tasks.update(task)
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func updateTaskImportance(taskId: String) {
        guard let env, var task = try? env.tasks.find(id: taskId) else { return }
        task.importance = task.importance == 0 ? 1 : 0
        do { try env.tasks.update(task); reload() } catch { errorMessage = error.localizedDescription }
    }

    func updateSelectedTask(_ mutate: (inout TaskItem) -> Void) {
        guard let env, var task = detailTask else { return }
        mutate(&task)
        do {
            try env.tasks.update(task)
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func toggleMyDay(taskId: String) {
        guard let env, let task = try? env.tasks.find(id: taskId) else { return }
        let today = DateCodec.day(Date())
        let target: String? = task.myDayDate == today ? nil : today
        do {
            try env.tasks.setMyDay(id: taskId, day: target)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteTask(taskId: String) {
        deleteTasks([taskId])
    }

    func deleteTasks(_ ids: [String], label: String = "任务已删除") {
        guard let env, !ids.isEmpty else { return }
        let now = Date()
        do {
            for id in ids { try env.tasks.delete(id: id, now: now) }
            undo = UndoState(taskIds: ids, label: label, deletedAt: now)
            checkedIds.subtract(ids)
            if let selectedTaskId, ids.contains(selectedTaskId) { self.selectedTaskId = nil }
            reload()
            scheduleReschedule()
            Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if self.undo?.deletedAt == now { self.undo = nil }
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func undoDelete() {
        guard let env, let undo else { return }
        do {
            for id in undo.taskIds { try env.tasks.restore(id: id, deletedAt: undo.deletedAt) }
            self.undo = nil
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func batchComplete() {
        guard let env else { return }
        let ids = Array(checkedIds)
        checkedIds.removeAll()
        for id in ids {
            if let task = try? env.tasks.find(id: id), task.completedAt == nil {
                toggleCompleted(taskId: id)
            }
        }
    }

    func batchDelete() {
        deleteTasks(Array(checkedIds), label: "已删除所选任务")
        checkedIds.removeAll()
    }

    func batchAddToMyDay() {
        let ids = Array(checkedIds)
        checkedIds.removeAll()
        for id in ids { toggleMyDay(taskId: id) }
    }

    func moveTask(taskId: String, toListId: String) {
        guard let env, !taskId.isEmpty,
              var task = try? env.tasks.find(id: taskId), task.listId != toListId else { return }
        do {
            let last = try env.tasks.incompleteTasks(inList: toListId).last?.position
            task.listId = toListId
            task.position = FractionalPosition.between(last, nil)
            task.myDayDate = nil
            task.myDayPosition = nil
            try env.tasks.update(task)
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func batchMove(toListId: String) {
        guard let env, !checkedIds.isEmpty else { return }
        do {
            var previous = try env.tasks.incompleteTasks(inList: toListId).last?.position
            for id in checkedIds {
                guard var task = try env.tasks.find(id: id) else { continue }
                let position = FractionalPosition.between(previous, nil)
                previous = position
                task.listId = toListId
                task.position = position
                task.myDayDate = nil
                task.myDayPosition = nil
                try env.tasks.update(task)
            }
            checkedIds.removeAll()
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func moveTasks(fromOffsets: IndexSet, toOffset: Int) {
        guard canReorderCurrentList else { return }
        var ids = tasks.map(\.id)
        let moving = fromOffsets.sorted().map { ids[$0] }
        fromOffsets.sorted(by: >).forEach { ids.remove(at: $0) }
        let removedBefore = fromOffsets.filter { $0 < toOffset }.count
        ids.insert(contentsOf: moving, at: toOffset - removedBefore)
        applyTaskOrder(ids: ids)
    }

    /// 长按拖动：将任务移动到目标任务所在位置。
    func reorderTask(movingId: String, targetId: String) {
        guard canReorderCurrentList, movingId != targetId else { return }
        var ids = tasks.map(\.id)
        guard let from = ids.firstIndex(of: movingId),
              let to = ids.firstIndex(of: targetId) else { return }
        let moved = ids.remove(at: from)
        ids.insert(moved, at: min(to, ids.count))
        applyTaskOrder(ids: ids)
    }

    func applyTaskOrder(ids: [String]) {
        guard let env else { return }
        do {
            if selection == .myDay {
                try env.tasks.reorderMyDay(day: DateCodec.day(Date()), ids: ids)
                reload()
                return
            }
            let descending = selection.listId
                .flatMap { try? env.lists.find(id: $0) }?.sortDirection == .desc
            let orderedIds = descending ? ids.reversed() : ids
            var previous: String?
            for id in orderedIds {
                guard var task = try env.tasks.find(id: id) else { continue }
                let position = FractionalPosition.between(previous, nil)
                task.position = position
                try env.tasks.update(task)
                previous = position
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func registerNotificationHandler() {
        NotificationEventBus.shared.onAction = { [weak self] action, taskId in
            Task { @MainActor in
                self?.handleNotificationAction(action, taskId: taskId)
            }
        }
    }

    func handleNotificationAction(_ action: NotificationAction, taskId: String) {
        guard let env, let task = try? env.tasks.find(id: taskId) else { return }
        switch action {
        case .complete:
            if task.completedAt == nil { toggleCompleted(taskId: taskId) }
        case .snoozeHour, .snoozeMorning:
            var updated = task
            updated.reminderAt = action == .snoozeHour
                ? NotificationPlanner.snoozeOneHour(from: Date())
                : NotificationPlanner.tomorrowMorning(from: Date())
            do {
                try env.tasks.update(updated)
                reload()
                scheduleReschedule()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
