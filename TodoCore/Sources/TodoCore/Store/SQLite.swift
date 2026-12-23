import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum DBError: Error, LocalizedError, Equatable {
    case open(String)
    case prepare(String)
    case step(String)
    case unsupportedParameter(String)
    case unsupportedSchemaVersion(Int32)

    public var errorDescription: String? {
        switch self {
        case .open(let m): return "数据库打开失败：\(m)"
        case .prepare(let m): return "SQL 准备失败：\(m)"
        case .step(let m): return "SQL 执行失败：\(m)"
        case .unsupportedParameter(let m): return "不支持的参数类型：\(m)"
        case .unsupportedSchemaVersion(let v): return "数据库版本 \(v) 高于当前程序支持的版本"
        }
    }
}

public final class SQLiteDB {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()
    private var transactionDepth = 0

    public init(path: String) throws {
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

    public func execute(_ sql: String, _ params: [Any?] = []) throws {
        lock.lock(); defer { lock.unlock() }
        let stmt = try prepareLocked(sql, params)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw DBError.step(errorMessage()) }
    }

    public func query(_ sql: String, _ params: [Any?] = []) throws -> [[String: Any?]] {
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

    public func transaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        if transactionDepth > 0 {
            let savepoint = "sp_\(transactionDepth)"
            try execute("SAVEPOINT \(savepoint);")
            transactionDepth += 1
            do {
                let result = try body()
                transactionDepth -= 1
                try execute("RELEASE SAVEPOINT \(savepoint);")
                return result
            } catch {
                transactionDepth -= 1
                try? execute("ROLLBACK TO SAVEPOINT \(savepoint);")
                try? execute("RELEASE SAVEPOINT \(savepoint);")
                throw error
            }
        }
        try execute("BEGIN IMMEDIATE;")
        transactionDepth = 1
        do {
            let result = try body()
            transactionDepth = 0
            try execute("COMMIT;")
            return result
        } catch {
            transactionDepth = 0
            try? execute("ROLLBACK;")
            throw error
        }
    }

    public func vacuumInto(path: String) throws {
        let escaped = path.replacingOccurrences(of: "'", with: "''")
        try execute("VACUUM INTO '\(escaped)';")
    }

    public func userVersion() throws -> Int32 {
        let rows = try query("PRAGMA user_version;")
        return Int32(rows.first?.values.compactMap { $0 as? Int }.first ?? 0)
    }

    public func setUserVersion(_ version: Int32) throws {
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
            case nil:
                sqlite3_bind_null(stmt, i)
            case let v as String:
                sqlite3_bind_text(stmt, i, v, -1, SQLITE_TRANSIENT)
            case let v as Bool:
                sqlite3_bind_int(stmt, i, v ? 1 : 0)
            case let v as Int:
                sqlite3_bind_int64(stmt, i, Int64(v))
            case let v as Int64:
                sqlite3_bind_int64(stmt, i, v)
            case let v as Double:
                sqlite3_bind_double(stmt, i, v)
            case let v:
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
