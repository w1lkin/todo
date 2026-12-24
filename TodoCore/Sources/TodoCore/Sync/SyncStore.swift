import Foundation

public enum SyncSpaceKind: String, Sendable {
    case personal
    case shared
}

public struct SyncSpace: Equatable, Sendable {
    public let spaceId: String
    public let kind: SyncSpaceKind
    public var alias: String
    public var lastSeq: Int
    public let joinedAt: Date

    public init(spaceId: String, kind: SyncSpaceKind, alias: String, lastSeq: Int, joinedAt: Date) {
        self.spaceId = spaceId
        self.kind = kind
        self.alias = alias
        self.lastSeq = lastSeq
        self.joinedAt = joinedAt
    }
}

public struct SpaceOp: Equatable, Sendable {
    public let opId: String
    public let spaceId: String
    public let entity: String
    public let entityId: String
    public let stamp: String
    public let payloadJSON: String

    public init(opId: String, spaceId: String, entity: String, entityId: String, stamp: String, payloadJSON: String) {
        self.opId = opId
        self.spaceId = spaceId
        self.entity = entity
        self.entityId = entityId
        self.stamp = stamp
        self.payloadJSON = payloadJSON
    }
}

public struct FieldStamp: Equatable, Sendable {
    public let valueJSON: String?
    public let stamp: String

    public init(valueJSON: String?, stamp: String) {
        self.valueJSON = valueJSON
        self.stamp = stamp
    }
}

public struct EntitySpace: Equatable, Sendable {
    public let spaceId: String
    public let ownerStamp: String

    public init(spaceId: String, ownerStamp: String) {
        self.spaceId = spaceId
        self.ownerStamp = ownerStamp
    }
}

/// Persistent sync bookkeeping. All wire-agnostic SQL lives here; the DO is the source of truth for ops.
public final class SyncStore {
    private let db: SQLiteDB

    public init(db: SQLiteDB) {
        self.db = db
    }

    // MARK: meta

    public func meta(_ key: String) throws -> String? {
        try db.query("SELECT value FROM sync_meta WHERE key = ?;", [key]).first?["value"] as? String
    }

    public func setMeta(_ value: String, for key: String) throws {
        try db.execute("INSERT INTO sync_meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;",
                       [key, value])
    }

    public func deleteMeta(_ key: String) throws {
        try db.execute("DELETE FROM sync_meta WHERE key = ?;", [key])
    }

    // MARK: spaces

    public func spaces() throws -> [SyncSpace] {
        try db.query("SELECT * FROM sync_spaces ORDER BY rowid ASC;").compactMap(Self.mapSpace)
    }

    public func space(id: String) throws -> SyncSpace? {
        try db.query("SELECT * FROM sync_spaces WHERE space_id = ?;", [id]).first.flatMap(Self.mapSpace)
    }

    public func addSpace(spaceId: String, kind: SyncSpaceKind, alias: String, joinedAt: Date = Date()) throws {
        try db.execute("""
            INSERT INTO sync_spaces(space_id, kind, alias, last_seq, joined_at) VALUES(?, ?, ?, 0, ?)
            ON CONFLICT(space_id) DO UPDATE SET alias = excluded.alias;
            """, [spaceId, kind.rawValue, alias, DateCodec.stamp(joinedAt)])
    }

    public func updateSpaceAlias(spaceId: String, alias: String) throws {
        try db.execute("UPDATE sync_spaces SET alias = ? WHERE space_id = ?;", [alias, spaceId])
    }

    /// Removes a space and every sync row scoped to it. Domain rows are the caller's responsibility.
    public func removeSpace(id: String) throws {
        try db.transaction {
            try db.execute("DELETE FROM crdt_fields WHERE space_id = ?;", [id])
            try db.execute("DELETE FROM outbox WHERE space_id = ?;", [id])
            try db.execute("DELETE FROM list_space WHERE space_id = ?;", [id])
            try db.execute("DELETE FROM list_group_space WHERE space_id = ?;", [id])
            try db.execute("DELETE FROM sync_spaces WHERE space_id = ?;", [id])
        }
    }

