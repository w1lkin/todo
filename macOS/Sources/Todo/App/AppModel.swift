import TodoCore
import Foundation
import AppKit
import Observation

enum SidebarSelection: Hashable {
    case myDay, important, planned, all, completed
    case list(String)
}

struct UndoState: Equatable {
    let taskIds: [String]
    let label: String
    let deletedAt: Date
}

struct TaskMeta: Equatable {
    var stepsTotal: Int = 0
    var stepsDone: Int = 0
    var attachmentCount: Int = 0
}

struct AppEnvironment {
    let db: SQLiteDB
    let lists: ListRepository
    let tasks: TaskRepository
    let steps: StepRepository
    let attachments: AttachmentRepository
    let store: AttachmentStore
    let backup: BackupService
    let settings: SettingsRepository
}

@MainActor
@Observable
final class AppModel {
    let dataDir: URL
    let notificationsEnabled: Bool
    var env: AppEnvironment?

    var lists: [TaskList] = []
    var groups: [ListGroup] = []
    var listCounts: [String: Int] = [:]
    var hiddenSidebarItems: Set<String> = SidebarVisibility.defaultHidden
    var selection: SidebarSelection = .myDay
    var tasks: [TaskItem] = []
    var completedTasks: [TaskItem] = []
    var suggestions: [TaskItem] = []
    var plannedGroups: [PlannedGroup] = []
    var searchResults: [TaskItem] = []
    var allTags: [String] = []
    var searchText: String = ""
    var tagFilter: String?
    var searched: Bool = false
    var selectedTaskId: String?
    var checkedIds: Set<String> = []
    var detailTask: TaskItem?
    var steps: [Step] = []
    var attachments: [Attachment] = []
    var taskMeta: [String: TaskMeta] = [:]
    var undo: UndoState?
    var errorMessage: String?
    var importReport: ImportReport?
    var importProgress: ImportProgress?
    var appearance: String = "system"
    var myDayThemeColor: String = "blue"
    var hideMyDayCompleted: Bool = false
    var showDetail: Bool = true
    private var myDaySyncedDay: String?

    init(dataDir: URL? = nil, notificationsEnabled: Bool = true) {
        let defaultDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Todo", isDirectory: true)
        self.dataDir = dataDir ?? defaultDir
        self.notificationsEnabled = notificationsEnabled
    }

    var attachmentsDir: URL { dataDir.appendingPathComponent("attachments", isDirectory: true) }
    var backupsDir: URL { dataDir.appendingPathComponent("backups", isDirectory: true) }

