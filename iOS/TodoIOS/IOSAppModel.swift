import Foundation
import Observation
import TodoCore
import WidgetKit

enum IOSSelection: Hashable {
    case myDay
    case important
    case planned
    case all
    case completed
    case list(String)
}

struct IOSUndoState: Equatable {
    let taskIds: [String]
    let label: String
    let deletedAt: Date
}

struct IOSTaskMeta: Equatable {
    var stepsTotal: Int = 0
    var stepsDone: Int = 0
    var attachmentCount: Int = 0
}

struct IOSEnvironment {
    let db: SQLiteDB
    let lists: ListRepository
    let tasks: TaskRepository
    let steps: StepRepository
    let attachments: AttachmentRepository
    let store: AttachmentStore
    let settings: SettingsRepository
}

@MainActor
@Observable
final class IOSAppModel {
    let dataDir: URL
    var env: IOSEnvironment?

    var lists: [TaskList] = []
    var groups: [ListGroup] = []
    var listCounts: [String: Int] = [:]
    var smartCounts: [String: Int] = [:]
    var hiddenSidebarItems: Set<String> = SidebarVisibility.defaultHidden
    var selection: IOSSelection = .myDay
    var tasks: [TaskItem] = []
    var completedTasks: [TaskItem] = []
    var suggestions: [TaskItem] = []
    var plannedGroups: [PlannedGroup] = []
    var searchResults: [TaskItem] = []
    var allTags: [String] = []
    var searchText = ""
    var tagFilter: String?
    var searched = false
    var taskMeta: [String: IOSTaskMeta] = [:]
    var detailTaskId: String?
    var detailTask: TaskItem?
    var steps: [Step] = []
    var attachments: [Attachment] = []
    var checkedIds: Set<String> = []
    var undo: IOSUndoState?
    var errorMessage: String?
    var appearance = "system"
    var myDayThemeColor = "blue"
    var isLoaded = false
    var myDaySyncedDay: String?

    /// 与 Widget Extension 共享的 App Group 数据目录。
    static let appGroupIdentifier = "group.local.welkin.todo"
    static let dataFolderName = "Todo"

    init(dataDir: URL? = nil) {
        self.dataDir = dataDir ?? Self.resolveDefaultDataDir()
    }

    private static func resolveDefaultDataDir() -> URL {
        let fm = FileManager.default
        let legacy = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(dataFolderName, isDirectory: true)
        guard let container = fm.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            return legacy
        }
        let shared = container.appendingPathComponent(dataFolderName, isDirectory: true)
        let sharedDB = shared.appendingPathComponent("todo.sqlite")
        if fm.fileExists(atPath: sharedDB.path) {
            return shared
        }
        guard fm.fileExists(atPath: legacy.appendingPathComponent("todo.sqlite").path) else {
            return shared
        }
        do {
            try fm.createDirectory(at: shared, withIntermediateDirectories: true)
            let names = ["todo.sqlite", "todo.sqlite-wal", "todo.sqlite-shm"]
            for name in names {
                let source = legacy.appendingPathComponent(name)
                let destination = shared.appendingPathComponent(name)
                if fm.fileExists(atPath: source.path) {
                    if fm.fileExists(atPath: destination.path) {
                        try fm.removeItem(at: destination)
                    }
                    try fm.copyItem(at: source, to: destination)
                }
            }
            for folder in ["attachments", "backups"] {
                let source = legacy.appendingPathComponent(folder, isDirectory: true)
                let destination = shared.appendingPathComponent(folder, isDirectory: true)
                if fm.fileExists(atPath: source.path), !fm.fileExists(atPath: destination.path) {
                    try fm.copyItem(at: source, to: destination)
                }
            }
            return shared
        } catch {
            return legacy
        }
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    var attachmentsDir: URL { dataDir.appendingPathComponent("attachments", isDirectory: true) }
    var backupsDir: URL { dataDir.appendingPathComponent("backups", isDirectory: true) }

    var selectedList: TaskList? {
        guard case .list(let id) = selection else { return nil }
        return lists.first { $0.id == id }
    }

