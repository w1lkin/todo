import TodoCore
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var authText = "未查询"
    @State private var legacyDB = LegacyImporter.defaultDatabaseURL().path
    @State private var legacyAttachments = LegacyImporter.defaultAttachmentsURL().path
    @State private var restoreCandidate: URL?

    var body: some View {
        TabView {
            generalTab.tabItem { Label("通用", systemImage: "gearshape") }
            dataTab.tabItem { Label("数据", systemImage: "externaldrive") }
        }
        .frame(width: 580, height: 540)
        .task { await refreshAuth() }
        .alert("还原备份", isPresented: Binding(
            get: { restoreCandidate != nil },
            set: { if !$0 { restoreCandidate = nil } }
        ), presenting: restoreCandidate) { url in
            Button("还原并覆盖当前数据", role: .destructive) {
                restoreCandidate = nil
                Task { await model.restoreNow(from: url) }
            }
            Button("取消", role: .cancel) { restoreCandidate = nil }
        } message: { _ in
            Text("还原前会自动备份当前数据。")
        }
    }

    private var generalTab: some View {
        Form {
            Section("外观") {
                Picker("外观", selection: Binding(
                    get: { model.appearance },
                    set: { model.updateAppearance($0) }
                )) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
            }
            Section("显示/隐藏列表") {
                ForEach(SidebarVisibility.smartItems, id: \.token) { item in
                    Toggle(item.title, isOn: visibilityBinding(item.token))
                }
                ForEach(model.lists) { list in
                    Toggle(list.isDefault ? "\(list.name)（默认列表）" : list.name,
                           isOn: visibilityBinding(SidebarVisibility.list(list.id)))
                }
            }
            Section("通知") {
                LabeledContent("通知权限") { Text(authText) }
                HStack {
                    Button("发送测试通知") { model.sendTestNotification() }
                    Button("重新查询权限") { Task { await refreshAuth() } }
                }
            }
        }
        .padding(16)
    }

    private func visibilityBinding(_ token: String) -> Binding<Bool> {
        Binding(
            get: { model.isSidebarItemVisible(token) },
            set: { model.setSidebarItemVisible(token, $0) }
        )
    }

    private var dataTab: some View {
        Form {
            Section("从 Microsoft To Do 导入（替换当前数据，导入前自动备份）") {
                TextField("旧数据库路径", text: $legacyDB)
                TextField("旧附件目录", text: $legacyAttachments)
                HStack {
                    Button("选择数据库…") { if let url = chooseFile() { legacyDB = url.path } }
                    Button("选择附件目录…") { if let url = chooseDirectory() { legacyAttachments = url.path } }
                }
                Button("开始导入") {
                    model.runLegacyImport(
                        database: URL(fileURLWithPath: legacyDB),
                        attachments: URL(fileURLWithPath: legacyAttachments))
                }
                .disabled(model.importProgress != nil)
                if let progress = model.importProgress {
                    ImportProgressView(progress: progress)
                        .padding(.vertical, 4)
                }
                if let report = model.importReport {
                    Text("列表 \(report.lists) · 任务 \(report.tasks) · 步骤 \(report.steps) · 附件 \(report.attachments)（链接 \(report.linksOnly)）")
                        .font(.callout)
                    if !report.missingLocalFiles.isEmpty {
                        Text("缺少本地文件：\(report.missingLocalFiles.joined(separator: "、"))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("备份与还原") {
                Button("立即备份…") {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = "Todo-backup-\(AppModel.fileStamp(Date())).zip"
                    if panel.runModal() == .OK, let url = panel.url {
                        model.backupNow(to: url)
                    }
                }
                .disabled(model.importProgress != nil)
                Button("从备份还原…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.zip]
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK {
                        restoreCandidate = panel.url
                    }
                }
                .disabled(model.importProgress != nil)
                Button("打开数据目录") { model.openDataDir() }
            }
        }
        .padding(16)
    }

    private func refreshAuth() async {
        let status = await NotificationService.shared.authorizationStatus()
        switch status {
        case .authorized, .provisional: authText = "已授权"
        case .denied: authText = "已拒绝（请在系统设置 → 通知中开启 Todo）"
        case .notDetermined: authText = "未授权"
        @unknown default: authText = "未知"
        }
    }

    private func chooseFile() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func chooseDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}
