import Foundation

/// Records local domain writes as CRDT ops: updates `crdt_fields` and appends to `outbox`.
/// No-op while sync is disabled or recording is suppressed; sync bookkeeping failures never
/// break local writes.
public enum ChangeRecorder {
    public static let didChangeNotification = Notification.Name("TodoSyncDidChange")

    private static let lock = NSLock()
    private static var suppressionDepth = 0

    public static var isSuppressed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return suppressionDepth > 0
    }

    /// Runs `body` with op recording suppressed (used by merge/migration paths).
    public static func withoutRecording<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        suppressionDepth += 1
        lock.unlock()
        defer {
            lock.lock()
            suppressionDepth -= 1
            lock.unlock()
        }
        return try body()
    }

    public static func isEnabled(db: SQLiteDB) -> Bool {
        guard let value = try? db.query("SELECT value FROM settings WHERE key = ?;", [SettingsKey.syncEnabled])
            .first?["value"] as? String else { return false }
        return value == "1"
    }

    // MARK: Local diff recording

    public static func record(db: SQLiteDB, entity: SyncEntity, id: String, old: [String: JSONValue],
                              new: [String: JSONValue], now: Date = Date()) {
        guard !isSuppressed, isEnabled(db: db) else { return }
        let changed = WireMapping.changedFields(old: old, new: new)
        guard !changed.isEmpty else { return }
        let store = SyncStore(db: db)
        var dirtySpaces: Set<String> = []
        do {
            try db.transaction {
                if entity == .task,
                   let oldList = old["listId"]?.stringValue,
                   let newList = new["listId"]?.stringValue,
                   oldList != newList,
                   let oldSpace = try listSpaceOrPersonal(db: db, store: store, listId: oldList),
                   let newSpace = try listSpaceOrPersonal(db: db, store: store, listId: newList),
                   oldSpace != newSpace {
                    // Cross-space move: tombstone in the old space, full snapshot (+ steps) in the new one.
                    let wire = DateCodec.wireStamp(now)
                    _ = try enqueue(store: store, spaceId: oldSpace, entity: .task, entityId: id,
                                    fields: ["deletedAt": .string(wire)], now: now)
                    _ = try enqueue(store: store, spaceId: newSpace, entity: .task, entityId: id,
                                    fields: new, now: now)
                    try transferSteps(db: db, store: store, taskId: id, from: oldSpace, to: newSpace, now: now)
                    dirtySpaces.insert(oldSpace)
                    dirtySpaces.insert(newSpace)
                    return
                }
                guard let spaceId = try resolveSpace(db: db, store: store, entity: entity, id: id, old: old, new: new) else {
                    return
                }
                _ = try enqueue(store: store, spaceId: spaceId, entity: entity, entityId: id,
                                fields: changed, now: now)
                dirtySpaces.insert(spaceId)
            }
        } catch {
            return
        }
        for spaceId in dirtySpaces {
            NotificationCenter.default.post(name: didChangeNotification, object: nil,
                                            userInfo: ["spaceId": spaceId])
        }
    }

    private static func listSpaceOrPersonal(db: SQLiteDB, store: SyncStore, listId: String) throws -> String? {
        if let mapped = try store.listSpace(listId: listId) { return mapped.spaceId }
        return try personalSpace(db: db, store: store)
    }

    private static func transferSteps(db: SQLiteDB, store: SyncStore, taskId: String,
                                      from oldSpace: String, to newSpace: String, now: Date) throws {
        let wire = DateCodec.wireStamp(now)
        let rows = try db.query("SELECT * FROM steps WHERE task_id = ? AND deleted_at IS NULL;", [taskId])
        for row in rows {
            guard let step = StepRepository.map(row) else { continue }
            _ = try enqueue(store: store, spaceId: oldSpace, entity: .step, entityId: step.id,
                            fields: ["deletedAt": .string(wire)], now: now)
            _ = try enqueue(store: store, spaceId: newSpace, entity: .step, entityId: step.id,
                            fields: WireMapping.fields(of: step), now: now)
        }
    }

    // MARK: Explicit snapshots (baseline / migration / remote bookkeeping)

    /// Enqueues a full-field op into a specific space, bypassing the `sync_enabled` and
    /// suppression checks (callers must only invoke this intentionally).
    @discardableResult
    public static func recordFullSnapshot(db: SQLiteDB, spaceId: String, entity: SyncEntity, id: String,
                                          fields: [String: JSONValue], now: Date = Date()) -> SpaceOp? {
        let store = SyncStore(db: db)
        var op: SpaceOp?
        do {
            try db.transaction {
                op = try enqueue(store: store, spaceId: spaceId, entity: entity, entityId: id,
                                 fields: fields, now: now)
            }
        } catch {
            return nil
        }
        NotificationCenter.default.post(name: didChangeNotification, object: nil,
                                        userInfo: ["spaceId": spaceId])
        return op
    }

    // MARK: Space resolution

    public static func resolveSpace(db: SQLiteDB, store: SyncStore, entity: SyncEntity, id: String,
                                    old: [String: JSONValue], new: [String: JSONValue]) throws -> String? {
        switch entity {
        case .list:
            if let mapped = try store.listSpace(listId: id) { return mapped.spaceId }
        case .listGroup:
            if let mapped = try store.listGroupSpace(groupId: id) { return mapped.spaceId }
        case .task:
            if let listId = new["listId"]?.stringValue ?? old["listId"]?.stringValue,
               let mapped = try store.listSpace(listId: listId) {
                return mapped.spaceId
            }
        case .step:
            if let taskId = new["taskId"]?.stringValue ?? old["taskId"]?.stringValue,
               let listId = try taskListId(db: db, taskId: taskId),
               let mapped = try store.listSpace(listId: listId) {
                return mapped.spaceId
            }
        }
        return try personalSpace(db: db, store: store)
    }

    public static func personalSpace(db: SQLiteDB, store: SyncStore) throws -> String? {
        if let meta = try store.meta("personal_space_id"), !meta.isEmpty { return meta }
        return try store.spaces().first(where: { $0.kind == .personal })?.spaceId
    }

    private static func taskListId(db: SQLiteDB, taskId: String) throws -> String? {
        try db.query("SELECT list_id FROM tasks WHERE id = ?;", [taskId]).first?["list_id"] as? String
    }

    // MARK: Op construction

    /// Appends a new op with fresh HLC stamp and unique opId; caller supplies the transaction.
    @discardableResult
    public static func enqueue(store: SyncStore, spaceId: String, entity: SyncEntity, entityId: String,
                               fields: [String: JSONValue], now: Date = Date()) throws -> SpaceOp {
        let deviceId = try ensureDeviceId(store: store)
        var clock = try loadClock(store: store, deviceId: deviceId)
        let stamp = clock.next(nowMs: Int64(now.timeIntervalSince1970 * 1000))
        try saveClock(store: store, clock)
        let opId = try nextOpId(store: store, deviceId: deviceId)

        for (field, value) in fields {
            let valueJSON: String? = (value == .null) ? nil : JSONCoding.encode(value)
            try store.upsertField(spaceId: spaceId, entity: entity.rawValue, entityId: entityId,
                                  field: field, valueJSON: valueJSON, stamp: stamp)
        }
        let op = SpaceOp(opId: opId, spaceId: spaceId, entity: entity.rawValue, entityId: entityId,
                         stamp: stamp, payloadJSON: JSONCoding.encode(fields))
        try store.enqueue(op: op, createdAt: now)
        return op
    }

    private static func ensureDeviceId(store: SyncStore) throws -> String {
        if let existing = try store.meta("device_id"), !existing.isEmpty { return existing }
        let id = UUID().uuidString
        try store.setMeta(id, for: "device_id")
        return id
    }

    private static func loadClock(store: SyncStore, deviceId: String) throws -> HLCClock {
        let ms = try store.meta("hlc_ms").flatMap(Int64.init) ?? 0
        let counter = try store.meta("hlc_counter").flatMap(Int.init) ?? 0
        return HLCClock(deviceId: deviceId, lastMs: ms, counter: counter)
    }

    private static func saveClock(store: SyncStore, _ clock: HLCClock) throws {
        try store.setMeta(String(clock.lastMs), for: "hlc_ms")
        try store.setMeta(String(clock.counter), for: "hlc_counter")
    }

    private static func nextOpId(store: SyncStore, deviceId: String) throws -> String {
        let current = try store.meta("outbox_counter").flatMap(Int.init) ?? 0
        let next = current + 1
        try store.setMeta(String(next), for: "outbox_counter")
        return "\(deviceId):\(next)"
    }
}
