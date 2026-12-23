import Foundation

public final class TaskRepository {
    public let db: SQLiteDB
    public init(db: SQLiteDB) { self.db = db }

    public func find(id: String) throws -> TaskItem? {
        try db.query("SELECT * FROM tasks WHERE id = ? AND deleted_at IS NULL;", [id]).first.flatMap(Self.map)
    }

    public func allActiveTasks() throws -> [TaskItem] {
        try db.query("SELECT * FROM tasks WHERE deleted_at IS NULL;").compactMap(Self.map)
    }

    public func incompleteTasks(inList listId: String) throws -> [TaskItem] {
        try db.query("SELECT * FROM tasks WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NULL ORDER BY position ASC;", [listId]).compactMap(Self.map)
    }

    public func completedTasks(inList listId: String) throws -> [TaskItem] {
        try db.query("SELECT * FROM tasks WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NOT NULL ORDER BY completed_at DESC;", [listId]).compactMap(Self.map)
    }

    public func create(title: String, listId: String, now: Date = Date()) throws -> TaskItem {
        try db.transaction {
            let last = try db.query("SELECT position FROM tasks WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NULL ORDER BY position DESC LIMIT 1;", [listId]).first?["position"] as? String
            let task = TaskItem(id: UUID().uuidString, listId: listId, title: title, notes: "", completedAt: nil, dueDate: nil,
                                importance: 0, reminderAt: nil, recurrence: .none, myDayDate: nil, myDayPosition: nil,
                                position: FractionalPosition.between(last, nil), source: "manual",
                                createdAt: now, updatedAt: now, deletedAt: nil)
            try insert(task)
            return task
        }
    }

    public func insert(_ task: TaskItem) throws {
        try db.transaction {
            try db.execute("""
                INSERT INTO tasks(id, list_id, title, notes, completed_at, due_date, importance, reminder_at,
                recurrence_type, recurrence_interval, recurrence_interval_type, recurrence_days_of_week,
                my_day_date, my_day_position, position, source, created_at, updated_at, deleted_at)
                VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);
                """, bindValues(task))
            try syncTags(for: task)
        }
    }

    public func update(_ task: TaskItem, now: Date = Date()) throws {
        try db.transaction {
            var updated = task
            updated.updatedAt = now
            let today = DateCodec.day(now)
            let existing = try find(id: task.id)
            if updated.completedAt == nil,
               let due = updated.dueDate,
               DateCodec.day(due) == today,
               updated.myDayDate != today,
               existing?.dueDate.map(DateCodec.day) != today {
                updated.myDayDate = today
                updated.myDayPosition = try nextMyDayPosition(day: today)
            }
            try db.execute("""
                UPDATE tasks SET list_id = ?, title = ?, notes = ?, completed_at = ?, due_date = ?, importance = ?,
                reminder_at = ?, recurrence_type = ?, recurrence_interval = ?, recurrence_interval_type = ?,
                recurrence_days_of_week = ?, my_day_date = ?, my_day_position = ?, position = ?, source = ?,
                created_at = ?, updated_at = ?, deleted_at = ? WHERE id = ?;
                """, [
                    updated.listId, updated.title, updated.notes,
                    updated.completedAt.map(DateCodec.stamp), updated.dueDate.map(DateCodec.day),
                    updated.importance, updated.reminderAt.map(DateCodec.stamp),
                    updated.recurrence.type.rawValue, updated.recurrence.interval, updated.recurrence.intervalType,
                    updated.recurrence.daysOfWeek.map(String.init).joined(separator: ","),
                    updated.myDayDate, updated.myDayPosition, updated.position, updated.source,
                    DateCodec.stamp(updated.createdAt), DateCodec.stamp(updated.updatedAt),
                    updated.deletedAt.map(DateCodec.stamp), updated.id
                ])
            try syncTags(for: updated)
        }
    }

    public func setCompleted(id: String, completed: Bool, now: Date = Date()) throws {
        guard let task = try find(id: id) else { return }
        var updated = task
        updated.completedAt = completed ? now : nil
        updated.updatedAt = now
        try update(updated, now: now)
    }

