import Foundation
import TodoCore

struct IOSBackupManifest: Codable {
    let formatVersion: Int
    let app: String
    let exportedAt: String
}

struct IOSBackupGroup: Codable {
    let id: String
    let name: String
    let position: String
    let collapsed: Bool
    let createdAt: String
    let updatedAt: String
}

struct IOSBackupList: Codable {
    let id: String
    let name: String
    let icon: String
    let themeColor: String
    let themeBackground: String
    let position: String
    let sortOrder: String
    let sortDirection: String
    let showCompleted: Bool
    let isDefault: Bool
    let groupId: String?
    let createdAt: String
    let updatedAt: String
}

struct IOSBackupTask: Codable {
    let id: String
    let listId: String
    let title: String
    let notes: String
    let completedAt: String?
    let dueDate: String?
    let importance: Int
    let reminderAt: String?
    let recurrenceType: String
    let recurrenceInterval: Int
    let recurrenceIntervalType: String
    let recurrenceDaysOfWeek: String
    let myDayDate: String?
    let myDayPosition: String?
    let position: String
    let source: String
    let createdAt: String
    let updatedAt: String
}

struct IOSBackupStep: Codable {
    let id: String
    let taskId: String
    let title: String
    let completed: Bool
    let position: String
    let createdAt: String
}

struct IOSBackupAttachment: Codable {
    let id: String
    let taskId: String
    let kind: String
    let displayName: String
    let storedPath: String
    let webLink: String?
    let mime: String?
    let size: Int64?
    let createdAt: String
    let dataBase64: String?
}

struct IOSBackupFile: Codable {
    let manifest: IOSBackupManifest
    let hiddenSidebarItems: [String]
    let appearance: String
    let groups: [IOSBackupGroup]
    let lists: [IOSBackupList]
    let tasks: [IOSBackupTask]
    let steps: [IOSBackupStep]
    let attachments: [IOSBackupAttachment]
}

enum IOSBackupError: Error, LocalizedError {
    case notReady
    case invalidFile
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .notReady: return "数据尚未加载完成"
        case .invalidFile: return "文件不是有效的 Todo 备份"
        case .unsupportedVersion(let v): return "备份版本 \(v) 高于当前程序支持"
        }
    }
}

enum IOSBackupService {
    static let formatVersion = 1

