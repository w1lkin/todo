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

    static func icon(for name: String) -> String {
        switch name {
        case "green": return "✅"
        case "purple": return "🎬"
        case "red": return "📕"
        case "orange": return "📦"
        case "yellow": return "🔆"
        case "teal": return "🌐"
        case "pink": return "🛍️"
        case "brown": return "💼"
        case "gray": return "⚙️"
        default: return "📋"
        }
    }
}

extension ListSortOrder {
    var sortTitle: String {
        switch self {
        case .position: return "自定义顺序"
        case .created: return "创建日期"
        case .due: return "截止日期"
        case .importance: return "重要性"
        case .alpha: return "字母顺序"
        }
    }
}

struct ImportProgressView: View {
    let progress: ImportProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(progress.message)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer()
                Text("\(Int((min(max(progress.fraction, 0), 1) * 100).rounded()))%")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: min(max(progress.fraction, 0), 1), total: 1)
                .progressViewStyle(.linear)
        }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var subtitle: String?
    var onDark: Bool = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(onDark ? Color.white.opacity(0.7) : Color.secondary.opacity(0.6))
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(onDark ? Color.white.opacity(0.9) : Color.secondary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(onDark ? Color.white.opacity(0.65) : Color.secondary.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
