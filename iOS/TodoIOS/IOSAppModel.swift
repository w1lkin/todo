import Foundation
import Observation
import TodoCore

enum IOSSelection: Hashable {
    case myDay
    case list(String)
}

struct IOSEnvironment {
    let db: SQLiteDB
    let lists: ListRepository
    let tasks: TaskRepository
    let steps: StepRepository
    let attachments: AttachmentRepository
    let store: AttachmentStore
}

@MainActor
@Observable
final class IOSAppModel {
    let dataDir: URL
    var env: IOSEnvironment?
    var lists: [TaskList] = []
    var selection: IOSSelection = .myDay
    var tasks: [TaskItem] = []
    var completedTasks: [TaskItem] = []
    var counts: [String: Int] = [:]
    var searchText = ""
    var errorMessage: String?
    var isLoaded = false

    init(dataDir: URL? = nil) {
        let defaultDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Todo", isDirectory: true)
        self.dataDir = dataDir ?? defaultDir
    }

    var selectedList: TaskList? {
        guard case .list(let id) = selection else { return nil }
        return lists.first { $0.id == id }
    }

    var title: String {
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "搜索" }
        switch selection {
        case .myDay: return "我的一天"
        case .list(let id): return lists.first { $0.id == id }?.name ?? "列表"
        }
    }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func start() async {
        guard env == nil else { return }
        do {
            try openEnvironment()
            isLoaded = true
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openEnvironment() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dataDir.appendingPathComponent("attachments", isDirectory: true),
                               withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        let environment = IOSEnvironment(
            db: db,
            lists: ListRepository(db: db),
            tasks: TaskRepository(db: db),
            steps: StepRepository(db: db),
            attachments: AttachmentRepository(db: db),
            store: AttachmentStore(dataDir: dataDir)
        )
        env = environment
        _ = try environment.lists.ensureDefaultList()
        lists = try environment.lists.all()
    }

    func reload() {
        guard let env else { return }
        do {
            lists = try env.lists.all()
            counts = try env.tasks.incompleteCounts()
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                tasks = try env.tasks.search(query: query)
                completedTasks = []
                return
            }
            switch selection {
            case .myDay:
                let day = DateCodec.day(Date())
                tasks = try env.tasks.myDayTasks(day: day)
                completedTasks = try env.tasks.myDayCompleted(day: day)
            case .list(let id):
                guard let list = lists.first(where: { $0.id == id }) else {
                    selection = lists.first.map { .list($0.id) } ?? .myDay
                    reload()
                    return
                }
                tasks = try env.tasks.sortedIncompleteTasks(inList: list)
                completedTasks = list.showCompleted ? try env.tasks.completedTasks(inList: id) : []
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func select(_ newSelection: IOSSelection) {
        selection = newSelection
        searchText = ""
        reload()
    }

    func createList(name: String) {
        guard let env else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let list = try env.lists.create(name: trimmed)
            selection = .list(list.id)
            searchText = ""
            isLoaded = true
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteList(id: String, deleteTasks: Bool) {
        guard let env else { return }
        do {
            try env.lists.delete(id: id, deleteTasks: deleteTasks)
            if selection == .list(id) { selection = .myDay }
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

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
                var task = try env.tasks.create(title: line, listId: targetList.id)
                if addToMyDay {
                    try env.tasks.setMyDay(id: task.id, day: DateCodec.day(Date()))
                    task = try env.tasks.find(id: task.id) ?? task
                }
                created.append(task)
            }
            var anchor = descending ? existing.last?.position : existing.first?.position
            for var task in created.reversed() {
                let position = descending
                    ? FractionalPosition.between(anchor, nil)
                    : FractionalPosition.between(nil, anchor)
                task.position = position
                try env.tasks.update(task)
                anchor = position
            }
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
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
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleImportant(taskId: String) {
        guard let env, var task = try? env.tasks.find(id: taskId) else { return }
        task.importance = task.importance == 0 ? 1 : 0
        do {
            try env.tasks.update(task)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleMyDay(taskId: String) {
        guard let env, let task = try? env.tasks.find(id: taskId) else { return }
        let today = DateCodec.day(Date())
        let target: String? = task.myDayDate == today ? nil : today
        do {
            try env.tasks.setMyDay(id: taskId, day: target)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteTask(taskId: String) {
        guard let env else { return }
        do {
            try env.tasks.delete(id: taskId)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func task(id: String) -> TaskItem? {
        try? env?.tasks.find(id: id)
    }

    func updateTask(_ task: TaskItem) {
        guard let env else { return }
        do {
            try env.tasks.update(task)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func steps(for taskId: String) -> [Step] {
        (try? env?.steps.steps(for: taskId)) ?? []
    }

    func addStep(taskId: String, title: String) {
        guard let env else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try env.steps.add(title: trimmed, to: taskId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleStep(id: String, completed: Bool) {
        guard let env else { return }
        do {
            try env.steps.setCompleted(id: id, completed: completed)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteStep(id: String) {
        guard let env else { return }
        do {
            try env.steps.delete(id: id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