    public func setLastSeq(spaceId: String, seq: Int) throws {
        try db.execute("UPDATE sync_spaces SET last_seq = ? WHERE space_id = ?;", [seq, spaceId])
    }

    public func lastSeq(spaceId: String) throws -> Int {
        try db.query("SELECT last_seq FROM sync_spaces WHERE space_id = ?;", [spaceId]).first?["last_seq"] as? Int ?? 0
    }

    // MARK: crdt fields

    public func stamp(spaceId: String, entity: String, entityId: String, field: String) throws -> String? {
        try db.query("""
            SELECT stamp FROM crdt_fields WHERE space_id = ? AND entity = ? AND entity_id = ? AND field = ?;
            """, [spaceId, entity, entityId, field]).first?["stamp"] as? String
    }

    public func upsertField(spaceId: String, entity: String, entityId: String, field: String,
                            valueJSON: String?, stamp: String) throws {
        try db.execute("""
            INSERT INTO crdt_fields(space_id, entity, entity_id, field, value, stamp) VALUES(?, ?, ?, ?, ?, ?)
            ON CONFLICT(space_id, entity, entity_id, field) DO UPDATE SET value = excluded.value, stamp = excluded.stamp;
            """, [spaceId, entity, entityId, field, valueJSON, stamp])
    }

    public func fields(spaceId: String, entity: String, entityId: String) throws -> [String: FieldStamp] {
        let rows = try db.query("""
            SELECT field, value, stamp FROM crdt_fields WHERE space_id = ? AND entity = ? AND entity_id = ?;
            """, [spaceId, entity, entityId])
        var out: [String: FieldStamp] = [:]
        for row in rows {
            guard let field = row["field"] as? String, let stamp = row["stamp"] as? String else { continue }
            out[field] = FieldStamp(valueJSON: row["value"] as? String, stamp: stamp)
        }
        return out
    }

    // MARK: outbox

    public func enqueue(op: SpaceOp, createdAt: Date = Date()) throws {
        try db.execute("""
            INSERT INTO outbox(op_id, space_id, entity, entity_id, stamp, payload, created_at)
            VALUES(?, ?, ?, ?, ?, ?, ?);
            """, [op.opId, op.spaceId, op.entity, op.entityId, op.stamp, op.payloadJSON,
                  Int(createdAt.timeIntervalSince1970 * 1000)])
    }

    public func pendingOps(spaceId: String, limit: Int) throws -> [SpaceOp] {
        try db.query("""
            SELECT op_id, space_id, entity, entity_id, stamp, payload FROM outbox
            WHERE space_id = ? ORDER BY rowid ASC LIMIT ?;
            """, [spaceId, limit]).compactMap { row in
                guard let opId = row["op_id"] as? String,
                      let space = row["space_id"] as? String,
                      let entity = row["entity"] as? String,
                      let entityId = row["entity_id"] as? String,
                      let stamp = row["stamp"] as? String,
                      let payload = row["payload"] as? String else { return nil }
                return SpaceOp(opId: opId, spaceId: space, entity: entity, entityId: entityId,
                               stamp: stamp, payloadJSON: payload)
            }
    }

    public func deleteOutbox(opIds: [String]) throws {
        guard !opIds.isEmpty else { return }
        try db.transaction {
            for opId in opIds {
                try db.execute("DELETE FROM outbox WHERE op_id = ?;", [opId])
            }
        }
    }

    public func outboxCount(spaceId: String) throws -> Int {
        try db.query("SELECT COUNT(*) AS c FROM outbox WHERE space_id = ?;", [spaceId]).first?["c"] as? Int ?? 0
    }