    var title: String {
        if searched { return "搜索" }
        switch selection {
        case .myDay: return "我的一天"
        case .important: return "重要"
        case .planned: return "计划"
        case .all: return "所有"
        case .completed: return "已完成"
        case .list(let id): return lists.first { $0.id == id }?.name ?? "列表"
        }
    }

    var isSearching: Bool { searched }

    func start() async {
        guard env == nil else { return }
        do {
            try openEnvironment()
            isLoaded = true
            try cleanupOldData()
            reload()
            registerNotificationHandler()
            await rescheduleNotifications()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openEnvironment() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        let environment = IOSEnvironment(
            db: db,
            lists: ListRepository(db: db),
            tasks: TaskRepository(db: db),
            steps: StepRepository(db: db),
            attachments: AttachmentRepository(db: db),
            store: AttachmentStore(dataDir: dataDir),
            settings: SettingsRepository(db: db)
        )
        env = environment
        _ = try environment.lists.ensureDefaultList()
        appearance = (try environment.settings.string(for: SettingsKey.appearance)) ?? "system"
        myDayThemeColor = (try environment.settings.string(for: SettingsKey.myDayThemeColor)) ?? "blue"
        if let raw = try environment.settings.string(for: SettingsKey.hiddenSidebarItems) {
            hiddenSidebarItems = Set(raw.split(separator: ",").map(String.init))
        } else {
            hiddenSidebarItems = SidebarVisibility.defaultHidden
        }
        lists = try environment.lists.all()
        myDaySyncedDay = nil
    }

    private func cleanupOldData() throws {
        guard let env else { return }
        let cutoff = DateCodec.addDays(-30, to: Date())
        try env.tasks.purgeDeleted(olderThan: cutoff)
        try env.steps.purge(olderThan: cutoff)
        for path in try env.attachments.purge(olderThan: cutoff) {
            env.store.removeFile(at: path)
        }
    }

    // MARK: 选中与刷新

    func select(_ newSelection: IOSSelection) {
        selection = newSelection
        checkedIds.removeAll()
        reload()
    }

    func clearSearch() {
        searchText = ""
        tagFilter = nil
        reload()
    }

    private func syncDueTodayIntoMyDayIfNeeded(_ env: IOSEnvironment) {
        let today = DateCodec.day(Date())
        guard myDaySyncedDay != today else { return }
        myDaySyncedDay = today
        try? env.tasks.syncDueTodayIntoMyDay(now: Date())
    }

    func reload() {
        guard let env else { return }
        do {
            syncDueTodayIntoMyDayIfNeeded(env)
            lists = try env.lists.all()
            groups = try env.lists.groups()
            listCounts = (try? env.tasks.incompleteCounts()) ?? [:]
            let today = DateCodec.day(Date())
            smartCounts = [
                SidebarVisibility.myDay: ((try? env.tasks.myDayTasks(day: today)) ?? []).count,
                SidebarVisibility.important: ((try? env.tasks.importantOpenTasks()) ?? []).count,
                SidebarVisibility.planned: ((try? env.tasks.plannedOpenTasks()) ?? []).count,
                SidebarVisibility.all: ((try? env.tasks.allOpenTasksOrdered()) ?? []).count,
                SidebarVisibility.completed: ((try? env.tasks.allCompletedTasks()) ?? []).count
            ]
            allTags = try env.tasks.allTagNames()
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            searched = !trimmed.isEmpty || tagFilter != nil
            if searched {
                searchResults = try env.tasks.search(query: searchText, tag: tagFilter)
                tasks = []
                completedTasks = []
                suggestions = []
                plannedGroups = []
            } else {
                searchResults = []
                switch selection {
                case .list(let id):
                    guard let list = lists.first(where: { $0.id == id }) else {
                        selection = .myDay
                        reload()
                        return
                    }
                    tasks = try env.tasks.sortedIncompleteTasks(inList: list)
                    completedTasks = list.showCompleted ? try env.tasks.completedTasks(inList: id) : []
                    suggestions = []
                    plannedGroups = []
                case .myDay:
                    let day = DateCodec.day(Date())
                    tasks = try env.tasks.myDayTasks(day: day)
                    completedTasks = try env.tasks.myDayCompleted(day: day)
                    suggestions = try env.tasks.myDaySuggestions(now: Date())
                    plannedGroups = []
                case .important:
                    tasks = try env.tasks.importantOpenTasks()
                    completedTasks = try env.tasks.importantCompletedTasks()
                    suggestions = []
                    plannedGroups = []
                case .planned:
                    tasks = try env.tasks.plannedOpenTasks()
                    plannedGroups = PlannedGrouper.groups(tasks: tasks, now: Date())
                    completedTasks = []
                    suggestions = []
                case .all:
                    tasks = try env.tasks.allOpenTasksOrdered()
                    completedTasks = []
                    suggestions = []
                    plannedGroups = []
                case .completed:
                    tasks = []
                    completedTasks = try env.tasks.allCompletedTasks()
                    suggestions = []
                    plannedGroups = []
                }
            }
            if let id = detailTaskId, (try? env.tasks.find(id: id)) == nil {
                detailTaskId = nil
            }
            let existingIds = Set((tasks + completedTasks + suggestions + searchResults + plannedGroups.flatMap(\.tasks)).map(\.id))
            if !checkedIds.isSubset(of: existingIds) {
                checkedIds.formIntersection(existingIds)
            }
            loadMeta()
            loadDetail()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMeta() {
        guard let env else { taskMeta = [:]; return }
        var ids = Set<String>()
        for task in tasks + completedTasks + suggestions + plannedGroups.flatMap(\.tasks) + searchResults {
            ids.insert(task.id)
        }
        var meta: [String: IOSTaskMeta] = [:]
        for id in ids {
            let allSteps = (try? env.steps.steps(for: id)) ?? []
            let attachCount = ((try? env.attachments.attachments(for: id)) ?? []).count
            meta[id] = IOSTaskMeta(stepsTotal: allSteps.count,
                                   stepsDone: allSteps.filter(\.completed).count,
                                   attachmentCount: attachCount)
        }
        taskMeta = meta
    }

    func loadDetail() {
        guard let env, let id = detailTaskId, let task = try? env.tasks.find(id: id) else {
            detailTask = nil
            steps = []
            attachments = []
            return
        }
        detailTask = task
        steps = (try? env.steps.steps(for: id)) ?? []
        attachments = (try? env.attachments.attachments(for: id)) ?? []
    }

    func openTask(id: String) {
        detailTaskId = id
        loadDetail()
    }

    func closeTask() {
        detailTaskId = nil
        detailTask = nil
        steps = []
        attachments = []
    }

    // MARK: 列表与分组

    func createList(name: String) {
        guard let env else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let list = try env.lists.create(name: trimmed)
            selection = .list(list.id)
            checkedIds.removeAll()
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func createGroup(name: String) {
        guard let env else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try env.lists.createGroup(name: trimmed)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func renameGroup(id: String, name: String) {
        guard let env, var group = groups.first(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        group.name = trimmed
        do {
            try env.lists.updateGroup(group)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func toggleGroupCollapsed(id: String) {
        guard let env, var group = groups.first(where: { $0.id == id }) else { return }
        group.collapsed.toggle()
        do {
            try env.lists.updateGroup(group)
            groups = try env.lists.groups()
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteGroup(id: String) {
        guard let env else { return }
        do {
            try env.lists.deleteGroup(id: id)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func setListGroup(listId: String, groupId: String?) {
        updateList(id: listId) { $0.groupId = groupId }
    }

    func updateList(id: String, mutate: (inout TaskList) -> Void) {
        guard let env, var list = try? env.lists.find(id: id) else { return }
        let wasDefault = list.isDefault
        mutate(&list)
        list.isDefault = wasDefault || list.isDefault
        do {
            try env.lists.update(list)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteList(id: String, deleteTasks: Bool) {
        guard let env else { return }
        do {
            try env.lists.delete(id: id, deleteTasks: deleteTasks)
            if case .list(let current) = selection, current == id {
                selection = .myDay
            }
            checkedIds.removeAll()
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func moveList(fromOffsets: IndexSet, toOffset: Int) {
        guard let env else { return }
        var reorderable = lists.filter {
            !$0.isDefault && $0.groupId == nil && isSidebarItemVisible(SidebarVisibility.list($0.id))
        }
        let moving = fromOffsets.sorted().compactMap { reorderable.indices.contains($0) ? reorderable[$0] : nil }
        fromOffsets.sorted(by: >).forEach { if reorderable.indices.contains($0) { reorderable.remove(at: $0) } }
        let removedBefore = fromOffsets.filter { $0 < toOffset }.count
        let insertIndex = min(max(toOffset - removedBefore, 0), reorderable.count)
        reorderable.insert(contentsOf: moving, at: insertIndex)
        persistListOrder(reorderable)
    }

    /// 移动端适配：以「上移/下移」替代拖拽，与拖拽排序共用同一套持久化规则。
    func moveList(id: String, by offset: Int) {
        var reorderable = lists.filter {
            !$0.isDefault && $0.groupId == nil && isSidebarItemVisible(SidebarVisibility.list($0.id))
        }
        guard let index = reorderable.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard reorderable.indices.contains(target) else { return }
        let moved = reorderable.remove(at: index)
        reorderable.insert(moved, at: target)
        persistListOrder(reorderable)
    }

    /// 长按拖动：将列表移动到目标列表所在位置。
    func reorderList(movingId: String, targetId: String) {
        guard movingId != targetId else { return }
        var reorderable = lists.filter {
            !$0.isDefault && $0.groupId == nil && isSidebarItemVisible(SidebarVisibility.list($0.id))
        }
        guard let from = reorderable.firstIndex(where: { $0.id == movingId }),
              let to = reorderable.firstIndex(where: { $0.id == targetId }) else { return }
        let moved = reorderable.remove(at: from)
        reorderable.insert(moved, at: min(to, reorderable.count))
        persistListOrder(reorderable)
    }

    private func persistListOrder(_ reorderable: [TaskList]) {
        guard let env else { return }
        let defaultList = lists.first { $0.isDefault }
        let groupedVisible = lists.filter {
            !$0.isDefault && $0.groupId != nil && isSidebarItemVisible(SidebarVisibility.list($0.id))
        }
        let hidden = lists.filter { !$0.isDefault && !isSidebarItemVisible(SidebarVisibility.list($0.id)) }
        var ordered: [TaskList] = []
        if let defaultList { ordered.append(defaultList) }
        ordered.append(contentsOf: reorderable)
        ordered.append(contentsOf: groupedVisible)
        ordered.append(contentsOf: hidden)
        do {
            var previous: String?
            for var list in ordered {
                let position = FractionalPosition.between(previous, nil)
                list.position = position
                try env.lists.update(list)
                previous = position
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func isSidebarItemVisible(_ token: String) -> Bool {
        !hiddenSidebarItems.contains(token)
    }

    func setSidebarItemVisible(_ token: String, _ visible: Bool) {
        if visible {
            hiddenSidebarItems.remove(token)
        } else {
            hiddenSidebarItems.insert(token)
        }
        try? env?.settings.setString(hiddenSidebarItems.sorted().joined(separator: ","),
                                     for: SettingsKey.hiddenSidebarItems)
        if !visible && selectionMatches(token) {
            selection = .myDay
            checkedIds.removeAll()
            reload()
        }
    }

    private func selectionMatches(_ token: String) -> Bool {
        switch (token, selection) {
        case (SidebarVisibility.myDay, .myDay),
             (SidebarVisibility.important, .important),
             (SidebarVisibility.planned, .planned),
             (SidebarVisibility.all, .all),
             (SidebarVisibility.completed, .completed):
            return true
        case let (token, .list(id)) where token == SidebarVisibility.list(id):
            return true
        default:
            return false
        }
    }

    func updateAppearance(_ value: String) {
        appearance = value
        try? env?.settings.setString(value, for: SettingsKey.appearance)
    }

    func setMyDayThemeColor(_ value: String) {
        myDayThemeColor = value
        try? env?.settings.setString(value, for: SettingsKey.myDayThemeColor)
        reloadWidgets()
    }

    // MARK: 任务

    func addTask(title: String) {
        guard let env else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let targetList: TaskList
            if case .list(let id) = selection, let found = try env.lists.find(id: id) {
                targetList = found
            } else {
                targetList = try env.lists.defaultList() ?? env.lists.ensureDefaultList()
            }
            let addToMyDay = selection == .myDay
            let descending = targetList.sortDirection == .desc
            let existing = try env.tasks.incompleteTasks(inList: targetList.id)
            var created: [TaskItem] = []
            for line in trimmed.split(whereSeparator: \.isNewline).map(String.init) where !line.isEmpty {
                var task = try env.tasks.create(title: String(line.prefix(300)), listId: targetList.id)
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

    func toggleImportant(taskId: String) {
        guard let env, var task = try? env.tasks.find(id: taskId) else { return }
        task.importance = task.importance == 0 ? 1 : 0
        do {
            try env.tasks.update(task)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func updateTaskTitle(taskId: String, title: String) {
        guard let env, var task = try? env.tasks.find(id: taskId) else { return }
        let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !trimmed.isEmpty else { return }
        task.title = trimmed
        do { try env.tasks.update(task); reload() }
        catch { errorMessage = error.localizedDescription }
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
            undo = IOSUndoState(taskIds: ids, label: label, deletedAt: now)
            checkedIds.subtract(ids)
            if let detailTaskId, ids.contains(detailTaskId) {
                closeTask()
            }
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
        } catch { errorMessage = error.localizedDescription }
    }

    func moveTasks(fromOffsets: IndexSet, toOffset: Int) {
        guard canReorderTasks else { return }
        var ids = tasks.map(\.id)
        let moving = fromOffsets.sorted().map { ids[$0] }
        fromOffsets.sorted(by: >).forEach { ids.remove(at: $0) }
        let removedBefore = fromOffsets.filter { $0 < toOffset }.count
        ids.insert(contentsOf: moving, at: toOffset - removedBefore)
        applyCurrentTaskOrder(ids: ids)
    }

    /// 长按拖动：将任务移动到目标任务所在位置。
    func reorderTasks(movingId: String, targetId: String) {
        guard canReorderTasks, movingId != targetId else { return }
        var ids = tasks.map(\.id)
        guard let from = ids.firstIndex(of: movingId),
              let to = ids.firstIndex(of: targetId) else { return }
        let moved = ids.remove(at: from)
        ids.insert(moved, at: min(to, ids.count))
        applyCurrentTaskOrder(ids: ids)
    }

    var canReorderTasks: Bool {
        guard !searched else { return false }
        switch selection {
        case .myDay:
            return true
        case .list:
            return selectedList?.sortOrder == .position
        default:
            return false
        }
    }

    private func applyCurrentTaskOrder(ids: [String]) {
        if selection == .myDay {
            applyMyDayOrder(ids: ids)
        } else {
            applyTaskOrder(ids: ids)
        }
    }

    private func applyMyDayOrder(ids: [String]) {
        guard let env else { return }
        do {
            try env.tasks.reorderMyDay(day: DateCodec.day(Date()), ids: ids)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func applyTaskOrder(ids: [String]) {
        guard let env else { return }
        do {
            let descending = selectedList?.sortDirection == .desc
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

    // MARK: 多选

    func toggleChecked(taskId: String) {
        if checkedIds.contains(taskId) {
            checkedIds.remove(taskId)
        } else {
            checkedIds.insert(taskId)
        }
    }

    func clearChecked() {
        checkedIds.removeAll()
    }

    // MARK: 步骤

    func addStep(title: String) {
        guard let env, let taskId = detailTaskId else { return }
        let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !trimmed.isEmpty else { return }
        do { _ = try env.steps.add(title: trimmed, to: taskId); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func toggleStep(id: String, completed: Bool) {
        guard let env else { return }
        do { try env.steps.setCompleted(id: id, completed: completed); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func renameStep(id: String, title: String) {
        guard let env else { return }
        let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !trimmed.isEmpty else { return }
        do { try env.steps.rename(id: id, title: trimmed); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func deleteStep(id: String) {
        guard let env else { return }
        do { try env.steps.delete(id: id); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    /// 长按拖动：将步骤移动到目标步骤所在位置。
    func reorderStep(movingId: String, targetId: String) {
        guard let env, let taskId = detailTaskId, movingId != targetId else { return }
        var ids = steps.map(\.id)
        guard let from = ids.firstIndex(of: movingId),
              let to = ids.firstIndex(of: targetId) else { return }
        let moved = ids.remove(at: from)
        ids.insert(moved, at: min(to, ids.count))
        do {
            try env.steps.reorder(taskId: taskId, ids: ids)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: 附件

    func addAttachmentFiles(_ urls: [URL]) {
        guard let env, let taskId = detailTaskId else { return }
        do {
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let id = UUID().uuidString
                let info = try env.store.storeFile(from: url, attachmentId: id)
                try env.attachments.insert(Attachment(
                    id: id, taskId: taskId, kind: info.kind, displayName: info.displayName,
                    storedPath: info.storedPath, webLink: nil, mime: info.mime, size: info.size,
                    createdAt: Date(), deletedAt: nil))
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func addAttachmentImageData(_ data: Data, name: String) {
        guard let env, let taskId = detailTaskId else { return }
        let id = UUID().uuidString
        let fileName = name.isEmpty ? "图片-\(id.prefix(8)).png" : name
        do {
            let info = try env.store.storeImageData(data, name: fileName, attachmentId: id)
            try env.attachments.insert(Attachment(
                id: id, taskId: taskId, kind: .image, displayName: info.displayName,
                storedPath: info.storedPath, webLink: nil, mime: info.mime, size: info.size,
                createdAt: Date(), deletedAt: nil))
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func addLinkAttachment(urlText: String, name: String) {
        guard let env, let taskId = detailTaskId else { return }
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else {
            errorMessage = "链接格式无效"
            return
        }
        let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try env.attachments.insert(Attachment(
                id: UUID().uuidString, taskId: taskId, kind: .link,
                displayName: display.isEmpty ? trimmed : display, storedPath: "",
                webLink: trimmed, mime: nil, size: nil, createdAt: Date(), deletedAt: nil))
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func removeAttachment(id: String) {
        guard let env else { return }
        do { try env.attachments.delete(id: id); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func attachmentURL(_ item: Attachment) -> URL? {
        guard let env, !item.storedPath.isEmpty else { return nil }
        return env.store.absoluteURL(forStoredPath: item.storedPath)
    }

    // MARK: 通知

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

    private var rescheduleTask: Task<Void, Never>?
    private var rescheduleAgain = false

    /// Coalesces concurrent reschedule requests into one serial chain, so a
    /// stale request can never re-add a deleted task's notification after a
    /// newer reschedule removed it.
    func scheduleReschedule() {
        if rescheduleTask != nil {
            rescheduleAgain = true
            return
        }
        rescheduleTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                self.rescheduleAgain = false
                await self.rescheduleNotifications()
            } while self.rescheduleAgain
            self.rescheduleTask = nil
        }
    }

    func rescheduleNotifications() async {
        guard let env else { return }
        guard let all = try? env.tasks.allActiveTasks() else { return }
        if all.contains(where: { $0.reminderAt != nil }) {
            let status = await NotificationService.shared.authorizationStatus()
            if status == .notDetermined {
                _ = await NotificationService.shared.requestAuthorization()
            }
        }
        let freshLists = (try? env.lists.all()) ?? lists
        let names = Dictionary(freshLists.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        await NotificationService.shared.reschedule(tasks: all, listNames: names)
    }

    func notificationAuthorizationText() async -> String {
        let status = await NotificationService.shared.authorizationStatus()
        switch status {
        case .authorized, .provisional: return "已授权"
        case .denied: return "已拒绝（请在系统设置 → 通知中开启 Todo）"
        case .notDetermined: return "未授权"
        @unknown default: return "未知"
        }
    }

    func requestNotificationAuthorization() async -> Bool {
        await NotificationService.shared.requestAuthorization()
    }

    func sendTestNotification() {
        Task {
            guard await NotificationService.shared.requestAuthorization() else { return }
            await NotificationService.shared.sendTestNotification()
        }
    }

    nonisolated static func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }
}
