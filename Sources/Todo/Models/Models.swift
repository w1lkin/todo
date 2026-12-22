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

struct ListGroup: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var position: String
    var collapsed: Bool
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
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
    var groupId: String?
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