    /// Removes an op from the outbox and re-queues it under a new op id/stamp (clock-skew recovery).
    public func requeue(op: SpaceOp, newOpId: String, newStamp: String, createdAt: Date = Date()) throws {
        try db.transaction {
            try db.execute("DELETE FROM outbox WHERE op_id = ?;", [op.opId])
            try enqueue(op: SpaceOp(opId: newOpId, spaceId: op.spaceId, entity: op.entity,
                                    entityId: op.entityId, stamp: newStamp, payloadJSON: op.payloadJSON),
                        createdAt: createdAt)
        }
    }

    // MARK: entity space ownership

    public func listSpace(listId: String) throws -> EntitySpace? {
        try db.query("SELECT space_id, owner_stamp FROM list_space WHERE list_id = ?;", [listId])
            .first
            .flatMap { row in
                guard let space = row["space_id"] as? String, let stamp = row["owner_stamp"] as? String else { return nil }
                return EntitySpace(spaceId: space, ownerStamp: stamp)
            }
    }

    public func setListSpace(listId: String, spaceId: String, ownerStamp: String) throws {
        try db.execute("""
            INSERT INTO list_space(list_id, space_id, owner_stamp) VALUES(?, ?, ?)
            ON CONFLICT(list_id) DO UPDATE SET space_id = excluded.space_id, owner_stamp = excluded.owner_stamp;
            """, [listId, spaceId, ownerStamp])
    }

    public func deleteListSpace(listId: String) throws {
        try db.execute("DELETE FROM list_space WHERE list_id = ?;", [listId])
    }

    public func allListSpaces() throws -> [String: EntitySpace] {
        try db.query("SELECT list_id, space_id, owner_stamp FROM list_space;").reduce(into: [:]) { dict, row in
            guard let listId = row["list_id"] as? String,
                  let space = row["space_id"] as? String,
                  let stamp = row["owner_stamp"] as? String else { return }
            dict[listId] = EntitySpace(spaceId: space, ownerStamp: stamp)
        }
    }

    public func listGroupSpace(groupId: String) throws -> EntitySpace? {
        try db.query("SELECT space_id, owner_stamp FROM list_group_space WHERE group_id = ?;", [groupId])
            .first
            .flatMap { row in
                guard let space = row["space_id"] as? String, let stamp = row["owner_stamp"] as? String else { return nil }
                return EntitySpace(spaceId: space, ownerStamp: stamp)
            }
    }

    public func setListGroupSpace(groupId: String, spaceId: String, ownerStamp: String) throws {
        try db.execute("""
            INSERT INTO list_group_space(group_id, space_id, owner_stamp) VALUES(?, ?, ?)
            ON CONFLICT(group_id) DO UPDATE SET space_id = excluded.space_id, owner_stamp = excluded.owner_stamp;
            """, [groupId, spaceId, ownerStamp])
    }

    public func deleteListGroupSpace(groupId: String) throws {
        try db.execute("DELETE FROM list_group_space WHERE group_id = ?;", [groupId])
    }

    public func allListGroupSpaces() throws -> [String: EntitySpace] {
        try db.query("SELECT group_id, space_id, owner_stamp FROM list_group_space;").reduce(into: [:]) { dict, row in
            guard let groupId = row["group_id"] as? String,
                  let space = row["space_id"] as? String,
                  let stamp = row["owner_stamp"] as? String else { return }
            dict[groupId] = EntitySpace(spaceId: space, ownerStamp: stamp)
        }
    }

    // MARK: mapping

    private static func mapSpace(_ row: [String: Any?]) -> SyncSpace? {
        guard let spaceId = row["space_id"] as? String,
              let kindRaw = row["kind"] as? String,
              let kind = SyncSpaceKind(rawValue: kindRaw) else { return nil }
        return SyncSpace(
            spaceId: spaceId,
            kind: kind,
            alias: row["alias"] as? String ?? "",
            lastSeq: row["last_seq"] as? Int ?? 0,
            joinedAt: DateCodec.date(fromStamp: row["joined_at"] as? String) ?? Date()
        )
    }
}
