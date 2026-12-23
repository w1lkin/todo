import TodoCore
import SwiftUI

struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建任务") {
                NotificationCenter.default.post(name: .focusQuickAdd, object: nil)
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("新建列表") {
                NotificationCenter.default.post(name: .newList, object: nil)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("搜索") {
                NotificationCenter.default.post(name: .focusSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: .command)
        }
        CommandMenu("任务") {
            Button("完成选中任务") {
                if let id = model.selectedTaskId { model.toggleCompleted(taskId: id) }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.selectedTaskId == nil)

            Button("切换详情栏") {
                NotificationCenter.default.post(name: .toggleDetailPane, object: nil)
            }
            .keyboardShortcut("i", modifiers: [.option, .command])

            Button("删除选中任务") {
                if let id = model.selectedTaskId { model.deleteTask(taskId: id) }
            }
            .keyboardShortcut(.delete, modifiers: [])
            .disabled(model.selectedTaskId == nil)

            Divider()

            Button("撤销删除") { model.undoDelete() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(model.undo == nil)
        }
    }
}
