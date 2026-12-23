import Foundation

public final class AttachmentRepository {
    private let db: SQLiteDB
    public init(db: SQLiteDB) { self.db = db }

    public func attachments(for taskId: String) throws -> [Attachment] {
        try db.query("SELECT * FROM attachments WHERE task_id = ? AND deleted_at IS NULL ORDER BY created_at ASC;", [taskId]).compactMap(Self.map)
    }

    public func find(id: String) throws -> Attachment? {
        try db.query("SELECT * FROM attachments WHERE id = ? AND deleted_at IS NULL;", [id]).first.flatMap(Self.map)
    }

    public func insert(_ a: Attachment) throws {
        try db.execute("""
            INSERT INTO attachments(id, task_id, kind, display_name, stored_path, web_link, mime, size, created_at, deleted_at)
            VALUES(?,?,?,?,?,?,?,?,?,?);
            """, [a.id, a.taskId, a.kind.rawValue, a.displayName, a.storedPath, a.webLink, a.mime, a.size,
                  DateCodec.stamp(a.createdAt), a.deletedAt.map(DateCodec.stamp)])
    }

    public func delete(id: String, now: Date = Date()) throws {
        try db.execute("UPDATE attachments SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL;", [DateCodec.stamp(now), id])
    }

    public func purge(olderThan cutoff: Date) throws -> [String] {
        let stamp = DateCodec.stamp(cutoff)
        let paths = try db.query("SELECT stored_path FROM attachments WHERE deleted_at IS NOT NULL AND deleted_at < ? AND stored_path != '';", [stamp]).compactMap { $0["stored_path"] as? String }
        try db.execute("DELETE FROM attachments WHERE deleted_at IS NOT NULL AND deleted_at < ?;", [stamp])
        var orphans: [String] = []
        for path in Set(paths) {
            let count = try db.query("SELECT COUNT(*) AS c FROM attachments WHERE stored_path = ?;", [path]).first?["c"] as? Int ?? 0
            if count == 0 { orphans.append(path) }
        }
        return orphans
    }

    private static func map(_ row: [String: Any?]) -> Attachment? {
        guard let id = row["id"] as? String, let taskId = row["task_id"] as? String else { return nil }
        return Attachment(id: id, taskId: taskId,
                          kind: AttachmentKind(rawValue: row["kind"] as? String ?? "") ?? .file,
                          displayName: row["display_name"] as? String ?? "",
                          storedPath: row["stored_path"] as? String ?? "",
                          webLink: row["web_link"] as? String,
                          mime: row["mime"] as? String,
                          size: row["size"] as? Int64 ?? (row["size"] as? Int).map(Int64.init),
                          createdAt: DateCodec.date(fromStamp: row["created_at"] as? String) ?? Date(),
                          deletedAt: DateCodec.date(fromStamp: row["deleted_at"] as? String))
    }
}
