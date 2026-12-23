import Foundation
import TodoCore

enum TodoWidgetGroup {
    static let identifier = "group.local.welkin.todo"
    static let folderName = "Todo"

    static func databaseURL() -> URL? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) else { return nil }
        return container
            .appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent("todo.sqlite")
    }

    static let legacyDatabaseURL: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(folderName, isDirectory: true)
        .appendingPathComponent("todo.sqlite")
}

struct WidgetSelection: Hashable {
    let id: String
    let title: String
    let emoji: String?
    let symbolName: String?

    init(id: String, title: String, emoji: String? = nil, symbolName: String? = nil) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.symbolName = symbolName
    }
}

enum WidgetDueStyle {
    case none
    case today
    case overdue
    case normal
}

struct WidgetTask: Identifiable {
    let id: String
    let title: String
    let listEmoji: String
    let listName: String
    let showListName: Bool
    let dueText: String?
    let dueStyle: WidgetDueStyle
    let hasReminder: Bool
    let recurrenceText: String?
}

struct WidgetSnapshot {
    let selectionId: String
    let title: String
    let symbolName: String?
    let emoji: String?
    let dateText: String
    let themeColor: String
    let tasks: [WidgetTask]

    static let placeholder = WidgetSnapshot(
        selectionId: "my-day",
        title: "我的一天",
        symbolName: "sun.max",
        emoji: nil,
        dateText: WidgetText.dateLine(Date()),
        themeColor: "blue",
        tasks: [
            WidgetTask(
                id: "placeholder-1",
                title: "报告管理设计评审",
                listEmoji: "🔧",
                listName: "工作",
                showListName: true,
                dueText: "今天",
                dueStyle: .today,
                hasReminder: true,
                recurrenceText: nil
            )
        ]
    )
}

enum WidgetText {
    static func dateLine(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        return formatter.string(from: date)
    }

    static func dueLabel(_ due: Date, now: Date) -> (text: String, style: WidgetDueStyle) {
        let calendar = DateCodec.calendar
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: due)
        if day < today {
            return (monthDay(due), .overdue)
        }
        if day == today {
            return ("今天", .today)
        }
        if day == DateCodec.addDays(1, to: today) {
            return ("明天", .normal)
        }
        return (monthDay(due), .normal)
    }

    static func monthDay(_ date: Date) -> String {
        let calendar = DateCodec.calendar
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            ? "M月d日"
            : "yyyy年M月d日"
        return formatter.string(from: date)
    }

    static func recurrenceSummary(_ recurrence: Recurrence) -> String {
        if recurrence.type == .weekly,
           max(1, recurrence.interval) == 1,
           recurrence.daysOfWeek.sorted() == [1, 2, 3, 4, 5] {
            return "工作日"
        }
        let unit: String
        switch recurrence.type {
        case .daily: unit = "天"
        case .weekly: unit = "周"
        case .monthly: unit = "月"
        case .yearly: unit = "年"
        case .none: unit = ""
        }
        if max(1, recurrence.interval) > 1 {
            return "每 \(recurrence.interval) \(unit)"
        }
        return recurrence.type.label
    }
}

enum TodoWidgetLoader {
    static let myDayID = "my-day"
    static let allID = "all"
    static let listPrefix = "list:"

    static func listEmoji(_ list: TaskList) -> String {
        list.icon.isEmpty ? ListIcon.themeIcon(for: list.themeColor) : list.icon
    }

    static func selectionChoices() -> [WidgetSelection] {
        var choices: [WidgetSelection] = [
            WidgetSelection(id: myDayID, title: "我的一天", symbolName: "sun.max"),
            WidgetSelection(id: allID, title: "全部", symbolName: "infinity")
        ]
        if let db = openDatabaseSync() {
            let lists = (try? ListRepository(db: db).all()) ?? []
            for list in lists {
                choices.append(
                    WidgetSelection(
                        id: listPrefix + list.id,
                        title: list.name,
                        emoji: listEmoji(list)
                    )
                )
            }
        }
        return choices
    }

