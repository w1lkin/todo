import Foundation

public struct PlannedGroup: Equatable {
    public let title: String
    public let tasks: [TaskItem]

    public init(title: String, tasks: [TaskItem]) {
        self.title = title
        self.tasks = tasks
    }
}

public enum PlannedGrouper {
    public static let titles = ["已过期", "今天", "明天", "本周", "以后"]

    public static func groups(tasks: [TaskItem], now: Date, calendar: Calendar = DateCodec.calendar) -> [PlannedGroup] {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let isoWeekday = (calendar.component(.weekday, from: today) + 5) % 7 + 1
        let nextWeekStart = calendar.date(byAdding: .day, value: 8 - isoWeekday, to: today)!
        var buckets: [String: [(Date, Int, TaskItem)]] = [:]
        for (index, task) in tasks.enumerated() {
            guard let raw = task.dueDate ?? task.reminderAt else { continue }
            let d = calendar.startOfDay(for: raw)
            let bucket: String
            if d < today { bucket = "已过期" }
            else if d == today { bucket = "今天" }
            else if d == tomorrow { bucket = "明天" }
            else if d < nextWeekStart { bucket = "本周" }
            else { bucket = "以后" }
            buckets[bucket, default: []].append((d, index, task))
        }
        return titles.compactMap { title in
            guard let items = buckets[title], !items.isEmpty else { return nil }
            let sorted = items.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
            return PlannedGroup(title: title, tasks: sorted)
        }
    }
}

extension TaskRepository {
    public func queryItems(_ sql: String, _ params: [Any?] = []) throws -> [TaskItem] {
        try db.query(sql, params).compactMap(Self.map)
    }

    public func sortedIncompleteTasks(inList list: TaskList) throws -> [TaskItem] {
        let direction = list.sortDirection == .desc ? "DESC" : "ASC"
        let orderBy: String
        switch list.sortOrder {
        case .position:
            orderBy = "position \(direction)"
        case .created:
            orderBy = "created_at \(direction), position ASC"
        case .due:
            orderBy = "(due_date IS NULL) ASC, due_date \(direction), position ASC"
        case .importance:
            orderBy = "importance \(direction), position ASC"
        case .alpha:
            orderBy = "title COLLATE NOCASE \(direction), position ASC"
        }
        let sql = "SELECT * FROM tasks WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NULL ORDER BY \(orderBy);"
        return try queryItems(sql, [list.id])
    }

    public func myDayTasks(day: String) throws -> [TaskItem] {
        try queryItems("""
            SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL AND my_day_date = ?
            ORDER BY COALESCE(my_day_position, position) ASC;
            """, [day])
    }

    public func myDayCompleted(day: String) throws -> [TaskItem] {
        try queryItems("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND my_day_date = ? ORDER BY completed_at DESC;", [day])
    }

    public func myDaySuggestions(now: Date) throws -> [TaskItem] {
        let day = DateCodec.day(now)
        let start = DateCodec.stamp(DateCodec.startOfDay(now))
        let end = DateCodec.stamp(DateCodec.addDays(1, to: DateCodec.startOfDay(now)))
        return try queryItems("""
            SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL
            AND (my_day_date IS NULL OR my_day_date != ?)
            AND ((due_date IS NOT NULL AND due_date <= ?) OR (reminder_at IS NOT NULL AND reminder_at >= ? AND reminder_at < ?))
            ORDER BY COALESCE(due_date, substr(reminder_at, 1, 10)) ASC, position ASC;
            """, [day, day, start, end])
    }

    public func importantOpenTasks() throws -> [TaskItem] {
        try queryItems("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL AND importance != 0 ORDER BY position ASC;", [])
    }

    public func importantCompletedTasks() throws -> [TaskItem] {
        try queryItems("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND importance != 0 ORDER BY completed_at DESC;", [])
    }

    public func plannedOpenTasks() throws -> [TaskItem] {
        try queryItems("""
            SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL
            AND (due_date IS NOT NULL OR reminder_at IS NOT NULL)
            ORDER BY COALESCE(due_date, substr(reminder_at, 1, 10)) ASC, position ASC;
            """, [])
    }

    public func allOpenTasksOrdered() throws -> [TaskItem] {
        try queryItems("""
            SELECT t.* FROM tasks t JOIN lists l ON l.id = t.list_id
            WHERE t.deleted_at IS NULL AND t.completed_at IS NULL AND l.deleted_at IS NULL
            ORDER BY l.position ASC, t.position ASC;
            """, [])
    }

    public func allCompletedTasks() throws -> [TaskItem] {
        try queryItems("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NOT NULL ORDER BY completed_at DESC;", [])
    }

    public func search(query text: String, tag: String? = nil) throws -> [TaskItem] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTag = tag?.lowercased()
        if trimmed.isEmpty && normalizedTag == nil { return [] }
        var clauses = ["t.deleted_at IS NULL"]
        var params: [Any?] = []
        if !trimmed.isEmpty {
            let escaped = trimmed.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
            let pattern = "%\(escaped)%"
            clauses.append("""
                (t.title LIKE ? ESCAPE '\\' OR t.notes LIKE ? ESCAPE '\\'
                OR EXISTS (SELECT 1 FROM steps s WHERE s.task_id = t.id AND s.deleted_at IS NULL AND s.title LIKE ? ESCAPE '\\'))
                """)
            params += [pattern, pattern, pattern]
        }
        if let normalizedTag {
            clauses.append("""
                EXISTS (SELECT 1 FROM task_tags tt JOIN tags g ON g.id = tt.tag_id
                WHERE tt.task_id = t.id AND g.name = ?)
                """)
            params.append(normalizedTag)
        }
        let sql = "SELECT t.* FROM tasks t WHERE \(clauses.joined(separator: " AND ")) ORDER BY (t.completed_at IS NOT NULL) ASC, t.updated_at DESC;"
        return try queryItems(sql, params)
    }

    public func incompleteCounts() throws -> [String: Int] {
        let rows = try db.query("SELECT list_id, COUNT(*) AS c FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL GROUP BY list_id;")
        var result: [String: Int] = [:]
        for row in rows {
            if let id = row["list_id"] as? String, let count = row["c"] as? Int {
                result[id] = count
            }
        }
        return result
    }

    public func allTagNames() throws -> [String] {
        try db.query("""
            SELECT DISTINCT g.name AS name FROM tags g
            JOIN task_tags tt ON tt.tag_id = g.id
            JOIN tasks t ON t.id = tt.task_id AND t.deleted_at IS NULL
            ORDER BY g.name;
            """).compactMap { $0["name"] as? String }
    }
}
