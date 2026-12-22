import Foundation

enum SettingsKey {
    static let appearance = "appearance"
    static let lastBackupAt = "last_backup_at"
    static let legacyImportDone = "legacy_import_done"
    static let hiddenSidebarItems = "hidden_sidebar_items"
}

enum SidebarVisibility {
    static let myDay = "myDay"
    static let important = "important"
    static let planned = "planned"
    static let all = "all"
    static let completed = "completed"
    static let defaultHidden: Set<String> = [important, planned, all, completed]

    static func list(_ id: String) -> String { "list:\(id)" }

    static let smartItems: [(token: String, title: String)] = [
        (myDay, "我的一天"),
        (important, "重要"),
        (planned, "计划"),
        (all, "所有"),
        (completed, "已完成")
    ]
}

final class SettingsRepository {
    private let db: SQLiteDB
    init(db: SQLiteDB) { self.db = db }

    func string(for key: String) throws -> String? {
        try db.query("SELECT value FROM settings WHERE key = ?;", [key]).first?["value"] as? String
    }

    func setString(_ value: String, for key: String) throws {
        try db.execute("INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;", [key, value])
    }

    func remove(_ key: String) throws {
        try db.execute("DELETE FROM settings WHERE key = ?;", [key])
    }

    func int(for key: String) throws -> Int? { try string(for: key).flatMap(Int.init) }
    func setInt(_ value: Int, for key: String) throws { try setString(String(value), for: key) }
    func date(for key: String) throws -> Date? { try string(for: key).flatMap(DateCodec.date(fromStamp:)) }
    func setDate(_ value: Date, for key: String) throws { try setString(DateCodec.stamp(value), for: key) }
}