    static func load(selectionId: String, now: Date = Date()) -> WidgetSnapshot {
        let dateText = WidgetText.dateLine(now)
        guard let db = openDatabaseSync() else {
            return WidgetSnapshot(
                selectionId: selectionId,
                title: "我的一天",
                symbolName: "sun.max",
                emoji: nil,
                dateText: dateText,
                themeColor: "blue",
                tasks: []
            )
        }
        let lists = (try? ListRepository(db: db).all()) ?? []
        let tasksRepo = TaskRepository(db: db)
        let settings = SettingsRepository(db: db)
        let listById = Dictionary(lists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        if selectionId == myDayID {
            let theme = (try? settings.string(for: SettingsKey.myDayThemeColor)) ?? "blue"
            let today = DateCodec.day(now)
            let items = (try? tasksRepo.myDayTasks(day: today)) ?? []
            return WidgetSnapshot(
                selectionId: selectionId,
                title: "我的一天",
                symbolName: "sun.max",
                emoji: nil,
                dateText: dateText,
                themeColor: theme,
                tasks: makeTasks(items, lists: listById, now: now, showListName: true)
            )
        }

        if selectionId == allID {
            let items = (try? tasksRepo.allOpenTasksOrdered()) ?? []
            return WidgetSnapshot(
                selectionId: selectionId,
                title: "全部",
                symbolName: "infinity",
                emoji: nil,
                dateText: dateText,
                themeColor: "blue",
                tasks: makeTasks(items, lists: listById, now: now, showListName: true)
            )
        }

        let listId = selectionId.hasPrefix(listPrefix)
            ? String(selectionId.dropFirst(listPrefix.count))
            : selectionId
        if let list = lists.first(where: { $0.id == listId }) {
            let items = (try? tasksRepo.sortedIncompleteTasks(inList: list)) ?? []
            return WidgetSnapshot(
                selectionId: selectionId,
                title: list.name,
                symbolName: nil,
                emoji: listEmoji(list),
                dateText: dateText,
                themeColor: list.themeColor,
                tasks: makeTasks(items, lists: listById, now: now, showListName: false)
            )
        }

        // 配置的列表已删除时回退到我的一天
        let theme = (try? settings.string(for: SettingsKey.myDayThemeColor)) ?? "blue"
        let today = DateCodec.day(now)
        let items = (try? tasksRepo.myDayTasks(day: today)) ?? []
        return WidgetSnapshot(
            selectionId: myDayID,
            title: "我的一天",
            symbolName: "sun.max",
            emoji: nil,
            dateText: dateText,
            themeColor: theme,
            tasks: makeTasks(items, lists: listById, now: now, showListName: true)
        )
    }

    private static func makeTasks(
        _ items: [TaskItem],
        lists: [String: TaskList],
        now: Date,
        showListName: Bool
    ) -> [WidgetTask] {
        items.map { task in
            let list = lists[task.listId]
            let due = task.dueDate.map { WidgetText.dueLabel($0, now: now) }
            return WidgetTask(
                id: task.id,
                title: task.title,
                listEmoji: list.map(listEmoji) ?? "📋",
                listName: list?.name ?? "任务",
                showListName: showListName,
                dueText: due?.text,
                dueStyle: due?.style ?? .none,
                hasReminder: task.reminderAt != nil,
                recurrenceText: task.recurrence.isActive
                    ? WidgetText.recurrenceSummary(task.recurrence)
                    : nil
            )
        }
    }

    private static func openDatabaseSync() -> SQLiteDB? {
        let candidates = [TodoWidgetGroup.databaseURL(), TodoWidgetGroup.legacyDatabaseURL]
        for url in candidates.compactMap({ $0 }) {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            if let db = try? SQLiteDB(path: url.path) {
                return db
            }
        }
        return nil
    }
}
