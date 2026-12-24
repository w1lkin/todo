import Foundation

/// Minimal JSON value used for wire payloads. Encoding with `JSONCoding.encode` is deterministic
/// (sorted keys) so payload hashes/strings are stable across platforms.
public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let v): return Int(exactly: v)
        default: return nil
        }
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let v) = self { return v }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let v) = self { return v }
        return nil
    }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Int64.self) { self = .int(value); return }
        if let value = try? container.decode(Double.self) { self = .double(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        if let value = try? container.decode([JSONValue].self) { self = .array(value); return }
        if let value = try? container.decode([String: JSONValue].self) { self = .object(value); return }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        case .double(let v): try container.encode(v)
        case .string(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        }
    }
}

public enum JSONCoding {
    public static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "null" }
        return String(data: data, encoding: .utf8) ?? "null"
    }

    public static func decode<T: Decodable>(_ type: T.Type, from json: String) -> T? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

public struct WireOp: Equatable, Sendable, Codable {
    public let opId: String
    public let entity: String
    public let entityId: String
    public let stamp: String
    public let fields: [String: JSONValue]

    public init(opId: String, entity: String, entityId: String, stamp: String, fields: [String: JSONValue]) {
        self.opId = opId
        self.entity = entity
        self.entityId = entityId
        self.stamp = stamp
        self.fields = fields
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        opId = try c.decode(String.self, forKey: .opId)
        entity = try c.decode(String.self, forKey: .entity)
        entityId = try c.decode(String.self, forKey: .entityId)
        stamp = try c.decode(String.self, forKey: .stamp)
        fields = try c.decodeIfPresent([String: JSONValue].self, forKey: .fields) ?? [:]
    }

    public func encoded() -> String { JSONCoding.encode(self) }
}

public struct SequencedOp: Equatable, Sendable {
    public let seq: Int
    public let op: WireOp

    public init(seq: Int, op: WireOp) {
        self.seq = seq
        self.op = op
    }

    public init?(jsonObject: [String: Any]) {
        guard let seq = jsonObject["seq"] as? Int,
              let opId = jsonObject["opId"] as? String,
              let entity = jsonObject["entity"] as? String,
              let entityId = jsonObject["entityId"] as? String,
              let stamp = jsonObject["stamp"] as? String else { return nil }
        let rawFields = jsonObject["fields"] ?? [String: Any]()
        guard let data = try? JSONSerialization.data(withJSONObject: rawFields),
              let fields = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { return nil }
        self.seq = seq
        self.op = WireOp(opId: opId, entity: entity, entityId: entityId, stamp: stamp, fields: fields)
    }
}

public enum SyncEntity: String, CaseIterable, Sendable {
    case list
    case listGroup = "list_group"
    case task
    case step

    public var tableName: String {
        switch self {
        case .list: return "lists"
        case .listGroup: return "list_groups"
        case .task: return "tasks"
        case .step: return "steps"
        }
    }
}
