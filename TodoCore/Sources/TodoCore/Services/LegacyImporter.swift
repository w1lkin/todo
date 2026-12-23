import Foundation

public struct ImportReport: Equatable {
    public var lists: Int
    public var tasks: Int
    public var steps: Int
    public var attachments: Int
    public var linksOnly: Int
    public var missingLocalFiles: [String]

    public init(lists: Int = 0, tasks: Int = 0, steps: Int = 0, attachments: Int = 0,
                linksOnly: Int = 0, missingLocalFiles: [String] = []) {
        self.lists = lists
        self.tasks = tasks
        self.steps = steps
        self.attachments = attachments
        self.linksOnly = linksOnly
        self.missingLocalFiles = missingLocalFiles
    }
}

public struct ImportProgress: Equatable, Sendable {
    public let message: String
    public let fraction: Double

    public init(message: String, fraction: Double) {
        self.message = message
        self.fraction = fraction
    }
}

public final class LegacyImporter {
    private let db: SQLiteDB
    private let dataDir: URL

    public init(db: SQLiteDB, dataDir: URL) {
        self.db = db
        self.dataDir = dataDir
    }

    public static func defaultDatabaseURL() -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Group Containers/UBF8T346G9.com.microsoft.to-do-mac/AccountData/userdatabase.db")
    }

    public static func defaultAttachmentsURL() -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Group Containers/UBF8T346G9.com.microsoft.to-do-mac/Documents/attachments")
    }

    public func importLegacy(databasePath: URL, attachmentsPath: URL?, now: Date = Date(),
                      progress: ((ImportProgress) -> Void)? = nil) throws -> ImportReport {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("legacy-import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let copied = tmp.appendingPathComponent("userdatabase.db")
        try fm.copyItem(at: databasePath, to: copied)
        for suffix in ["-wal", "-shm"] {
            let side = URL(fileURLWithPath: databasePath.path + suffix)
            if fm.fileExists(atPath: side.path) {
                try? fm.copyItem(at: side, to: URL(fileURLWithPath: copied.path + suffix))
            }
        }

        var lastReported = -1.0
        func emit(_ fraction: Double, _ message: String, force: Bool = false) {
            let clamped = min(max(fraction, 0), 1)
            guard force || clamped - lastReported >= 0.004 else { return }
            lastReported = clamped
            progress?(ImportProgress(message: message, fraction: clamped))
        }

        emit(0.02, "正在读取旧数据…", force: true)
        let legacy = try SQLiteDB(path: copied.path)
        let folders = try legacy.query("SELECT * FROM task_folders WHERE deleted = 0 ORDER BY is_default DESC, position DESC;")
        let legacyTasks = try legacy.query("SELECT * FROM tasks WHERE deleted = 0;")
        let legacySteps = try legacy.query("SELECT * FROM steps WHERE deleted = 0;")
        let legacyLinks = try legacy.query("SELECT * FROM linked_entities WHERE deleted = 0;")

        // 先建立旧列表本地 ID → 新列表 ID 的映射，用于按列表分组任务
        var orderedFolderRows: [(row: [String: Any?], id: String)] = []
        var listIdsByFolder: [String: String] = [:]
        for row in folders {
            let folderLocal = row["local_id"] as? String ?? UUID().uuidString
            let newId = UUID().uuidString
            listIdsByFolder[folderLocal] = newId
            orderedFolderRows.append((row, newId))
        }
        let fallbackListId = orderedFolderRows.first?.id ?? UUID().uuidString
        if orderedFolderRows.isEmpty {
            listIdsByFolder[""] = fallbackListId
        }
        func resolvedListId(_ row: [String: Any?]) -> String {
            let folderLocal = row["task_folder_local_id"] as? String ?? ""
            return listIdsByFolder[folderLocal] ?? fallbackListId
        }

        // 任务按列表分组、旧 position 升序排列，重新生成新的分数排序位，保证导入后顺序一致
        let orderedTasks = legacyTasks.sorted { a, b in
            let la = resolvedListId(a)
            let lb = resolvedListId(b)
            if la != lb { return la < lb }
            let pa = a["position"] as? String ?? ""
            let pb = b["position"] as? String ?? ""
            if pa != pb { return pa < pb }
            let ca = a["created_datetime"] as? String ?? ""
            let cb = b["created_datetime"] as? String ?? ""
            return ca < cb
        }

        // 我的一天按日期分组，按旧 committed_order 升序重新生成 my_day_position
        let committedRows: [(localId: String, day: String, order: String)] = legacyTasks.compactMap { row in
            guard let localId = row["local_id"] as? String,
                  let committed = Self.parseLegacyDay(row["committed_date"] as? String) else { return nil }
            return (localId, DateCodec.day(committed), row["committed_order"] as? String ?? "")
        }.sorted { a, b in
            if a.day != b.day { return a.day < b.day }
            return a.order < b.order
        }
        var myDayPositions: [String: String] = [:]
        var lastMyDayPositionByDay: [String: String] = [:]
        for item in committedRows {
            let position = FractionalPosition.between(lastMyDayPositionByDay[item.day], nil)
            lastMyDayPositionByDay[item.day] = position
            myDayPositions[item.localId] = position
        }

        // 步骤按任务分组、旧 position 降序排列；微软 To Do 中旧步骤 position 更大，新步骤更小
        let orderedSteps = legacySteps.sorted { a, b in
            let ta = a["task_local_id"] as? String ?? ""
            let tb = b["task_local_id"] as? String ?? ""
            if ta != tb { return ta < tb }
            let pa = a["position"] as? String ?? ""
            let pb = b["position"] as? String ?? ""
            if pa != pb { return pa > pb }
            let ca = a["created_datetime"] as? String ?? ""
            let cb = b["created_datetime"] as? String ?? ""
            return ca < cb
        }

        emit(0.08, "正在准备导入…", force: true)

        // 附件先写入临时暂存目录，事务成功后再整体替换，避免失败时破坏现有附件
        let stagingDir = tmp.appendingPathComponent("staging", isDirectory: true)
        let stagingStore = AttachmentStore(dataDir: stagingDir)

        var report = ImportReport()
        try db.transaction {
            for table in ["task_tags", "tags", "attachments", "steps", "tasks", "lists"] {
                try db.execute("DELETE FROM \(table);")
            }

            var previousListPosition: String?
            for (index, item) in orderedFolderRows.enumerated() {
                let row = item.row
                let created = Self.parseLegacyTimestamp(row["created_datetime"] as? String) ?? now
                let updated = Self.parseLegacyTimestamp(row["last_modified_date_time"] as? String) ?? created
                let position = FractionalPosition.between(previousListPosition, nil)
                previousListPosition = position
                let parsedName = ListIcon.split(row["name"] as? String ?? "列表")
                let listName = parsedName.name.isEmpty ? "列表" : parsedName.name
                let listIcon = parsedName.icon.isEmpty ? ListIcon.defaultIcon : parsedName.icon
                try db.execute("""
                    INSERT INTO lists(id, name, icon, theme_color, theme_background, position, sort_order, sort_direction,
                    show_completed, is_default, created_at, updated_at, deleted_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,NULL);
                    """, [item.id, listName, listIcon,
                          row["theme_color"] as? String ?? "blue",
                          row["theme_background"] as? String ?? "mountain",
                          position,
                          Self.mapSortOrder(row["sorting_order"] as? String).rawValue,
                          (row["sorting_direction"] as? String)?.uppercased() == "ASCENDING" ? "asc" : "desc",
                          (row["show_completed_tasks"] as? Int ?? 1),
                          (row["is_default"] as? Int ?? 0),
                          DateCodec.stamp(created), DateCodec.stamp(updated)])
                report.lists += 1
                emit(0.10 + 0.08 * Double(index + 1) / Double(max(orderedFolderRows.count, 1)),
                     "正在导入列表 \(index + 1)/\(orderedFolderRows.count)")
            }
            if report.lists == 0 {
                let position = FractionalPosition.between(nil, nil)
                try db.execute("""
                    INSERT INTO lists(id, name, icon, theme_color, theme_background, position, sort_order, sort_direction,
                    show_completed, is_default, created_at, updated_at, deleted_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,NULL);
                    """, [fallbackListId, "任务", ListIcon.defaultIcon, "blue", "mountain", position,
                          "position", "asc", 1, 1, DateCodec.stamp(now), DateCodec.stamp(now)])
                report.lists = 1
                emit(0.18, "正在导入列表 1/1", force: true)
            }

            var taskIdsByLocal: [String: String] = [:]
            var taskKeysById: [String: [String]] = [:]
            var lastTaskPositionByList: [String: String] = [:]
            for (index, row) in orderedTasks.enumerated() {
                let localId = row["local_id"] as? String ?? UUID().uuidString
                let listId = resolvedListId(row)
                let taskId = UUID().uuidString
                taskIdsByLocal[localId] = taskId
                taskKeysById[taskId] = [localId, row["online_id"] as? String].compactMap { $0 }
                let title = row["subject"] as? String ?? ""
                let rawBody = row["body_content"] as? String ?? ""
                let bodyType = (row["body_content_type"] as? String ?? "Text").lowercased()
                let notes = bodyType == "html" ? HTMLConverter.plainText(fromHTML: rawBody) : rawBody
                // 微软旧库中重复任务的 NotStarted 记录可能残留上一次的 completed_datetime，
                // 必须以 status 判断是否完成，否则会被误判为已完成。
                let status = (row["status"] as? String ?? "").lowercased()
                let completed = status == "completed"
                    ? Self.parseLegacyTimestamp(row["completed_datetime"] as? String)
                    : nil
                let due = Self.parseLegacyDay(row["due_date"] as? String)
                let reminder = (row["is_reminder_on"] as? Int ?? 0) != 0
                    ? Self.parseLegacyTimestamp(row["reminder_datetime"] as? String) : nil
                let type = RecurrenceType(rawValue: (row["recurrence_type"] as? String ?? "none").lowercased()) ?? .none
                let recurrence = Recurrence(type: type,
                                            interval: row["recurrence_interval"] as? Int ?? 1,
                                            intervalType: row["recurrence_interval_type"] as? String ?? "",
                                            daysOfWeek: Self.parseDays(row["recurrence_days_of_week"] as? String))
                let myDay = Self.parseLegacyDay(row["committed_date"] as? String).map(DateCodec.day)
                let created = Self.parseLegacyTimestamp(row["created_datetime"] as? String) ?? now
                let updated = Self.parseLegacyTimestamp(row["last_modified_date_time"] as? String) ?? created
                let position = FractionalPosition.between(lastTaskPositionByList[listId], nil)
                lastTaskPositionByList[listId] = position
                try db.execute("""
                    INSERT INTO tasks(id, list_id, title, notes, completed_at, due_date, importance, reminder_at,
                    recurrence_type, recurrence_interval, recurrence_interval_type, recurrence_days_of_week,
                    my_day_date, my_day_position, position, source, created_at, updated_at, deleted_at)
                    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,NULL);
                    """, [taskId, listId, title, notes,
                          completed.map(DateCodec.stamp), due.map(DateCodec.day),
                          row["importance"] as? Int ?? 0, reminder.map(DateCodec.stamp),
                          recurrence.type.rawValue, recurrence.interval, recurrence.intervalType,
                          recurrence.daysOfWeek.map(String.init).joined(separator: ","),
                          myDay, myDayPositions[localId], position,
                          "imported", DateCodec.stamp(created), DateCodec.stamp(updated)])
                try syncTags(taskId: taskId, text: title + "\n" + notes)
                report.tasks += 1
                emit(0.18 + 0.44 * Double(index + 1) / Double(max(orderedTasks.count, 1)),
                     "正在导入任务 \(index + 1)/\(orderedTasks.count)")
            }

            var lastStepPositionByTask: [String: String] = [:]
            for (index, row) in orderedSteps.enumerated() {
                guard let taskLocal = row["task_local_id"] as? String,
                      let taskId = taskIdsByLocal[taskLocal] else { continue }
                let created = Self.parseLegacyTimestamp(row["created_datetime"] as? String) ?? now
                let position = FractionalPosition.between(lastStepPositionByTask[taskId], nil)
                lastStepPositionByTask[taskId] = position
                try db.execute("INSERT INTO steps(id, task_id, title, completed, position, created_at, deleted_at) VALUES(?,?,?,?,?,?,NULL);",
                               [UUID().uuidString, taskId, row["subject"] as? String ?? "",
                                row["completed"] as? Int ?? 0,
                                position, DateCodec.stamp(created)])
                report.steps += 1
                emit(0.62 + 0.10 * Double(index + 1) / Double(max(orderedSteps.count, 1)),
                     "正在导入步骤 \(index + 1)/\(orderedSteps.count)")
            }

            for (index, row) in legacyLinks.enumerated() {
                defer {
                    emit(0.72 + 0.20 * Double(index + 1) / Double(max(legacyLinks.count, 1)),
                         "正在导入附件 \(index + 1)/\(legacyLinks.count)")
                }
                guard let taskLocal = row["task_local_id"] as? String,
                      let taskId = taskIdsByLocal[taskLocal] else { continue }
                let entityType = (row["entity_type"] as? String ?? "").lowercased()
                let displayName = (row["display_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "附件"
                let webLink = row["web_link"] as? String
                let newId = UUID().uuidString
                if entityType == "link" {
                    try insertAttachment(id: newId, taskId: taskId, kind: .link, displayName: displayName,
                                         storedPath: "", webLink: webLink, mime: nil, size: nil, now: now)
                    report.attachments += 1
                    report.linksOnly += 1
                    continue
                }
                if let attachmentsPath,
                   let file = locateFile(attachmentsPath: attachmentsPath,
                                         taskKeys: taskKeysById[taskId] ?? [taskLocal],
                                         displayName: displayName),
                   let info = try? stagingStore.storeFile(from: file, attachmentId: newId) {
                    try insertAttachment(id: newId, taskId: taskId, kind: info.kind, displayName: info.displayName,
                                         storedPath: info.storedPath, webLink: webLink, mime: info.mime, size: info.size, now: now)
                    report.attachments += 1
                } else if let webLink, !webLink.isEmpty {
                    try insertAttachment(id: newId, taskId: taskId, kind: .link, displayName: displayName,
                                         storedPath: "", webLink: webLink, mime: nil, size: nil, now: now)
                    report.attachments += 1
                    report.linksOnly += 1
                } else {
                    report.missingLocalFiles.append(displayName)
                }
            }
        }

        emit(0.95, "正在写入附件…", force: true)
        // 全量替换附件目录：先删除旧目录，再移入本次导入的暂存结果
        let destAttachments = dataDir.appendingPathComponent("attachments", isDirectory: true)
        let stagedAttachments = stagingDir.appendingPathComponent("attachments", isDirectory: true)
        try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: destAttachments.path) {
            try fm.removeItem(at: destAttachments)
        }
        if fm.fileExists(atPath: stagedAttachments.path) {
            try fm.moveItem(at: stagedAttachments, to: destAttachments)
        } else {
            try fm.createDirectory(at: destAttachments, withIntermediateDirectories: true)
        }
        emit(1.0, "导入完成", force: true)
        return report
    }

    private func insertAttachment(id: String, taskId: String, kind: AttachmentKind, displayName: String,
                                  storedPath: String, webLink: String?, mime: String?, size: Int64?, now: Date) throws {
        try db.execute("""
            INSERT INTO attachments(id, task_id, kind, display_name, stored_path, web_link, mime, size, created_at, deleted_at)
            VALUES(?,?,?,?,?,?,?,?,?,NULL);
            """, [id, taskId, kind.rawValue, displayName, storedPath, webLink, mime, size, DateCodec.stamp(now)])
    }

    private func syncTags(taskId: String, text: String) throws {
        for name in TagParser.tags(in: text) {
            let tagId: String
            if let existing = try db.query("SELECT id FROM tags WHERE name = ?;", [name]).first?["id"] as? String {
                tagId = existing
            } else {
                tagId = UUID().uuidString
                try db.execute("INSERT INTO tags(id, name) VALUES(?, ?);", [tagId, name])
            }
            try db.execute("INSERT OR IGNORE INTO task_tags(task_id, tag_id) VALUES(?, ?);", [taskId, tagId])
        }
    }

    private func locateFile(attachmentsPath: URL, taskKeys: [String], displayName: String) -> URL? {
        let fm = FileManager.default
        let safeName = (displayName as NSString).lastPathComponent
        guard !safeName.isEmpty, safeName != ".", safeName != ".." else { return nil }
        let accounts = (try? fm.contentsOfDirectory(at: attachmentsPath, includingPropertiesForKeys: nil)) ?? []
        for account in accounts {
            for key in taskKeys {
                let candidate = account.appendingPathComponent(key).appendingPathComponent(safeName)
                if fm.fileExists(atPath: candidate.path) { return candidate }
            }
        }
        for key in taskKeys {
            let candidate = attachmentsPath.appendingPathComponent(key).appendingPathComponent(safeName)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    private static func mapSortOrder(_ raw: String?) -> ListSortOrder {
        switch (raw ?? "").uppercased() {
        case "IMPORTANCE", "BY_IMPORTANCE": return .importance
        case "DUE_DATE", "BY_DUE_DATE": return .due
        case "ALPHABETICALLY", "BY_ALPHABETICALLY": return .alpha
        case "CREATED_DATE", "BY_CREATION_DATE": return .created
        default: return .position
        }
    }

    private static let legacyStampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS"
        return f
    }()

    private static let legacyStampNoFraction: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    public static func parseLegacyTimestamp(_ value: String?) -> Date? {
        guard let s = value, !s.isEmpty else { return nil }
        return DateCodec.date(fromStamp: s) ?? legacyStampFormatter.date(from: s) ?? legacyStampNoFraction.date(from: s)
    }

    public static func parseLegacyDay(_ value: String?) -> Date? {
        guard let s = value, s.count >= 10 else { return nil }
        return DateCodec.date(fromDay: String(s.prefix(10)))
    }

    public static func parseDays(_ raw: String?) -> [Int] {
        guard let raw, !raw.isEmpty else { return [] }
        if let data = raw.data(using: .utf8),
           let array = try? JSONSerialization.jsonObject(with: data) as? [Int] {
            return array
        }
        let cleaned = raw.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
            .replacingOccurrences(of: "\"", with: "")
        return cleaned.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }
}
