# Todo（macOS 本地待办）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 交付一个不登录、纯本地的 macOS 待办应用 `Todo`，功能对齐 Microsoft To Do（列表、待办、步骤、提醒、重复、附件、备注、我的一天、智能列表、搜索、标签、备份），并把本机 Microsoft To Do 的旧数据完整迁入。

**Architecture:** SwiftPM 可执行工程，SwiftUI 三栏界面 + AppKit 辅助；`Models / Store / Services / Views / App` 分层，SQLite3 只出现在 `Store` 层；本地通知走 `UserNotifications`；附件复制进应用数据目录；旧库经 `LegacyImporter` 一次性替换导入。

**Tech Stack:** Swift 6 编译器（语言模式 v5）、SwiftUI、AppKit、SQLite3 C API、UserNotifications、UniformTypeIdentifiers；无第三方依赖。

**Spec:** `docs/superpowers/specs/2026-12-22-local-todo-design.md`

## Global Constraints

- 应用名 `Todo`；Bundle ID `local.welkin.todo`；数据目录 `~/Library/Application Support/Todo/`（`todo.sqlite`、`attachments/`、`backups/`）。
- 最低 macOS 14；开发机为 macOS 26.6.2 / arm64，已装完整 Xcode。
- 零第三方依赖；应用运行期不发起任何网络请求；不修改/不注入原 Microsoft To Do 应用。
- SQL 只能出现在 `Sources/Todo/Store/`；`Models` 为纯数据结构；`Views` 不直接访问 SQLite。
- 所有写操作走事务；任务/步骤/附件删除为软删除（`deleted_at`），支持 5 秒 Undo，启动时清理超过 30 天的软删除记录。
- 时间字段以本地时区 ISO8601 字符串存储（`DateCodec.stamp`），日期字段以本地 `yyyy-MM-dd` 存储（`DateCodec.day`）。
- 不自动生成/保存截图，UI 验证用人工冒烟清单。
- 每个任务完成后 `swift test` 必须通过并提交一次 git commit。

## File Structure

- `Package.swift` — SwiftPM 定义（product `Todo`，target `Todo`，test target `TodoTests`）
- `scripts/build-app.sh` — 构建并组装 `Todo.app`（Info.plist + ad-hoc 签名）
- `Sources/Todo/App/TodoApp.swift`、`AppDelegate.swift`、`AppCommands.swift`、`AppModel.swift`
- `Sources/Todo/Support/DateCodec.swift`、`FractionalPosition.swift`、`TagParser.swift`
- `Sources/Todo/Models/Models.swift`
- `Sources/Todo/Store/SQLite.swift`、`Schema.swift`、`SettingsRepository.swift`、`ListRepository.swift`、`TaskRepository.swift`、`TaskQueries.swift`、`StepRepository.swift`、`AttachmentRepository.swift`、`AttachmentStore.swift`
- `Sources/Todo/Services/NotificationPlanner.swift`、`NotificationService.swift`、`RecurrenceService.swift`、`HTMLConverter.swift`、`LegacyImporter.swift`、`BackupService.swift`
- `Sources/Todo/Views/ContentView.swift`、`SidebarView.swift`、`TaskListView.swift`、`TaskDetailView.swift`、`SmartListViews.swift`、`SearchView.swift`、`SettingsView.swift`
- `Tests/TodoTests/*.swift` — 与上面模块一一对应的单元测试

---

### Task 1: 工程骨架、打包脚本与 DateCodec

**Files:**
- Create: `Package.swift`
- Create: `scripts/build-app.sh`
- Create: `Sources/Todo/Support/DateCodec.swift`
- Create: `Sources/Todo/App/TodoApp.swift`
- Create: `Tests/TodoTests/DateCodecTests.swift`

**Interfaces:**
- Consumes: 无
- Produces: `DateCodec.calendar: Calendar`、`DateCodec.day(_:) -> String`、`DateCodec.date(fromDay:) -> Date?`、`DateCodec.stamp(_:) -> String`、`DateCodec.date(fromStamp:) -> Date?`、`DateCodec.startOfDay(_:) -> Date`、`DateCodec.addDays(_:to:) -> Date`

- [ ] **Step 1: 写失败的 DateCodec 测试**

```swift
// Tests/TodoTests/DateCodecTests.swift
import XCTest
@testable import Todo

final class DateCodecTests: XCTestCase {
    func testRoundTripDay() throws {
        let date = try XCTUnwrap(DateCodec.calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 15, minute: 30)))
        XCTAssertEqual(DateCodec.day(date), "2026-12-22")
        let parsed = try XCTUnwrap(DateCodec.date(fromDay: "2026-12-22"))
        XCTAssertEqual(DateCodec.day(parsed), "2026-12-22")
    }

    func testRoundTripStamp() throws {
        let date = try XCTUnwrap(DateCodec.calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9, minute: 5, second: 7)))
        let parsed = try XCTUnwrap(DateCodec.date(fromStamp: DateCodec.stamp(date)))
        XCTAssertEqual(parsed.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.01)
    }

    func testEmptyInputs() {
        XCTAssertNil(DateCodec.date(fromDay: nil))
        XCTAssertNil(DateCodec.date(fromDay: ""))
        XCTAssertNil(DateCodec.date(fromStamp: nil))
        XCTAssertNil(DateCodec.date(fromStamp: ""))
    }
}
```

- [ ] **Step 2: 创建 Package.swift 并运行测试确认失败**

```swift
// Package.swift
// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Todo",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Todo", targets: ["Todo"])
    ],
    targets: [
        .executableTarget(name: "Todo", path: "Sources/Todo"),
        .testTarget(name: "TodoTests", dependencies: ["Todo"], path: "Tests/TodoTests")
    ],
    swiftLanguageModes: [.v5]
)
```

Run: `swift test --filter DateCodecTests`
Expected: FAIL（找不到 `DateCodec` / 缺少 `Sources/Todo`）

- [ ] **Step 3: 实现 DateCodec**

```swift
// Sources/Todo/Support/DateCodec.swift
import Foundation

enum DateCodec {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let stampFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = calendar.timeZone
        return f
    }()

    private static let stampFallback: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = calendar.timeZone
        return f
    }()

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }

    static func date(fromDay s: String?) -> Date? {
        guard let s, s.count >= 10 else { return nil }
        return dayFormatter.date(from: String(s.prefix(10)))
    }

    static func stamp(_ date: Date) -> String { stampFormatter.string(from: date) }

    static func date(fromStamp s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return stampFormatter.date(from: s) ?? stampFallback.date(from: s)
    }

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    static func addDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }
}
```

- [ ] **Step 4: 加最小可运行 SwiftUI App 并跑测试**

```swift
// Sources/Todo/App/TodoApp.swift
import SwiftUI

@main
struct TodoApp: App {
    var body: some Scene {
        WindowGroup("Todo") {
            Text("Todo")
                .frame(minWidth: 900, minHeight: 560)
        }
    }
}
```

Run: `swift test --filter DateCodecTests`
Expected: PASS（3 个测试）

- [ ] **Step 5: 写打包脚本并验证 .app 能启动**

```bash
# scripts/build-app.sh
#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP_DIR="$PWD/Todo.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp ".build/release/Todo" "$APP_DIR/Contents/MacOS/Todo"
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Todo</string>
  <key>CFBundleDisplayName</key><string>Todo</string>
  <key>CFBundleIdentifier</key><string>local.welkin.todo</string>
  <key>CFBundleExecutable</key><string>Todo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --deep --sign - "$APP_DIR"
echo "Built $APP_DIR"
```

Run: `chmod +x scripts/build-app.sh && ./scripts/build-app.sh && open Todo.app`
Expected: 出现一个标题为 Todo 的窗口；`swift test` 全绿。

- [ ] **Step 6: 提交**

```bash
git add Package.swift scripts/build-app.sh Sources/Todo Tests/TodoTests
git commit -m "feat: 初始化 SwiftPM 工程、日期工具与应用打包脚本"
```

---

### Task 2: 通知计划纯逻辑、本地通知服务与 AppDelegate

**Files:**
- Create: `Sources/Todo/Services/NotificationPlanner.swift`
- Create: `Sources/Todo/Services/NotificationService.swift`
- Create: `Sources/Todo/App/AppDelegate.swift`
- Modify: `Sources/Todo/App/TodoApp.swift`
- Test: `Tests/TodoTests/NotificationPlannerTests.swift`

**Interfaces:**
- Consumes: `TaskItem`（Task 7 定义；本任务测试用一个最小 `TaskItem` 字面量，Task 7 Step 2 先落地 `Models.swift` 后本测试才编译——因此本任务实施前先执行 Task 7 Step 2 创建 `Sources/Todo/Models/Models.swift`，再回到本任务）
- Produces:
  - `NotificationPlan`、`NotificationAction(rawValue:) -> complete|snoozeHour|snoozeMorning`
  - `NotificationPlanner.identifier(taskId:)`、`taskId(fromIdentifier:)`、`plans(tasks:listNames:now:)`、`tomorrowMorning(from:calendar:)`
  - `NotificationService.shared.requestAuthorization() async -> Bool`、`sendTestNotification() async`、`registerCategories()`、`reschedule(tasks:listNames:) async`
  - `NotificationEventBus.shared.onAction: ((NotificationAction, String) -> Void)?`、`emit(_:taskId:)`

- [ ] **Step 1: 先创建 Models.swift（Task 7 的模型部分）**

```swift
// Sources/Todo/Models/Models.swift
import Foundation

enum RecurrenceType: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, daily, weekly, monthly, yearly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        }
    }
}

struct Recurrence: Equatable, Codable, Sendable {
    var type: RecurrenceType = .none
    var interval: Int = 1
    var intervalType: String = ""
    var daysOfWeek: [Int] = []
    var isActive: Bool { type != .none }
    static let none = Recurrence()
}

enum ListSortOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case position, created, due, importance, alpha
    var id: String { rawValue }
    var label: String {
        switch self {
        case .position: return "与列表顺序一致"
        case .created: return "创建日期"
        case .due: return "截止日期"
        case .importance: return "重要性"
        case .alpha: return "字母顺序"
        }
    }
}

enum SortDirection: String, Codable, Sendable {
    case asc, desc
}

struct TaskList: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var themeColor: String
    var themeBackground: String
    var position: String
    var sortOrder: ListSortOrder
    var sortDirection: SortDirection
    var showCompleted: Bool
    var isDefault: Bool
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
}

struct TaskItem: Identifiable, Equatable, Sendable {
    var id: String
    var listId: String
    var title: String
    var notes: String
    var completedAt: Date?
    var dueDate: Date?
    var importance: Int
    var reminderAt: Date?
    var recurrence: Recurrence
    var myDayDate: String?
    var myDayPosition: String?
    var position: String
    var source: String
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var isCompleted: Bool { completedAt != nil }
    var isImportant: Bool { importance != 0 }
}

struct Step: Identifiable, Equatable, Sendable {
    var id: String
    var taskId: String
    var title: String
    var completed: Bool
    var position: String
    var createdAt: Date
    var deletedAt: Date?
}

enum AttachmentKind: String, Codable, Sendable {
    case file, image, link
}

struct Attachment: Identifiable, Equatable, Sendable {
    var id: String
    var taskId: String
    var kind: AttachmentKind
    var displayName: String
    var storedPath: String
    var webLink: String?
    var mime: String?
    var size: Int64?
    var createdAt: Date
    var deletedAt: Date?
}
```

- [ ] **Step 2: 写失败的 NotificationPlanner 测试**

```swift
// Tests/TodoTests/NotificationPlannerTests.swift
import XCTest
@testable import Todo

final class NotificationPlannerTests: XCTestCase {
    private func makeTask(id: String, reminder: Date?, completedAt: Date? = nil, deletedAt: Date? = nil) -> TaskItem {
        TaskItem(id: id, listId: "L1", title: "买牛奶", notes: "", completedAt: completedAt, dueDate: nil,
                 importance: 0, reminderAt: reminder, recurrence: .none, myDayDate: nil, myDayPosition: nil,
                 position: "V", source: "manual", createdAt: Date(timeIntervalSince1970: 0),
                 updatedAt: Date(timeIntervalSince1970: 0), deletedAt: deletedAt)
    }

    func testPlansFiltersPastCompletedDeletedAndSortsByFireDate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let soon = now.addingTimeInterval(60)
        let later = now.addingTimeInterval(3600)
        let tasks = [
            makeTask(id: "past", reminder: now.addingTimeInterval(-1)),
            makeTask(id: "done", reminder: soon, completedAt: now),
            makeTask(id: "deleted", reminder: soon, deletedAt: now),
            makeTask(id: "none", reminder: nil),
            makeTask(id: "b", reminder: later),
            makeTask(id: "a", reminder: soon)
        ]
        let plans = NotificationPlanner.plans(tasks: tasks, listNames: ["L1": "工作"], now: now)
        XCTAssertEqual(plans.map(\.taskId), ["a", "b"])
        XCTAssertEqual(plans[0].identifier, "task.a")
        XCTAssertEqual(plans[0].title, "买牛奶")
        XCTAssertEqual(plans[0].body, "工作")
        XCTAssertEqual(plans[0].fireDate, soon)
    }

    func testIdentifierRoundTripAndInvalid() {
        XCTAssertEqual(NotificationPlanner.identifier(taskId: "abc"), "task.abc")
        XCTAssertEqual(NotificationPlanner.taskId(fromIdentifier: "task.abc"), "abc")
        XCTAssertNil(NotificationPlanner.taskId(fromIdentifier: "other.abc"))
    }

    func testTomorrowMorningIsNextDayAtNine() throws {
        let calendar = DateCodec.calendar
        let base = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 23, minute: 10)))
        let result = NotificationPlanner.tomorrowMorning(from: base, calendar: calendar)
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: result)
        XCTAssertEqual(c.year, 2026)
        XCTAssertEqual(c.month, 12)
        XCTAssertEqual(c.day, 23)
        XCTAssertEqual(c.hour, 9)
        XCTAssertEqual(c.minute, 0)
    }
}
```

- [ ] **Step 3: 运行测试确认失败**

Run: `swift test --filter NotificationPlannerTests`
Expected: FAIL（`NotificationPlanner` 未定义）

- [ ] **Step 4: 实现 NotificationPlanner 与 NotificationService、AppDelegate、事件总线**

```swift
// Sources/Todo/Services/NotificationPlanner.swift
import Foundation

struct NotificationPlan: Equatable {
    let identifier: String
    let taskId: String
    let title: String
    let body: String
    let fireDate: Date
}

enum NotificationAction: String {
    case complete
    case snoozeHour
    case snoozeMorning
}

enum NotificationPlanner {
    static let prefix = "task."
    static let categoryIdentifier = "TASK"
    static let completeAction = "TODO_COMPLETE"
    static let snoozeHourAction = "TODO_SNOOZE_1H"
    static let snoozeMorningAction = "TODO_SNOOZE_MORNING"

    static func identifier(taskId: String) -> String { prefix + taskId }

    static func taskId(fromIdentifier identifier: String) -> String? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return String(identifier.dropFirst(prefix.count))
    }

    static func plans(tasks: [TaskItem], listNames: [String: String], now: Date = Date()) -> [NotificationPlan] {
        tasks.filter { $0.deletedAt == nil && $0.completedAt == nil }
            .compactMap { task in
                guard let reminder = task.reminderAt, reminder > now else { return nil }
                let title = task.title.isEmpty ? "未命名任务" : task.title
                let body = listNames[task.listId] ?? "Todo"
                return NotificationPlan(identifier: identifier(taskId: task.id), taskId: task.id,
                                        title: title, body: body, fireDate: reminder)
            }
            .sorted { $0.fireDate < $1.fireDate }
    }

    static func tomorrowMorning(from date: Date, calendar: Calendar = DateCodec.calendar) -> Date {
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: nextDay) ?? nextDay
    }

    static func snoozeOneHour(from date: Date) -> Date { date.addingTimeInterval(3600) }
}
```

```swift
// Sources/Todo/Services/NotificationService.swift
import Foundation
import UserNotifications

final class NotificationService {
    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()

    private init() {}

    func registerCategories() {
        let complete = UNNotificationAction(identifier: NotificationPlanner.completeAction, title: "完成")
        let hour = UNNotificationAction(identifier: NotificationPlanner.snoozeHourAction, title: "延后 1 小时")
        let morning = UNNotificationAction(identifier: NotificationPlanner.snoozeMorningAction, title: "延后到明天上午")
        let category = UNNotificationCategory(identifier: NotificationPlanner.categoryIdentifier,
                                              actions: [complete, hour, morning], intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func reschedule(tasks: [TaskItem], listNames: [String: String]) async {
        let plans = NotificationPlanner.plans(tasks: tasks, listNames: listNames)
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map(\.identifier).filter { $0.hasPrefix(NotificationPlanner.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for plan in plans {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.sound = .default
            content.categoryIdentifier = NotificationPlanner.categoryIdentifier
            content.userInfo = ["taskId": plan.taskId]
            let comps = DateCodec.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: plan.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: plan.identifier, content: content, trigger: trigger))
        }
    }

    func sendTestNotification() async {
        let content = UNMutableNotificationContent()
        content.title = "Todo 测试通知"
        content.body = "本地通知可用。"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "test.\(UUID().uuidString)", content: content, trigger: trigger))
    }
}

final class NotificationEventBus {
    static let shared = NotificationEventBus()
    var onAction: ((NotificationAction, String) -> Void)?
    private init() {}

    func emit(_ action: NotificationAction, taskId: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onAction?(action, taskId)
        }
    }
}
```

```swift
// Sources/Todo/App/AppDelegate.swift
import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NotificationService.shared.registerCategories()
        NSApp.setActivationPolicy(.regular)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let taskId = response.notification.request.content.userInfo["taskId"] as? String ?? ""
        let action: NotificationAction?
        switch response.actionIdentifier {
        case NotificationPlanner.completeAction: action = .complete
        case NotificationPlanner.snoozeHourAction: action = .snoozeHour
        case NotificationPlanner.snoozeMorningAction: action = .snoozeMorning
        default: action = nil
        }
        if let action {
            NotificationEventBus.shared.emit(action, taskId: taskId)
        }
    }
}
```

```swift
// Sources/Todo/App/TodoApp.swift（替换为带 Delegate 与 --notify-spike 验证入口）
import SwiftUI

@main
struct TodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Todo") {
            Text("Todo")
                .frame(minWidth: 900, minHeight: 560)
                .task {
                    if CommandLine.arguments.contains("--notify-spike") {
                        if await NotificationService.shared.requestAuthorization() {
                            await NotificationService.shared.sendTestNotification()
                        }
                    }
                }
        }
    }
}
```

- [ ] **Step 5: 跑测试并做真实通知 spike**

Run: `swift test --filter NotificationPlannerTests`
Expected: PASS（3 个测试）

Run: `./scripts/build-app.sh && open -a "$PWD/Todo.app" --args --notify-spike`
Expected: 弹出系统通知授权；允许后约 2 秒出现「Todo 测试通知」横幅。若无法弹出：把 `Todo.app` 复制到 `/Applications` 再试；仍失败则在计划外记录为阻塞项，先继续其它任务。

- [ ] **Step 6: 提交**

```bash
git add Sources/Todo Tests/TodoTests
git commit -m "feat: 本地通知计划、通知服务与通知代理"
```