    static func exportData(env: IOSEnvironment, hiddenSidebarItems: Set<String>, appearance: String) throws -> Data {
        let lists = try env.lists.all().map { list in
            IOSBackupList(id: list.id, name: list.name, icon: list.icon,
                          themeColor: list.themeColor, themeBackground: list.themeBackground,
                          position: list.position, sortOrder: list.sortOrder.rawValue,
                          sortDirection: list.sortDirection.rawValue, showCompleted: list.showCompleted,
                          isDefault: list.isDefault, groupId: list.groupId,
                          createdAt: DateCodec.stamp(list.createdAt),
                          updatedAt: DateCodec.stamp(list.updatedAt))
        }
        let groups = try env.lists.groups().map { group in
            IOSBackupGroup(id: group.id, name: group.name, position: group.position,
                           collapsed: group.collapsed, createdAt: DateCodec.stamp(group.createdAt),
                           updatedAt: DateCodec.stamp(group.updatedAt))
        }
        let tasks = try env.tasks.allActiveTasks().map { task in
            IOSBackupTask(id: task.id, listId: task.listId, title: task.title, notes: task.notes,
                          completedAt: task.completedAt.map(DateCodec.stamp),
                          dueDate: task.dueDate.map(DateCodec.day),
                          importance: task.importance,
                          reminderAt: task.reminderAt.map(DateCodec.stamp),
                          recurrenceType: task.recurrence.type.rawValue,
                          recurrenceInterval: task.recurrence.interval,
                          recurrenceIntervalType: task.recurrence.intervalType,
                          recurrenceDaysOfWeek: task.recurrence.daysOfWeek.map(String.init).joined(separator: ","),
                          myDayDate: task.myDayDate, myDayPosition: task.myDayPosition,
                          position: task.position, source: task.source,
                          createdAt: DateCodec.stamp(task.createdAt),
                          updatedAt: DateCodec.stamp(task.updatedAt))
        }
        var steps: [IOSBackupStep] = []
        var attachments: [IOSBackupAttachment] = []
        for task in tasks {
            for step in try env.steps.steps(for: task.id) {
                steps.append(IOSBackupStep(id: step.id, taskId: step.taskId, title: step.title,
                                           completed: step.completed, position: step.position,
                                           createdAt: DateCodec.stamp(step.createdAt)))
            }
            for item in try env.attachments.attachments(for: task.id) {
                var encoded: String?
                if !item.storedPath.isEmpty,
                   let url = env.store.absoluteURL(forStoredPath: item.storedPath),
                   let data = try? Data(contentsOf: url) {
                    encoded = data.base64EncodedString()
                }
                attachments.append(IOSBackupAttachment(
                    id: item.id, taskId: item.taskId, kind: item.kind.rawValue,
                    displayName: item.displayName, storedPath: item.storedPath,
                    webLink: item.webLink, mime: item.mime, size: item.size,
                    createdAt: DateCodec.stamp(item.createdAt), dataBase64: encoded))
            }
        }
        let file = IOSBackupFile(
            manifest: IOSBackupManifest(formatVersion: formatVersion, app: "Todo",
                                        exportedAt: DateCodec.stamp(Date())),
            hiddenSidebarItems: hiddenSidebarItems.sorted(),
            appearance: appearance,
            groups: groups,
            lists: lists,
            tasks: tasks,
            steps: steps,
            attachments: attachments)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    static func readFile(from data: Data) throws -> IOSBackupFile {
        guard let file = try? JSONDecoder().decode(IOSBackupFile.self, from: data) else {
            throw IOSBackupError.invalidFile
        }
        guard file.manifest.formatVersion <= formatVersion else {
            throw IOSBackupError.unsupportedVersion(file.manifest.formatVersion)
        }
        guard !file.lists.isEmpty else { throw IOSBackupError.invalidFile }
        return file
    }

    static func restore(file: IOSBackupFile, env: IOSEnvironment, dataDir: URL) throws {
        let fm = FileManager.default
        let attachmentsDir = dataDir.appendingPathComponent("attachments", isDirectory: true)
        try? fm.removeItem(at: attachmentsDir)
        try fm.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)

        try env.db.transaction {
            for table in ["task_tags", "tags", "steps", "attachments", "tasks", "lists", "list_groups"] {
                try env.db.execute("DELETE FROM \(table);")
            }
            for group in file.groups {
                try env.db.execute("""
                    INSERT INTO list_groups(id, name, position, collapsed, created_at, updated_at, deleted_at)
                    VALUES(?,?,?,?,?,?,NULL);
                    """, [group.id, group.name, group.position, group.collapsed ? 1 : 0,
                          group.createdAt, group.updatedAt])
            }
            for list in file.lists {
                try env.db.execute("""
                    INSERT INTO lists(id, name, icon, theme_color, theme_background, position, sort_order,
                    sort_direction, show_completed, is_default, group_id, created_at, updated_at, deleted_at)
                    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,NULL);
                    """, [list.id, list.name, list.icon, list.themeColor, list.themeBackground,
                          list.position, list.sortOrder, list.sortDirection, list.showCompleted ? 1 : 0,
                          list.isDefault ? 1 : 0, list.groupId, list.createdAt, list.updatedAt])
            }
            for item in file.tasks {
                let days = item.recurrenceDaysOfWeek.split(separator: ",").compactMap { Int($0) }
                let task = TaskItem(
                    id: item.id, listId: item.listId, title: item.title, notes: item.notes,
                    completedAt: DateCodec.date(fromStamp: item.completedAt),
                    dueDate: DateCodec.date(fromDay: item.dueDate),
                    importance: item.importance,
                    reminderAt: DateCodec.date(fromStamp: item.reminderAt),
                    recurrence: Recurrence(type: RecurrenceType(rawValue: item.recurrenceType) ?? .none,
                                           interval: max(1, item.recurrenceInterval),
                                           intervalType: item.recurrenceIntervalType,
                                           daysOfWeek: days),
                    myDayDate: item.myDayDate, myDayPosition: item.myDayPosition,
                    position: item.position, source: item.source,
                    createdAt: DateCodec.date(fromStamp: item.createdAt) ?? Date(),
                    updatedAt: DateCodec.date(fromStamp: item.updatedAt) ?? Date(),
                    deletedAt: nil)
                try env.tasks.insert(task)
            }
            for step in file.steps {
                try env.db.execute("""
                    INSERT INTO steps(id, task_id, title, completed, position, created_at, deleted_at)
                    VALUES(?,?,?,?,?,?,NULL);
                    """, [step.id, step.taskId, step.title, step.completed ? 1 : 0,
                          step.position, step.createdAt])
            }
            for item in file.attachments {
                var storedPath = item.storedPath
                if let encoded = item.dataBase64, let data = Data(base64Encoded: encoded) {
                    let info = try env.store.storeImageData(
                        data, name: item.displayName.isEmpty ? "附件" : item.displayName,
                        attachmentId: item.id)
                    storedPath = info.storedPath
                }
                try env.attachments.insert(Attachment(
                    id: item.id, taskId: item.taskId,
                    kind: AttachmentKind(rawValue: item.kind) ?? .file,
                    displayName: item.displayName, storedPath: storedPath,
                    webLink: item.webLink, mime: item.mime, size: item.size,
                    createdAt: DateCodec.date(fromStamp: item.createdAt) ?? Date(),
                    deletedAt: nil))
            }
            try env.settings.setString(file.hiddenSidebarItems.sorted().joined(separator: ","),
                                       for: SettingsKey.hiddenSidebarItems)
            try env.settings.setString(file.appearance, for: SettingsKey.appearance)
        }
    }
}

extension IOSAppModel {
    func exportBackupData() throws -> Data {
        guard let env else { throw IOSBackupError.notReady }
        return try IOSBackupService.exportData(env: env, hiddenSidebarItems: hiddenSidebarItems,
                                               appearance: appearance)
    }

    /// 还原前先把当前数据写入 backups/pre-restore-*.json，规则与 macOS 端 pre-restore 快照一致。
    func restoreBackup(from data: Data) throws {
        guard let env else { throw IOSBackupError.notReady }
        let file = try IOSBackupService.readFile(from: data)
        if let current = try? exportBackupData() {
            let fm = FileManager.default
            try? fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
            let url = backupsDir.appendingPathComponent(
                "pre-restore-\(Self.fileStamp(Date())).json")
            try? current.write(to: url)
        }
        try IOSBackupService.restore(file: file, env: env, dataDir: dataDir)
        appearance = (try? env.settings.string(for: SettingsKey.appearance)) ?? "system"
        if let raw = try? env.settings.string(for: SettingsKey.hiddenSidebarItems) {
            hiddenSidebarItems = Set(raw.split(separator: ",").map(String.init))
        } else {
            hiddenSidebarItems = SidebarVisibility.defaultHidden
        }
        selection = .myDay
        searchText = ""
        tagFilter = nil
        checkedIds.removeAll()
        closeTask()
        undo = nil
        myDaySyncedDay = nil
        reload()
        Task { await rescheduleNotifications() }
    }
}
