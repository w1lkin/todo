import Foundation
import UniformTypeIdentifiers

public struct StoredFileInfo: Equatable {
    public let displayName: String
    public let storedPath: String
    public let mime: String
    public let size: Int64
    public let kind: AttachmentKind

    public init(displayName: String, storedPath: String, mime: String, size: Int64, kind: AttachmentKind) {
        self.displayName = displayName
        self.storedPath = storedPath
        self.mime = mime
        self.size = size
        self.kind = kind
    }
}

public final class AttachmentStore {
    public let root: URL
    private let fm = FileManager.default

    public init(dataDir: URL) {
        root = dataDir.appendingPathComponent("attachments", isDirectory: true)
    }

    public func storeFile(from source: URL, attachmentId: String) throws -> StoredFileInfo {
        let dir = root.appendingPathComponent(attachmentId, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let originalName = source.lastPathComponent.isEmpty ? "附件" : source.lastPathComponent
        let name = uniqueName(originalName, in: dir)
        let dest = dir.appendingPathComponent(name)
        try fm.copyItem(at: source, to: dest)
        return StoredFileInfo(displayName: name, storedPath: "\(attachmentId)/\(name)",
                              mime: mimeType(for: dest), size: fileSize(at: dest),
                              kind: kind(forExtension: dest.pathExtension))
    }

    public func copyStoredFile(from source: URL, attachmentId: String) throws -> StoredFileInfo {
        try storeFile(from: source, attachmentId: attachmentId)
    }

    public func storeImageData(_ data: Data, name: String, attachmentId: String) throws -> StoredFileInfo {
        let dir = root.appendingPathComponent(attachmentId, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let originalName = name.isEmpty ? "image.png" : name
        let fileName = uniqueName(originalName, in: dir)
        let dest = dir.appendingPathComponent(fileName)
        try data.write(to: dest)
        let type = UTType(filenameExtension: dest.pathExtension)
        return StoredFileInfo(displayName: fileName, storedPath: "\(attachmentId)/\(fileName)",
                              mime: type?.preferredMIMEType ?? "image/png", size: Int64(data.count),
                              kind: (type?.conforms(to: .image) ?? true) ? .image : .file)
    }

    public func absoluteURL(forStoredPath path: String) -> URL? {
        guard !path.isEmpty else { return nil }
        let base = root.standardizedFileURL.path
        let url = root.appendingPathComponent(path).standardizedFileURL
        guard url.path.hasPrefix(base + "/") else { return nil }
        return url
    }

    public func removeFile(at relativePath: String) {
        guard let url = absoluteURL(forStoredPath: relativePath) else { return }
        try? fm.removeItem(at: url)
        try? fm.removeItem(at: url.deletingLastPathComponent())
    }

    private func uniqueName(_ name: String, in dir: URL) -> String {
        var candidate = name
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var index = 2
        while fm.fileExists(atPath: dir.appendingPathComponent(candidate).path) {
            candidate = ext.isEmpty ? "\(stem) (\(index))" : "\(stem) (\(index)).\(ext)"
            index += 1
        }
        return candidate
    }

    private func mimeType(for url: URL) -> String {
        UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }

    private func kind(forExtension ext: String) -> AttachmentKind {
        guard let type = UTType(filenameExtension: ext) else { return .file }
        return type.conforms(to: .image) ? .image : .file
    }

    private func fileSize(at url: URL) -> Int64 {
        ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
