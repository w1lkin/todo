import TodoCore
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
        case "green": return Color(red: 12 / 255, green: 142 / 255, blue: 90 / 255)
        case "purple": return Color(red: 124 / 255, green: 58 / 255, blue: 237 / 255)
        case "red": return Color(red: 220 / 255, green: 59 / 255, blue: 59 / 255)
        case "orange": return Color(red: 229 / 255, green: 116 / 255, blue: 24 / 255)
        case "yellow": return Color(red: 201 / 255, green: 149 / 255, blue: 6 / 255)
        case "teal": return Color(red: 15 / 255, green: 140 / 255, blue: 148 / 255)
        case "pink": return Color(red: 214 / 255, green: 66 / 255, blue: 140 / 255)
        case "brown": return Color(red: 138 / 255, green: 101 / 255, blue: 70 / 255)
        case "gray": return Color(red: 107 / 255, green: 114 / 255, blue: 128 / 255)
        default: return Color(red: 11 / 255, green: 110 / 255, blue: 243 / 255)
        }
    }
}

enum ThemeColors {
    static let palette: [(key: String, label: String)] = [
        ("blue", "蓝色"), ("purple", "紫色"), ("green", "绿色"), ("red", "红色"),
        ("orange", "橙色"), ("yellow", "黄色"), ("teal", "青色"), ("pink", "粉色"),
        ("brown", "棕色"), ("gray", "灰色")
    ]

    static func icon(for name: String) -> String {
        ListIcon.themeIcon(for: name)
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
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(onDark ? Color.white.opacity(0.7) : Color.secondary.opacity(0.6))
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(onDark ? Color.white.opacity(0.9) : Color.secondary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(onDark ? Color.white.opacity(0.65) : Color.secondary.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
