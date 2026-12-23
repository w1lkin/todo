@testable import TodoCore
import XCTest

final class LegacyImporterTests: XCTestCase {
    private var temp: URL!
    private var legacyPath: URL!
    private var attachmentsDir: URL!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("legacy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        legacyPath = temp.appendingPathComponent("userdatabase.db")
        attachmentsDir = temp.appendingPathComponent("legacy-attachments", isDirectory: true)
        try makeLegacyDatabase()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temp)
    }

    private func makeLegacyDatabase() throws {
        let db = try SQLiteDB(path: legacyPath.path)
        for sql in [
            "CREATE TABLE task_folders(local_id TEXT, name TEXT, theme_color TEXT, theme_background TEXT, position TEXT, sorting_order TEXT, sorting_direction TEXT, show_completed_tasks INTEGER, is_default INTEGER, deleted INTEGER);",
            "CREATE TABLE tasks(local_id TEXT, online_id TEXT, task_folder_local_id TEXT, subject TEXT, body_content TEXT, body_content_type TEXT, status TEXT, due_date TEXT, importance INTEGER, is_reminder_on INTEGER, reminder_datetime TEXT, recurrence_type TEXT, recurrence_interval INTEGER, recurrence_interval_type TEXT, recurrence_days_of_week TEXT, committed_date TEXT, committed_order TEXT, position TEXT, created_datetime TEXT, last_modified_date_time TEXT, completed_datetime TEXT, deleted INTEGER);",
            "CREATE TABLE steps(local_id TEXT, task_local_id TEXT, subject TEXT, completed INTEGER, position TEXT, created_datetime TEXT, deleted INTEGER);",
            "CREATE TABLE linked_entities(local_id TEXT, entity_type TEXT, display_name TEXT, web_link TEXT, task_local_id TEXT, deleted INTEGER);"
        ] { try db.execute(sql) }
        try db.execute("INSERT INTO task_folders VALUES(?,?,?,?,?,?,?,?,?,?);",
                       ["folder-1", "工作", "green", "mountain", "V", "IMPORTANCE", "DESCENDING", 0, 1, 0])
        try db.execute("INSERT INTO tasks VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);",
                       ["task-1", "online-1", "folder-1", "写周报 #工作", "<p>第一行<br>第二行 &amp; 更多</p>", "html", "NotStarted",
                        "2026-12-23T00:00:00.000", 1, 1, "2026-12-23T01:00:00.000", "weekly", 2, "", "[1,3]", "2026-12-22", "V1", "W", "2026-12-20T00:00:00.000", "2026-12-21T00:00:00.000", nil, 0])
        try db.execute("INSERT INTO tasks VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);",
                       ["task-2", "online-2", "folder-1", "已完成任务", "纯文本备注", "Text", "Completed", nil, 0, 0, nil, nil, 1, "", "", nil, nil, "X", "2026-12-19T00:00:00.000", "2026-12-20T00:00:00.000", "2026-12-20T02:00:00.000", 0])
        try db.execute("INSERT INTO steps VALUES(?,?,?,?,?,?,?);",
                       ["step-1", "task-1", "整理数据", 0, "V", "2026-12-20T00:00:00.000", 0])
        let taskDir = attachmentsDir.appendingPathComponent("acct-1").appendingPathComponent("task-1")
        try FileManager.default.createDirectory(at: taskDir, withIntermediateDirectories: true)
        try "附件内容".write(to: taskDir.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)
        try db.execute("INSERT INTO linked_entities VALUES(?,?,?,?,?,?);", ["le-1", "file", "note.txt", nil, "task-1", 0])
        try db.execute("INSERT INTO linked_entities VALUES(?,?,?,?,?,?);", ["le-2", "file", "gone.pdf", nil, "task-2", 0])
    }

    func testImportMapsAllEntitiesAndAttachments() throws {
        let dataDir = temp.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        let report = try LegacyImporter(db: db, dataDir: dataDir)
            .importLegacy(databasePath: legacyPath, attachmentsPath: attachmentsDir, now: Date())
        XCTAssertEqual(report.lists, 1)
        XCTAssertEqual(report.tasks, 2)
        XCTAssertEqual(report.steps, 1)
        XCTAssertEqual(report.attachments, 1)
        XCTAssertEqual(report.missingLocalFiles, ["gone.pdf"])

        let lists = try ListRepository(db: db).all()
        XCTAssertEqual(lists.first?.name, "工作")
        XCTAssertEqual(lists.first?.icon, ListIcon.defaultIcon)
        XCTAssertEqual(lists.first?.sortOrder, .importance)
        XCTAssertEqual(lists.first?.sortDirection, .desc)
        XCTAssertEqual(lists.first?.showCompleted, false)

        let repo = TaskRepository(db: db)
        let open = try XCTUnwrap(repo.allActiveTasks().first { $0.title == "写周报 #工作" })
        XCTAssertEqual(open.notes, "第一行\n第二行 & 更多")
        XCTAssertEqual(open.dueDate.map(DateCodec.day), "2026-12-23")
        XCTAssertEqual(open.importance, 1)
        XCTAssertNotNil(open.reminderAt)
        XCTAssertEqual(open.recurrence.type, .weekly)
        XCTAssertEqual(open.recurrence.interval, 2)
        XCTAssertEqual(open.recurrence.daysOfWeek, [1, 3])
        XCTAssertEqual(open.myDayDate, "2026-12-22")
        XCTAssertEqual(Set(try repo.tags(forTask: open.id)), ["工作"])

        let done = try XCTUnwrap(repo.allActiveTasks().first { $0.title == "已完成任务" })
        XCTAssertNotNil(done.completedAt)
        XCTAssertEqual(try StepRepository(db: db).steps(for: open.id).map(\.title), ["整理数据"])
        let attachments = try AttachmentRepository(db: db).attachments(for: open.id)
        XCTAssertEqual(attachments.count, 1)
        let stored = try XCTUnwrap(attachments.first)
        let fileURL = try XCTUnwrap(AttachmentStore(dataDir: dataDir).absoluteURL(forStoredPath: stored.storedPath))
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "附件内容")
    }

    func testImportIsIdempotentReplace() throws {
        let dataDir = temp.appendingPathComponent("data2", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        let importer = LegacyImporter(db: db, dataDir: dataDir)
        let first = try importer.importLegacy(databasePath: legacyPath, attachmentsPath: attachmentsDir, now: Date())
        let staleFile = dataDir.appendingPathComponent("attachments/stale/old.txt")
        try FileManager.default.createDirectory(at: staleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "stale".write(to: staleFile, atomically: true, encoding: .utf8)

        let second = try importer.importLegacy(databasePath: legacyPath, attachmentsPath: attachmentsDir, now: Date())
        XCTAssertEqual(second, first)
        XCTAssertEqual(second.tasks, 2)
        let tasks = try TaskRepository(db: db).allActiveTasks()
        XCTAssertEqual(tasks.count, 2)
        XCTAssertEqual(try ListRepository(db: db).all().count, 1)
        let tagNames = try db.query("SELECT name FROM tags;").compactMap { $0["name"] as? String }
        XCTAssertEqual(Set(tagNames), ["工作"])
        let steps = try tasks.reduce(0) { $0 + (try StepRepository(db: db).steps(for: $1.id).count) }
        XCTAssertEqual(steps, 1)
        let attachments = try tasks.reduce(0) { $0 + (try AttachmentRepository(db: db).attachments(for: $1.id).count) }
        XCTAssertEqual(attachments, 1)

        let attachmentsRoot = dataDir.appendingPathComponent("attachments", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: attachmentsRoot, includingPropertiesForKeys: nil)
            .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        XCTAssertEqual(files.map(\.lastPathComponent), ["note.txt"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleFile.path))
    }

    func testImportUsesStatusForCompletionInsteadOfStaleTimestamp() throws {
        let legacy = try SQLiteDB(path: legacyPath.path)
        try legacy.execute("INSERT INTO tasks VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);",
                           ["task-3", "online-3", "folder-1", "待办周期任务", "", "Text", "NotStarted",
                            nil, 0, 0, nil, "Weekly", 1, "", "", nil, nil, "V", "2026-12-18T00:00:00.000",
                            "2026-12-19T00:00:00.000", "2026-10-14T00:00:00.000", 0])

        let dataDir = temp.appendingPathComponent("data-status", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        let report = try LegacyImporter(db: db, dataDir: dataDir)
            .importLegacy(databasePath: legacyPath, attachmentsPath: attachmentsDir, now: Date())
        XCTAssertEqual(report.tasks, 3)

        let tasks = try TaskRepository(db: db).allActiveTasks()
        let recurringOpen = try XCTUnwrap(tasks.first { $0.title == "待办周期任务" })
        XCTAssertNil(recurringOpen.completedAt)
        let done = try XCTUnwrap(tasks.first { $0.title == "已完成任务" })
        XCTAssertNotNil(done.completedAt)
    }

    func testImportReportsProgress() throws {
        let dataDir = temp.appendingPathComponent("data3", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        var updates: [ImportProgress] = []
        _ = try LegacyImporter(db: db, dataDir: dataDir)
            .importLegacy(databasePath: legacyPath, attachmentsPath: attachmentsDir, now: Date(),
                          progress: { updates.append($0) })
        XCTAssertFalse(updates.isEmpty)
        XCTAssertEqual(updates.first?.fraction, 0.02)
        XCTAssertEqual(updates.last?.fraction, 1.0)
        XCTAssertEqual(updates.last?.message, "导入完成")
        for pair in zip(updates, updates.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.0.fraction, pair.1.fraction)
        }
    }

    func testImportPreservesMicrosoftToDoOrdering() throws {
        let legacy = try SQLiteDB(path: legacyPath.path)
        try legacy.execute("INSERT INTO task_folders VALUES(?,?,?,?,?,?,?,?,?,?);",
                           ["folder-2", "📁 列表A", "blue", "mountain", "2020-01-02T00:00:00.000",
                            "STORED_POSITION", "DESCENDING", 1, 0, 0])
        try legacy.execute("INSERT INTO task_folders VALUES(?,?,?,?,?,?,?,?,?,?);",
                           ["folder-3", "⭐ 列表B", "red", "mountain", "2020-01-01T00:00:00.000",
                            "BY_CREATION_DATE", "DESCENDING", 1, 0, 0])
        try legacy.execute("INSERT INTO tasks VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);",
                           ["task-3", "online-3", "folder-2", "旧任务", "", "Text", "NotStarted",
                            nil, 0, 0, nil, nil, 1, "", "", nil, nil, "2021-01-01T00:00:00.000",
                            "2021-01-01T00:00:00.000", "2021-01-01T00:00:00.000", nil, 0])
        try legacy.execute("INSERT INTO tasks VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);",
                           ["task-4", "online-4", "folder-2", "新任务", "", "Text", "NotStarted",
                            nil, 0, 0, nil, nil, 1, "", "", nil, nil, "2022-01-01T00:00:00.000",
                            "2022-01-01T00:00:00.000", "2022-01-01T00:00:00.000", nil, 0])
        try legacy.execute("INSERT INTO steps VALUES(?,?,?,?,?,?,?);",
                           ["step-2", "task-1", "第二步", 0, "T", "2026-12-21T00:00:00.000", 0])

        let dataDir = temp.appendingPathComponent("data4", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        _ = try LegacyImporter(db: db, dataDir: dataDir)
            .importLegacy(databasePath: legacyPath, attachmentsPath: nil, now: Date())

        let lists = try ListRepository(db: db).all()
        XCTAssertEqual(lists.map(\.name), ["工作", "列表A", "列表B"])
        XCTAssertEqual(lists.map(\.icon), [ListIcon.defaultIcon, "📁", "⭐"])
        XCTAssertEqual(lists[1].sortOrder, .position)
        XCTAssertEqual(lists[1].sortDirection, .desc)
        XCTAssertEqual(lists[2].sortOrder, .created)
        XCTAssertEqual(lists[2].sortDirection, .desc)

        let taskRepo = TaskRepository(db: db)
        XCTAssertEqual(try taskRepo.sortedIncompleteTasks(inList: lists[1]).map(\.title), ["新任务", "旧任务"])
        let open = try XCTUnwrap(taskRepo.allActiveTasks().first { $0.title == "写周报 #工作" })
        XCTAssertEqual(try StepRepository(db: db).steps(for: open.id).map(\.title), ["整理数据", "第二步"])
    }
}
