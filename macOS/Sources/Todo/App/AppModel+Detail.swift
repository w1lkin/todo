import TodoCore
import Foundation
import AppKit

extension AppModel {
    // MARK: 步骤
    func addStep(title: String) {
        guard let env, let taskId = selectedTaskId else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do { _ = try env.steps.add(title: trimmed, to: taskId); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func toggleStep(id: String, completed: Bool) {
        guard let env else { return }
        do { try env.steps.setCompleted(id: id, completed: completed); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func renameStep(id: String, title: String) {
        guard let env else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do { try env.steps.rename(id: id, title: trimmed); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func deleteStep(id: String) {
        guard let env else { return }
        do { try env.steps.delete(id: id); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func reorderSteps(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let env, let taskId = selectedTaskId else { return }
        var ordered = steps
        ordered.move(fromOffsets: source, toOffset: destination)
        do {
            try env.steps.reorder(taskId: taskId, ids: ordered.map(\.id))
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    /// 长按拖动：将步骤移动到目标步骤所在位置。
    func reorderStep(movingId: String, targetId: String) {
        guard let env, let taskId = selectedTaskId, movingId != targetId else { return }
        var ids = steps.map(\.id)
        guard let from = ids.firstIndex(of: movingId),
              let to = ids.firstIndex(of: targetId) else { return }
        let moved = ids.remove(at: from)
        ids.insert(moved, at: min(to, ids.count))
        do {
            try env.steps.reorder(taskId: taskId, ids: ids)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: 附件
    func pickAttachmentFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK { addAttachmentFiles(panel.urls) }
    }

    func addAttachmentFiles(_ urls: [URL]) {
        guard let env, let taskId = selectedTaskId else { return }
        do {
            for url in urls {
                let id = UUID().uuidString
                let info = try env.store.storeFile(from: url, attachmentId: id)
                try env.attachments.insert(Attachment(
                    id: id, taskId: taskId, kind: info.kind, displayName: info.displayName,
                    storedPath: info.storedPath, webLink: nil, mime: info.mime, size: info.size,
                    createdAt: Date(), deletedAt: nil))
            }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func pasteImageFromPasteboard() {
        guard let env, let taskId = selectedTaskId else { return }
        let pb = NSPasteboard.general
        guard let data = pb.data(forType: .png) ?? pb.data(forType: .tiff),
              let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let id = UUID().uuidString
        do {
            let info = try env.store.storeImageData(png, name: "粘贴图片-\(id.prefix(8)).png", attachmentId: id)
            try env.attachments.insert(Attachment(
                id: id, taskId: taskId, kind: .image, displayName: info.displayName,
                storedPath: info.storedPath, webLink: nil, mime: info.mime, size: info.size,
                createdAt: Date(), deletedAt: nil))
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func addLinkAttachment(urlText: String, name: String) {
        guard let env, let taskId = selectedTaskId else { return }
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else {
            errorMessage = "链接格式无效"
            return
        }
        let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try env.attachments.insert(Attachment(
                id: UUID().uuidString, taskId: taskId, kind: .link,
                displayName: display.isEmpty ? trimmed : display, storedPath: "",
                webLink: trimmed, mime: nil, size: nil, createdAt: Date(), deletedAt: nil))
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func removeAttachment(id: String) {
        guard let env else { return }
        do { try env.attachments.delete(id: id); reload() }
        catch { errorMessage = error.localizedDescription }
    }

    func openAttachment(id: String) {
        guard let env, let item = try? env.attachments.find(id: id) else { return }
        if item.kind == .link, let link = item.webLink, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
            return
        }
        if let url = env.store.absoluteURL(forStoredPath: item.storedPath) {
            NSWorkspace.shared.open(url)
        }
    }

    func revealAttachment(id: String) {
        guard let env, let item = try? env.attachments.find(id: id),
              let url = env.store.absoluteURL(forStoredPath: item.storedPath) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