---

### Task 3: SQLite 封装、Schema v1 与 SettingsRepository

**Files:**
- Create: `Sources/Todo/Store/SQLite.swift`
- Create: `Sources/Todo/Store/Schema.swift`
- Create: `Sources/Todo/Store/SettingsRepository.swift`
- Test: `Tests/TodoTests/SQLiteTests.swift`

**Interfaces:**
- Consumes: `DateCodec`
- Produces:
  - `DBError`
  - `SQLiteDB(path:) throws`、`execute(_:_:)`、`query(_:_:) throws -> [[String: Any?]]`、`transaction<T>(_:) throws -> T`、`vacuumInto(path:)`、`userVersion() throws -> Int32`、`setUserVersion(_:)`
  - `Schema.version: Int32 = 1`、`Schema.migrate(_ db: SQLiteDB) throws`
  - `SettingsRepository(db:)`、`string(for:)`、`setString(_:for:)`、`int(for:)`、`setInt(_:for:)`、`date(for:)`、`setDate(_:for:)`、`remove(_:)`

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/SQLiteTests.swift
import XCTest
@testable import Todo

final class SQLiteTests: XCTestCase {
    private func tempDBPath() -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("todo-test-\(UUID().uuidString).sqlite").path
    }

    func testSchemaCreatesTablesAndVersion() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        XCTAssertEqual(try db.userVersion(), 1)
        let tables = try db.query("SELECT name FROM sqlite_master WHERE type='table';")
            .compactMap { $0["name"] as? String }
        for expected in ["lists", "tasks", "steps", "attachments", "tags", "task_tags", "settings"] {
            XCTAssertTrue(tables.contains(expected), "缺少表 \(expected)")
        }
        try Schema.migrate(db) // 幂等
    }

    func testUnsupportedSchemaVersionThrows() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try db.setUserVersion(99)
        XCTAssertThrowsError(try Schema.migrate(db)) { error in
            XCTAssertEqual(error as? DBError, .unsupportedSchemaVersion(99))
        }
    }

    func testTransactionRollsBack() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        XCTAssertThrowsError(try db.transaction {
            try db.execute("INSERT INTO settings(key, value) VALUES(?, ?);", ["k", "v"])
            throw DBError.step("boom")
        })
        XCTAssertNil(try SettingsRepository(db: db).string(for: "k"))
    }

    func testSettingsRoundTrip() throws {
        let db = try SQLiteDB(path: tempDBPath())
        try Schema.migrate(db)
        let repo = SettingsRepository(db: db)
        try repo.setString("dark", for: "appearance")
        XCTAssertEqual(try repo.string(for: "appearance"), "dark")
        try repo.setString("light", for: "appearance")
        XCTAssertEqual(try repo.string(for: "appearance"), "light")
        try repo.setInt(7, for: "n")
        XCTAssertEqual(try repo.int(for: "n"), 7)
        let d = Date(timeIntervalSince1970: 1_800_000_000)
        try repo.setDate(d, for: "last")
        XCTAssertEqual(try repo.date(for: "last")?.timeIntervalSince1970 ?? 0, d.timeIntervalSince1970, accuracy: 0.01)
        try repo.remove("n")
        XCTAssertNil(try repo.int(for: "n"))
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter SQLiteTests`
Expected: FAIL（`SQLiteDB` 未定义）

- [ ] **Step 3: 实现 SQLiteDB、Schema、SettingsRepository**

```swift
// Sources/Todo/Store/SQLite.swift
import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum DBError: Error, LocalizedError, Equatable {
    case open(String)
    case prepare(String)
    case step(String)
    case unsupportedParameter(String)
    case unsupportedSchemaVersion(Int32)

    var errorDescription: String? {
        switch self {
        case .open(let m): return "数据库打开失败：\(m)"
        case .prepare(let m): return "SQL 准备失败：\(m)"
        case .step(let m): return "SQL 执行失败：\(m)"
        case .unsupportedParameter(let m): return "不支持的参数类型：\(m)"
        case .unsupportedSchemaVersion(let v): return "数据库版本 \(v) 高于当前程序支持的版本"
        }
    }
}

final class SQLiteDB {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()

    init(path: String) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &db, flags, nil) != SQLITE_OK {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(db)
            throw DBError.open(msg)
        }
        handle = db
        try execute("PRAGMA foreign_keys = ON;")
        try execute("PRAGMA journal_mode = WAL;")
    }

    deinit { if let handle { sqlite3_close(handle) } }

    func execute(_ sql: String, _ params: [Any?] = []) throws {
        lock.lock(); defer { lock.unlock() }
        let stmt = try prepareLocked(sql, params)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw DBError.step(errorMessage()) }
    }

    func query(_ sql: String, _ params: [Any?] = []) throws -> [[String: Any?]] {
        lock.lock(); defer { lock.unlock() }
        let stmt = try prepareLocked(sql, params)
        defer { sqlite3_finalize(stmt) }
        var rows: [[String: Any?]] = []
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW {
            var row: [String: Any?] = [:]
            for i in 0..<sqlite3_column_count(stmt) {
                let name = String(cString: sqlite3_column_name(stmt, i))
                switch sqlite3_column_type(stmt, i) {
                case SQLITE_INTEGER: row[name] = Int(sqlite3_column_int64(stmt, i))
                case SQLITE_FLOAT: row[name] = sqlite3_column_double(stmt, i)
                case SQLITE_TEXT: row[name] = sqlite3_column_text(stmt, i).map { String(cString: $0) }
                default: row[name] = nil
                }
            }
            rows.append(row)
            rc = sqlite3_step(stmt)
        }
        guard rc == SQLITE_DONE else { throw DBError.step(errorMessage()) }
        return rows
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE;")
        do {
            let result = try body()
            try execute("COMMIT;")
            return result
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func vacuumInto(path: String) throws {
        let escaped = path.replacingOccurrences(of: "'", with: "''")
        try execute("VACUUM INTO '\(escaped)';")
    }

    func userVersion() throws -> Int32 {
        let rows = try query("PRAGMA user_version;")
        return Int32(rows.first?.values.compactMap { $0 as? Int }.first ?? 0)
    }

    func setUserVersion(_ version: Int32) throws {
        try execute("PRAGMA user_version = \(version);")
    }

    private func prepareLocked(_ sql: String, _ params: [Any?]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw DBError.prepare(errorMessage())
        }
        for (index, value) in params.enumerated() {
            let i = Int32(index + 1)
            switch value {
            case nil: sqlite3_bind_null(stmt, i)
            case let v as String: sqlite3_bind_text(stmt, i, v, -1, SQLITE_TRANSIENT)
            case let v as Int: sqlite3_bind_int64(stmt, i, Int64(v))
            case let v as Int64: sqlite3_bind_int64(stmt, i, v)
            case let v as Double: sqlite3_bind_double(stmt, i, v)
            case let v as Bool: sqlite3_bind_int(stmt, i, v ? 1 : 0)
            case let v as Any:
                sqlite3_finalize(stmt)
                throw DBError.unsupportedParameter(String(describing: type(of: v)))
            }
        }
        return stmt
    }

    private func errorMessage() -> String {
        handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
    }
}
```

```swift
// Sources/Todo/Store/Schema.swift
import Foundation

enum Schema {
    static let version: Int32 = 1

    static func migrate(_ db: SQLiteDB) throws {
        let current = try db.userVersion()
        if current > version { throw DBError.unsupportedSchemaVersion(current) }
        if current < version {
            try db.transaction {
                for sql in v1Statements { try db.execute(sql) }
                try db.setUserVersion(version)
            }
        }
    }

    static let v1Statements: [String] = [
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
```

```swift
// Sources/Todo/Store/SettingsRepository.swift
import Foundation

enum SettingsKey {
    static let appearance = "appearance"
    static let lastBackupAt = "last_backup_at"
    static let legacyImportDone = "legacy_import_done"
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

    func int(for key: String) throws -> Int? { string(for: key).flatMap(Int.init) }
    func setInt(_ value: Int, for key: String) throws { try setString(String(value), for: key) }
    func date(for key: String) throws -> Date? { string(for: key).flatMap(DateCodec.date(fromStamp:)) }
    func setDate(_ value: Date, for key: String) throws { try setString(DateCodec.stamp(value), for: key) }
}
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter SQLiteTests`
Expected: PASS（4 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Store Tests/TodoTests/SQLiteTests.swift
git commit -m "feat: 增加 SQLite 封装、Schema v1 与设置仓储"
```

---

### Task 4: 字符串分数排序位 FractionalPosition

**Files:**
- Create: `Sources/Todo/Support/FractionalPosition.swift`
- Test: `Tests/TodoTests/FractionalPositionTests.swift`

**Interfaces:**
- Consumes: 无
- Produces: `FractionalPosition.between(_ lower: String?, _ upper: String?) -> String`

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/FractionalPositionTests.swift
import XCTest
@testable import Todo

final class FractionalPositionTests: XCTestCase {
    func testFirstPositionIsMiddle() {
        XCTAssertEqual(FractionalPosition.between(nil, nil), "V")
    }

    func testBetweenBounds() {
        let a = FractionalPosition.between(nil, "V")
        let b = FractionalPosition.between("V", nil)
        XCTAssertTrue(a < "V")
        XCTAssertTrue("V" < b)
    }

    func testAdjacentPositionsStillHaveRoom() {
        let mid = FractionalPosition.between("V", "W")
        XCTAssertTrue("V" < mid)
        XCTAssertTrue(mid < "W")
    }

    func testRepeatedInsertionAtFrontKeepsOrder() {
        var positions: [String] = [FractionalPosition.between(nil, nil)]
        for _ in 0..<50 {
            let next = FractionalPosition.between(nil, positions.first)
            positions.insert(next, at: 0)
        }
        XCTAssertEqual(positions, positions.sorted())
        XCTAssertEqual(Set(positions).count, positions.count)
    }

    func testRepeatedInsertionAtEndKeepsOrder() {
        var positions: [String] = [FractionalPosition.between(nil, nil)]
        for _ in 0..<50 {
            let next = FractionalPosition.between(positions.last, nil)
            positions.append(next)
        }
        XCTAssertEqual(positions, positions.sorted())
        XCTAssertEqual(Set(positions).count, positions.count)
    }

    func testRepeatedInsertionBetweenTwoPositions() {
        let lower = "V"
        var upper = FractionalPosition.between("V", nil)
        var inserted: [String] = []
        for _ in 0..<30 {
            let mid = FractionalPosition.between(lower, upper)
            XCTAssertTrue(lower < mid && mid < upper)
            inserted.append(mid)
            upper = mid
        }
        XCTAssertEqual(inserted, inserted.sorted())
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter FractionalPositionTests`
Expected: FAIL（`FractionalPosition` 未定义）

- [ ] **Step 3: 实现 FractionalPosition**

```swift
// Sources/Todo/Support/FractionalPosition.swift
import Foundation

enum FractionalPosition {
    private static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
    private static let radix = alphabet.count

    static func between(_ lower: String?, _ upper: String?) -> String {
        let a = (lower ?? "").map(digit)
        let b = upper.map { $0.map(digit) }
        return midpoint(a, b)
    }

    private static func digit(_ c: Character) -> Int {
        alphabet.firstIndex(of: c) ?? 0
    }

    private static func midpoint(_ a: [Int], _ b: [Int]?) -> String {
        var result = ""
        var i = 0
        while true {
            let da = i < a.count ? a[i] : 0
            let db = (b != nil && i < b!.count) ? b![i] : radix
            if da == db {
                result.append(alphabet[da])
                i += 1
                continue
            }
            if db - da >= 2 {
                result.append(alphabet[(da + db) / 2])
                return result
            }
            result.append(alphabet[da])
            let tail = i + 1 < a.count ? Array(a[(i + 1)...]) : []
            return result + openMidpoint(tail)
        }
    }

    private static func openMidpoint(_ a: [Int]) -> String {
        var result = ""
        var i = 0
        while true {
            let da = i < a.count ? a[i] : 0
            if da < radix - 1 {
                result.append(alphabet[(da + radix) / 2])
                return result
            }
            result.append(alphabet[da])
            i += 1
        }
    }
}
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter FractionalPositionTests`
Expected: PASS（6 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Support/FractionalPosition.swift Tests/TodoTests/FractionalPositionTests.swift
git commit -m "feat: 实现字符串分数排序位"
```

---

### Task 5: 标签解析 TagParser

**Files:**
- Create: `Sources/Todo/Support/TagParser.swift`
- Test: `Tests/TodoTests/TagParserTests.swift`

**Interfaces:**
- Consumes: 无
- Produces: `TagParser.tags(in text: String) -> [String]`（按出现顺序、去重、统一小写）

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/TagParserTests.swift
import XCTest
@testable import Todo

final class TagParserTests: XCTestCase {
    func testParsesMultipleTagsInOrderDeduplicated() {
        XCTAssertEqual(TagParser.tags(in: "买 #牛奶 和 #水果，再买 #牛奶"), ["牛奶", "水果"])
    }

    func testIgnoresHashInsideWord() {
        XCTAssertEqual(TagParser.tags(in: "C#开发 和 foo#bar"), [])
    }

    func testSupportsUnderscoreNumbersAndLatinLowercased() {
        XCTAssertEqual(TagParser.tags(in: "#Work_1 #APIv2"), ["work_1", "apiv2"])
    }

    func testStopsAtPunctuation() {
        XCTAssertEqual(TagParser.tags(in: "#今日, #重要！"), ["今日", "重要"])
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter TagParserTests`
Expected: FAIL（`TagParser` 未定义）

- [ ] **Step 3: 实现 TagParser**

```swift
// Sources/Todo/Support/TagParser.swift
import Foundation

enum TagParser {
    static func tags(in text: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        var token = ""
        var inTag = false
        var previous: Character = " "

        func flush() {
            if inTag && !token.isEmpty {
                let name = token.lowercased()
                if seen.insert(name).inserted { result.append(name) }
            }
            token = ""
            inTag = false
        }

        for ch in text {
            if ch == "#" {
                flush()
                if !isTagChar(previous) { inTag = true }
            } else if inTag && isTagChar(ch) {
                token.append(ch)
            } else {
                flush()
            }
            previous = ch
        }
        flush()
        return result
    }

    private static func isTagChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_"
    }
}
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter TagParserTests`
Expected: PASS（4 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Support/TagParser.swift Tests/TodoTests/TagParserTests.swift
git commit -m "feat: 实现 #标签解析"
```

---

### Task 6: 重复规则 RecurrenceService

**Files:**
- Create: `Sources/Todo/Services/RecurrenceService.swift`
- Test: `Tests/TodoTests/RecurrenceServiceTests.swift`

**Interfaces:**
- Consumes: `Recurrence`、`TaskItem`（Task 2 Step 1 已创建 `Models.swift`）、`DateCodec`
- Produces:
  - `RecurrenceService.nextDueDate(after due: Date, rule: Recurrence, now: Date, calendar: Calendar = DateCodec.calendar) -> Date`
  - `RecurrenceService.nextInstance(of task: TaskItem, newId: String, now: Date = Date(), calendar: Calendar = DateCodec.calendar) -> TaskItem?`

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/RecurrenceServiceTests.swift
import XCTest
@testable import Todo

final class RecurrenceServiceTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func testDailyWithInterval() {
        let due = date(2026, 12, 20)
        let now = date(2026, 12, 22)
        let rule = Recurrence(type: .daily, interval: 2)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: now, calendar: calendar), date(2026, 12, 24))
    }

    func testEarlyReminderFutureDueAdvancesOneInterval() {
        let due = date(2026, 12, 30)
        let now = date(2026, 12, 22)
        let rule = Recurrence(type: .daily, interval: 3)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: now, calendar: calendar), date(2027, 1, 2))
    }

    func testWeeklyOnSpecifiedWeekdays() {
        // 2026-12-21 是周一
        let due = date(2026, 12, 21)
        let now = date(2026, 12, 21)
        let rule = Recurrence(type: .weekly, interval: 1, daysOfWeek: [1, 3, 5])
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: now, calendar: calendar), date(2026, 12, 23))
        XCTAssertEqual(RecurrenceService.nextDueDate(after: date(2026, 12, 23), rule: rule, now: now, calendar: calendar), date(2026, 12, 25))
        XCTAssertEqual(RecurrenceService.nextDueDate(after: date(2026, 12, 25), rule: rule, now: now, calendar: calendar), date(2026, 12, 28))
    }

    func testWeeklyWithIntervalSkipsWeeks() {
        let due = date(2026, 12, 21) // 周一
        let rule = Recurrence(type: .weekly, interval: 2, daysOfWeek: [1])
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: due, calendar: calendar), date(2027, 1, 4))
    }

    func testMonthlyClampsToLastDay() {
        let due = date(2026, 1, 31)
        let rule = Recurrence(type: .monthly)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: due, calendar: calendar), date(2026, 2, 28))
    }

    func testYearlyClampsLeapDay() {
        let due = date(2024, 2, 29)
        let rule = Recurrence(type: .yearly)
        XCTAssertEqual(RecurrenceService.nextDueDate(after: due, rule: rule, now: due, calendar: calendar), date(2025, 2, 28))
    }

    func testNextInstancePreservesOffsetAndClearsState() {
        let due = date(2026, 12, 22)
        let reminder = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: due)!
        var task = TaskItem(id: "old", listId: "L1", title: "周报", notes: "备注", completedAt: due, dueDate: due,
                            importance: 1, reminderAt: reminder,
                            recurrence: Recurrence(type: .daily, interval: 1),
                            myDayDate: "2026-12-22", myDayPosition: "V", position: "V", source: "manual",
                            createdAt: due, updatedAt: due, deletedAt: nil)
        task.completedAt = date(2026, 12, 22)
        let next = RecurrenceService.nextInstance(of: task, newId: "new", now: due, calendar: calendar)
        XCTAssertNotNil(next)
        XCTAssertEqual(next?.id, "new")
        XCTAssertNil(next?.completedAt)
        XCTAssertNil(next?.myDayDate)
        XCTAssertEqual(next?.dueDate, date(2026, 12, 23))
        XCTAssertEqual(next?.reminderAt, calendar.date(bySettingHour: 9, minute: 30, second: 0, of: date(2026, 12, 23)))
        XCTAssertEqual(next?.source, "recurrence")
        XCTAssertEqual(next?.recurrence, task.recurrence)
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter RecurrenceServiceTests`
Expected: FAIL（`RecurrenceService` 未定义）

- [ ] **Step 3: 实现 RecurrenceService**

```swift
// Sources/Todo/Services/RecurrenceService.swift
import Foundation

