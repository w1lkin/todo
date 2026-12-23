import SwiftUI
import UniformTypeIdentifiers
import TodoCore

struct SettingsView: View {
    @Environment(IOSAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var authText = "未授权"
    @State private var exportData: Data?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: Data?
    @State private var showImportConfirm = false
    @State private var notice: String?

    var body: some View {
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
                    visibilityToggle(title: item.title, token: item.token)
                }
                ForEach(model.lists) { list in
                    visibilityToggle(
                        title: list.isDefault ? "\(list.name)（默认列表）" : list.name,
                        token: SidebarVisibility.list(list.id)
                    )
                }
            }

            Section("通知") {
                LabeledContent("通知权限", value: authText)
                Button("请求通知权限") {
                    Task {
                        _ = await model.requestNotificationAuthorization()
                        await refreshAuth()
                    }
                }
                Button("发送测试通知") {
                    model.sendTestNotification()
                }
            }

            Section {
                Button("导出备份") {
                    do {
                        exportData = try model.exportBackupData()
                        showExporter = true
                    } catch {
                        model.errorMessage = error.localizedDescription
                    }
                }
                Button("从备份还原…") {
                    showImporter = true
                }
            } header: {
                Text("数据")
            } footer: {
                Text("备份为 JSON 文件，包含列表、任务、步骤与附件；还原前会自动将当前数据另存到数据目录的 backups 文件夹。")
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                IOSBackButton(title: model.title) { dismiss() }
            }
        }
        .task { await refreshAuth() }
        .fileExporter(
            isPresented: $showExporter,
            document: exportData.map { IOSJSONDocument(data: $0) },
            contentType: .json,
            defaultFilename: "Todo-备份-\(IOSAppModel.fileStamp(Date()))"
        ) { result in
            exportData = nil
            switch result {
            case .success:
                notice = "已导出备份"
            case .failure(let error):
                model.errorMessage = error.localizedDescription
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                do {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    _ = try IOSBackupService.readFile(from: data)
                    pendingImport = data
                    showImportConfirm = true
                } catch {
                    model.errorMessage = error.localizedDescription
                }
            case .failure(let error):
                model.errorMessage = error.localizedDescription
            }
        }
        .confirmationDialog(
            "从备份还原？",
            isPresented: $showImportConfirm,
            titleVisibility: .visible
        ) {
            Button("还原并覆盖当前数据", role: .destructive) {
                restorePending()
            }
            Button("取消", role: .cancel) { pendingImport = nil }
        } message: {
            Text("还原会覆盖当前所有列表、任务与设置，还原前会自动留存当前数据的快照文件。")
        }
        .alert("提示", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        )) {
            Button("好", role: .cancel) { notice = nil }
        } message: {
            Text(notice ?? "")
        }
    }

    private func visibilityToggle(title: String, token: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { model.isSidebarItemVisible(token) },
            set: { model.setSidebarItemVisible(token, $0) }
        ))
    }

    private func refreshAuth() async {
        authText = await model.notificationAuthorizationText()
    }

    private func restorePending() {
        guard let data = pendingImport else { return }
        pendingImport = nil
        do {
            try model.restoreBackup(from: data)
            notice = "已从备份还原"
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }
}
