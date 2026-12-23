import TodoCore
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