enum RecurrenceService {
    static func nextDueDate(after due: Date, rule: Recurrence, now: Date,
                            calendar: Calendar = DateCodec.calendar) -> Date {
        let anchor = calendar.startOfDay(for: due)
        let threshold = max(anchor, calendar.startOfDay(for: now))
        switch rule.type {
        case .none:
            return anchor
        case .daily:
            let interval = max(1, rule.interval)
            let days = calendar.dateComponents([.day], from: anchor, to: threshold).day ?? 0
            let steps = days / interval + 1
            return calendar.date(byAdding: .day, value: steps * interval, to: anchor) ?? anchor
        case .weekly:
            let interval = max(1, rule.interval)
            let days = rule.daysOfWeek.isEmpty ? [isoWeekday(anchor, calendar)] : rule.daysOfWeek
            let anchorWeekStart = startOfWeek(anchor, calendar)
            var candidate = anchor
            while true {
                candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
                let weekDays = calendar.dateComponents([.day], from: anchorWeekStart, to: startOfWeek(candidate, calendar)).day ?? 0
                let weeks = weekDays / 7
                if candidate > threshold, weeks % interval == 0, days.contains(isoWeekday(candidate, calendar)) {
                    return candidate
                }
            }
        case .monthly:
            let interval = max(1, rule.interval)
            let ac = calendar.dateComponents([.year, .month, .day], from: anchor)
            let day = ac.day ?? 1
            let anchorIndex = (ac.year ?? 0) * 12 + ((ac.month ?? 1) - 1)
            let tc = calendar.dateComponents([.year, .month], from: threshold)
            let thresholdIndex = (tc.year ?? 0) * 12 + ((tc.month ?? 1) - 1)
            var k = max(1, (thresholdIndex - anchorIndex) / interval)
            while true {
                let index = anchorIndex + k * interval
                let year = index / 12
                let month = index % 12 + 1
                var comps = DateComponents(year: year, month: month, day: 1)
                guard let first = calendar.date(from: comps),
                      let range = calendar.range(of: .day, in: .month, for: first) else { return anchor }
                comps.day = min(day, range.count)
                if let candidate = calendar.date(from: comps), candidate > threshold { return candidate }
                k += 1
            }
        case .yearly:
            let interval = max(1, rule.interval)
            let ac = calendar.dateComponents([.year, .month, .day], from: anchor)
            let month = ac.month ?? 1
            let day = ac.day ?? 1
            let thresholdYear = calendar.component(.year, from: threshold)
            var k = max(1, (thresholdYear - (ac.year ?? 0)) / interval)
            while true {
                let year = (ac.year ?? 0) + k * interval
                var comps = DateComponents(year: year, month: month, day: 1)
                guard let first = calendar.date(from: comps),
                      let range = calendar.range(of: .day, in: .month, for: first) else { return anchor }
                comps.day = min(day, range.count)
                if let candidate = calendar.date(from: comps), candidate > threshold { return candidate }
                k += 1
            }
        }
    }

    static func nextInstance(of task: TaskItem, newId: String, now: Date = Date(),
                             calendar: Calendar = DateCodec.calendar) -> TaskItem? {
        guard task.recurrence.isActive else { return nil }
        let baseDue = task.dueDate ?? calendar.startOfDay(for: now)
        let nextDue = nextDueDate(after: baseDue, rule: task.recurrence, now: now, calendar: calendar)
        let offset = task.reminderAt.map { $0.timeIntervalSince(baseDue) }
        var next = task
        next.id = newId
        next.position = ""
        next.dueDate = nextDue
        next.reminderAt = offset.map { nextDue.addingTimeInterval($0) }
        next.myDayDate = nil
        next.myDayPosition = nil
        next.completedAt = nil
        next.createdAt = now
        next.updatedAt = now
        next.deletedAt = nil
        next.source = "recurrence"
        return next
    }

    private static func isoWeekday(_ date: Date, _ calendar: Calendar) -> Int {
        let weekday = calendar.component(.weekday, from: date) // 1=周日...7=周六
        return (weekday + 5) % 7 + 1 // 1=周一...7=周日
    }

    private static func startOfWeek(_ date: Date, _ calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let offset = isoWeekday(day, calendar) - 1
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }
}
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter RecurrenceServiceTests`
Expected: PASS（8 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Services/RecurrenceService.swift Tests/TodoTests/RecurrenceServiceTests.swift
git commit -m "feat: 实现重复规则下次日期与下一实例生成"
```

---

### Task 7: ListRepository 与 TaskRepository（CRUD、排序位、软删除、标签同步）

**Files:**
- Create: `Sources/Todo/Store/ListRepository.swift`
- Create: `Sources/Todo/Store/TaskRepository.swift`
- Test: `Tests/TodoTests/RepositoryTests.swift`

**Interfaces:**
- Consumes: `SQLiteDB`、`Schema`、`FractionalPosition`、`TagParser`、`DateCodec`、`Models.swift`
- Produces:
  - `ListRepository(db:)`：`all() throws -> [TaskList]`、`find(id:) throws -> TaskList?`、`defaultList() throws -> TaskList?`、`create(name:themeColor:now:) throws -> TaskList`、`ensureDefaultList(now:) throws -> TaskList`、`update(_ list: TaskList, now:) throws`、`move(id:after:before:) throws`、`delete(id:deleteTasks:now:) throws`
  - `TaskRepository(db:)`：`find(id:) throws -> TaskItem?`、`allActiveTasks() throws -> [TaskItem]`、`incompleteTasks(inList:) throws -> [TaskItem]`、`completedTasks(inList:) throws -> [TaskItem]`、`create(title:listId:now:) throws -> TaskItem`、`insert(_ task: TaskItem) throws`、`update(_ task: TaskItem, now:) throws`、`setCompleted(id:completed:now:) throws`、`delete(id:now:) throws`、`restore(id:deletedAt:) throws`、`purgeDeleted(olderThan:) throws`、`move(id:after:before:) throws`、`setMyDay(id:day:) throws`、`tags(forTask:) throws -> [String]`

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/RepositoryTests.swift
import XCTest
@testable import Todo

