import Foundation

public enum Schema {
    public static let version: Int32 = 4

    public static func migrate(_ db: SQLiteDB) throws {
        let current = try db.userVersion()
        if current > version { throw DBError.unsupportedSchemaVersion(current) }
        if current < version {
            try db.transaction {
                if current < 1 {
                    for sql in v1Statements { try db.execute(sql) }
                }
                if current < 2 {
                    for sql in v2Statements { try db.execute(sql) }
                }
                if current < 3 {
                    for sql in v3Statements { try db.execute(sql) }
                    try splitLegacyListNames(db)
                }
                if current < 4 {
                    for sql in v4Statements { try db.execute(sql) }
                }
                try db.setUserVersion(version)
            }
        }
    }

    public static let v4Statements: [String] = [
        """
        CREATE TABLE IF NOT EXISTS sync_spaces (
            space_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            alias TEXT NOT NULL DEFAULT '',
            last_seq INTEGER NOT NULL DEFAULT 0,
            joined_at TEXT NOT NULL
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS crdt_fields (
            space_id TEXT NOT NULL,
            entity TEXT NOT NULL,
            entity_id TEXT NOT NULL,
            field TEXT NOT NULL,
            value TEXT,
            stamp TEXT NOT NULL,
            PRIMARY KEY (space_id, entity, entity_id, field)
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS outbox (
            op_id TEXT PRIMARY KEY,
            space_id TEXT NOT NULL,
            entity TEXT NOT NULL,
            entity_id TEXT NOT NULL,
            stamp TEXT NOT NULL,
            payload TEXT NOT NULL,
            created_at INTEGER NOT NULL
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_outbox_space ON outbox(space_id);",
        """
        CREATE TABLE IF NOT EXISTS sync_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS list_space (
            list_id TEXT PRIMARY KEY,
            space_id TEXT NOT NULL,
            owner_stamp TEXT NOT NULL
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS list_group_space (
            group_id TEXT PRIMARY KEY,
            space_id TEXT NOT NULL,
            owner_stamp TEXT NOT NULL
        );
        """
    ]

    public static let v3Statements: [String] = [
        "ALTER TABLE lists ADD COLUMN icon TEXT NOT NULL DEFAULT '';"
    ]

    private static func splitLegacyListNames(_ db: SQLiteDB) throws {
        let rows = try db.query("SELECT id, name FROM lists;")
        for row in rows {
            guard let id = row["id"] as? String,
                  let rawName = row["name"] as? String else { continue }
            let parsed = ListIcon.split(rawName)
            guard !parsed.icon.isEmpty else { continue }
            try db.execute("UPDATE lists SET name = ?, icon = ? WHERE id = ?;",
                           [parsed.name, parsed.icon, id])
        }
    }

    public static let v2Statements: [String] = [
        """
        CREATE TABLE IF NOT EXISTS list_groups (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            position TEXT NOT NULL,
            collapsed INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            deleted_at TEXT
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_list_groups_position ON list_groups(position);",
        "ALTER TABLE lists ADD COLUMN group_id TEXT;"
    ]

    public static let v1Statements: [String] = [
        """
        CREATE TABLE IF NOT EXISTS lists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            theme_color TEXT NOT NULL DEFAULT 'blue',
            theme_background TEXT NOT NULL DEFAULT 'mountain',
            position TEXT NOT NULL,
            sort_order TEXT NOT NULL DEFAULT 'position',
            sort_direction TEXT NOT NULL DEFAULT 'asc',
            show_completed INTEGER NOT NULL DEFAULT 1,
            is_default INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            deleted_at TEXT
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_lists_position ON lists(position);",
        """
        CREATE TABLE IF NOT EXISTS tasks (
            id TEXT PRIMARY KEY,
            list_id TEXT NOT NULL,
            title TEXT NOT NULL,
            notes TEXT NOT NULL DEFAULT '',
            completed_at TEXT,
            due_date TEXT,
            importance INTEGER NOT NULL DEFAULT 0,
            reminder_at TEXT,
            recurrence_type TEXT NOT NULL DEFAULT 'none',
            recurrence_interval INTEGER NOT NULL DEFAULT 1,
            recurrence_interval_type TEXT NOT NULL DEFAULT '',
            recurrence_days_of_week TEXT NOT NULL DEFAULT '',
            my_day_date TEXT,
            my_day_position TEXT,
            position TEXT NOT NULL,
            source TEXT NOT NULL DEFAULT 'manual',
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            deleted_at TEXT
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_tasks_list ON tasks(list_id, deleted_at);",
        "CREATE INDEX IF NOT EXISTS idx_tasks_due ON tasks(due_date);",
        "CREATE INDEX IF NOT EXISTS idx_tasks_my_day ON tasks(my_day_date);",
        "CREATE INDEX IF NOT EXISTS idx_tasks_important ON tasks(deleted_at, importance);",
        "CREATE INDEX IF NOT EXISTS idx_tasks_reminder ON tasks(reminder_at);",
        """
        CREATE TABLE IF NOT EXISTS steps (
            id TEXT PRIMARY KEY,
            task_id TEXT NOT NULL,
            title TEXT NOT NULL,
            completed INTEGER NOT NULL DEFAULT 0,
            position TEXT NOT NULL,
            created_at TEXT NOT NULL,
            deleted_at TEXT
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_steps_task ON steps(task_id, deleted_at);",
        """
        CREATE TABLE IF NOT EXISTS attachments (
            id TEXT PRIMARY KEY,
            task_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            display_name TEXT NOT NULL,
            stored_path TEXT NOT NULL DEFAULT '',
            web_link TEXT,
            mime TEXT,
            size INTEGER,
            created_at TEXT NOT NULL,
            deleted_at TEXT
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_attachments_task ON attachments(task_id, deleted_at);",
        """
        CREATE TABLE IF NOT EXISTS tags (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL UNIQUE
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS task_tags (
            task_id TEXT NOT NULL,
            tag_id TEXT NOT NULL,
            PRIMARY KEY (task_id, tag_id)
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_task_tags_tag ON task_tags(tag_id);",
        """
        CREATE TABLE IF NOT EXISTS settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        """
    ]
}
