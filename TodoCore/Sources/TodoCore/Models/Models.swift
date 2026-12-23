import Foundation

public enum RecurrenceType: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, daily, weekly, monthly, yearly
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        }
    }
}

public struct Recurrence: Equatable, Codable, Sendable {
    public var type: RecurrenceType
    public var interval: Int
    public var intervalType: String
    public var daysOfWeek: [Int]
    public var isActive: Bool { type != .none }
    public static let none = Recurrence()

    public init(type: RecurrenceType = .none, interval: Int = 1,
                intervalType: String = "", daysOfWeek: [Int] = []) {
        self.type = type
        self.interval = interval
        self.intervalType = intervalType
        self.daysOfWeek = daysOfWeek
    }
}

public enum ListSortOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case position, created, due, importance, alpha
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .position: return "与列表顺序一致"
        case .created: return "创建日期"
        case .due: return "截止日期"
        case .importance: return "重要性"
        case .alpha: return "字母顺序"
        }
    }
}

public enum SortDirection: String, Codable, Sendable {
    case asc, desc
}

public struct ListGroup: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var position: String
    public var collapsed: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(id: String, name: String, position: String, collapsed: Bool,
                createdAt: Date, updatedAt: Date, deletedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.position = position
        self.collapsed = collapsed
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

public struct TaskList: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var icon: String
    public var themeColor: String
    public var themeBackground: String
    public var position: String
    public var sortOrder: ListSortOrder
    public var sortDirection: SortDirection
    public var showCompleted: Bool
    public var isDefault: Bool
    public var groupId: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(id: String, name: String, icon: String = "", themeColor: String,
                themeBackground: String, position: String, sortOrder: ListSortOrder,
                sortDirection: SortDirection, showCompleted: Bool, isDefault: Bool,
                groupId: String? = nil, createdAt: Date, updatedAt: Date,
                deletedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
        self.themeColor = themeColor
        self.themeBackground = themeBackground
        self.position = position
        self.sortOrder = sortOrder
        self.sortDirection = sortDirection
        self.showCompleted = showCompleted
        self.isDefault = isDefault
        self.groupId = groupId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

public struct TaskItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var listId: String
    public var title: String
    public var notes: String
    public var completedAt: Date?
    public var dueDate: Date?
    public var importance: Int
    public var reminderAt: Date?
    public var recurrence: Recurrence
    public var myDayDate: String?
    public var myDayPosition: String?
    public var position: String
    public var source: String
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var isCompleted: Bool { completedAt != nil }
    public var isImportant: Bool { importance != 0 }

    public init(id: String, listId: String, title: String, notes: String,
                completedAt: Date? = nil, dueDate: Date? = nil, importance: Int = 0,
                reminderAt: Date? = nil, recurrence: Recurrence = .none,
                myDayDate: String? = nil, myDayPosition: String? = nil, position: String,
                source: String, createdAt: Date, updatedAt: Date, deletedAt: Date? = nil) {
        self.id = id
        self.listId = listId
        self.title = title
        self.notes = notes
        self.completedAt = completedAt
        self.dueDate = dueDate
        self.importance = importance
        self.reminderAt = reminderAt
        self.recurrence = recurrence
        self.myDayDate = myDayDate
        self.myDayPosition = myDayPosition
        self.position = position
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

public struct Step: Identifiable, Equatable, Sendable {
    public var id: String
    public var taskId: String
    public var title: String
    public var completed: Bool
    public var position: String
    public var createdAt: Date
    public var deletedAt: Date?

    public init(id: String, taskId: String, title: String, completed: Bool, position: String,
                createdAt: Date, deletedAt: Date? = nil) {
        self.id = id
        self.taskId = taskId
        self.title = title
        self.completed = completed
        self.position = position
        self.createdAt = createdAt
        self.deletedAt = deletedAt
    }
}

public enum AttachmentKind: String, Codable, Sendable {
    case file, image, link
}

public struct Attachment: Identifiable, Equatable, Sendable {
    public var id: String
    public var taskId: String
    public var kind: AttachmentKind
    public var displayName: String
    public var storedPath: String
    public var webLink: String?
    public var mime: String?
    public var size: Int64?
    public var createdAt: Date
    public var deletedAt: Date?

    public init(id: String, taskId: String, kind: AttachmentKind, displayName: String,
                storedPath: String, webLink: String? = nil, mime: String? = nil,
                size: Int64? = nil, createdAt: Date, deletedAt: Date? = nil) {
        self.id = id
        self.taskId = taskId
        self.kind = kind
        self.displayName = displayName
        self.storedPath = storedPath
        self.webLink = webLink
        self.mime = mime
        self.size = size
        self.createdAt = createdAt
        self.deletedAt = deletedAt
    }
}