    public func delete(id: String, now: Date = Date()) throws {
        try db.transaction {
            let stamp = DateCodec.stamp(now)
            try db.execute("UPDATE tasks SET deleted_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL;", [stamp, stamp, id])
            try db.execute("UPDATE steps SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, id])
            try db.execute("UPDATE attachments SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, id])
        }
    }

    public func restore(id: String, deletedAt: Date) throws {
        try db.transaction {
            let stamp = DateCodec.stamp(deletedAt)
            try db.execute("UPDATE tasks SET deleted_at = NULL WHERE id = ? AND deleted_at = ?;", [id, stamp])
            try db.execute("UPDATE steps SET deleted_at = NULL WHERE task_id = ? AND deleted_at = ?;", [id, stamp])
            try db.execute("UPDATE attachments SET deleted_at = NULL WHERE task_id = ? AND deleted_at = ?;", [id, stamp])
        }
    }

    public func purgeDeleted(olderThan cutoff: Date) throws {
        try db.transaction {
            let cutoffStamp = DateCodec.stamp(cutoff)
            let ids = try db.query("SELECT id FROM tasks WHERE deleted_at IS NOT NULL AND deleted_at < ?;", [cutoffStamp]).compactMap { $0["id"] as? String }
            for id in ids {
                try db.execute("DELETE FROM task_tags WHERE task_id = ?;", [id])
                try db.execute("DELETE FROM steps WHERE task_id = ?;", [id])
                try db.execute("DELETE FROM attachments WHERE task_id = ?;", [id])
                try db.execute("DELETE FROM tasks WHERE id = ?;", [id])
            }
            try db.execute("DELETE FROM steps WHERE deleted_at IS NOT NULL AND deleted_at < ?;", [cutoffStamp])
            try db.execute("DELETE FROM attachments WHERE deleted_at IS NOT NULL AND deleted_at < ?;", [cutoffStamp])
        }
    }

    public func move(id: String, after: String?, before: String?) throws {
        guard let task = try find(id: id) else { return }
        let lower = try after.flatMap { try db.query("SELECT position FROM tasks WHERE id = ?;", [$0]).first?["position"] as? String }
        let upper = try before.flatMap { try db.query("SELECT position FROM tasks WHERE id = ?;", [$0]).first?["position"] as? String }
        try db.execute("UPDATE tasks SET position = ? WHERE id = ?;", [FractionalPosition.between(lower, upper), task.id])
    }

    /// 将截止日期为今天的未完成任务自动加入“我的一天”。
    public func syncDueTodayIntoMyDay(now: Date = Date()) throws {
        let today = DateCodec.day(now)
        try db.transaction {
            let rows = try db.query("""
                SELECT id FROM tasks
                WHERE deleted_at IS NULL AND completed_at IS NULL AND due_date = ?
                  AND (my_day_date IS NULL OR my_day_date <> ?)
                ORDER BY position ASC;
                """, [today, today])
            guard !rows.isEmpty else { return }
            var last = try db.query("SELECT my_day_position FROM tasks WHERE my_day_date = ? AND my_day_position IS NOT NULL AND deleted_at IS NULL ORDER BY my_day_position DESC LIMIT 1;", [today]).first?["my_day_position"] as? String
            let stamp = DateCodec.stamp(now)
            for row in rows {
                guard let id = row["id"] as? String else { continue }
                let position = FractionalPosition.between(last, nil)
                last = position
                try db.execute("UPDATE tasks SET my_day_date = ?, my_day_position = ?, updated_at = ? WHERE id = ?;",
                               [today, position, stamp, id])
            }
        }
    }

    private func nextMyDayPosition(day: String) throws -> String {
        let last = try db.query("SELECT my_day_position FROM tasks WHERE my_day_date = ? AND my_day_position IS NOT NULL ORDER BY my_day_position DESC LIMIT 1;", [day]).first?["my_day_position"] as? String
        return FractionalPosition.between(last, nil)
    }

    /// 按给定顺序重写“我的一天”当天任务的排序位置。
    public func reorderMyDay(day: String, ids: [String], now: Date = Date()) throws {
        try db.transaction {
            let stamp = DateCodec.stamp(now)
            var previous: String?
            for id in ids {
                let position = FractionalPosition.between(previous, nil)
                try db.execute("UPDATE tasks SET my_day_position = ?, updated_at = ? WHERE id = ? AND my_day_date = ? AND deleted_at IS NULL;",
                               [position, stamp, id, day])
                previous = position
            }
        }
    }

    public func setMyDay(id: String, day: String?, now: Date = Date()) throws {
        guard let task = try find(id: id) else { return }
        var updated = task
        if let day {
            let last = try db.query("SELECT my_day_position FROM tasks WHERE my_day_date = ? AND my_day_position IS NOT NULL ORDER BY my_day_position DESC LIMIT 1;", [day]).first?["my_day_position"] as? String
            updated.myDayDate = day
            updated.myDayPosition = FractionalPosition.between(last, nil)
        } else {
            updated.myDayDate = nil
            updated.myDayPosition = nil
        }
        try update(updated, now: now)
    }

    public func tags(forTask taskId: String) throws -> [String] {
        try db.query("""
            SELECT g.name AS name FROM task_tags tt JOIN tags g ON g.id = tt.tag_id
            WHERE tt.task_id = ? ORDER BY g.name;
            """, [taskId]).compactMap { $0["name"] as? String }
    }

    private func syncTags(for task: TaskItem) throws {
        let names = TagParser.tags(in: task.title + "\n" + task.notes)
        try db.execute("DELETE FROM task_tags WHERE task_id = ?;", [task.id])
        for name in names {
            let existing = try db.query("SELECT id FROM tags WHERE name = ?;", [name]).first?["id"] as? String
            let tagId: String
            if let existing {
                tagId = existing
            } else {
                tagId = UUID().uuidString
                try db.execute("INSERT INTO tags(id, name) VALUES(?, ?);", [tagId, name])
            }
            try db.execute("INSERT OR IGNORE INTO task_tags(task_id, tag_id) VALUES(?, ?);", [task.id, tagId])
        }
    }

    private func bindValues(_ task: TaskItem) -> [Any?] {
        [
            task.id, task.listId, task.title, task.notes,
            task.completedAt.map(DateCodec.stamp), task.dueDate.map(DateCodec.day),
            task.importance, task.reminderAt.map(DateCodec.stamp),
            task.recurrence.type.rawValue, task.recurrence.interval, task.recurrence.intervalType,
            task.recurrence.daysOfWeek.map(String.init).joined(separator: ","),
            task.myDayDate, task.myDayPosition, task.position, task.source,
            DateCodec.stamp(task.createdAt), DateCodec.stamp(task.updatedAt),
            task.deletedAt.map(DateCodec.stamp)
        ]
    }

    public static func map(_ row: [String: Any?]) -> TaskItem? {
        guard let id = row["id"] as? String, let listId = row["list_id"] as? String else { return nil }
        let days = (row["recurrence_days_of_week"] as? String ?? "")
            .split(separator: ",").compactMap { Int($0) }
        return TaskItem(
            id: id,
            listId: listId,
            title: row["title"] as? String ?? "",
            notes: row["notes"] as? String ?? "",
            completedAt: DateCodec.date(fromStamp: row["completed_at"] as? String),
            dueDate: DateCodec.date(fromDay: row["due_date"] as? String),
            importance: row["importance"] as? Int ?? 0,
            reminderAt: DateCodec.date(fromStamp: row["reminder_at"] as? String),
            recurrence: Recurrence(type: RecurrenceType(rawValue: row["recurrence_type"] as? String ?? "") ?? .none,
                                   interval: row["recurrence_interval"] as? Int ?? 1,
                                   intervalType: row["recurrence_interval_type"] as? String ?? "",
                                   daysOfWeek: days),
            myDayDate: row["my_day_date"] as? String,
            myDayPosition: row["my_day_position"] as? String,
            position: row["position"] as? String ?? "V",
            source: row["source"] as? String ?? "manual",
            createdAt: DateCodec.date(fromStamp: row["created_at"] as? String) ?? Date(),
            updatedAt: DateCodec.date(fromStamp: row["updated_at"] as? String) ?? Date(),
            deletedAt: DateCodec.date(fromStamp: row["deleted_at"] as? String)
        )
    }
}
