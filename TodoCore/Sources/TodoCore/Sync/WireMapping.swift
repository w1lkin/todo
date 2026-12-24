import Foundation

public struct SQLBinding {
    public let column: String
    public let value: Any?

    public init(column: String, value: Any?) {
        self.column = column
        self.value = value
    }
}

/// Mapping between domain models and canonical wire field values (spec §4.1).
public enum WireMapping {
    public static let recurrenceColumns = [
        "recurrence_type", "recurrence_interval", "recurrence_interval_type", "recurrence_days_of_week"
    ]

    // MARK: Field whitelist

    public static func fields(for entity: SyncEntity) -> Set<String> {
        switch entity {
        case .list:
            return ["name", "icon", "themeColor", "themeBackground", "position", "sortOrder", "sortDirection",
                    "showCompleted", "isDefault", "groupId", "deletedAt", "createdAt"]
        case .listGroup:
            return ["name", "position", "collapsed", "deletedAt", "createdAt"]
        case .task:
            return ["listId", "title", "notes", "completedAt", "dueDate", "importance", "reminderAt",
                    "recurrence", "myDayDate", "myDayPosition", "position", "source", "deletedAt", "createdAt"]
        case .step:
            return ["taskId", "title", "completed", "position", "deletedAt", "createdAt"]
        }
    }

    // MARK: Domain -> wire

    public static func fields(of list: TaskList) -> [String: JSONValue] {
        var f: [String: JSONValue] = [:]
        f["name"] = .string(list.name)
        f["icon"] = .string(list.icon)
        f["themeColor"] = .string(list.themeColor)
        f["themeBackground"] = .string(list.themeBackground)
        f["position"] = .string(list.position)
        f["sortOrder"] = .string(list.sortOrder.rawValue)
        f["sortDirection"] = .string(list.sortDirection.rawValue)
        f["showCompleted"] = .bool(list.showCompleted)
        f["isDefault"] = .bool(list.isDefault)
        f["groupId"] = list.groupId.map { .string($0) } ?? .null
        f["deletedAt"] = list.deletedAt.map { .string(DateCodec.wireStamp($0)) } ?? .null
        f["createdAt"] = .string(DateCodec.wireStamp(list.createdAt))
        return f
    }

    public static func fields(of group: ListGroup) -> [String: JSONValue] {
        var f: [String: JSONValue] = [:]
        f["name"] = .string(group.name)
        f["position"] = .string(group.position)
        f["collapsed"] = .bool(group.collapsed)
        f["deletedAt"] = group.deletedAt.map { .string(DateCodec.wireStamp($0)) } ?? .null
        f["createdAt"] = .string(DateCodec.wireStamp(group.createdAt))
        return f
    }

    public static func fields(of task: TaskItem) -> [String: JSONValue] {
        var f: [String: JSONValue] = [:]
        f["listId"] = .string(task.listId)
        f["title"] = .string(task.title)
        f["notes"] = .string(task.notes)
        f["completedAt"] = task.completedAt.map { .string(DateCodec.wireStamp($0)) } ?? .null
        f["dueDate"] = task.dueDate.map { .string(DateCodec.day($0)) } ?? .null
        f["importance"] = .int(Int64(task.importance))
        f["reminderAt"] = task.reminderAt.map { .string(DateCodec.wireStamp($0)) } ?? .null
        f["recurrence"] = recurrenceValue(task.recurrence)
        f["myDayDate"] = task.myDayDate.map { .string($0) } ?? .null
        f["myDayPosition"] = task.myDayPosition.map { .string($0) } ?? .null
        f["position"] = .string(task.position)
        f["source"] = .string(task.source)
        f["deletedAt"] = task.deletedAt.map { .string(DateCodec.wireStamp($0)) } ?? .null
        f["createdAt"] = .string(DateCodec.wireStamp(task.createdAt))
        return f
    }

    public static func fields(of step: Step) -> [String: JSONValue] {
        var f: [String: JSONValue] = [:]
        f["taskId"] = .string(step.taskId)
        f["title"] = .string(step.title)
        f["completed"] = .bool(step.completed)
        f["position"] = .string(step.position)
        f["deletedAt"] = step.deletedAt.map { .string(DateCodec.wireStamp($0)) } ?? .null
        f["createdAt"] = .string(DateCodec.wireStamp(step.createdAt))
        return f
    }

    public static func recurrenceValue(_ recurrence: Recurrence) -> JSONValue {
        .object([
            "type": .string(recurrence.type.rawValue),
            "interval": .int(Int64(recurrence.interval)),
            "intervalType": .string(recurrence.intervalType),
            "daysOfWeek": .array(recurrence.daysOfWeek.map { .int(Int64($0)) }),
        ])
    }

