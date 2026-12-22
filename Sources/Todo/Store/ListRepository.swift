import Foundation

final class ListRepository {
    private let db: SQLiteDB
    init(db: SQLiteDB) { self.db = db }

    func all() throws -> [TaskList] {
        try db.query("SELECT * FROM lists WHERE deleted_at IS NULL ORDER BY position ASC;").compactMap(Self.map)
    }

    func find(id: String) throws -> TaskList? {
        try db.query("SELECT * FROM lists WHERE id = ? AND deleted_at IS NULL;", [id]).first.flatMap(Self.map)
    }

    func defaultList() throws -> TaskList? {
        try db.query("SELECT * FROM lists WHERE deleted_at IS NULL ORDER BY is_default DESC, position ASC LIMIT 1;").first.flatMap(Self.map)
    }

    func create(name: String, themeColor: String = "blue", now: Date = Date()) throws -> TaskList {
        try db.transaction {
            try insertNewList(name: name, themeColor: themeColor, now: now)
        }
    }

    func ensureDefaultList(now: Date = Date()) throws -> TaskList {
        try db.transaction {
            try ensureDefaultListLocked(now: now)
        }
    }

    private func ensureDefaultListLocked(now: Date) throws -> TaskList {
        if let existing = try defaultList() { return existing }
        return try insertNewList(name: "任务", themeColor: "blue", now: now)
    }

    private func insertNewList(name: String, themeColor: String, now: Date) throws -> TaskList {
        let count = try db.query("SELECT COUNT(*) AS c FROM lists WHERE deleted_at IS NULL;").first?["c"] as? Int ?? 0
        let last = try db.query("SELECT position FROM lists WHERE deleted_at IS NULL ORDER BY position DESC LIMIT 1;").first?["position"] as? String
        let list = TaskList(id: UUID().uuidString, name: name, themeColor: themeColor, themeBackground: "mountain",
                            position: FractionalPosition.between(last, nil), sortOrder: .position, sortDirection: .asc,
                            showCompleted: true, isDefault: count == 0, createdAt: now, updatedAt: now, deletedAt: nil)
        try insert(list)
        return list
    }

    func update(_ list: TaskList, now: Date = Date()) throws {
        try db.transaction {
            var updated = list
            updated.updatedAt = now
            try db.execute("""
                UPDATE lists SET name = ?, theme_color = ?, theme_background = ?, position = ?, sort_order = ?,
                sort_direction = ?, show_completed = ?, is_default = ?, updated_at = ? WHERE id = ?;
                """, [updated.name, updated.themeColor, updated.themeBackground, updated.position,
                      updated.sortOrder.rawValue, updated.sortDirection.rawValue, updated.showCompleted,
                      updated.isDefault, DateCodec.stamp(now), updated.id])
            if updated.isDefault {
                try db.execute("UPDATE lists SET is_default = CASE WHEN id = ? THEN 1 ELSE 0 END;", [updated.id])
            }
        }
    }

    func move(id: String, after: String?, before: String?) throws {
        guard let list = try find(id: id) else { return }
        let lower = try after.flatMap { try db.query("SELECT position FROM lists WHERE id = ?;", [$0]).first?["position"] as? String }
        let upper = try before.flatMap { try db.query("SELECT position FROM lists WHERE id = ?;", [$0]).first?["position"] as? String }
        try db.execute("UPDATE lists SET position = ? WHERE id = ?;", [FractionalPosition.between(lower, upper), list.id])
    }

    func delete(id: String, deleteTasks: Bool, now: Date = Date()) throws {
        try db.transaction {
            guard let list = try find(id: id) else { return }
            let stamp = DateCodec.stamp(now)
            if deleteTasks {
                let taskIds = try db.query("SELECT id FROM tasks WHERE list_id = ? AND deleted_at IS NULL;", [list.id]).compactMap { $0["id"] as? String }
                for taskId in taskIds {
                    try db.execute("UPDATE tasks SET deleted_at = ?, updated_at = ? WHERE id = ?;", [stamp, stamp, taskId])
                    try db.execute("UPDATE steps SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, taskId])
                    try db.execute("UPDATE attachments SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, taskId])
                }
            } else {
                let fallback = try ensureDefaultListLocked(now: now)
                if fallback.id != list.id {
                    try db.execute("UPDATE tasks SET list_id = ? WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NULL;", [fallback.id, list.id])
                    let completedIds = try db.query("SELECT id FROM tasks WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NOT NULL;", [list.id]).compactMap { $0["id"] as? String }
                    for taskId in completedIds {
                        try db.execute("UPDATE tasks SET deleted_at = ?, updated_at = ? WHERE id = ?;", [stamp, stamp, taskId])
                        try db.execute("UPDATE steps SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, taskId])
                        try db.execute("UPDATE attachments SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, taskId])
                    }
                }
            }
            try db.execute("UPDATE lists SET deleted_at = ?, updated_at = ? WHERE id = ?;", [stamp, stamp, list.id])
            let remaining = try db.query("SELECT id FROM lists WHERE deleted_at IS NULL ORDER BY position ASC;").compactMap { $0["id"] as? String }
            if remaining.isEmpty {
                _ = try insertNewList(name: "任务", themeColor: "blue", now: now)
            } else if list.isDefault, let first = remaining.first {
                try db.execute("UPDATE lists SET is_default = CASE WHEN id = ? THEN 1 ELSE 0 END;", [first])
            }
        }
    }

    private func insert(_ list: TaskList) throws {
        try db.execute("""
            INSERT INTO lists(id, name, theme_color, theme_background, position, sort_order, sort_direction,
            show_completed, is_default, created_at, updated_at, deleted_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?);
            """, [list.id, list.name, list.themeColor, list.themeBackground, list.position, list.sortOrder.rawValue,
                  list.sortDirection.rawValue, list.showCompleted, list.isDefault,
                  DateCodec.stamp(list.createdAt), DateCodec.stamp(list.updatedAt), nil])
    }

    static func map(_ row: [String: Any?]) -> TaskList? {
        guard let id = row["id"] as? String else { return nil }
        return TaskList(
            id: id,
            name: row["name"] as? String ?? "",
            themeColor: row["theme_color"] as? String ?? "blue",
            themeBackground: row["theme_background"] as? String ?? "mountain",
            position: row["position"] as? String ?? "V",
            sortOrder: ListSortOrder(rawValue: row["sort_order"] as? String ?? "") ?? .position,
            sortDirection: SortDirection(rawValue: row["sort_direction"] as? String ?? "") ?? .asc,
            showCompleted: (row["show_completed"] as? Int ?? 1) != 0,
            isDefault: (row["is_default"] as? Int ?? 0) != 0,
            createdAt: DateCodec.date(fromStamp: row["created_at"] as? String) ?? Date(),
            updatedAt: DateCodec.date(fromStamp: row["updated_at"] as? String) ?? Date(),
            deletedAt: DateCodec.date(fromStamp: row["deleted_at"] as? String)
        )
    }
}
