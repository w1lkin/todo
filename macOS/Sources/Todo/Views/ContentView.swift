import TodoCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showDetail = true

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 300)
        } content: {
            TaskAreaView()
                .navigationSplitViewColumnWidth(min: 460, ideal: 540)
                .overlay(alignment: .bottom) {
                    if let undo = model.undo {
                        HStack(spacing: 12) {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                            Text(undo.label)
                            Spacer()
                            Button("撤销") { model.undoDelete() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 76)
                    }
                }
        } detail: {
            ZStack {
                Color(nsColor: .textBackgroundColor)
                    .ignoresSafeArea()
                if showDetail {
                    if model.detailTask != nil {
                        TaskDetailView()
                    } else {
                        EmptyStateView(icon: "sidebar.right",
                                       title: "选择任务查看详情",
                                       subtitle: "点击任务可编辑步骤、备注与附件")
                    }
                }
            }
            .animation(.easeInOut(duration: 0.16), value: model.detailTask?.id)
            .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 460)
        }
        .navigationSplitViewStyle(.balanced)
        .preferredColorScheme(colorScheme)
        .onReceive(NotificationCenter.default.publisher(for: .toggleDetailPane)) { _ in
            showDetail.toggle()
        }
        .alert("出错了", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .overlay {
            if let progress = model.importProgress {
                ZStack {
                    Color.black.opacity(0.25)
                        .ignoresSafeArea()
                    ImportProgressView(progress: progress)
                        .padding(20)
                        .frame(width: 380)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.2), radius: 18, y: 4)
                }
                .contentShape(Rectangle())
                .onTapGesture {}
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch model.appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
