import Foundation

public final class StepRepository {
    private let db: SQLiteDB
    public init(db: SQLiteDB) { self.db = db }

    public func steps(for taskId: String) throws -> [Step] {
        try db.query("SELECT * FROM steps WHERE task_id = ? AND deleted_at IS NULL ORDER BY position ASC;", [taskId]).compactMap(Self.map)
    }

    public func add(title: String, to taskId: String, now: Date = Date()) throws -> Step {
        let last = try db.query("SELECT position FROM steps WHERE task_id = ? AND deleted_at IS NULL ORDER BY position DESC LIMIT 1;", [taskId]).first?["position"] as? String
        let step = Step(id: UUID().uuidString, taskId: taskId, title: title, completed: false,
                        position: FractionalPosition.between(last, nil), createdAt: now, deletedAt: nil)
        try db.execute("INSERT INTO steps(id, task_id, title, completed, position, created_at, deleted_at) VALUES(?,?,?,?,?,?,NULL);",
                       [step.id, step.taskId, step.title, step.completed, step.position, DateCodec.stamp(now)])
        return step
    }

    public func setCompleted(id: String, completed: Bool) throws {
        try db.execute("UPDATE steps SET completed = ? WHERE id = ? AND deleted_at IS NULL;", [completed, id])
    }

    public func rename(id: String, title: String) throws {
        try db.execute("UPDATE steps SET title = ? WHERE id = ? AND deleted_at IS NULL;", [title, id])
    }

    public func delete(id: String, now: Date = Date()) throws {
        try db.execute("UPDATE steps SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL;", [DateCodec.stamp(now), id])
    }

    /// 按给定顺序重写步骤位置（仅影响仍存在的步骤）。
    public func reorder(taskId: String, ids: [String]) throws {
        let current = try steps(for: taskId).map(\.id)
        guard Set(current) == Set(ids) else { return }
        var last: String?
        for id in ids {
            let position = FractionalPosition.between(last, nil)
            try db.execute("UPDATE steps SET position = ? WHERE id = ? AND deleted_at IS NULL;", [position, id])
            last = position
        }
    }

    public func move(id: String, after: String?, before: String?) throws {
        let lower = try after.flatMap { try db.query("SELECT position FROM steps WHERE id = ?;", [$0]).first?["position"] as? String }
        let upper = try before.flatMap { try db.query("SELECT position FROM steps WHERE id = ?;", [$0]).first?["position"] as? String }
        try db.execute("UPDATE steps SET position = ? WHERE id = ? AND deleted_at IS NULL;",
                       [FractionalPosition.between(lower, upper), id])
    }

    public func purge(olderThan cutoff: Date) throws {
        try db.execute("DELETE FROM steps WHERE deleted_at IS NOT NULL AND deleted_at < ?;", [DateCodec.stamp(cutoff)])
    }

    private static func map(_ row: [String: Any?]) -> Step? {
        guard let id = row["id"] as? String, let taskId = row["task_id"] as? String else { return nil }
        return Step(id: id, taskId: taskId, title: row["title"] as? String ?? "",
                    completed: (row["completed"] as? Int ?? 0) != 0,
                    position: row["position"] as? String ?? "V",
                    createdAt: DateCodec.date(fromStamp: row["created_at"] as? String) ?? Date(),
                    deletedAt: DateCodec.date(fromStamp: row["deleted_at"] as? String))
    }
}