    public static func changedFields(old: [String: JSONValue], new: [String: JSONValue]) -> [String: JSONValue] {
        var changed: [String: JSONValue] = [:]
        for (key, newValue) in new where old[key] != newValue {
            changed[key] = newValue
        }
        return changed
    }

    // MARK: Wire -> SQL bindings

    /// Whitelisted 1:1 field → column mapping. `recurrence` expands to 4 columns and returns nil here.
    public static func column(for entity: SyncEntity, field: String) -> String? {
        switch (entity, field) {
        case (.list, "name"): return "name"
        case (.list, "icon"): return "icon"
        case (.list, "themeColor"): return "theme_color"
        case (.list, "themeBackground"): return "theme_background"
        case (.list, "position"): return "position"
        case (.list, "sortOrder"): return "sort_order"
        case (.list, "sortDirection"): return "sort_direction"
        case (.list, "showCompleted"): return "show_completed"
        case (.list, "isDefault"): return "is_default"
        case (.list, "groupId"): return "group_id"
        case (.list, "deletedAt"): return "deleted_at"
        case (.list, "createdAt"): return "created_at"
        case (.listGroup, "name"): return "name"
        case (.listGroup, "position"): return "position"
        case (.listGroup, "collapsed"): return "collapsed"
        case (.listGroup, "deletedAt"): return "deleted_at"
        case (.listGroup, "createdAt"): return "created_at"
        case (.task, "listId"): return "list_id"
        case (.task, "title"): return "title"
        case (.task, "notes"): return "notes"
        case (.task, "completedAt"): return "completed_at"
        case (.task, "dueDate"): return "due_date"
        case (.task, "importance"): return "importance"
        case (.task, "reminderAt"): return "reminder_at"
        case (.task, "myDayDate"): return "my_day_date"
        case (.task, "myDayPosition"): return "my_day_position"
        case (.task, "position"): return "position"
        case (.task, "source"): return "source"
        case (.task, "deletedAt"): return "deleted_at"
        case (.task, "createdAt"): return "created_at"
        case (.step, "taskId"): return "task_id"
        case (.step, "title"): return "title"
        case (.step, "completed"): return "completed"
        case (.step, "position"): return "position"
        case (.step, "deletedAt"): return "deleted_at"
        case (.step, "createdAt"): return "created_at"
        default: return nil
        }
    }

    /// Converts a wire field value to the local SQL column binding(s). Unknown fields yield `[]`.
    public static func sqlBindings(entity: SyncEntity, field: String, value: JSONValue) -> [SQLBinding] {
        if entity == .task && field == "recurrence" {
            return recurrenceBindings(value)
        }
        guard let column = column(for: entity, field: field) else { return [] }
        return [SQLBinding(column: column, value: sqlValue(entity: entity, field: field, value: value))]
    }

    private static func recurrenceBindings(_ value: JSONValue) -> [SQLBinding] {
        let object = value.objectValue ?? [:]
        let type = object["type"]?.stringValue ?? RecurrenceType.none.rawValue
        let interval = object["interval"]?.intValue ?? 1
        let intervalType = object["intervalType"]?.stringValue ?? ""
        let days = (object["daysOfWeek"]?.arrayValue ?? [])
            .compactMap { $0.intValue }
            .map(String.init)
            .joined(separator: ",")
        return [
            SQLBinding(column: "recurrence_type", value: type),
            SQLBinding(column: "recurrence_interval", value: interval),
            SQLBinding(column: "recurrence_interval_type", value: intervalType),
            SQLBinding(column: "recurrence_days_of_week", value: days),
        ]
    }

    private static func sqlValue(entity: SyncEntity, field: String, value: JSONValue) -> Any? {
        if field == "completedAt" || field == "reminderAt" || field == "deletedAt" || field == "createdAt" {
            guard let raw = value.stringValue, let date = DateCodec.date(fromWireStamp: raw) else { return nil }
            return DateCodec.stamp(date)
        }
        if field == "dueDate" {
            guard let raw = value.stringValue else { return nil }
            if let day = DateCodec.date(fromDay: raw) { return DateCodec.day(day) }
            return nil
        }
        switch (entity, field) {
        case (.list, "showCompleted"), (.list, "isDefault"):
            return value.boolValue
        case (.listGroup, "collapsed"):
            return value.boolValue
        case (.step, "completed"):
            return value.boolValue
        case (.task, "importance"):
            return value.intValue
        default:
            return value.stringValue
        }
    }
}
