import Foundation

struct ImportReport: Equatable {
    var lists = 0
    var tasks = 0
    var steps = 0
    var attachments = 0
    var linksOnly = 0
    var missingLocalFiles: [String] = []
}

final class LegacyImporter {
    private let db: SQLiteDB
    private let dataDir: URL

    init(db: SQLiteDB, dataDir: URL) {
        self.db = db
        self.dataDir = dataDir
    }

    static func defaultDatabaseURL() -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Group Containers/UBF8T346G9.com.microsoft.to-do-mac/AccountData/userdatabase.db")
    }

    static func defaultAttachmentsURL() -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Group Containers/UBF8T346G9.com.microsoft.to-do-mac/Documents/attachments")
    }

    func importLegacy(databasePath: URL, attachmentsPath: URL?, now: Date = Date()) throws -> ImportReport {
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
        let legacy = try SQLiteDB(path: copied.path)
        let folders = try legacy.query("SELECT * FROM task_folders WHERE deleted = 0;")
        let legacyTasks = try legacy.query("SELECT * FROM tasks WHERE deleted = 0;")
        let legacySteps = try legacy.query("SELECT * FROM steps WHERE deleted = 0;")
        let legacyLinks = try legacy.query("SELECT * FROM linked_entities WHERE deleted = 0;")

        // 附件先写入临时暂存目录，事务成功后再整体替换，避免失败时破坏现有附件
        let stagingDir = tmp.appendingPathComponent("staging", isDirectory: true)
        let stagingStore = AttachmentStore(dataDir: stagingDir)

        var report = ImportReport()
        try db.transaction {
            for table in ["task_tags", "tags", "attachments", "steps", "tasks", "lists"] {
                try db.execute("DELETE FROM \(table);")
            }
            var listIdsByFolder: [String: String] = [:]
            for row in folders {
                let folderLocal = row["local_id"] as? String ?? UUID().uuidString
                let newId = UUID().uuidString
                listIdsByFolder[folderLocal] = newId
                let created = Self.parseLegacyTimestamp(row["created_datetime"] as? String) ?? now
                let updated = Self.parseLegacyTimestamp(row["last_modified_date_time"] as? String) ?? created
                try db.execute("""
                    INSERT INTO lists(id, name, theme_color, theme_background, position, sort_order, sort_direction,
                    show_completed, is_default, created_at, updated_at, deleted_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,NULL);
                    """, [newId, row["name"] as? String ?? "列表",
                          row["theme_color"] as? String ?? "blue",
                          row["theme_background"] as? String ?? "mountain",
                          row["position"] as? String ?? FractionalPosition.between(nil, nil),
                          Self.mapSortOrder(row["sorting_order"] as? String).rawValue,
                          (row["sorting_direction"] as? String)?.uppercased() == "DESCENDING" ? "desc" : "asc",
                          (row["show_completed_tasks"] as? Int ?? 1),
                          (row["is_default"] as? Int ?? 0),
                          DateCodec.stamp(created), DateCodec.stamp(updated)])
                report.lists += 1
            }
            if report.lists == 0 {
                let id = UUID().uuidString
                try db.execute("""
                    INSERT INTO lists(id, name, theme_color, theme_background, position, sort_order, sort_direction,
                    show_completed, is_default, created_at, updated_at, deleted_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,NULL);
                    """, [id, "任务", "blue", "mountain", FractionalPosition.between(nil, nil),
                          "position", "asc", 1, 1, DateCodec.stamp(now), DateCodec.stamp(now)])
                listIdsByFolder[""] = id
                report.lists = 1
            }
            let fallbackListId = listIdsByFolder.values.first ?? ""

            var taskIdsByLocal: [String: String] = [:]
            var taskKeysById: [String: [String]] = [:]
            for row in legacyTasks {
                let localId = row["local_id"] as? String ?? UUID().uuidString
                let folderLocal = row["task_folder_local_id"] as? String ?? ""
                let listId = listIdsByFolder[folderLocal] ?? fallbackListId
                let taskId = UUID().uuidString
                taskIdsByLocal[localId] = taskId
                taskKeysById[taskId] = [localId, row["online_id"] as? String].compactMap { $0 }
                let title = row["subject"] as? String ?? ""
                let rawBody = row["body_content"] as? String ?? ""
                let bodyType = (row["body_content_type"] as? String ?? "Text").lowercased()
                let notes = bodyType == "html" ? HTMLConverter.plainText(fromHTML: rawBody) : rawBody
                let completed = Self.parseLegacyTimestamp(row["completed_datetime"] as? String)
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
                          myDay, row["committed_order"] as? String,
                          row["position"] as? String ?? FractionalPosition.between(nil, nil),
                          "imported", DateCodec.stamp(created), DateCodec.stamp(updated)])
                try syncTags(taskId: taskId, text: title + "\n" + notes)
                report.tasks += 1
            }

            for row in legacySteps {
                guard let taskLocal = row["task_local_id"] as? String,
                      let taskId = taskIdsByLocal[taskLocal] else { continue }
                let created = Self.parseLegacyTimestamp(row["created_datetime"] as? String) ?? now
                try db.execute("INSERT INTO steps(id, task_id, title, completed, position, created_at, deleted_at) VALUES(?,?,?,?,?,?,NULL);",
                               [UUID().uuidString, taskId, row["subject"] as? String ?? "",
                                row["completed"] as? Int ?? 0,
                                row["position"] as? String ?? FractionalPosition.between(nil, nil),
                                DateCodec.stamp(created)])
                report.steps += 1
            }

            for row in legacyLinks {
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
        case "IMPORTANCE": return .importance
        case "DUE_DATE": return .due
        case "ALPHABETICALLY": return .alpha
        case "CREATED_DATE": return .created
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

    static func parseLegacyTimestamp(_ value: String?) -> Date? {
        guard let s = value, !s.isEmpty else { return nil }
        return DateCodec.date(fromStamp: s) ?? legacyStampFormatter.date(from: s) ?? legacyStampNoFraction.date(from: s)
    }

    static func parseLegacyDay(_ value: String?) -> Date? {
        guard let s = value, s.count >= 10 else { return nil }
        return DateCodec.date(fromDay: String(s.prefix(10)))
    }

    static func parseDays(_ raw: String?) -> [Int] {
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
