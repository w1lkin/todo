import Foundation

public enum SettingsKey {
    public static let appearance = "appearance"
    public static let lastBackupAt = "last_backup_at"
    public static let legacyImportDone = "legacy_import_done"
    public static let hiddenSidebarItems = "hidden_sidebar_items"
    public static let myDayThemeColor = "my_day_theme_color"
    public static let syncEnabled = "sync_enabled"
    public static let syncWorkerURL = "sync_worker_url"
}

public enum SidebarVisibility {
    public static let myDay = "myDay"
    public static let important = "important"
    public static let planned = "planned"
    public static let all = "all"
    public static let completed = "completed"
    public static let defaultHidden: Set<String> = [important, planned, all, completed]

    public static func list(_ id: String) -> String { "list:\(id)" }

    public static let smartItems: [(token: String, title: String)] = [
        (myDay, "我的一天"),
        (important, "重要"),
        (planned, "计划"),
        (all, "所有"),
        (completed, "已完成")
    ]
}

public final class SettingsRepository {
    private let db: SQLiteDB
    public init(db: SQLiteDB) { self.db = db }

    public func string(for key: String) throws -> String? {
        try db.query("SELECT value FROM settings WHERE key = ?;", [key]).first?["value"] as? String
    }

    public func setString(_ value: String, for key: String) throws {
        try db.execute("INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;", [key, value])
    }

    public func remove(_ key: String) throws {
        try db.execute("DELETE FROM settings WHERE key = ?;", [key])
    }

    public func int(for key: String) throws -> Int? { try string(for: key).flatMap(Int.init) }
    public func setInt(_ value: Int, for key: String) throws { try setString(String(value), for: key) }
    public func date(for key: String) throws -> Date? { try string(for: key).flatMap(DateCodec.date(fromStamp:)) }
    public func setDate(_ value: Date, for key: String) throws { try setString(DateCodec.stamp(value), for: key) }
}
