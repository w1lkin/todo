import Foundation

/// Applies remote ops with field-level LWW, tracks list/group space ownership and rebuilds
/// domain rows from the owning space's field snapshots.
public final class Merger {
    private let db: SQLiteDB
    private let store: SyncStore

    private static let nullableColumns: Set<String> = [
        "deleted_at", "completed_at", "due_date", "reminder_at", "my_day_date", "my_day_position", "group_id"
    ]

    public init(db: SQLiteDB) {
        self.db = db
        self.store = SyncStore(db: db)
    }

    /// Applies ops (sorted by seq) and advances `sync_spaces.last_seq` monotonically.
    /// Returns the space's resulting `last_seq`.
    @discardableResult
    public func apply(spaceId: String, ops: [SequencedOp], now: Date = Date()) throws -> Int {
        try ChangeRecorder.withoutRecording {
            try db.transaction {
                try applyLocked(spaceId: spaceId, ops: ops, now: now)
            }
        }
    }

    private func applyLocked(spaceId: String, ops: [SequencedOp], now: Date) throws -> Int {
        let sorted = ops.sorted { $0.seq < $1.seq }
        guard !sorted.isEmpty else { return try store.lastSeq(spaceId: spaceId) }

        var clock = try loadClock()
        var touchedLists = Set<String>()
        var touchedGroups = Set<String>()
        var touchedTasks = Set<String>()
        var touchedSteps = Set<String>()
        var maxSeq = try store.lastSeq(spaceId: spaceId)

        for sequenced in sorted {
            let op = sequenced.op
            clock.observe(op.stamp)
            maxSeq = max(maxSeq, sequenced.seq)
            guard let entity = SyncEntity(rawValue: op.entity) else { continue }
            let allowed = WireMapping.fields(for: entity)

            for (field, value) in op.fields where allowed.contains(field) {
                if let existing = try store.stamp(spaceId: spaceId, entity: entity.rawValue,
                                                  entityId: op.entityId, field: field),
                   !Stamp.isNewer(op.stamp, than: existing) {
                    continue
                }
                let valueJSON: String? = value == .null ? nil : JSONCoding.encode(value)
                try store.upsertField(spaceId: spaceId, entity: entity.rawValue, entityId: op.entityId,
                                      field: field, valueJSON: valueJSON, stamp: op.stamp)
            }

            switch entity {
            case .list:
                if let current = try store.listSpace(listId: op.entityId) {
                    if Stamp.isNewer(op.stamp, than: current.ownerStamp) {
                        try store.setListSpace(listId: op.entityId, spaceId: spaceId, ownerStamp: op.stamp)
                    }
                } else {
                    try store.setListSpace(listId: op.entityId, spaceId: spaceId, ownerStamp: op.stamp)
                }
                touchedLists.insert(op.entityId)
            case .listGroup:
                if let current = try store.listGroupSpace(groupId: op.entityId) {
                    if Stamp.isNewer(op.stamp, than: current.ownerStamp) {
                        try store.setListGroupSpace(groupId: op.entityId, spaceId: spaceId, ownerStamp: op.stamp)
                    }
                } else {
                    try store.setListGroupSpace(groupId: op.entityId, spaceId: spaceId, ownerStamp: op.stamp)
                }
                touchedGroups.insert(op.entityId)
            case .task:
                touchedTasks.insert(op.entityId)
            case .step:
                touchedSteps.insert(op.entityId)
            }
        }

        try saveClock(clock)
        if maxSeq > (try store.lastSeq(spaceId: spaceId) ) {
            try store.setLastSeq(spaceId: spaceId, seq: maxSeq)
        }

        for groupId in touchedGroups {
            if let space = try store.listGroupSpace(groupId: groupId)?.spaceId {
                try materialize(spaceId: space, entity: .listGroup, entityId: groupId, now: now)
            }
        }
        for listId in touchedLists {
            if let space = try store.listSpace(listId: listId)?.spaceId {
                try materialize(spaceId: space, entity: .list, entityId: listId, now: now)
                try rebuildListChildren(spaceId: space, listId: listId, now: now)
            }
        }
        for taskId in touchedTasks {
            if let listId = try taskListId(taskId),
               let space = try store.listSpace(listId: listId)?.spaceId {
                try materialize(spaceId: space, entity: .task, entityId: taskId, now: now)
            }
        }
        for stepId in touchedSteps {
            if let taskId = try stepTaskId(stepId),
               let listId = try taskListId(taskId),
               let space = try store.listSpace(listId: listId)?.spaceId {
                try materialize(spaceId: space, entity: .step, entityId: stepId, now: now)
            }
        }
        return maxSeq
    }

    // MARK: Materialization