final class RepositoryTests: XCTestCase {
    private var db: SQLiteDB!
    private var lists: ListRepository!
    private var tasks: TaskRepository!

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("repo-\(UUID().uuidString).sqlite").path
        db = try SQLiteDB(path: path)
        try Schema.migrate(db)
        lists = ListRepository(db: db)
        tasks = TaskRepository(db: db)
    }

    func testCreateListAndEnsureDefault() throws {
        XCTAssertNil(try lists.defaultList())
        let first = try lists.ensureDefaultList()
        XCTAssertTrue(first.isDefault)
        XCTAssertEqual(first.name, "任务")
        let second = try lists.create(name: "工作", themeColor: "green")
        XCTAssertFalse(second.isDefault)
        XCTAssertGreaterThan(second.position, first.position)
        XCTAssertEqual(try lists.all().map(\.name), ["任务", "工作"])
    }

    func testCreateTasksAndMove() throws {
        let list = try lists.ensureDefaultList()
        let a = try tasks.create(title: "A", listId: list.id)
        let b = try tasks.create(title: "B", listId: list.id)
        XCTAssertLessThan(a.position, b.position)
        try tasks.move(id: b.id, after: nil, before: a.id)
        let ordered = try tasks.incompleteTasks(inList: list.id)
        XCTAssertEqual(ordered.map(\.title), ["B", "A"])
    }

    func testUpdateSyncsTags() throws {
        let list = try lists.ensureDefaultList()
        var task = try tasks.create(title: "旧标题", listId: list.id)
        task.title = "新标题 #Work"
        task.notes = "备注 #生活"
        try tasks.update(task)
        XCTAssertEqual(Set(try tasks.tags(forTask: task.id)), ["work", "生活"])
        task.title = "无标签"
        task.notes = ""
        try tasks.update(task)
        XCTAssertEqual(try tasks.tags(forTask: task.id), [])
    }

    func testSoftDeleteRestoreAndPurge() throws {
        let list = try lists.ensureDefaultList()
        let task = try tasks.create(title: "待删除", listId: list.id)
        let deletedAt = Date()
        try tasks.delete(id: task.id, now: deletedAt)
        XCTAssertNil(try tasks.find(id: task.id))
        try tasks.restore(id: task.id, deletedAt: deletedAt)
        XCTAssertEqual(try tasks.find(id: task.id)?.title, "待删除")
        try tasks.delete(id: task.id, now: deletedAt)
        try tasks.purgeDeleted(olderThan: deletedAt.addingTimeInterval(31 * 86400))
        let rows = try db.query("SELECT * FROM tasks WHERE id = ?;", [task.id])
        XCTAssertTrue(rows.isEmpty)
    }

    func testDeleteListMovesIncompleteTasksAndSoftDeletesCompleted() throws {
        let keep = try lists.ensureDefaultList()
        let target = try lists.create(name: "临时")
        let open = try tasks.create(title: "未完成", listId: target.id)
        var done = try tasks.create(title: "已完成", listId: target.id)
        done.completedAt = Date()
        try tasks.update(done)
        try lists.delete(id: target.id, deleteTasks: false)
        XCTAssertEqual(try tasks.find(id: open.id)?.listId, keep.id)
        XCTAssertNil(try tasks.find(id: done.id))
    }

    func testDeleteListWithTasksSoftDeletesAllAndKeepsDefault() throws {
        let only = try lists.ensureDefaultList()
        let task = try tasks.create(title: "任务", listId: only.id)
        try lists.delete(id: only.id, deleteTasks: true)
        XCTAssertNil(try tasks.find(id: task.id))
        let remaining = try lists.all()
        XCTAssertEqual(remaining.count, 1)
        XCTAssertTrue(remaining[0].isDefault)
        XCTAssertEqual(remaining[0].name, "任务")
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter RepositoryTests`
Expected: FAIL（`ListRepository` 未定义）

- [ ] **Step 3: 实现 ListRepository**

```swift
// Sources/Todo/Store/ListRepository.swift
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
            let count = try db.query("SELECT COUNT(*) AS c FROM lists WHERE deleted_at IS NULL;").first?["c"] as? Int ?? 0
            let last = try db.query("SELECT position FROM lists WHERE deleted_at IS NULL ORDER BY position DESC LIMIT 1;").first?["position"] as? String
            let list = TaskList(id: UUID().uuidString, name: name, themeColor: themeColor, themeBackground: "mountain",
                                position: FractionalPosition.between(last, nil), sortOrder: .position, sortDirection: .asc,
                                showCompleted: true, isDefault: count == 0, createdAt: now, updatedAt: now, deletedAt: nil)
            try insert(list)
            return list
        }
    }

    func ensureDefaultList(now: Date = Date()) throws -> TaskList {
        if let existing = try defaultList() { return existing }
        return try create(name: "任务", now: now)
    }

    func update(_ list: TaskList, now: Date = Date()) throws {
        try db.transaction {
            var updated = list
            updated.updatedAt = now
            try db.execute("""
                UPDATE lists SET name = ?, theme_color = ?, theme_background = ?, position = ?, sort_order = ?,
                sort_direction = ?, show_completed = ?, updated_at = ? WHERE id = ?;
                """, [updated.name, updated.themeColor, updated.themeBackground, updated.position,
                      updated.sortOrder.rawValue, updated.sortDirection.rawValue, updated.showCompleted, DateCodec.stamp(now), updated.id])
            try syncDefault(updated.id, isDefault: updated.isDefault)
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
                let fallback = try ensureDefaultList(now: now)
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
                _ = try create(name: "任务", now: now)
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

    private func syncDefault(_ id: String, isDefault: Bool) throws {
        if isDefault {
            try db.execute("UPDATE lists SET is_default = CASE WHEN id = ? THEN 1 ELSE 0 END;", [id])
        }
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
```

- [ ] **Step 4: 实现 TaskRepository**

```swift
// Sources/Todo/Store/TaskRepository.swift
import Foundation

final class TaskRepository {
    let db: SQLiteDB
    init(db: SQLiteDB) { self.db = db }

    func find(id: String) throws -> TaskItem? {
        try db.query("SELECT * FROM tasks WHERE id = ? AND deleted_at IS NULL;", [id]).first.flatMap(Self.map)
    }

    func allActiveTasks() throws -> [TaskItem] {
        try db.query("SELECT * FROM tasks WHERE deleted_at IS NULL;").compactMap(Self.map)
    }

    func incompleteTasks(inList listId: String) throws -> [TaskItem] {
        try db.query("SELECT * FROM tasks WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NULL ORDER BY position ASC;", [listId]).compactMap(Self.map)
    }

    func completedTasks(inList listId: String) throws -> [TaskItem] {
        try db.query("SELECT * FROM tasks WHERE list_id = ? AND deleted_at IS NULL AND completed_at IS NOT NULL ORDER BY completed_at DESC;", [listId]).compactMap(Self.map)
    }

    func create(title: String, listId: String, now: Date = Date()) throws -> TaskItem {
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

    func insert(_ task: TaskItem) throws {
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

    func update(_ task: TaskItem, now: Date = Date()) throws {
        try db.transaction {
            var updated = task
            updated.updatedAt = now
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

    func setCompleted(id: String, completed: Bool, now: Date = Date()) throws {
        guard let task = try find(id: id) else { return }
        var updated = task
        updated.completedAt = completed ? now : nil
        updated.updatedAt = now
        try update(updated, now: now)
    }

    func delete(id: String, now: Date = Date()) throws {
        try db.transaction {
            let stamp = DateCodec.stamp(now)
            try db.execute("UPDATE tasks SET deleted_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL;", [stamp, stamp, id])
            try db.execute("UPDATE steps SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, id])
            try db.execute("UPDATE attachments SET deleted_at = ? WHERE task_id = ? AND deleted_at IS NULL;", [stamp, id])
        }
    }

    func restore(id: String, deletedAt: Date) throws {
        try db.transaction {
            let stamp = DateCodec.stamp(deletedAt)
            try db.execute("UPDATE tasks SET deleted_at = NULL WHERE id = ? AND deleted_at = ?;", [id, stamp])
            try db.execute("UPDATE steps SET deleted_at = NULL WHERE task_id = ? AND deleted_at = ?;", [id, stamp])
            try db.execute("UPDATE attachments SET deleted_at = NULL WHERE task_id = ? AND deleted_at = ?;", [id, stamp])
        }
    }

    func purgeDeleted(olderThan cutoff: Date) throws {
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

    func move(id: String, after: String?, before: String?) throws {
        guard let task = try find(id: id) else { return }
        let lower = try after.flatMap { try db.query("SELECT position FROM tasks WHERE id = ?;", [$0]).first?["position"] as? String }
        let upper = try before.flatMap { try db.query("SELECT position FROM tasks WHERE id = ?;", [$0]).first?["position"] as? String }
        try db.execute("UPDATE tasks SET position = ? WHERE id = ?;", [FractionalPosition.between(lower, upper), task.id])
    }

    func setMyDay(id: String, day: String?, now: Date = Date()) throws {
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

    func tags(forTask taskId: String) throws -> [String] {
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

    static func map(_ row: [String: Any?]) -> TaskItem? {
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
```

- [ ] **Step 5: 运行测试**

Run: `swift test --filter RepositoryTests`
Expected: PASS（6 个测试）

- [ ] **Step 6: 提交**

```bash
git add Sources/Todo/Store/ListRepository.swift Sources/Todo/Store/TaskRepository.swift Tests/TodoTests/RepositoryTests.swift
git commit -m "feat: 实现列表与任务仓储及软删除"
```

---

### Task 8: 查询层（列表排序、智能列表、我的一天建议、搜索、计划分组）

**Files:**
- Create: `Sources/Todo/Store/TaskQueries.swift`
- Test: `Tests/TodoTests/TaskQueriesTests.swift`

**Interfaces:**
- Consumes: `TaskRepository`、`TaskList`、`DateCodec`、`FractionalPosition`
- Produces:
  - `TaskRepository.sortedIncompleteTasks(inList:) throws -> [TaskItem]`
  - `TaskRepository.myDayTasks(day: String) throws -> [TaskItem]`
  - `TaskRepository.myDayCompleted(day: String) throws -> [TaskItem]`
  - `TaskRepository.myDaySuggestions(now: Date) throws -> [TaskItem]`
  - `TaskRepository.importantOpenTasks() throws -> [TaskItem]`、`importantCompletedTasks() throws -> [TaskItem]`
  - `TaskRepository.plannedOpenTasks() throws -> [TaskItem]`
  - `TaskRepository.allOpenTasksOrdered() throws -> [TaskItem]`
  - `TaskRepository.allCompletedTasks() throws -> [TaskItem]`
  - `TaskRepository.search(query:tag:) throws -> [TaskItem]`
  - `TaskRepository.allTagNames() throws -> [String]`
  - `PlannedGrouper.groups(tasks:now:calendar:) -> [PlannedGroup]`

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/TaskQueriesTests.swift
import XCTest
@testable import Todo

final class TaskQueriesTests: XCTestCase {
    private var db: SQLiteDB!
    private var lists: ListRepository!
    private var tasks: TaskRepository!
    private var listId: String!

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("queries-\(UUID().uuidString).sqlite").path
        db = try SQLiteDB(path: path)
        try Schema.migrate(db)
        lists = ListRepository(db: db)
        tasks = TaskRepository(db: db)
        listId = try lists.ensureDefaultList().id
    }

    func testSortOrders() throws {
        var list = try lists.ensureDefaultList()
        var a = try tasks.create(title: "B 任务", listId: list.id)
        var b = try tasks.create(title: "A 任务", listId: list.id)
        b.importance = 1
        try tasks.update(b)
        list.sortOrder = .alpha
        list.sortDirection = .asc
        try lists.update(list)
        XCTAssertEqual(try tasks.sortedIncompleteTasks(inList: list).map(\.title), ["A 任务", "B 任务"])
        list.sortOrder = .importance
        list.sortDirection = .desc
        try lists.update(list)
        XCTAssertEqual(try tasks.sortedIncompleteTasks(inList: list).map(\.title), ["A 任务", "B 任务"])
        a.title = "B 任务"
        try tasks.update(a)
    }

    func testMyDayAndSuggestions() throws {
        let now = Date()
        let today = DateCodec.day(now)
        let yesterday = DateCodec.addDays(-1, to: now)
        var inMyDay = try tasks.create(title: "已在今天", listId: listId)
        try tasks.setMyDay(id: inMyDay.id, day: today)
        var dueToday = try tasks.create(title: "今天到期", listId: listId)
        dueToday.dueDate = DateCodec.startOfDay(now)
        try tasks.update(dueToday)
        var overdue = try tasks.create(title: "已过期", listId: listId)
        overdue.dueDate = DateCodec.startOfDay(yesterday)
        try tasks.update(overdue)
        let suggestionIds = Set(try tasks.myDaySuggestions(now: now).map(\.title))
        XCTAssertTrue(suggestionIds.contains("今天到期"))
        XCTAssertTrue(suggestionIds.contains("已过期"))
        XCTAssertFalse(suggestionIds.contains("已在今天"))
        XCTAssertEqual(try tasks.myDayTasks(day: today).map(\.title), ["已在今天"])
    }

    func testSearchTitleNotesStepsAndTag() throws {
        var a = try tasks.create(title: "写周报 #工作", listId: listId)
        var b = try tasks.create(title: "买牛奶", listId: listId)
        b.notes = "顺便买面包 #生活"
        try tasks.update(b)
        // 步骤搜索由 Task 9 的 StepRepository 写入同一 steps 表
        try db.execute("INSERT INTO steps(id, task_id, title, completed, position, created_at, deleted_at) VALUES(?,?,?,?,?,?,NULL);",
                       [UUID().uuidString, a.id, "整理数据", 0, "V", DateCodec.stamp(Date())])
        XCTAssertEqual(try tasks.search(query: "整理").map(\.title), ["写周报 #工作"])
        XCTAssertEqual(try tasks.search(query: "面包").map(\.title), ["买牛奶"])
        XCTAssertEqual(Set(try tasks.search(query: "工作").map(\.title)), ["写周报 #工作"])
        XCTAssertEqual(try tasks.search(query: "", tag: "生活").map(\.title), ["买牛奶"])
        XCTAssertTrue(try tasks.search(query: "   ").isEmpty)
        XCTAssertEqual(try tasks.allTagNames(), ["工作", "生活"])
    }

    func testCompletedSectionAndAllOrdered() throws {
        var done = try tasks.create(title: "已办", listId: listId)
        done.completedAt = Date()
        try tasks.update(done)
        let open = try tasks.create(title: "待办", listId: listId)
        XCTAssertEqual(try tasks.allCompletedTasks().map(\.title), ["已办"])
        XCTAssertEqual(try tasks.allOpenTasksOrdered().map(\.title), ["待办"])
        _ = open
    }

    func testPlannedGrouperBuckets() throws {
        let calendar = DateCodec.calendar
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))! // 周二
        func task(_ id: String, dayOffset: Int) -> TaskItem {
            let due = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now))!
            return TaskItem(id: id, listId: "L", title: id, notes: "", completedAt: nil, dueDate: due, importance: 0,
                            reminderAt: nil, recurrence: .none, myDayDate: nil, myDayPosition: nil, position: id,
                            source: "manual", createdAt: now, updatedAt: now, deletedAt: nil)
        }
        let groups = PlannedGrouper.groups(tasks: [task("past", dayOffset: -1), task("today", dayOffset: 0),
                                                   task("tomorrow", dayOffset: 1), task("week", dayOffset: 3),
                                                   task("later", dayOffset: 10)], now: now, calendar: calendar)
        XCTAssertEqual(groups.map(\.title), ["已过期", "今天", "明天", "本周", "以后"])
        XCTAssertEqual(groups.map { $0.tasks.map(\.title) }, [["past"], ["today"], ["tomorrow"], ["week"], ["later"]])
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter TaskQueriesTests`
Expected: FAIL（`sortedIncompleteTasks` / `PlannedGrouper` 未定义）

- [ ] **Step 3: 实现 TaskQueries 与 PlannedGrouper**

```swift
// Sources/Todo/Store/TaskQueries.swift
import Foundation

struct PlannedGroup: Equatable {
    let title: String
    let tasks: [TaskItem]
}

enum PlannedGrouper {
    static let titles = ["已过期", "今天", "明天", "本周", "以后"]

    static func groups(tasks: [TaskItem], now: Date, calendar: Calendar = DateCodec.calendar) -> [PlannedGroup] {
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
    func query(_ sql: String, _ params: [Any?] = []) throws -> [TaskItem] {
        try db.query(sql, params).compactMap(Self.map)
    }

    func sortedIncompleteTasks(inList list: TaskList) throws -> [TaskItem] {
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
        return try query(sql, [list.id])
    }

    func myDayTasks(day: String) throws -> [TaskItem] {
        try query("""
            SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL AND my_day_date = ?
            ORDER BY COALESCE(my_day_position, position) ASC;
            """, [day])
    }

    func myDayCompleted(day: String) throws -> [TaskItem] {
        try query("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND my_day_date = ? ORDER BY completed_at DESC;", [day])
    }

    func myDaySuggestions(now: Date) throws -> [TaskItem] {
        let day = DateCodec.day(now)
        let start = DateCodec.stamp(DateCodec.startOfDay(now))
        let end = DateCodec.stamp(DateCodec.addDays(1, to: DateCodec.startOfDay(now)))
        return try query("""
            SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL
            AND (my_day_date IS NULL OR my_day_date != ?)
            AND ((due_date IS NOT NULL AND due_date <= ?) OR (reminder_at IS NOT NULL AND reminder_at >= ? AND reminder_at < ?))
            ORDER BY COALESCE(due_date, substr(reminder_at, 1, 10)) ASC, position ASC;
            """, [day, day, start, end])
    }

    func importantOpenTasks() throws -> [TaskItem] {
        try query("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL AND importance != 0 ORDER BY position ASC;", [])
    }

    func importantCompletedTasks() throws -> [TaskItem] {
        try query("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NOT NULL AND importance != 0 ORDER BY completed_at DESC;", [])
    }

    func plannedOpenTasks() throws -> [TaskItem] {
        try query("""
            SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NULL
            AND (due_date IS NOT NULL OR reminder_at IS NOT NULL)
            ORDER BY COALESCE(due_date, substr(reminder_at, 1, 10)) ASC, position ASC;
            """, [])
    }

    func allOpenTasksOrdered() throws -> [TaskItem] {
        try query("""
            SELECT t.* FROM tasks t JOIN lists l ON l.id = t.list_id
            WHERE t.deleted_at IS NULL AND t.completed_at IS NULL AND l.deleted_at IS NULL
            ORDER BY l.position ASC, t.position ASC;
            """, [])
    }

    func allCompletedTasks() throws -> [TaskItem] {
        try query("SELECT * FROM tasks WHERE deleted_at IS NULL AND completed_at IS NOT NULL ORDER BY completed_at DESC;", [])
    }

    func search(query: String, tag: String? = nil) throws -> [TaskItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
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
        return try query(sql, params)
    }

    func allTagNames() throws -> [String] {
        try db.query("SELECT name FROM tags ORDER BY name;").compactMap { $0["name"] as? String }
    }

}
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter TaskQueriesTests`
Expected: PASS（5 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Store/TaskRepository.swift Sources/Todo/Store/TaskQueries.swift Tests/TodoTests/TaskQueriesTests.swift
git commit -m "feat: 实现列表排序、智能列表查询、搜索与计划分组"
```

---

### Task 9: StepRepository、AttachmentRepository 与 AttachmentStore

**Files:**
- Create: `Sources/Todo/Store/StepRepository.swift`
- Create: `Sources/Todo/Store/AttachmentRepository.swift`
- Create: `Sources/Todo/Store/AttachmentStore.swift`
- Test: `Tests/TodoTests/AttachmentTests.swift`

**Interfaces:**
- Consumes: `SQLiteDB`、`FractionalPosition`、`DateCodec`、`Models.swift`
- Produces:
  - `StepRepository(db:)`：`steps(for:) throws -> [Step]`、`add(title:to:now:) throws -> Step`、`setCompleted(id:completed:) throws`、`rename(id:title:) throws`、`delete(id:now:) throws`、`move(id:after:before:) throws`、`purge(olderThan:) throws`
  - `AttachmentRepository(db:)`：`attachments(for:) throws -> [Attachment]`、`insert(_:) throws`、`find(id:) throws -> Attachment?`、`delete(id:now:) throws`、`purge(olderThan:) throws -> [String]`
  - `StoredFileInfo`、`AttachmentStore(dataDir:)`：`storeFile(from:attachmentId:) throws -> StoredFileInfo`、`storeImageData(_:name:attachmentId:) throws -> StoredFileInfo`、`copyStoredFile(from:attachmentId:) throws -> StoredFileInfo`、`absoluteURL(forStoredPath:) -> URL?`、`removeFile(at:)`

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/AttachmentTests.swift
import XCTest
@testable import Todo

final class AttachmentTests: XCTestCase {
    private var temp: URL!
    private var db: SQLiteDB!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("attach-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        db = try SQLiteDB(path: temp.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temp)
    }

    func testStepCRUDAndMove() throws {
        let repo = StepRepository(db: db)
        let a = try repo.add(title: "A", to: "t1")
        let b = try repo.add(title: "B", to: "t1")
        XCTAssertLessThan(a.position, b.position)
        try repo.move(id: b.id, after: nil, before: a.id)
        XCTAssertEqual(try repo.steps(for: "t1").map(\.title), ["B", "A"])
        try repo.rename(id: b.id, title: "B2")
        try repo.setCompleted(id: b.id, completed: true)
        XCTAssertEqual(try repo.steps(for: "t1").first?.completed, true)
        try repo.delete(id: b.id, now: Date())
        XCTAssertEqual(try repo.steps(for: "t1").map(\.title), ["A"])
    }

    func testAttachmentStoreCopiesRenamesAndRejectsTraversal() throws {
        let store = AttachmentStore(dataDir: temp)
        let srcDir = temp.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let src = srcDir.appendingPathComponent("note.txt")
        try "hello".write(to: src, atomically: true, encoding: .utf8)
        let one = try store.storeFile(from: src, attachmentId: "id1")
        XCTAssertEqual(one.displayName, "note.txt")
        XCTAssertEqual(one.kind, .file)
        XCTAssertEqual(one.size, 5)
        let copy = try store.storeFile(from: src, attachmentId: "id1")
        XCTAssertEqual(copy.displayName, "note (2).txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.absoluteURL(forStoredPath: one.storedPath)!.path))
        let img = try store.storeImageData(Data([0x89, 0x50]), name: "shot.png", attachmentId: "id2")
        XCTAssertEqual(img.kind, .image)
        XCTAssertNil(store.absoluteURL(forStoredPath: "../escape.txt"))
        store.removeFile(at: one.storedPath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.absoluteURL(forStoredPath: one.storedPath)!.path))
    }

    func testAttachmentRepositoryPurgeReturnsOrphans() throws {
        let repo = AttachmentRepository(db: db)
        let old = Date().addingTimeInterval(-40 * 86400)
        let a = Attachment(id: "a1", taskId: "t1", kind: .file, displayName: "a.txt",
                           storedPath: "id1/a.txt", webLink: nil, mime: "text/plain", size: 1,
                           createdAt: old, deletedAt: nil)
        try repo.insert(a)
        try repo.delete(id: a.id, now: old)
        XCTAssertEqual(try repo.purge(olderThan: Date()), ["id1/a.txt"])
        XCTAssertNil(try repo.find(id: "a1"))
        var a2 = a; a2.id = "a2"; a2.storedPath = "id2/b.txt"
        try repo.insert(a2)
        try repo.delete(id: a2.id, now: old)
        var a3 = a; a3.id = "a3"; a3.storedPath = "id2/b.txt"
        try repo.insert(a3)
        XCTAssertTrue(try repo.purge(olderThan: Date()).isEmpty)
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter AttachmentTests`
Expected: FAIL（`StepRepository` 未定义）

- [ ] **Step 3: 实现 StepRepository、AttachmentRepository、AttachmentStore**

```swift
// Sources/Todo/Store/StepRepository.swift
import Foundation

final class StepRepository {
    private let db: SQLiteDB
    init(db: SQLiteDB) { self.db = db }

    func steps(for taskId: String) throws -> [Step] {
        try db.query("SELECT * FROM steps WHERE task_id = ? AND deleted_at IS NULL ORDER BY position ASC;", [taskId]).compactMap(Self.map)
    }

    func add(title: String, to taskId: String, now: Date = Date()) throws -> Step {
        let last = try db.query("SELECT position FROM steps WHERE task_id = ? AND deleted_at IS NULL ORDER BY position DESC LIMIT 1;", [taskId]).first?["position"] as? String
        let step = Step(id: UUID().uuidString, taskId: taskId, title: title, completed: false,
                        position: FractionalPosition.between(last, nil), createdAt: now, deletedAt: nil)
        try db.execute("INSERT INTO steps(id, task_id, title, completed, position, created_at, deleted_at) VALUES(?,?,?,?,?,?,NULL);",
                       [step.id, step.taskId, step.title, step.completed, step.position, DateCodec.stamp(now)])
        return step
    }

    func setCompleted(id: String, completed: Bool) throws {
        try db.execute("UPDATE steps SET completed = ? WHERE id = ? AND deleted_at IS NULL;", [completed, id])
    }

    func rename(id: String, title: String) throws {
        try db.execute("UPDATE steps SET title = ? WHERE id = ? AND deleted_at IS NULL;", [title, id])
    }

    func delete(id: String, now: Date = Date()) throws {
        try db.execute("UPDATE steps SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL;", [DateCodec.stamp(now), id])
    }

    func move(id: String, after: String?, before: String?) throws {
        let lower = try after.flatMap { try db.query("SELECT position FROM steps WHERE id = ?;", [$0]).first?["position"] as? String }
        let upper = try before.flatMap { try db.query("SELECT position FROM steps WHERE id = ?;", [$0]).first?["position"] as? String }
        try db.execute("UPDATE steps SET position = ? WHERE id = ? AND deleted_at IS NULL;",
                       [FractionalPosition.between(lower, upper), id])
    }

    func purge(olderThan cutoff: Date) throws {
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
```

```swift
// Sources/Todo/Store/AttachmentRepository.swift
import Foundation

final class AttachmentRepository {
    private let db: SQLiteDB
    init(db: SQLiteDB) { self.db = db }

    func attachments(for taskId: String) throws -> [Attachment] {
        try db.query("SELECT * FROM attachments WHERE task_id = ? AND deleted_at IS NULL ORDER BY created_at ASC;", [taskId]).compactMap(Self.map)
    }

    func find(id: String) throws -> Attachment? {
        try db.query("SELECT * FROM attachments WHERE id = ? AND deleted_at IS NULL;", [id]).first.flatMap(Self.map)
    }

    func insert(_ a: Attachment) throws {
        try db.execute("""
            INSERT INTO attachments(id, task_id, kind, display_name, stored_path, web_link, mime, size, created_at, deleted_at)
            VALUES(?,?,?,?,?,?,?,?,?,?);
            """, [a.id, a.taskId, a.kind.rawValue, a.displayName, a.storedPath, a.webLink, a.mime, a.size,
                  DateCodec.stamp(a.createdAt), a.deletedAt.map(DateCodec.stamp)])
    }

    func delete(id: String, now: Date = Date()) throws {
        try db.execute("UPDATE attachments SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL;", [DateCodec.stamp(now), id])
    }

    func purge(olderThan cutoff: Date) throws -> [String] {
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
```

```swift
// Sources/Todo/Store/AttachmentStore.swift
import Foundation
import UniformTypeIdentifiers

struct StoredFileInfo: Equatable {
    let displayName: String
    let storedPath: String
    let mime: String
    let size: Int64
    let kind: AttachmentKind
}

final class AttachmentStore {
    let root: URL
    private let fm = FileManager.default

    init(dataDir: URL) {
        root = dataDir.appendingPathComponent("attachments", isDirectory: true)
    }

    func storeFile(from source: URL, attachmentId: String) throws -> StoredFileInfo {
        let dir = root.appendingPathComponent(attachmentId, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let originalName = source.lastPathComponent.isEmpty ? "附件" : source.lastPathComponent
        let name = uniqueName(originalName, in: dir)
        let dest = dir.appendingPathComponent(name)
        try fm.copyItem(at: source, to: dest)
        return StoredFileInfo(displayName: originalName, storedPath: "\(attachmentId)/\(name)",
                              mime: mimeType(for: dest), size: fileSize(at: dest),
                              kind: kind(forExtension: dest.pathExtension))
    }

    func copyStoredFile(from source: URL, attachmentId: String) throws -> StoredFileInfo {
        try storeFile(from: source, attachmentId: attachmentId)
    }

    func storeImageData(_ data: Data, name: String, attachmentId: String) throws -> StoredFileInfo {
        let dir = root.appendingPathComponent(attachmentId, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let originalName = name.isEmpty ? "image.png" : name
        let fileName = uniqueName(originalName, in: dir)
        let dest = dir.appendingPathComponent(fileName)
        try data.write(to: dest)
        let type = UTType(filenameExtension: dest.pathExtension)
        return StoredFileInfo(displayName: originalName, storedPath: "\(attachmentId)/\(fileName)",
                              mime: type?.preferredMIMEType ?? "image/png", size: Int64(data.count),
                              kind: (type?.conforms(to: .image) ?? true) ? .image : .file)
    }

    func absoluteURL(forStoredPath path: String) -> URL? {
        guard !path.isEmpty else { return nil }
        let base = root.standardizedFileURL.path
        let url = root.appendingPathComponent(path).standardizedFileURL
        guard url.path.hasPrefix(base + "/") else { return nil }
        return url
    }

    func removeFile(at relativePath: String) {
        guard let url = absoluteURL(forStoredPath: relativePath) else { return }
        try? fm.removeItem(at: url)
        try? fm.removeItem(at: url.deletingLastPathComponent())
    }

    private func uniqueName(_ name: String, in dir: URL) -> String {
        var candidate = name
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var index = 2
        while fm.fileExists(atPath: dir.appendingPathComponent(candidate).path) {
            candidate = ext.isEmpty ? "\(stem) (\(index))" : "\(stem) (\(index)).\(ext)"
            index += 1
        }
        return candidate
    }

    private func mimeType(for url: URL) -> String {
        UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }

    private func kind(forExtension ext: String) -> AttachmentKind {
        guard let type = UTType(filenameExtension: ext) else { return .file }
        return type.conforms(to: .image) ? .image : .file
    }

    private func fileSize(at url: URL) -> Int64 {
        ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter AttachmentTests`
Expected: PASS（3 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Store/StepRepository.swift Sources/Todo/Store/AttachmentRepository.swift Sources/Todo/Store/AttachmentStore.swift Tests/TodoTests/AttachmentTests.swift
git commit -m "feat: 实现步骤、附件仓储与附件文件存储"
```

---

### Task 10: HTML 转纯文本与旧数据导入器 LegacyImporter

**Files:**
- Create: `Sources/Todo/Services/HTMLConverter.swift`
- Create: `Sources/Todo/Services/LegacyImporter.swift`
- Test: `Tests/TodoTests/LegacyImporterTests.swift`

**Interfaces:**
- Consumes: `SQLiteDB`、`Schema`、`AttachmentStore`、`HTMLConverter`、`TagParser`、`Models`
- Produces:
  - `HTMLConverter.plainText(fromHTML:) -> String`
  - `ImportReport`（`lists/tasks/steps/attachments/linksOnly/missingLocalFiles`）
  - `LegacyImporter(db:dataDir:)`：`importLegacy(databasePath:attachmentsPath:now:) throws -> ImportReport`、`defaultDatabaseURL()`、`defaultAttachmentsURL()`

> 旧库 `importance`、`body_content_type`、`recurrence_interval_type`、时间字段时区、附件目录 UUID 对应关系需按 spec §6.4 用 REA 确认；与下面默认映射不一致时只改 `LegacyImporter` 内的映射函数并补测试。

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/LegacyImporterTests.swift
import XCTest
@testable import Todo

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
        _ = try importer.importLegacy(databasePath: legacyPath, attachmentsPath: attachmentsDir, now: Date())
        let second = try importer.importLegacy(databasePath: legacyPath, attachmentsPath: attachmentsDir, now: Date())
        XCTAssertEqual(second.tasks, 2)
        XCTAssertEqual(try TaskRepository(db: db).allActiveTasks().count, 2)
        XCTAssertEqual(try ListRepository(db: db).all().count, 1)
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter LegacyImporterTests`
Expected: FAIL（`LegacyImporter` 未定义）

- [ ] **Step 3: 实现 HTMLConverter 与 LegacyImporter**

```swift
// Sources/Todo/Services/HTMLConverter.swift
import Foundation

enum HTMLConverter {
    static func plainText(fromHTML html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</(p|div|li|h[1-6])>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<a[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>", with: "$2 ($1)", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ s: String) -> String {
        var r = s
        for (k, v) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'"] {
            r = r.replacingOccurrences(of: k, with: v)
        }
        guard let regex = try? NSRegularExpression(pattern: "&#(\\d+);|&#x([0-9A-Fa-f]+);") else { return r }
        let ns = r as NSString
        var offset = 0
        for m in regex.matches(in: r, range: NSRange(location: 0, length: ns.length)) {
            let dec = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : nil
            let hex = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : nil
            guard let value = dec.flatMap(Int.init) ?? hex.flatMap({ Int($0, radix: 16) }),
                  let scalar = UnicodeScalar(value) else { continue }
            let replacement = String(scalar)
            let range = NSRange(location: m.range.location + offset, length: m.range.length)
            r = (r as NSString).replacingCharacters(in: range, with: replacement)
            offset += replacement.utf16.count - m.range.length
        }
        return r
    }
}
```

```swift
// Sources/Todo/Services/LegacyImporter.swift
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
    private let store: AttachmentStore

    init(db: SQLiteDB, dataDir: URL) {
        self.db = db
        self.dataDir = dataDir
        self.store = AttachmentStore(dataDir: dataDir)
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
                   let info = try? store.storeFile(from: file, attachmentId: newId) {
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
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter LegacyImporterTests`
Expected: PASS（2 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Services/HTMLConverter.swift Sources/Todo/Services/LegacyImporter.swift Tests/TodoTests/LegacyImporterTests.swift
git commit -m "feat: 实现 HTML 转纯文本与微软 To Do 旧数据导入"
```

---

### Task 11: BackupService 备份与还原

**Files:**
- Create: `Sources/Todo/Services/BackupService.swift`
- Test: `Tests/TodoTests/BackupServiceTests.swift`

**Interfaces:**
- Consumes: `SQLiteDB`、`Schema`、`DateCodec`
- Produces:
  - `BackupManifest(formatVersion:schemaVersion:app:exportedAt:)`
  - `BackupError`
  - `BackupService(dataDir:)`：`backup(to:db:now:) throws -> BackupManifest`、`restore(from:now:) throws -> BackupManifest`、`static readManifest(from:) throws -> BackupManifest`

- [ ] **Step 1: 写失败测试**

```swift
// Tests/TodoTests/BackupServiceTests.swift
import XCTest
@testable import Todo

final class BackupServiceTests: XCTestCase {
    private var temp: URL!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temp)
    }

    private func makeDataDir() throws -> URL {
        let dir = temp.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let db = try SQLiteDB(path: dir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        _ = try ListRepository(db: db).ensureDefaultList()
        let src = temp.appendingPathComponent("a.txt")
        try "abc".write(to: src, atomically: true, encoding: .utf8)
        let info = try AttachmentStore(dataDir: dir).storeFile(from: src, attachmentId: "att-1")
        XCTAssertFalse(info.storedPath.isEmpty)
        return dir
    }

    func testBackupAndRestoreRoundTrip() throws {
        let dir = try makeDataDir()
        let db = try SQLiteDB(path: dir.appendingPathComponent("todo.sqlite").path)
        let service = BackupService(dataDir: dir)
        let archive = temp.appendingPathComponent("backup.zip")
        let manifest = try service.backup(to: archive, db: db)
        XCTAssertEqual(manifest.formatVersion, BackupService.formatVersion)
        XCTAssertEqual(try BackupService.readManifest(from: archive).app, "Todo")

        let list = try XCTUnwrap(try ListRepository(db: db).defaultList())
        _ = try TaskRepository(db: db).create(title: "备份后新增", listId: list.id)
        try FileManager.default.removeItem(at: dir.appendingPathComponent("attachments"))

        let restored = try service.restore(from: archive)
        XCTAssertEqual(restored.formatVersion, BackupService.formatVersion)
        let reopened = try SQLiteDB(path: dir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(reopened)
        XCTAssertTrue(try TaskRepository(db: reopened).allActiveTasks().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("attachments/att-1/a.txt").path))
    }

    func testRestoreRejectsTooNewManifest() throws {
        let dir = temp.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fake = BackupManifest(formatVersion: 99, schemaVersion: 1, app: "Todo", exportedAt: DateCodec.stamp(Date()))
        try JSONEncoder().encode(fake).write(to: dir.appendingPathComponent("manifest.json"))
        let archive = temp.appendingPathComponent("bad.zip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--norsrc", dir.path, archive.path]
        try p.run(); p.waitUntilExit()
        let dataDir = temp.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        XCTAssertThrowsError(try BackupService(dataDir: dataDir).restore(from: archive)) { error in
            XCTAssertEqual(error as? BackupError, .manifestTooNew(99))
        }
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter BackupServiceTests`
Expected: FAIL（`BackupService` 未定义）

- [ ] **Step 3: 实现 BackupService**

```swift
// Sources/Todo/Services/BackupService.swift
import Foundation

struct BackupManifest: Codable, Equatable {
    let formatVersion: Int
    let schemaVersion: Int
    let app: String
    let exportedAt: String
}

enum BackupError: Error, LocalizedError, Equatable {
    case invalidArchive
    case manifestTooNew(Int)
    case missingDatabase
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive: return "备份文件格式无效"
        case .manifestTooNew(let v): return "备份版本 \(v) 高于当前程序支持"
        case .missingDatabase: return "备份中缺少数据库文件"
        case .commandFailed(let m): return "归档命令失败：\(m)"
        }
    }
}

final class BackupService {
    static let formatVersion = 1
    private let dataDir: URL
    private let fm = FileManager.default

    init(dataDir: URL) { self.dataDir = dataDir }

    func backup(to destination: URL, db: SQLiteDB, now: Date = Date()) throws -> BackupManifest {
        let staging = fm.temporaryDirectory.appendingPathComponent("todo-backup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        try db.vacuumInto(path: staging.appendingPathComponent("todo.sqlite").path)
        let attachments = dataDir.appendingPathComponent("attachments", isDirectory: true)
        if fm.fileExists(atPath: attachments.path) {
            try fm.copyItem(at: attachments, to: staging.appendingPathComponent("attachments", isDirectory: true))
        }
        let manifest = BackupManifest(formatVersion: Self.formatVersion, schemaVersion: Int(Schema.version),
                                      app: "Todo", exportedAt: DateCodec.stamp(now))
        try JSONEncoder().encode(manifest).write(to: staging.appendingPathComponent("manifest.json"))
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try Self.run("/usr/bin/ditto", ["-c", "-k", "--norsrc", staging.path, destination.path])
        return manifest
    }

    static func readManifest(from archive: URL) throws -> BackupManifest {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("todo-inspect-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try run("/usr/bin/ditto", ["-x", "-k", archive.path, tmp.path])
        guard let data = try? Data(contentsOf: tmp.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data) else {
            throw BackupError.invalidArchive
        }
        return manifest
    }

    func restore(from archive: URL, now: Date = Date()) throws -> BackupManifest {
        let tmp = fm.temporaryDirectory.appendingPathComponent("todo-restore-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try Self.run("/usr/bin/ditto", ["-x", "-k", archive.path, tmp.path])
        guard let data = try? Data(contentsOf: tmp.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data) else {
            throw BackupError.invalidArchive
        }
        guard manifest.formatVersion <= Self.formatVersion else { throw BackupError.manifestTooNew(manifest.formatVersion) }
        guard manifest.schemaVersion <= Int(Schema.version) else { throw BackupError.manifestTooNew(manifest.schemaVersion) }
        let snapshot = tmp.appendingPathComponent("todo.sqlite")
        guard fm.fileExists(atPath: snapshot.path) else { throw BackupError.missingDatabase }
        let check = try SQLiteDB(path: snapshot.path)
        let version = try check.userVersion()
        guard version <= Schema.version else { throw BackupError.manifestTooNew(Int(version)) }

        try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            try? fm.removeItem(at: dataDir.appendingPathComponent("todo.sqlite" + suffix))
        }
        try fm.copyItem(at: snapshot, to: dataDir.appendingPathComponent("todo.sqlite"))
        let targetAttachments = dataDir.appendingPathComponent("attachments", isDirectory: true)
        try? fm.removeItem(at: targetAttachments)
        let archivedAttachments = tmp.appendingPathComponent("attachments", isDirectory: true)
        if fm.fileExists(atPath: archivedAttachments.path) {
            try fm.copyItem(at: archivedAttachments, to: targetAttachments)
        }
        return manifest
    }

    private static func run(_ launchPath: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw BackupError.commandFailed("\(launchPath) 退出码 \(process.terminationStatus)")
        }
    }
}
```

- [ ] **Step 4: 运行测试**

Run: `swift test --filter BackupServiceTests`
Expected: PASS（2 个测试）

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo/Services/BackupService.swift Tests/TodoTests/BackupServiceTests.swift
git commit -m "feat: 实现备份与还原服务"
```

---

### Task 12: AppModel 核心、应用外壳与侧边栏（列表管理）

**Files:**
- Create: `Sources/Todo/App/AppModel.swift`
- Create: `Sources/Todo/Views/Theme.swift`
- Create: `Sources/Todo/Views/SidebarView.swift`
- Create: `Sources/Todo/Views/ContentView.swift`
- Modify: `Sources/Todo/App/TodoApp.swift`
- Test: `Tests/TodoTests/AppModelTests.swift`

**Interfaces:**
- Consumes: 全部 Store / Services（Task 1–11）
- Produces:
  - `SidebarSelection`（`.myDay/.important/.planned/.all/.completed/.list(String)`）
  - `UndoState(taskIds:label:deletedAt:)`
  - `TaskMeta(stepsTotal:stepsDone:attachmentCount:)`
  - `AppEnvironment`
  - `AppModel(dataDir:notificationsEnabled:)`、状态属性（`lists/tasks/completedTasks/suggestions/plannedGroups/searchResults/searchText/tagFilter/searched/selectedTaskId/checkedIds/detailTask/steps/attachments/undo/errorMessage/importReport/appearance/taskMeta`）
  - `AppModel.start() async`、`openEnvironment() throws`、`select(_:)`、`reload()`、`loadDetail()`、`clearSearch()`、`createList(name:)`、`updateList(id:mutate:)`、`deleteList(id:deleteTasks:)`、`moveList(fromOffsets:toOffset:)`、`updateAppearance(_:)`、`sendTestNotification()`、`rescheduleNotifications() async`、`autoBackupIfNeeded() async`、`backupNow(to:)`、`runLegacyImport(database:attachments:)`、`restoreNow(from:) async`、`openDataDir()`、`fileStamp(_:)`

- [ ] **Step 1: 写失败的 AppModel 测试**

```swift
// Tests/TodoTests/AppModelTests.swift
import XCTest
@testable import Todo

@MainActor
final class AppModelTests: XCTestCase {
    private func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("model-\(UUID().uuidString)", isDirectory: true)
    }

    func testStartCreatesDefaultListAndListOperations() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.lists.map(\.name), ["任务"])
        XCTAssertEqual(model.tasks, [])

        model.createList(name: "工作")
        XCTAssertEqual(model.lists.map(\.name), ["任务", "工作"])
        let work = try XCTUnwrap(model.lists.first { $0.name == "工作" })
        model.updateList(id: work.id) { $0.name = "工作2"; $0.themeColor = "red" }
        XCTAssertEqual(model.lists.first { $0.id == work.id }?.name, "工作2")
        XCTAssertEqual(model.lists.first { $0.id == work.id }?.themeColor, "red")

        model.deleteList(id: work.id, deleteTasks: false)
        XCTAssertEqual(model.lists.map(\.name), ["任务"])
    }

    func testBackupNowAndClearSearch() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        model.searchText = "abc"
        model.reload()
        XCTAssertTrue(model.searched)
        model.clearSearch()
        XCTAssertFalse(model.searched)
        XCTAssertEqual(model.searchText, "")

        let archive = dir.appendingPathComponent("manual.zip")
        model.backupNow(to: archive)
        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.path))
    }
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter AppModelTests`
Expected: FAIL（`AppModel` 未定义）

- [ ] **Step 3: 实现 AppModel 核心（列表/选中/数据加载/备份/设置/通知重排）**

```swift
// Sources/Todo/App/AppModel.swift
import Foundation
import AppKit
import Observation

enum SidebarSelection: Hashable {
    case myDay, important, planned, all, completed
    case list(String)
}

struct UndoState: Equatable {
    let taskIds: [String]
    let label: String
    let deletedAt: Date
}

struct TaskMeta: Equatable {
    var stepsTotal: Int = 0
    var stepsDone: Int = 0
    var attachmentCount: Int = 0
}

struct AppEnvironment {
    let db: SQLiteDB
    let lists: ListRepository
    let tasks: TaskRepository
    let steps: StepRepository
    let attachments: AttachmentRepository
    let store: AttachmentStore
    let backup: BackupService
    let settings: SettingsRepository
}

@MainActor
@Observable
final class AppModel {
    let dataDir: URL
    let notificationsEnabled: Bool
    var env: AppEnvironment?

    var lists: [TaskList] = []
    var selection: SidebarSelection = .myDay
    var tasks: [TaskItem] = []
    var completedTasks: [TaskItem] = []
    var suggestions: [TaskItem] = []
    var plannedGroups: [PlannedGroup] = []
    var searchResults: [TaskItem] = []
    var allTags: [String] = []
    var searchText: String = ""
    var tagFilter: String?
    var searched: Bool = false
    var selectedTaskId: String?
    var checkedIds: Set<String> = []
    var detailTask: TaskItem?
    var steps: [Step] = []
    var attachments: [Attachment] = []
    var taskMeta: [String: TaskMeta] = [:]
    var undo: UndoState?
    var errorMessage: String?
    var importReport: ImportReport?
    var appearance: String = "system"

    init(dataDir: URL? = nil, notificationsEnabled: Bool = true) {
        let defaultDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Todo", isDirectory: true)
        self.dataDir = dataDir ?? defaultDir
        self.notificationsEnabled = notificationsEnabled
    }

    var attachmentsDir: URL { dataDir.appendingPathComponent("attachments", isDirectory: true) }
    var backupsDir: URL { dataDir.appendingPathComponent("backups", isDirectory: true) }

    func start() async {
        guard env == nil else { return }
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
            try openEnvironment()
            try cleanupOldData()
            reload()
            await rescheduleNotifications()
            await autoBackupIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openEnvironment() throws {
        let db = try SQLiteDB(path: dataDir.appendingPathComponent("todo.sqlite").path)
        try Schema.migrate(db)
        let environment = AppEnvironment(
            db: db,
            lists: ListRepository(db: db),
            tasks: TaskRepository(db: db),
            steps: StepRepository(db: db),
            attachments: AttachmentRepository(db: db),
            store: AttachmentStore(dataDir: dataDir),
            backup: BackupService(dataDir: dataDir),
            settings: SettingsRepository(db: db))
        env = environment
        _ = try environment.lists.ensureDefaultList()
        appearance = (try environment.settings.string(for: SettingsKey.appearance)) ?? "system"
        lists = try environment.lists.all()
    }

    private func cleanupOldData() throws {
        guard let env else { return }
        let cutoff = DateCodec.addDays(-30, to: Date())
        try env.tasks.purgeDeleted(olderThan: cutoff)
        try env.steps.purge(olderThan: cutoff)
        for path in try env.attachments.purge(olderThan: cutoff) {
            env.store.removeFile(at: path)
        }
    }

    func select(_ newSelection: SidebarSelection) {
        selection = newSelection
        selectedTaskId = nil
        checkedIds.removeAll()
        reload()
    }

    func clearSearch() {
        searchText = ""
        tagFilter = nil
        reload()
    }

    func reload() {
        guard let env else { return }
        do {
            lists = try env.lists.all()
            allTags = try env.tasks.allTagNames()
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            searched = !trimmed.isEmpty || tagFilter != nil
            if searched {
                searchResults = try env.tasks.search(query: searchText, tag: tagFilter)
                tasks = []
                completedTasks = []
                suggestions = []
                plannedGroups = []
            } else {
                searchResults = []
                switch selection {
                case .list(let id):
                    guard let list = lists.first(where: { $0.id == id }) else {
                        selection = lists.first.map { .list($0.id) } ?? .myDay
                        reload()
                        return
                    }
                    tasks = try env.tasks.sortedIncompleteTasks(inList: list)
                    completedTasks = list.showCompleted ? try env.tasks.completedTasks(inList: id) : []
                    suggestions = []
                    plannedGroups = []
                case .myDay:
                    let day = DateCodec.day(Date())
                    tasks = try env.tasks.myDayTasks(day: day)
                    completedTasks = try env.tasks.myDayCompleted(day: day)
                    suggestions = try env.tasks.myDaySuggestions(now: Date())
                    plannedGroups = []
                case .important:
                    tasks = try env.tasks.importantOpenTasks()
                    completedTasks = try env.tasks.importantCompletedTasks()
                    suggestions = []
                    plannedGroups = []
                case .planned:
                    tasks = try env.tasks.plannedOpenTasks()
                    plannedGroups = PlannedGrouper.groups(tasks: tasks, now: Date())
                    completedTasks = []
                    suggestions = []
                case .all:
                    tasks = try env.tasks.allOpenTasksOrdered()
                    completedTasks = []
                    suggestions = []
                    plannedGroups = []
                case .completed:
                    tasks = []
                    completedTasks = try env.tasks.allCompletedTasks()
                    suggestions = []
                    plannedGroups = []
                }
            }
            if let id = selectedTaskId,
               !(tasks + completedTasks + suggestions + plannedGroups.flatMap(\.tasks) + searchResults).contains(where: { $0.id == id }) {
                selectedTaskId = nil
            }
            loadMeta()
            loadDetail()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMeta() {
        guard let env else { taskMeta = [:]; return }
        var ids = Set<String>()
        for task in tasks + completedTasks + suggestions + plannedGroups.flatMap(\.tasks) + searchResults {
            ids.insert(task.id)
        }
        var meta: [String: TaskMeta] = [:]
        for id in ids {
            let allSteps = (try? env.steps.steps(for: id)) ?? []
            let attachCount = ((try? env.attachments.attachments(for: id)) ?? []).count
            meta[id] = TaskMeta(stepsTotal: allSteps.count, stepsDone: allSteps.filter(\.completed).count, attachmentCount: attachCount)
        }
        taskMeta = meta
    }

    func loadDetail() {
        guard let env, let id = selectedTaskId, let task = try? env.tasks.find(id: id) else {
            detailTask = nil
            steps = []
            attachments = []
            return
        }
        detailTask = task
        steps = (try? env.steps.steps(for: id)) ?? []
        attachments = (try? env.attachments.attachments(for: id)) ?? []
    }

    func createList(name: String) {
        guard let env else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let list = try env.lists.create(name: trimmed)
            selection = .list(list.id)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func updateList(id: String, mutate: (inout TaskList) -> Void) {
        guard let env, var list = try? env.lists.find(id: id) else { return }
        let wasDefault = list.isDefault
        mutate(&list)
        list.isDefault = wasDefault || list.isDefault
        do {
            try env.lists.update(list)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteList(id: String, deleteTasks: Bool) {
        guard let env else { return }
        do {
            try env.lists.delete(id: id, deleteTasks: deleteTasks)
            if case .list(let current) = selection, current == id {
                selection = .myDay
            }
            selectedTaskId = nil
            reload()
            Task { await rescheduleNotifications() }
        } catch { errorMessage = error.localizedDescription }
    }

    func moveList(fromOffsets: IndexSet, toOffset: Int) {
        guard let env else { return }
        var ids = lists.map(\.id)
        let moving = fromOffsets.sorted().map { ids[$0] }
        fromOffsets.sorted(by: >).forEach { ids.remove(at: $0) }
        let removedBefore = fromOffsets.filter { $0 < toOffset }.count
        ids.insert(contentsOf: moving, at: toOffset - removedBefore)
        do {
            var previous: String?
            for id in ids {
                guard var list = try env.lists.find(id: id) else { continue }
                let position = FractionalPosition.between(previous, nil)
                list.position = position
                try env.lists.update(list)
                previous = position
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func updateAppearance(_ value: String) {
        appearance = value
        try? env?.settings.setString(value, for: SettingsKey.appearance)
    }

    func sendTestNotification() {
        Task {
            guard await NotificationService.shared.requestAuthorization() else { return }
            await NotificationService.shared.sendTestNotification()
        }
    }

    func rescheduleNotifications() async {
        guard notificationsEnabled, let env else { return }
        guard let all = try? env.tasks.allActiveTasks() else { return }
        if all.contains(where: { $0.reminderAt != nil }) {
            let status = await NotificationService.shared.authorizationStatus()
            if status == .notDetermined {
                _ = await NotificationService.shared.requestAuthorization()
            }
        }
        let names = Dictionary(lists.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        await NotificationService.shared.reschedule(tasks: all, listNames: names)
    }

    func autoBackupIfNeeded() async {
        guard let env else { return }
        do {
            if let last = try env.settings.date(for: SettingsKey.lastBackupAt),
               Date().timeIntervalSince(last) < 7 * 86400 { return }
            let url = backupsDir.appendingPathComponent("auto-\(Self.fileStamp(Date())).zip")
            _ = try env.backup.backup(to: url, db: env.db)
            try env.settings.setDate(Date(), for: SettingsKey.lastBackupAt)
            pruneBackups(keep: 5)
        } catch { errorMessage = error.localizedDescription }
    }

    func backupNow(to url: URL) {
        guard let env else { return }
        do {
            _ = try env.backup.backup(to: url, db: env.db)
            try env.settings.setDate(Date(), for: SettingsKey.lastBackupAt)
        } catch { errorMessage = error.localizedDescription }
    }

    private func pruneBackups(keep: Int) {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: backupsDir, includingPropertiesForKeys: nil) else { return }
        let zips = urls.filter { $0.pathExtension.lowercased() == "zip" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for url in zips.dropFirst(keep) { try? FileManager.default.removeItem(at: url) }
    }

    func runLegacyImport(database: URL, attachments: URL?) {
        guard let env else { return }
        do {
            let fm = FileManager.default
            try? fm.removeItem(at: attachmentsDir)
            try fm.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
            _ = try env.backup.backup(to: backupsDir.appendingPathComponent("pre-import-\(Self.fileStamp(Date())).zip"), db: env.db)
            let report = try LegacyImporter(db: env.db, dataDir: dataDir)
                .importLegacy(databasePath: database, attachmentsPath: attachments, now: Date())
            try env.settings.setString(DateCodec.stamp(Date()), for: SettingsKey.legacyImportDone)
            importReport = report
            selection = .myDay
            selectedTaskId = nil
            undo = nil
            reload()
            Task { await rescheduleNotifications() }
        } catch { errorMessage = error.localizedDescription }
    }

    func restoreNow(from url: URL) async {
        do {
            let manifest = try BackupService.readManifest(from: url)
            guard manifest.formatVersion <= BackupService.formatVersion else {
                throw BackupError.manifestTooNew(manifest.formatVersion)
            }
            if let env {
                _ = try? env.backup.backup(to: backupsDir.appendingPathComponent("pre-restore-\(Self.fileStamp(Date())).zip"), db: env.db)
            }
            env = nil
            _ = try BackupService(dataDir: dataDir).restore(from: url)
            try openEnvironment()
            selection = .myDay
            selectedTaskId = nil
            undo = nil
            reload()
            await rescheduleNotifications()
        } catch {
            errorMessage = error.localizedDescription
            if env == nil {
                try? openEnvironment()
                reload()
            }
        }
    }

    func openDataDir() {
        NSWorkspace.shared.open(dataDir)
    }

    nonisolated static func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }
}
```

- [ ] **Step 4: 实现主题色、侧边栏、外壳并替换 TodoApp**

```swift
// Sources/Todo/Views/Theme.swift
import SwiftUI

extension Notification.Name {
    static let focusQuickAdd = Notification.Name("Todo.focusQuickAdd")
    static let focusSearch = Notification.Name("Todo.focusSearch")
    static let newList = Notification.Name("Todo.newList")
    static let toggleDetailPane = Notification.Name("Todo.toggleDetailPane")
}

extension Color {
    static func todoTheme(_ name: String) -> Color {
        switch name {
        case "green": return .green
        case "purple": return .purple
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "teal": return .teal
        case "pink": return .pink
        case "brown": return .brown
        case "gray": return .gray
        default: return .blue
        }
    }
}

enum ThemeColors {
    static let listThemes = ["blue", "green", "purple", "red", "orange", "yellow", "teal", "pink", "brown", "gray"]
}
```

```swift
// Sources/Todo/Views/SidebarView.swift
import SwiftUI
import AppKit

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var newListName = ""
    @FocusState private var newListFocused: Bool
    @State private var deleteCandidate: TaskList?
    @State private var searchFocus: Bool = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索", text: Binding(get: { model.searchText }, set: { model.searchText = $0; model.reload() }))
                    .textFieldStyle(.plain)
                    .focused($searchFocus)
                if model.searched {
                    Button { model.clearSearch() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)

            List(selection: Binding(
                get: { Optional(model.selection) },
                set: { if let value = $0 { model.select(value) } }
            )) {
                Section("智能列表") {
                    Label("我的一天", systemImage: "sun.max.fill").foregroundStyle(.orange).tag(SidebarSelection.myDay)
                    Label("重要", systemImage: "star.fill").foregroundStyle(.yellow).tag(SidebarSelection.important)
                    Label("计划", systemImage: "calendar").foregroundStyle(.blue).tag(SidebarSelection.planned)
                    Label("所有", systemImage: "tray.full").tag(SidebarSelection.all)
                    Label("已完成", systemImage: "checkmark.circle").foregroundStyle(.green).tag(SidebarSelection.completed)
                }
                Section("列表") {
                    ForEach(model.lists) { list in
                        Label(list.name, systemImage: "circle.fill")
                            .foregroundStyle(Color.todoTheme(list.themeColor))
                            .tag(SidebarSelection.list(list.id))
                            .contextMenu {
                                Button("重命名") { rename(list) }
                                Menu("主题色") {
                                    ForEach(ThemeColors.listThemes, id: \.self) { color in
                                        Button(color) {
                                            model.updateList(id: list.id) { $0.themeColor = color }
                                        }
                                    }
                                }
                                Button("切换显示已完成") {
                                    model.updateList(id: list.id) { $0.showCompleted.toggle() }
                                }
                                Divider()
                                Button("删除列表…", role: .destructive) { deleteCandidate = list }
                            }
                    }
                    .onMove { from, to in model.moveList(fromOffsets: from, toOffset: to) }
                }
            }
            .listStyle(.sidebar)

            HStack(spacing: 6) {
                TextField("新建列表", text: $newListName)
                    .textFieldStyle(.roundedBorder)
                    .focused($newListFocused)
                    .onSubmit(addList)
                Button(action: addList) {
                    Image(systemName: "plus")
                }
                .disabled(newListName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(8)
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searchFocus = true }
        .onReceive(NotificationCenter.default.publisher(for: .newList)) { _ in newListFocused = true }
        .confirmationDialog(
            "删除列表「\(deleteCandidate?.name ?? "")」？",
            isPresented: Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } }),
            presenting: deleteCandidate
        ) { list in
            Button("仅删除列表（未完成任务移入默认列表）") {
                model.deleteList(id: list.id, deleteTasks: false)
                deleteCandidate = nil
            }
            Button("连同任务一起删除", role: .destructive) {
                model.deleteList(id: list.id, deleteTasks: true)
                deleteCandidate = nil
            }
            Button("取消", role: .cancel) { deleteCandidate = nil }
        }
    }

    private func addList() {
        let name = newListName
        newListName = ""
        model.createList(name: name)
    }

    private func rename(_ list: TaskList) {
        let alert = NSAlert()
        alert.messageText = "重命名列表"
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = list.name
        alert.accessoryView = field
        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                model.updateList(id: list.id) { $0.name = name }
            }
        }
    }
}
```

```swift
// Sources/Todo/Views/ContentView.swift
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .frame(minWidth: 220)
        } content: {
            VStack(spacing: 8) {
                Text(currentTitle).font(.title2).bold()
                Text("选择或新建任务").foregroundStyle(.secondary)
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        } detail: {
            Text("选择任务查看详情")
                .foregroundStyle(.secondary)
                .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(colorScheme)
        .alert("出错了", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var currentTitle: String {
        switch model.selection {
        case .myDay: return "我的一天"
        case .important: return "重要"
        case .planned: return "计划"
        case .all: return "所有"
        case .completed: return "已完成"
        case .list(let id): return model.lists.first { $0.id == id }?.name ?? "列表"
        }
    }

    private var colorScheme: ColorScheme? {
        switch model.appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
```

```swift
// Sources/Todo/App/TodoApp.swift（替换）
import SwiftUI

@main
struct TodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Todo") {
            ContentView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 560)
                .task { await model.start() }
        }
    }
}
```

- [ ] **Step 5: 运行测试并人工启动**

Run: `swift test`
Expected: 全部通过（含新增 `AppModelTests` 2 个测试）

Run: `./scripts/build-app.sh && open Todo.app`
Expected: 三栏窗口；侧边栏智能列表 + 列表；可新建/重命名/改主题色/删除列表（弹确认框）。

- [ ] **Step 6: 提交**

```bash
git add Sources/Todo/App Sources/Todo/Views Tests/TodoTests/AppModelTests.swift
git commit -m "feat: 应用外壳、AppModel 核心与侧边栏列表管理"
```

---

### Task 13: 任务操作与任务区界面（列表/智能列表/搜索/批量/Undo）

**Files:**
- Create: `Sources/Todo/App/AppModel+Tasks.swift`
- Create: `Sources/Todo/Views/TaskAreaView.swift`
- Modify: `Sources/Todo/Views/ContentView.swift`
- Test: `Tests/TodoTests/AppModelTests.swift`

**Interfaces:**
- Consumes: `AppModel`（Task 12）、`TaskRepository`、`StepRepository`、`AttachmentRepository`、`RecurrenceService`
- Produces（`extension AppModel`）：
  - `addTask(title:)`、`toggleCompleted(taskId:)`、`updateTaskTitle(taskId:title:)`、`updateTaskImportance(taskId:)`
  - `deleteTask(taskId:)`、`deleteTasks(_:label:)`、`undoDelete()`、`batchComplete()`、`batchDelete()`、`batchAddToMyDay()`、`batchMove(toListId:)`
  - `moveTasks(fromOffsets:toOffset:)`、`applyTaskOrder(ids:)`、`toggleMyDay(taskId:)`、`updateSelectedTask(_:)`
  - `registerNotificationHandler()`、`handleNotificationAction(_:taskId:)`
  - 视图：`TaskAreaView`、`TaskListView`、`TaskRowView`、`BatchToolbar`、`MyDaySuggestionsView`、`PlannedListView`、`SearchResultsView`

- [ ] **Step 1: 给 AppModelTests 加失败测试**

```swift
// 追加到 Tests/TodoTests/AppModelTests.swift
    func testAddTaskToggleRecurringDeleteAndUndo() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        let list = try XCTUnwrap(model.lists.first)
        model.select(.list(list.id))
        model.addTask(title: "买牛奶\n买面包")
        XCTAssertEqual(model.tasks.map(\.title), ["买牛奶", "买面包"])

        let env = try XCTUnwrap(model.env)
        let first = try XCTUnwrap(model.tasks.first)
        var recurring = try XCTUnwrap(try env.tasks.find(id: first.id))
        recurring.dueDate = DateCodec.startOfDay(Date())
        recurring.recurrence = Recurrence(type: .daily, interval: 1)
        try env.tasks.update(recurring)
        model.reload()

        model.toggleCompleted(taskId: first.id)
        XCTAssertEqual(model.tasks.count, 2)
        XCTAssertTrue(model.tasks.contains { $0.source == "recurrence" && $0.title == "买牛奶" })
        XCTAssertEqual(model.completedTasks.count, 1)

        model.deleteTask(taskId: first.id)
        XCTAssertEqual(model.completedTasks.count, 0)
        XCTAssertNotNil(model.undo)
        model.undoDelete()
        XCTAssertEqual(model.completedTasks.count, 1)
        XCTAssertNil(model.undo)
    }
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter AppModelTests.testAddTaskToggleRecurringDeleteAndUndo`
Expected: FAIL（`toggleCompleted` 等未定义）

- [ ] **Step 3: 实现 AppModel+Tasks**

```swift
// Sources/Todo/App/AppModel+Tasks.swift
import Foundation

extension SidebarSelection {
    var listId: String? {
        if case .list(let id) = self { return id }
        return nil
    }
}

extension AppModel {
    var canReorderCurrentList: Bool {
        guard let id = selection.listId, let list = lists.first(where: { $0.id == id }) else { return false }
        return list.sortOrder == .position
    }

    func addTask(title: String) {
        guard let env else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let targetList = try env.lists.defaultList() ?? env.lists.ensureDefaultList()
            var targetListId = targetList.id
            var addToMyDay = false
            if let id = selection.listId {
                targetListId = id
            } else if selection == .myDay {
                addToMyDay = true
            }
            for line in trimmed.split(whereSeparator: \.isNewline).map(String.init) where !line.isEmpty {
                let task = try env.tasks.create(title: line, listId: targetListId)
                if addToMyDay { try env.tasks.setMyDay(id: task.id, day: DateCodec.day(Date())) }
            }
            reload()
            Task { await rescheduleNotifications() }
        } catch { errorMessage = error.localizedDescription }
    }

    func toggleCompleted(taskId: String) {
        guard let env, let task = try? env.tasks.find(id: taskId) else { return }
        do {
            if task.completedAt == nil {
                try env.tasks.setCompleted(id: taskId, completed: true)
                if task.recurrence.isActive,
                   let next = RecurrenceService.nextInstance(of: task, newId: UUID().uuidString) {
                    var copy = next
                    let open = try env.tasks.incompleteTasks(inList: task.listId)
                    copy.position = FractionalPosition.between(open.last?.position, nil)
                    try env.tasks.insert(copy)
                    for step in try env.steps.steps(for: taskId) {
                        _ = try env.steps.add(title: step.title, to: copy.id)
                    }
                    for attachment in try env.attachments.attachments(for: taskId) {
                        var copied = attachment
                        copied.id = UUID().uuidString
                        copied.taskId = copy.id
                        copied.deletedAt = nil
                        if !attachment.storedPath.isEmpty,
                           let source = env.store.absoluteURL(forStoredPath: attachment.storedPath),
                           let info = try? env.store.copyStoredFile(from: source, attachmentId: copied.id) {
                            copied.storedPath = info.storedPath
                        }
                        try env.attachments.insert(copied)
                    }
                }
            } else {
                try env.tasks.setCompleted(id: taskId, completed: false)
            }
            reload()
            Task { await rescheduleNotifications() }
        } catch { errorMessage = error.localizedDescription }
    }

    func updateTaskTitle(taskId: String, title: String) {
        guard let env, var task = try? env.tasks.find(id: taskId) else { return }
        task.title = title
        do { try env.tasks.update(task); reload() } catch { errorMessage = error.localizedDescription }
    }

    func updateTaskImportance(taskId: String) {
        guard let env, var task = try? env.tasks.find(id: taskId) else { return }
        task.importance = task.importance == 0 ? 1 : 0
        do { try env.tasks.update(task); reload() } catch { errorMessage = error.localizedDescription }
    }

    func updateSelectedTask(_ mutate: (inout TaskItem) -> Void) {
        guard let env, var task = detailTask else { return }
        mutate(&task)
        do {
            try env.tasks.update(task)
            reload()
            Task { await rescheduleNotifications() }
        } catch { errorMessage = error.localizedDescription }
    }

    func toggleMyDay(taskId: String) {
        guard let env, let task = try? env.tasks.find(id: taskId) else { return }
        let today = DateCodec.day(Date())
        let target: String? = task.myDayDate == today ? nil : today
        do {
            try env.tasks.setMyDay(id: taskId, day: target)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func deleteTask(taskId: String) {
        deleteTasks([taskId])
    }

    func deleteTasks(_ ids: [String], label: String = "任务已删除") {
        guard let env, !ids.isEmpty else { return }
        let now = Date()
        do {
            for id in ids { try env.tasks.delete(id: id, now: now) }
            undo = UndoState(taskIds: ids, label: label, deletedAt: now)
            checkedIds.subtract(ids)
            if let selectedTaskId, ids.contains(selectedTaskId) { self.selectedTaskId = nil }
            reload()
            Task { await rescheduleNotifications() }
            Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if self.undo?.deletedAt == now { self.undo = nil }
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func undoDelete() {
        guard let env, let undo else { return }
        do {
            for id in undo.taskIds { try env.tasks.restore(id: id, deletedAt: undo.deletedAt) }
            self.undo = nil
            reload()
            Task { await rescheduleNotifications() }
        } catch { errorMessage = error.localizedDescription }
    }

    func batchComplete() {
        guard let env else { return }
        let ids = Array(checkedIds)
        checkedIds.removeAll()
        for id in ids {
            if let task = try? env.tasks.find(id: id), task.completedAt == nil {
                toggleCompleted(taskId: id)
            }
        }
    }

    func batchDelete() {
        deleteTasks(Array(checkedIds), label: "已删除所选任务")
        checkedIds.removeAll()
    }

    func batchAddToMyDay() {
        let ids = Array(checkedIds)
        checkedIds.removeAll()
        for id in ids { toggleMyDay(taskId: id) }
    }

    func batchMove(toListId: String) {
        guard let env, !checkedIds.isEmpty else { return }
        do {
            var previous = try env.tasks.incompleteTasks(inList: toListId).last?.position
            for id in checkedIds {
                guard var task = try env.tasks.find(id: id) else { continue }
                previous = FractionalPosition.between(previous, nil)
                task.listId = toListId
                task.position = previous
                task.myDayDate = nil
                task.myDayPosition = nil
                try env.tasks.update(task)
            }
            checkedIds.removeAll()
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func moveTasks(fromOffsets: IndexSet, toOffset: Int) {
        guard canReorderCurrentList else { return }
        var ids = tasks.map(\.id)
        let moving = fromOffsets.sorted().map { ids[$0] }
        fromOffsets.sorted(by: >).forEach { ids.remove(at: $0) }
        let removedBefore = fromOffsets.filter { $0 < toOffset }.count
        ids.insert(contentsOf: moving, at: toOffset - removedBefore)
        applyTaskOrder(ids: ids)
    }

    func applyTaskOrder(ids: [String]) {
        guard let env else { return }
        do {
            var previous: String?
            for id in ids {
                guard var task = try env.tasks.find(id: id) else { continue }
                let position = FractionalPosition.between(previous, nil)
                task.position = position
                try env.tasks.update(task)
                previous = position
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func registerNotificationHandler() {
        NotificationEventBus.shared.onAction = { [weak self] action, taskId in
            Task { @MainActor in
                self?.handleNotificationAction(action, taskId: taskId)
            }
        }
    }

    func handleNotificationAction(_ action: NotificationAction, taskId: String) {
        guard let env, let task = try? env.tasks.find(id: taskId) else { return }
        switch action {
        case .complete:
            if task.completedAt == nil { toggleCompleted(taskId: taskId) }
        case .snoozeHour, .snoozeMorning:
            var updated = task
            updated.reminderAt = action == .snoozeHour
                ? NotificationPlanner.snoozeOneHour(from: Date())
                : NotificationPlanner.tomorrowMorning(from: Date())
            do {
                try env.tasks.update(updated)
                reload()
                Task { await rescheduleNotifications() }
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
```

- [ ] **Step 4: 实现任务区视图并接入 ContentView**

```swift
// Sources/Todo/Views/TaskAreaView.swift
import SwiftUI

struct TaskAreaView: View {
    @Environment(AppModel.self) private var model
    @State private var newTaskTitle = ""
    @FocusState private var addFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.searched {
                SearchResultsView()
            } else {
                if showsAddField { addField }
                switch model.selection {
                case .planned:
                    PlannedListView()
                case .myDay:
                    MyDaySuggestionsView()
                    TaskListView()
                case .completed:
                    CompletedGroupedView()
                default:
                    TaskListView()
                }
                BatchToolbar()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusQuickAdd)) { _ in addFocused = true }
    }

    private var header: some View {
        HStack {
            Text(title).font(.title2).bold()
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var title: String {
        switch model.selection {
        case .myDay: return "我的一天"
        case .important: return "重要"
        case .planned: return "计划"
        case .all: return "所有"
        case .completed: return "已完成"
        case .list(let id): return model.lists.first { $0.id == id }?.name ?? "列表"
        }
    }

    private var showsAddField: Bool {
        switch model.selection {
        case .planned, .completed: return false
        default: return true
        }
    }

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle").foregroundStyle(Color.accentColor)
            TextField("添加任务（可粘贴多行）", text: $newTaskTitle)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .onSubmit(submit)
            Button("添加", action: submit)
                .disabled(newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func submit() {
        let text = newTaskTitle
        newTaskTitle = ""
        model.addTask(title: text)
        addFocused = true
    }
}

struct TaskListView: View {
    @Environment(AppModel.self) private var model

    private var selectionBinding: Binding<Set<String>> {
        Binding(get: { model.checkedIds }, set: { newValue in
            let added = newValue.subtracting(model.checkedIds)
            model.checkedIds = newValue
            if newValue.count == 1, let id = added.first {
                model.selectedTaskId = id
                model.loadDetail()
            } else if newValue.isEmpty {
                model.selectedTaskId = nil
                model.loadDetail()
            }
        })
    }

    var body: some View {
        List(selection: selectionBinding) {
            ForEach(model.tasks) { task in
                TaskRowView(task: task, showsListName: showsListName)
                    .tag(task.id)
            }
            .onMove { from, to in model.moveTasks(fromOffsets: from, toOffset: to) }
            if !model.completedTasks.isEmpty {
                Section {
                    ForEach(model.completedTasks) { task in
                        TaskRowView(task: task, showsListName: showsListName)
                            .tag(task.id)
                    }
                } header: {
                    Text("已完成（\(model.completedTasks.count)）")
                }
            }
        }
        .overlay {
            if model.tasks.isEmpty && model.completedTasks.isEmpty {
                Text("暂无任务").foregroundStyle(.secondary)
            }
        }
    }

    private var showsListName: Bool {
        switch model.selection {
        case .list: return false
        default: return true
        }
    }
}

struct TaskRowView: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var showsListName: Bool = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.toggleCompleted(taskId: task.id) } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                    .font(.system(size: 16))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    TextField("标题", text: $draft)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(commit)
                        .onExitCommand { editing = false }
                } else {
                    Text(task.title.isEmpty ? "未命名任务" : task.title)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .onTapGesture(count: 2) {
                            draft = task.title
                            editing = true
                            focused = true
                        }
                }
                badges
            }
            Spacer(minLength: 0)
            if task.isImportant {
                Button { model.updateTaskImportance(taskId: task.id) } label: {
                    Image(systemName: "star.fill").foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .contextMenu {
            Button(task.isCompleted ? "取消完成" : "完成") { model.toggleCompleted(taskId: task.id) }
            Button("加入/移出我的一天") { model.toggleMyDay(taskId: task.id) }
            Button(task.isImportant ? "取消重要" : "标记重要") { model.updateTaskImportance(taskId: task.id) }
            Divider()
            Button("删除", role: .destructive) { model.deleteTask(taskId: task.id) }
        }
    }

    @ViewBuilder private var badges: some View {
        let meta = model.taskMeta[task.id]
        let hasDue = task.dueDate != nil
        let hasReminder = task.reminderAt != nil
        let hasSteps = (meta?.stepsTotal ?? 0) > 0
        let hasAttach = (meta?.attachmentCount ?? 0) > 0
        let listName = showsListName ? model.lists.first { $0.id == task.listId }?.name : nil
        if hasDue || hasReminder || hasSteps || hasAttach || listName != nil {
            HStack(spacing: 6) {
                if let due = task.dueDate { badge(Self.dayText(due), "calendar") }
                if let reminder = task.reminderAt { badge(Self.reminderText(reminder), "bell") }
                if hasSteps, let meta { badge("\(meta.stepsDone)/\(meta.stepsTotal)", "checklist") }
                if hasAttach, let meta { badge("\(meta.attachmentCount)", "paperclip") }
                if let listName { badge(listName, "list.bullet") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func badge(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon).labelStyle(.titleAndIcon)
    }

    private func commit() {
        editing = false
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != task.title {
            model.updateTaskTitle(taskId: task.id, title: trimmed)
        }
    }

    static func dayText(_ date: Date) -> String {
        let today = DateCodec.startOfDay(Date())
        if date == today { return "今天" }
        if date == DateCodec.addDays(1, to: today) { return "明天" }
        return DateCodec.day(date)
    }

    static func reminderText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f.string(from: date)
    }
}

struct BatchToolbar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.checkedIds.isEmpty {
            HStack(spacing: 10) {
                Text("已选 \(model.checkedIds.count) 项").font(.callout)
                Button("完成") { model.batchComplete() }
                Button("加入我的一天") { model.batchAddToMyDay() }
                Menu("移动到") {
                    ForEach(model.lists) { list in
                        Button(list.name) { model.batchMove(toListId: list.id) }
                    }
                }
                Button("删除", role: .destructive) { model.batchDelete() }
                Spacer()
                Button("取消选择") { model.checkedIds.removeAll() }
            }
            .padding(8)
            .background(.bar)
        }
    }
}

struct MyDaySuggestionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.suggestions.isEmpty {
            DisclosureGroup("建议（\(model.suggestions.count)）") {
                ForEach(model.suggestions) { task in
                    HStack {
                        Button { model.toggleMyDay(taskId: task.id) } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.plain)
                        Text(task.title)
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }
}

struct PlannedListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.plannedGroups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.tasks) { task in
                        TaskRowView(task: task, showsListName: true)
                    }
                }
            }
        }
        .overlay {
            if model.plannedGroups.isEmpty {
                Text("没有已计划的任务").foregroundStyle(.secondary)
            }
        }
    }
}

struct CompletedGroupedView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let grouped = Dictionary(grouping: model.completedTasks, by: \.listId)
        List {
            ForEach(model.lists) { list in
                if let items = grouped[list.id], !items.isEmpty {
                    Section(list.name) {
                        ForEach(items) { task in
                            TaskRowView(task: task, showsListName: false)
                        }
                    }
                }
            }
        }
        .overlay {
            if model.completedTasks.isEmpty {
                Text("暂无已完成任务").foregroundStyle(.secondary)
            }
        }
    }
}

struct SearchResultsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if !model.allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(model.allTags, id: \.self) { tag in
                            Button("#\(tag)") {
                                model.tagFilter = model.tagFilter == tag ? nil : tag
                                model.reload()
                            }
                            .buttonStyle(.bordered)
                            .tint(model.tagFilter == tag ? Color.accentColor : Color.secondary)
                        }
                    }
                    .padding(8)
                }
            }
            let grouped = Dictionary(grouping: model.searchResults, by: \.listId)
            List {
                ForEach(model.lists) { list in
                    if let items = grouped[list.id], !items.isEmpty {
                        Section(list.name) {
                            ForEach(items) { task in
                                TaskRowView(task: task, showsListName: false)
                            }
                        }
                    }
                }
            }
            .overlay {
                if model.searchResults.isEmpty {
                    Text("没有匹配的任务").foregroundStyle(.secondary)
                }
            }
        }
    }
}
```

```swift
// Sources/Todo/Views/ContentView.swift（替换 body 与 detail）
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showDetail = true

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .frame(minWidth: 220)
        } content: {
            TaskAreaView()
                .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if let undo = model.undo {
                        HStack {
                            Text(undo.label)
                            Spacer()
                            Button("撤销") { model.undoDelete() }
                        }
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding(10)
                    }
                }
        } detail: {
            if showDetail {
                if model.detailTask != nil {
                    TaskDetailView()
                        .frame(minWidth: 280)
                } else {
                    Text("选择任务查看详情")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .preferredColorScheme(colorScheme)
        .onReceive(NotificationCenter.default.publisher(for: .toggleDetailPane)) { _ in
            showDetail.toggle()
        }
        .alert("出错了", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var colorScheme: ColorScheme? {
        switch model.appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
```

> `ContentView` 引用 `TaskDetailView`；本任务提供可用的精简详情栏（标题、完成、重要、我的一天、删除），Task 14 将其替换为含步骤/附件/备注/重复的完整版本。

```swift
// Sources/Todo/Views/TaskDetailView.swift（精简版）
import SwiftUI

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let task = model.detailTask {
            VStack(alignment: .leading, spacing: 12) {
                TextField("标题", text: Binding(
                    get: { task.title },
                    set: { newValue in model.updateSelectedTask { t in t.title = newValue } }
                ))
                .textFieldStyle(.roundedBorder)
                HStack {
                    Button(task.isCompleted ? "取消完成" : "完成") { model.toggleCompleted(taskId: task.id) }
                    Button(task.isImportant ? "取消重要" : "标记重要") { model.updateTaskImportance(taskId: task.id) }
                    Button("加入/移出我的一天") { model.toggleMyDay(taskId: task.id) }
                }
                Spacer()
                Button("删除任务", role: .destructive) { model.deleteTask(taskId: task.id) }
            }
            .padding()
        }
    }
}
```

- [ ] **Step 5: 运行测试并人工启动**

Run: `swift test`
Expected: 全部通过（新增 1 个 AppModel 测试）

Run: `./scripts/build-app.sh && open Todo.app`
Expected: 选择列表后可添加（含多行粘贴）、完成、双击编辑、拖拽排序（按位置排序时）、右键菜单；`⌘`/`Shift` 多选出现批量条；删除后底部出现撤销条 5 秒；搜索框输入实时出结果、标签 chips 可点；我的一天显示建议区。

- [ ] **Step 6: 提交**

```bash
git add Sources/Todo/App/AppModel+Tasks.swift Sources/Todo/Views Tests/TodoTests/AppModelTests.swift
git commit -m "feat: 任务操作、任务区界面、智能列表与搜索"
```

---

### Task 14: 完整详情栏（属性、备注、步骤、附件）

**Files:**
- Create: `Sources/Todo/App/AppModel+Detail.swift`
- Modify: `Sources/Todo/Views/TaskDetailView.swift`（替换为完整实现）
- Test: `Tests/TodoTests/AppModelTests.swift`

**Interfaces:**
- Consumes: `AppModel`、`StepRepository`、`AttachmentRepository`、`AttachmentStore`
- Produces（`extension AppModel`）：
  - 步骤：`addStep(title:)`、`toggleStep(id:completed:)`、`renameStep(id:title:)`、`deleteStep(id:)`、`reorderSteps(fromOffsets:toOffset:)`
  - 附件：`pickAttachmentFiles()`、`addAttachmentFiles(_:)`、`pasteImageFromPasteboard()`、`addLinkAttachment(urlText:name:)`、`removeAttachment(id:)`、`openAttachment(id:)`、`revealAttachment(id:)`

- [ ] **Step 1: 给 AppModelTests 加失败测试**

```swift
// 追加到 Tests/TodoTests/AppModelTests.swift
    func testStepsAndAttachmentsThroughModel() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(dataDir: dir, notificationsEnabled: false)
        await model.start()
        let list = try XCTUnwrap(model.lists.first)
        model.select(.list(list.id))
        model.addTask(title: "写方案")
        let task = try XCTUnwrap(model.tasks.first)
        model.selectedTaskId = task.id
        model.loadDetail()

        model.addStep(title: "步骤一")
        XCTAssertEqual(model.steps.map(\.title), ["步骤一"])
        model.addStep(title: "步骤二")
        let stepOne = try XCTUnwrap(model.steps.first)
        model.toggleStep(id: stepOne.id, completed: true)
        XCTAssertEqual(model.steps.first?.completed, true)
        model.reorderSteps(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(model.steps.map(\.title), ["步骤二", "步骤一"])
        model.renameStep(id: stepOne.id, title: "步骤一改")
        XCTAssertTrue(model.steps.contains { $0.title == "步骤一改" })
        model.deleteStep(id: stepOne.id)
        XCTAssertEqual(model.steps.count, 1)

        let file = dir.appendingPathComponent("attachment.txt")
        try "abc".write(to: file, atomically: true, encoding: .utf8)
        model.addAttachmentFiles([file])
        XCTAssertEqual(model.attachments.count, 1)
        XCTAssertEqual(model.attachments.first?.displayName, "attachment.txt")
        let stored = try XCTUnwrap(model.attachments.first)
        let storedURL = try XCTUnwrap(model.env?.store.absoluteURL(forStoredPath: stored.storedPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storedURL.path))
        model.removeAttachment(id: stored.id)
        XCTAssertTrue(model.attachments.isEmpty)
    }
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --filter AppModelTests.testStepsAndAttachmentsThroughModel`
Expected: FAIL（`addStep` / `addAttachmentFiles` 未定义）

- [ ] **Step 3: 实现 AppModel+Detail**

```swift
// Sources/Todo/App/AppModel+Detail.swift
import Foundation
import AppKit

extension AppModel {
    // MARK: 步骤
    func addStep(title: String) {
        guard let env, let taskId = selectedTaskId else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do { _ = try env.steps.add(title: trimmed, to: taskId); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func toggleStep(id: String, completed: Bool) {
        guard let env else { return }
        do { try env.steps.setCompleted(id: id, completed: completed); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func renameStep(id: String, title: String) {
        guard let env else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do { try env.steps.rename(id: id, title: trimmed); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func deleteStep(id: String) {
        guard let env else { return }
        do { try env.steps.delete(id: id); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func reorderSteps(fromOffsets: IndexSet, toOffset: Int) {
        guard let env else { return }
        var ids = steps.map(\.id)
        let moving = fromOffsets.sorted().map { ids[$0] }
        fromOffsets.sorted(by: >).forEach { ids.remove(at: $0) }
        let removedBefore = fromOffsets.filter { $0 < toOffset }.count
        ids.insert(contentsOf: moving, at: toOffset - removedBefore)
        do {
            for (index, id) in ids.enumerated() {
                let after = index > 0 ? ids[index - 1] : nil
                let before = index < ids.count - 1 ? ids[index + 1] : nil
                try env.steps.move(id: id, after: after, before: before)
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: 附件
    func pickAttachmentFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK { addAttachmentFiles(panel.urls) }
    }

    func addAttachmentFiles(_ urls: [URL]) {
        guard let env, let taskId = selectedTaskId else { return }
        do {
            for url in urls {
                let id = UUID().uuidString
                let info = try env.store.storeFile(from: url, attachmentId: id)
                try env.attachments.insert(Attachment(
                    id: id, taskId: taskId, kind: info.kind, displayName: info.displayName,
                    storedPath: info.storedPath, webLink: nil, mime: info.mime, size: info.size,
                    createdAt: Date(), deletedAt: nil))
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func pasteImageFromPasteboard() {
        guard let env, let taskId = selectedTaskId else { return }
        let pb = NSPasteboard.general
        guard let data = pb.data(forType: .png) ?? pb.data(forType: .tiff),
              let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let id = UUID().uuidString
        do {
            let info = try env.store.storeImageData(png, name: "粘贴图片-\(id.prefix(8)).png", attachmentId: id)
            try env.attachments.insert(Attachment(
                id: id, taskId: taskId, kind: .image, displayName: info.displayName,
                storedPath: info.storedPath, webLink: nil, mime: info.mime, size: info.size,
                createdAt: Date(), deletedAt: nil))
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func addLinkAttachment(urlText: String, name: String) {
        guard let env, let taskId = selectedTaskId else { return }
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else {
            errorMessage = "链接格式无效"
            return
        }
        let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try env.attachments.insert(Attachment(
                id: UUID().uuidString, taskId: taskId, kind: .link,
                displayName: display.isEmpty ? trimmed : display, storedPath: "",
                webLink: trimmed, mime: nil, size: nil, createdAt: Date(), deletedAt: nil))
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func removeAttachment(id: String) {
        guard let env else { return }
        do { try env.attachments.delete(id: id); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func openAttachment(id: String) {
        guard let env, let item = try? env.attachments.find(id: id) else { return }
        if item.kind == .link, let link = item.webLink, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
            return
        }
        if let url = env.store.absoluteURL(forStoredPath: item.storedPath) {
            NSWorkspace.shared.open(url)
        }
    }

    func revealAttachment(id: String) {
        guard let env, let item = try? env.attachments.find(id: id),
              let url = env.store.absoluteURL(forStoredPath: item.storedPath) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
```

- [ ] **Step 4: 替换 TaskDetailView 为完整详情栏**

```swift
// Sources/Todo/Views/TaskDetailView.swift（替换）
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    @State private var newStep = ""
    @State private var showLinkSheet = false
    @State private var linkURL = ""
    @State private var linkName = ""

    var body: some View {
        if let task = model.detailTask {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    titleRow(task)
                    attributeRows(task)
                    notesSection(task)
                    stepsSection
                    attachmentsSection
                    Button("删除任务", role: .destructive) { model.deleteTask(taskId: task.id) }
                }
                .padding(14)
            }
            .alert("添加链接", isPresented: $showLinkSheet) {
                TextField("https://…", text: $linkURL)
                TextField("名称（可选）", text: $linkName)
                Button("添加") {
                    model.addLinkAttachment(urlText: linkURL, name: linkName)
                    linkURL = ""; linkName = ""
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func titleRow(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("标题", text: Binding(
                get: { task.title },
                set: { newValue in model.updateSelectedTask { t in t.title = newValue } }
            ), axis: .vertical)
            .font(.title3.bold())
            .textFieldStyle(.plain)

            HStack(spacing: 8) {
                Button { model.toggleCompleted(taskId: task.id) } label: {
                    Label(task.isCompleted ? "取消完成" : "完成", systemImage: task.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle")
                }
                Button { model.toggleMyDay(taskId: task.id) } label: {
                    Label(isInMyDay(task) ? "移出我的一天" : "加入我的一天", systemImage: "sun.max")
                }
                Button { model.updateTaskImportance(taskId: task.id) } label: {
                    Image(systemName: task.isImportant ? "star.fill" : "star")
                        .foregroundStyle(task.isImportant ? Color.yellow : Color.secondary)
                }
                .help(task.isImportant ? "取消重要" : "标记重要")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    @ViewBuilder private func attributeRows(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("截止日期", isOn: Binding(
                get: { task.dueDate != nil },
                set: { on in model.updateSelectedTask { t in t.dueDate = on ? DateCodec.startOfDay(Date()) : nil } }
            ))
            if let due = task.dueDate {
                DatePicker("日期", selection: Binding(
                    get: { due },
                    set: { value in model.updateSelectedTask { t in t.dueDate = DateCodec.startOfDay(value) } }
                ), displayedComponents: .date)
            }

            Toggle("提醒", isOn: Binding(
                get: { task.reminderAt != nil },
                set: { on in
                    let base = task.dueDate ?? DateCodec.startOfDay(Date())
                    model.updateSelectedTask { t in
                        t.reminderAt = on ? DateCodec.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) : nil
                    }
                }
            ))
            if let reminder = task.reminderAt {
                DatePicker("提醒时间", selection: Binding(
                    get: { reminder },
                    set: { value in model.updateSelectedTask { t in t.reminderAt = value } }
                ), displayedComponents: [.date, .hourAndMinute])
            }

            Picker("重复", selection: Binding(
                get: { task.recurrence.type },
                set: { type in model.updateSelectedTask { t in t.recurrence.type = type } }
            )) {
                ForEach(RecurrenceType.allCases) { type in Text(type.label).tag(type) }
            }
            if task.recurrence.type != .none {
                Stepper("每 \(task.recurrence.interval) \(unitLabel(task.recurrence.type))",
                        value: Binding(
                            get: { task.recurrence.interval },
                            set: { value in model.updateSelectedTask { t in t.recurrence.interval = max(1, value) } }
                        ), in: 1...365)
                if task.recurrence.type == .weekly {
                    weekdayPicker(task)
                }
            }

            Picker("列表", selection: Binding(
                get: { task.listId },
                set: { listId in model.updateSelectedTask { t in t.listId = listId } }
            )) {
                ForEach(model.lists) { list in Text(list.name).tag(list.id) }
            }
        }
    }

    private func weekdayPicker(_ task: TaskItem) -> some View {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let day = index + 1
                let selected = task.recurrence.daysOfWeek.contains(day)
                Button(labels[index]) {
                    model.updateSelectedTask { t in
                        if selected { t.recurrence.daysOfWeek.removeAll { $0 == day } }
                        else { t.recurrence.daysOfWeek = (t.recurrence.daysOfWeek + [day]).sorted() }
                    }
                }
                .buttonStyle(.bordered)
                .tint(selected ? Color.accentColor : Color.secondary)
                .controlSize(.small)
            }
        }
    }

    private func notesSection(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("备注").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: Binding(
                get: { task.notes },
                set: { newValue in model.updateSelectedTask { t in t.notes = newValue } }
            ))
            .font(.body)
            .frame(minHeight: 70, maxHeight: 140)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        }
    }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("步骤").font(.caption).foregroundStyle(.secondary)
            ForEach(model.steps) { step in
                HStack(spacing: 6) {
                    Button { model.toggleStep(id: step.id, completed: !step.completed) } label: {
                        Image(systemName: step.completed ? "checkmark.square.fill" : "square")
                    }
                    .buttonStyle(.plain)
                    TextField("步骤", text: Binding(
                        get: { step.title },
                        set: { newValue in model.renameStep(id: step.id, title: newValue) }
                    ))
                    .textFieldStyle(.plain)
                    .strikethrough(step.completed)
                    Button { model.deleteStep(id: step.id) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                TextField("添加步骤", text: $newStep)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addStep)
                Button("添加", action: addStep)
                    .disabled(newStep.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var attachmentsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("附件").font(.caption).foregroundStyle(.secondary)
            ForEach(model.attachments) { item in
                HStack(spacing: 6) {
                    if item.kind == .image,
                       let url = model.env?.store.absoluteURL(forStoredPath: item.storedPath),
                       let image = NSImage(contentsOf: url) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    Button(item.displayName) { model.openAttachment(id: item.id) }
                        .buttonStyle(.plain)
                        .lineLimit(1)
                    if item.kind == .link {
                        Image(systemName: "link").foregroundStyle(.secondary)
                    } else {
                        Button { model.revealAttachment(id: item.id) } label: { Image(systemName: "folder") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.removeAttachment(id: item.id) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("添加文件…") { model.pickAttachmentFiles() }
                Button("粘贴图片") { model.pasteImageFromPasteboard() }
                Button("添加链接…") { showLinkSheet = true }
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: nil) { providers in
            for provider in providers {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var url: URL?
                    if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                    else if let value = item as? URL { url = value }
                    if let url {
                        Task { @MainActor in model.addAttachmentFiles([url]) }
                    }
                }
            }
            return true
        }
    }

    private func addStep() {
        let title = newStep
        newStep = ""
        model.addStep(title: title)
    }

    private func isInMyDay(_ task: TaskItem) -> Bool {
        task.myDayDate == DateCodec.day(Date())
    }

    private func unitLabel(_ type: RecurrenceType) -> String {
        switch type {
        case .daily: return "天"
        case .weekly: return "周"
        case .monthly: return "月"
        case .yearly: return "年"
        case .none: return ""
        }
    }
}
```

- [ ] **Step 5: 运行测试并人工启动**

Run: `swift test`
Expected: 全部通过（新增 1 个测试）

Run: `./scripts/build-app.sh && open Todo.app`
Expected: 选中任务后右栏可改标题/截止/提醒/重复/列表/备注；步骤可增删改勾选；附件可选文件、拖入文件、粘贴剪贴板图片、添加链接、打开/在访达显示/删除。

- [ ] **Step 6: 提交**

```bash
git add Sources/Todo/App/AppModel+Detail.swift Sources/Todo/Views/TaskDetailView.swift Tests/TodoTests/AppModelTests.swift
git commit -m "feat: 完整任务详情栏（属性、备注、步骤、附件）"
```

---

### Task 15: 菜单栏命令、快捷键与通知动作接线

**Files:**
- Create: `Sources/Todo/App/AppCommands.swift`
- Modify: `Sources/Todo/App/TodoApp.swift`
- Modify: `Sources/Todo/App/AppModel.swift`（start 中注册通知动作）

**Interfaces:**
- Consumes: `AppModel`、`.focusQuickAdd/.focusSearch/.newList/.toggleDetailPane`（Task 12 定义）
- Produces: `AppCommands(model:)` 菜单与快捷键；`AppModel.start()` 调用 `registerNotificationHandler()`

- [ ] **Step 1: 实现 AppCommands**

```swift
// Sources/Todo/App/AppCommands.swift
import SwiftUI

struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建任务") {
                NotificationCenter.default.post(name: .focusQuickAdd, object: nil)
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("新建列表") {
                NotificationCenter.default.post(name: .newList, object: nil)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("搜索") {
                NotificationCenter.default.post(name: .focusSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: .command)
        }
        CommandMenu("任务") {
            Button("完成选中任务") {
                if let id = model.selectedTaskId { model.toggleCompleted(taskId: id) }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.selectedTaskId == nil)

            Button("切换详情栏") {
                NotificationCenter.default.post(name: .toggleDetailPane, object: nil)
            }
            .keyboardShortcut("i", modifiers: [.option, .command])

            Button("删除选中任务") {
                if let id = model.selectedTaskId { model.deleteTask(taskId: id) }
            }
            .keyboardShortcut(.delete, modifiers: [])
            .disabled(model.selectedTaskId == nil)

            Divider()

            Button("撤销删除") { model.undoDelete() }
                .disabled(model.undo == nil)
        }
    }
}
```

- [ ] **Step 2: 接入 TodoApp 与通知动作**

```swift
// Sources/Todo/App/TodoApp.swift（替换 body）
import SwiftUI

@main
struct TodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Todo") {
            ContentView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 560)
                .task { await model.start() }
        }
        .commands {
            AppCommands(model: model)
        }
    }
}
```

在 `Sources/Todo/App/AppModel.swift` 的 `start()` 中，在 `reload()` 之后、`await rescheduleNotifications()` 之前加入一行：

```swift
            registerNotificationHandler()
```

- [ ] **Step 3: 构建并人工验证菜单与快捷键**

Run: `swift test && ./scripts/build-app.sh && open Todo.app`
Expected: 菜单栏有「任务」菜单；`⌘N` 聚焦添加框、`⇧⌘N` 聚焦新建列表、`⌘F` 聚焦搜索、`⌘↩` 完成选中任务、`⌥⌘I` 切换详情栏、`⌘⌫` 删除选中任务；通知「完成」「延后 1 小时」「延后到明天上午」会回写任务（在系统通知上点按即可验证）。

- [ ] **Step 4: 提交**

```bash
git add Sources/Todo/App/AppCommands.swift Sources/Todo/App/TodoApp.swift Sources/Todo/App/AppModel.swift
git commit -m "feat: 菜单命令、快捷键与通知动作接线"
```

---

### Task 16: 设置窗口、应用图标、README 与最终冒烟

**Files:**
- Create: `Sources/Todo/Views/SettingsView.swift`
- Create: `scripts/make-icon.swift`
- Create: `README.md`
- Modify: `Sources/Todo/App/TodoApp.swift`（添加 Settings scene）
- Modify: `Sources/Todo/Views/SidebarView.swift`（底部设置入口）
- Modify: `scripts/build-app.sh`（生成图标并写入 Info.plist）
- Modify: `.gitignore`（忽略 `.icon-build/`）

**Interfaces:**
- Consumes: `AppModel`（`appearance/updateAppearance/sendTestNotification/runLegacyImport/backupNow/restoreNow/openDataDir/fileStamp`）、`LegacyImporter.defaultDatabaseURL/defaultAttachmentsURL`
- Produces: 设置窗口（通用/数据两个 Tab）、`Todo.app` 图标、构建与使用说明

- [ ] **Step 1: 实现设置窗口**

```swift
// Sources/Todo/Views/SettingsView.swift
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var authText = "未查询"
    @State private var legacyDB = LegacyImporter.defaultDatabaseURL().path
    @State private var legacyAttachments = LegacyImporter.defaultAttachmentsURL().path
    @State private var restoreCandidate: URL?

    var body: some View {
        TabView {
            generalTab.tabItem { Label("通用", systemImage: "gearshape") }
            dataTab.tabItem { Label("数据", systemImage: "externaldrive") }
        }
        .frame(width: 580, height: 460)
        .task { await refreshAuth() }
        .alert("还原备份", isPresented: Binding(
            get: { restoreCandidate != nil },
            set: { if !$0 { restoreCandidate = nil } }
        ), presenting: restoreCandidate) { url in
            Button("还原并覆盖当前数据", role: .destructive) {
                restoreCandidate = nil
                Task { await model.restoreNow(from: url) }
            }
            Button("取消", role: .cancel) { restoreCandidate = nil }
        } message: { _ in
            Text("还原前会自动备份当前数据。")
        }
    }

    private var generalTab: some View {
        Form {
            Picker("外观", selection: Binding(
                get: { model.appearance },
                set: { model.updateAppearance($0) }
            )) {
                Text("跟随系统").tag("system")
                Text("浅色").tag("light")
                Text("深色").tag("dark")
            }
            LabeledContent("通知权限") { Text(authText) }
            HStack {
                Button("发送测试通知") { model.sendTestNotification() }
                Button("重新查询权限") { Task { await refreshAuth() } }
            }
        }
        .padding(16)
    }

    private var dataTab: some View {
        Form {
            Section("从 Microsoft To Do 导入（替换当前数据，导入前自动备份）") {
                TextField("旧数据库路径", text: $legacyDB)
                TextField("旧附件目录", text: $legacyAttachments)
                HStack {
                    Button("选择数据库…") { if let url = chooseFile() { legacyDB = url.path } }
                    Button("选择附件目录…") { if let url = chooseDirectory() { legacyAttachments = url.path } }
                }
                Button("开始导入") {
                    model.runLegacyImport(
                        database: URL(fileURLWithPath: legacyDB),
                        attachments: URL(fileURLWithPath: legacyAttachments))
                }
                if let report = model.importReport {
                    Text("列表 \(report.lists) · 任务 \(report.tasks) · 步骤 \(report.steps) · 附件 \(report.attachments)（链接 \(report.linksOnly)）")
                        .font(.callout)
                    if !report.missingLocalFiles.isEmpty {
                        Text("缺少本地文件：\(report.missingLocalFiles.joined(separator: "、"))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("备份与还原") {
                Button("立即备份…") {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = "Todo-backup-\(AppModel.fileStamp(Date())).zip"
                    if panel.runModal() == .OK, let url = panel.url {
                        model.backupNow(to: url)
                    }
                }
                Button("从备份还原…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.zip]
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK {
                        restoreCandidate = panel.url
                    }
                }
                Button("打开数据目录") { model.openDataDir() }
            }
        }
        .padding(16)
    }

    private func refreshAuth() async {
        let status = await NotificationService.shared.authorizationStatus()
        switch status {
        case .authorized, .provisional: authText = "已授权"
        case .denied: authText = "已拒绝（请在系统设置 → 通知中开启 Todo）"
        case .notDetermined: authText = "未授权"
        @unknown default: authText = "未知"
        }
    }

    private func chooseFile() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func chooseDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}
```

在 `Sources/Todo/App/TodoApp.swift` 中给 `WindowGroup` 之后加入：

```swift
        Settings {
            SettingsView()
                .environment(model)
        }
```

在 `Sources/Todo/Views/SidebarView.swift` 的 `List { … }` 结束后、新建列表 HStack 之前加入：

```swift
            HStack {
                SettingsLink { Label("设置", systemImage: "gearshape") }
                    .buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
```

- [ ] **Step 2: 应用图标脚本与构建脚本更新**

```swift
// scripts/make-icon.swift
import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".icon-build")
let iconset = root.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(Int, String)] = [
    (16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"),
    (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"),
    (512, "512x512"), (1024, "512x512@2x")
]

for (px, name) in variants {
    let size = CGFloat(px)
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let inset = size * 0.08
    let path = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2),
                            xRadius: size * 0.2, yRadius: size * 0.2)
    NSColor(calibratedRed: 0.12, green: 0.48, blue: 0.96, alpha: 1).setFill()
    path.fill()
    let check = NSBezierPath()
    check.lineWidth = size * 0.08
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    check.move(to: NSPoint(x: size * 0.30, y: size * 0.52))
    check.line(to: NSPoint(x: size * 0.44, y: size * 0.36))
    check.line(to: NSPoint(x: size * 0.72, y: size * 0.66))
    NSColor.white.setStroke()
    check.stroke()
    image.unlockFocus()
    if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: iconset.appendingPathComponent("icon_\(name).png"))
    }
}
print(iconset.path)
```

在 `scripts/build-app.sh` 中，`cp ".build/release/Todo" …` 之前插入图标生成：

```bash
swift scripts/make-icon.swift "$PWD/.icon-build"
iconutil -c icns "$PWD/.icon-build/AppIcon.iconset" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
rm -rf "$PWD/.icon-build"
```

并在 Info.plist 的 `<dict>` 内增加：

```xml
  <key>CFBundleIconFile</key><string>AppIcon</string>
```

在 `.gitignore` 追加一行：

```text
.icon-build/
```

- [ ] **Step 3: 写 README**

```markdown
# Todo

macOS 本地待办应用（参考 Microsoft To Do 的功能模型，SwiftUI 原生实现）。无账号、无网络，数据全部保存在本机。

## 功能

- 列表（主题色、排序、显示/隐藏已完成）、待办、步骤、截止日期、提醒（本地通知）、重复任务、重要标记、备注
- 我的一天（手动加入 + 建议区，跨天自动失效）、计划、所有、已完成、全局搜索与 #标签
- 附件（文件复制本地、拖拽/粘贴图片、网页链接）、批量操作、拖拽排序、删除撤销
- 本地备份/还原（zip），首次启动自动备份且每 7 天一次（保留最近 5 份）
- 从本机 Microsoft To Do 数据一次性导入（设置 → 数据）

## 环境与构建

- macOS 14+，Xcode / Swift 6 工具链
- 构建 App：`./scripts/build-app.sh`，产物 `Todo.app`（ad-hoc 签名，可拖入 `/Applications` 长期使用）
- 运行测试：`swift test`
- 直接用 Xcode 打开 `Package.swift` 也可开发调试

## 数据位置

`~/Library/Application Support/Todo/`

- `todo.sqlite`：主数据库
- `attachments/`：附件副本
- `backups/`：自动/手动备份

详细设计见 `docs/superpowers/specs/2026-12-22-local-todo-design.md`。
```

- [ ] **Step 4: 全量测试、打包与人工冒烟**

Run: `swift test`
Expected: 全部测试通过

Run: `./scripts/build-app.sh && open Todo.app`
Expected: 冒烟清单逐项通过：
1. 侧边栏新建/重命名/改主题色/拖拽排序/删除列表（两种删除模式与确认框）
2. 列表行内添加（含粘贴多行）、完成/取消完成、双击编辑标题、拖拽排序、右键菜单
3. `⌘`/`Shift` 多选出现批量条（完成/加入我的一天/移动/删除）；删除后 5 秒 Undo 条可撤销
4. 我的一天：加入任务、建议区一键加入、已完成沉底；次日后旧任务不再出现在我的一天
5. 计划按已过期/今天/明天/本周/以后分组；重要/所有/已完成视图正常
6. 详情栏：截止、提醒、重复（每天/每周选星期/每月/每年 + 间隔）、列表、备注、步骤（增删改勾选）、附件（文件/拖拽/粘贴图片/链接/打开/删除）
7. 重复任务完成：生成下一实例，步骤重置、附件复制、提醒平移
8. 提醒：到点弹系统通知；退出应用后仍投递；通知「完成」「延后 1 小时」「延后到明天上午」回写成功
9. 搜索：标题/备注/步骤命中并分组高亮；标签 chips 过滤
10. 备份/还原：设置立即备份 → 改数据 → 还原后恢复原数据且附件完整
11. 旧数据导入：默认路径自动定位成功则导入；若权限受限手动选择后导入；报告数量与缺失文件清单正确
12. 外观切换浅色/深色/跟随系统；重启后保持
13. 应用图标在 Dock/访达中显示

- [ ] **Step 5: 提交**

```bash
git add Sources/Todo scripts README.md .gitignore
git commit -m "feat: 设置窗口、应用图标、README 与完整构建脚本"
```

---

## 计划完成后的验收

- `swift test` 全部通过（DateCodec / NotificationPlanner / SQLite / FractionalPosition / TagParser / RecurrenceService / Repository / TaskQueries / Attachment / LegacyImporter / BackupService / AppModel）
- `./scripts/build-app.sh` 产出 `Todo.app` 可独立运行
- 上述 13 项人工冒烟全部通过
- 真实数据验收：用设置 → 数据 → 从 Microsoft To Do 导入本机旧库，核对列表数、任务数、步骤数、附件数与本机 To Do 一致；若 REA 确认的字段映射与计划默认值不一致，先修正 `LegacyImporter` 及测试再验收