    func start() async {
        guard env == nil else { return }
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
            try openEnvironment()
            try cleanupOldData()
            reload()
            registerNotificationHandler()
            await rescheduleNotifications()
            await autoBackupIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openEnvironment() throws {
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        let environment = AppEnvironment(
            db: db,
            lists: ListRepository(db: db),
            tasks: TaskRepository(db: db),
            steps: StepRepository(db: db),
            attachments: AttachmentRepository(db: db),
            store: AttachmentStore(dataDir: dataDir),
            backup: BackupService(dataDir: dataDir),
            settings: SettingsRepository(db: db))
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

    func select(_ newSelection: SidebarSelection) {
        selection = newSelection
        selectedTaskId = nil
        checkedIds.removeAll()
        reload()
    }

    func clearSearch() {
        searchText = ""
        tagFilter = nil
        reload()
    }

    private func syncDueTodayIntoMyDayIfNeeded(_ env: AppEnvironment) {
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
                        selection = lists.first.map { .list($0.id) } ?? .myDay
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
            if let id = selectedTaskId,
               !(tasks + completedTasks + suggestions + plannedGroups.flatMap(\.tasks) + searchResults).contains(where: { $0.id == id }) {
                selectedTaskId = nil
            }
            loadMeta()
            loadDetail()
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
        var meta: [String: TaskMeta] = [:]
        for id in ids {
            let allSteps = (try? env.steps.steps(for: id)) ?? []
            let attachCount = ((try? env.attachments.attachments(for: id)) ?? []).count
            meta[id] = TaskMeta(stepsTotal: allSteps.count, stepsDone: allSteps.filter(\.completed).count, attachmentCount: attachCount)
        }
        taskMeta = meta
    }

    func loadDetail() {
        guard let env, let id = selectedTaskId, let task = try? env.tasks.find(id: id) else {
            detailTask = nil
            steps = []
            attachments = []
            return
        }
        detailTask = task
        steps = (try? env.steps.steps(for: id)) ?? []
        attachments = (try? env.attachments.attachments(for: id)) ?? []
    }

    func createList(name: String) {
        guard let env else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let list = try env.lists.create(name: trimmed)
            selection = .list(list.id)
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
        let oldName = list.name
        mutate(&list)
        list.isDefault = wasDefault || list.isDefault
        do {
            try env.lists.update(list)
            reload()
            if list.name != oldName { scheduleReschedule() }
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteList(id: String, deleteTasks: Bool) {
        guard let env else { return }
        do {
            try env.lists.delete(id: id, deleteTasks: deleteTasks)
            if case .list(let current) = selection, current == id {
                selection = .myDay
            }
            selectedTaskId = nil
            reload()
            scheduleReschedule()
        } catch { errorMessage = error.localizedDescription }
    }

    func moveList(fromOffsets: IndexSet, toOffset: Int) {
        guard let env else { return }
        let defaultList = lists.first { $0.isDefault }
        var reorderable = lists.filter {
            !$0.isDefault && $0.groupId == nil && isSidebarItemVisible(SidebarVisibility.list($0.id))
        }
        let moving = fromOffsets.sorted().compactMap { reorderable.indices.contains($0) ? reorderable[$0] : nil }
        fromOffsets.sorted(by: >).forEach { if reorderable.indices.contains($0) { reorderable.remove(at: $0) } }
        let removedBefore = fromOffsets.filter { $0 < toOffset }.count
        let insertIndex = min(max(toOffset - removedBefore, 0), reorderable.count)
        reorderable.insert(contentsOf: moving, at: insertIndex)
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

    /// 长按拖动：将列表移动到目标列表所在位置。
    func reorderList(movingId: String, targetId: String) {
        guard movingId != targetId else { return }
        let reorderable = lists.filter {
            !$0.isDefault && $0.groupId == nil && isSidebarItemVisible(SidebarVisibility.list($0.id))
        }
        guard let from = reorderable.firstIndex(where: { $0.id == movingId }),
              let to = reorderable.firstIndex(where: { $0.id == targetId }) else { return }
        moveList(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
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
            selectedTaskId = nil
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
    }

    func sendTestNotification() {
        Task {
            guard await NotificationService.shared.requestAuthorization() else { return }
            await NotificationService.shared.sendTestNotification()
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
        guard notificationsEnabled, let env else { return }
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

    func autoBackupIfNeeded() async {
        guard let env else { return }
        do {
            if let last = try env.settings.date(for: SettingsKey.lastBackupAt),
               Date().timeIntervalSince(last) < 7 * 86400 { return }
            let url = backupsDir.appendingPathComponent("auto-\(Self.fileStamp(Date())).zip")
            _ = try env.backup.backup(to: url, db: env.db)
            try env.settings.setDate(Date(), for: SettingsKey.lastBackupAt)
            pruneBackups(keep: 5)
        } catch { errorMessage = error.localizedDescription }
    }

    func backupNow(to url: URL) {
        guard let env else { return }
        do {
            _ = try env.backup.backup(to: url, db: env.db)
            try env.settings.setDate(Date(), for: SettingsKey.lastBackupAt)
        } catch { errorMessage = error.localizedDescription }
    }

    private func pruneBackups(keep: Int) {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: backupsDir, includingPropertiesForKeys: nil) else { return }
        let zips = urls.filter { $0.pathExtension.lowercased() == "zip" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for url in zips.dropFirst(keep) { try? FileManager.default.removeItem(at: url) }
    }

    func runLegacyImport(database: URL, attachments: URL?) {
        guard let env, importProgress == nil else { return }
        let now = Date()
        let backup = env.backup
        let db = env.db
        let backupsDir = self.backupsDir
        let dataDir = self.dataDir
        importProgress = ImportProgress(message: "正在备份当前数据…", fraction: 0.01)
        errorMessage = nil
        Task {
            let onProgress: (ImportProgress) -> Void = { [weak self] progress in
                Task { @MainActor [weak self] in
                    guard let self, let current = self.importProgress,
                          progress.fraction >= current.fraction else { return }
                    self.importProgress = progress
                }
            }
            let result: Result<ImportReport, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    _ = try backup.backup(
                        to: backupsDir.appendingPathComponent("pre-import-\(AppModel.fileStamp(now)).zip"),
                        db: db)
                    let report = try LegacyImporter(db: db, dataDir: dataDir)
                        .importLegacy(databasePath: database, attachmentsPath: attachments,
                                      now: now, progress: onProgress)
                    return .success(report)
                } catch {
                    return .failure(error)
                }
            }.value
            switch result {
            case .success(let report):
                try? env.settings.setString(DateCodec.stamp(Date()), for: SettingsKey.legacyImportDone)
                importReport = report
                selection = .myDay
                selectedTaskId = nil
                undo = nil
                importProgress = nil
                myDaySyncedDay = nil
                reload()
                scheduleReschedule()
            case .failure(let error):
                importProgress = nil
                errorMessage = error.localizedDescription
            }
        }
    }

    func restoreNow(from url: URL) async {
        do {
            let manifest = try BackupService.readManifest(from: url)
            guard manifest.formatVersion <= BackupService.formatVersion else {
                throw BackupError.manifestTooNew(manifest.formatVersion)
            }
            if let env {
                _ = try? env.backup.backup(to: backupsDir.appendingPathComponent("pre-restore-\(Self.fileStamp(Date())).zip"), db: env.db)
            }
            env = nil
            _ = try BackupService(dataDir: dataDir).restore(from: url)
            try openEnvironment()
            selection = .myDay
            selectedTaskId = nil
            undo = nil
            reload()
            scheduleReschedule()
        } catch {
            errorMessage = error.localizedDescription
            if env == nil {
                try? openEnvironment()
                reload()
            }
        }
    }

    func openDataDir() {
        NSWorkspace.shared.open(dataDir)
    }

    nonisolated static func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }
}