    private func materialize(spaceId: String, entity: SyncEntity, entityId: String, now: Date) throws {
        let fields = try store.fields(spaceId: spaceId, entity: entity.rawValue, entityId: entityId)
        guard !fields.isEmpty else { return }

        func decoded(_ field: String) -> JSONValue? {
            guard let stamp = fields[field] else { return nil }
            guard let raw = stamp.valueJSON else { return .null }
            return JSONCoding.decode(JSONValue.self, from: raw) ?? .null
        }

        let stampNow = DateCodec.stamp(now)
        switch entity {
        case .list:
            try db.execute("INSERT OR IGNORE INTO lists(id, name, position, created_at, updated_at) VALUES(?, '', 'V', ?, ?);",
                           [entityId, stampNow, stampNow])
        case .listGroup:
            try db.execute("INSERT OR IGNORE INTO list_groups(id, name, position, created_at, updated_at) VALUES(?, '', 'V', ?, ?);",
                           [entityId, stampNow, stampNow])
        case .task:
            guard let listId = decoded("listId")?.stringValue else { return }
            try db.execute("INSERT OR IGNORE INTO tasks(id, list_id, title, position, created_at, updated_at) VALUES(?, ?, '', 'V', ?, ?);",
                           [entityId, listId, stampNow, stampNow])
        case .step:
            guard let taskId = decoded("taskId")?.stringValue else { return }
            try db.execute("INSERT OR IGNORE INTO steps(id, task_id, title, position, created_at) VALUES(?, ?, '', 'V', ?);",
                           [entityId, taskId, stampNow])
        }

        for (field, stamp) in fields {
            let value: JSONValue
            if let raw = stamp.valueJSON, let parsed = JSONCoding.decode(JSONValue.self, from: raw) {
                value = parsed
            } else {
                value = .null
            }
            for binding in WireMapping.sqlBindings(entity: entity, field: field, value: value) {
                if binding.value == nil && !Self.nullableColumns.contains(binding.column) { continue }
                try db.execute("UPDATE \(entity.tableName) SET \(binding.column) = ? WHERE id = ?;",
                               [binding.value, entityId])
            }
        }

        if entity != .step {
            try db.execute("UPDATE \(entity.tableName) SET updated_at = ? WHERE id = ?;", [stampNow, entityId])
        }

        if entity == .task,
           let row = try db.query("SELECT * FROM tasks WHERE id = ?;", [entityId]).first,
           let task = TaskRepository.map(row) {
            try TaskRepository(db: db).syncTags(for: task)
        }
    }

    private func rebuildListChildren(spaceId: String, listId: String, now: Date) throws {
        let listValue = JSONCoding.encode(JSONValue.string(listId))
        let taskIds = try db.query("""
            SELECT DISTINCT entity_id FROM crdt_fields
            WHERE space_id = ? AND entity = 'task' AND field = 'listId' AND value = ?;
            """, [spaceId, listValue]).compactMap { $0["entity_id"] as? String }
        for taskId in taskIds {
            try materialize(spaceId: spaceId, entity: .task, entityId: taskId, now: now)
            let taskValue = JSONCoding.encode(JSONValue.string(taskId))
            let stepIds = try db.query("""
                SELECT DISTINCT entity_id FROM crdt_fields
                WHERE space_id = ? AND entity = 'step' AND field = 'taskId' AND value = ?;
                """, [spaceId, taskValue]).compactMap { $0["entity_id"] as? String }
            for stepId in stepIds {
                try materialize(spaceId: spaceId, entity: .step, entityId: stepId, now: now)
            }
        }
    }

    // MARK: Lookups

    private func taskListId(_ taskId: String) throws -> String? {
        let row = try db.query("""
            SELECT value FROM crdt_fields
            WHERE entity = 'task' AND entity_id = ? AND field = 'listId' AND value IS NOT NULL
            ORDER BY stamp DESC LIMIT 1;
            """, [taskId]).first
        guard let raw = row?["value"] as? String else { return nil }
        return JSONCoding.decode(JSONValue.self, from: raw)?.stringValue
    }

    private func stepTaskId(_ stepId: String) throws -> String? {
        let row = try db.query("""
            SELECT value FROM crdt_fields
            WHERE entity = 'step' AND entity_id = ? AND field = 'taskId' AND value IS NOT NULL
            ORDER BY stamp DESC LIMIT 1;
            """, [stepId]).first
        guard let raw = row?["value"] as? String else { return nil }
        return JSONCoding.decode(JSONValue.self, from: raw)?.stringValue
    }

    // MARK: Clock

    private func loadClock() throws -> HLCClock {
        let deviceId = try store.meta("device_id") ?? "observer"
        let ms = try store.meta("hlc_ms").flatMap(Int64.init) ?? 0
        let counter = try store.meta("hlc_counter").flatMap(Int.init) ?? 0
        return HLCClock(deviceId: deviceId, lastMs: ms, counter: counter)
    }

    private func saveClock(_ clock: HLCClock) throws {
        try store.setMeta(String(clock.lastMs), for: "hlc_ms")
        try store.setMeta(String(clock.counter), for: "hlc_counter")
    }
}
