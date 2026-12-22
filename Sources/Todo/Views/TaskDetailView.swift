import SwiftUI

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let task = model.detailTask {
            VStack(alignment: .leading, spacing: 12) {
                TextField("标题", text: Binding(
                    get: { task.title },
                    set: { newValue in model.updateSelectedTask { t in t.title = newValue } }
                ))
                .textFieldStyle(.roundedBorder)
                HStack {
                    Button(task.isCompleted ? "取消完成" : "完成") { model.toggleCompleted(taskId: task.id) }
                    Button(task.isImportant ? "取消重要" : "标记重要") { model.updateTaskImportance(taskId: task.id) }
                    Button("加入/移出我的一天") { model.toggleMyDay(taskId: task.id) }
                }
                Spacer()
                Button("删除任务", role: .destructive) { model.deleteTask(taskId: task.id) }
            }
            .padding()
        }
    }
}
