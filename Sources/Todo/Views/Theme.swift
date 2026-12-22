import SwiftUI

extension Notification.Name {
    static let focusQuickAdd = Notification.Name("Todo.focusQuickAdd")
    static let focusSearch = Notification.Name("Todo.focusSearch")
    static let newList = Notification.Name("Todo.newList")
    static let toggleDetailPane = Notification.Name("Todo.toggleDetailPane")
}

extension Color {
    static func todoTheme(_ name: String) -> Color {
        switch name {
        case "green": return Color(red: 0.13, green: 0.66, blue: 0.38)
        case "purple": return Color(red: 0.52, green: 0.36, blue: 0.90)
        case "red": return Color(red: 0.90, green: 0.26, blue: 0.27)
        case "orange": return Color(red: 0.96, green: 0.54, blue: 0.16)
        case "yellow": return Color(red: 0.95, green: 0.72, blue: 0.13)
        case "teal": return Color(red: 0.10, green: 0.64, blue: 0.66)
        case "pink": return Color(red: 0.92, green: 0.36, blue: 0.62)
        case "brown": return Color(red: 0.58, green: 0.42, blue: 0.30)
        case "gray": return Color(red: 0.55, green: 0.58, blue: 0.62)
        default: return Color(red: 0.15, green: 0.45, blue: 0.93)
        }
    }
}

enum ThemeColors {
    static let listThemes = ["blue", "green", "purple", "red", "orange", "yellow", "teal", "pink", "brown", "gray"]

    static func displayName(_ name: String) -> String {
        switch name {
        case "blue": return "蓝色"
        case "green": return "绿色"
        case "purple": return "紫色"
        case "red": return "红色"
        case "orange": return "橙色"
        case "yellow": return "黄色"
        case "teal": return "青色"
        case "pink": return "粉色"
        case "brown": return "棕色"
        case "gray": return "灰色"
        default: return "蓝色"
        }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
