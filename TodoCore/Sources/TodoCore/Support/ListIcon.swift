import Foundation

public enum ListIcon {
    public static let defaultIcon = "📋"

    public struct Preset: Identifiable, Hashable, Sendable {
        public let icon: String
        public let title: String
        public var id: String { icon }

        public init(icon: String, title: String) {
            self.icon = icon
            self.title = title
        }
    }

    public static let presets: [Preset] = [
        Preset(icon: "📋", title: "清单"),
        Preset(icon: "📁", title: "文件夹"),
        Preset(icon: "💼", title: "工作"),
        Preset(icon: "📚", title: "学习"),
        Preset(icon: "🏠", title: "家庭"),
        Preset(icon: "🛒", title: "购物"),
        Preset(icon: "📅", title: "日程"),
        Preset(icon: "🎯", title: "目标"),
        Preset(icon: "💡", title: "想法"),
        Preset(icon: "✈️", title: "旅行"),
        Preset(icon: "🏃", title: "运动"),
        Preset(icon: "❤️", title: "健康")
    ]

    public static func themeIcon(for name: String) -> String {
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

    /// 从旧库/已有列表名中拆出前缀 emoji 图标与剩余名称。
    public static func split(_ raw: String) -> (icon: String, name: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let scalars = Array(trimmed.unicodeScalars)
        var index = 0
        while index < scalars.count, isEmojiScalar(scalars[index]) {
            index += 1
        }
        guard index > 0 else { return ("", trimmed) }
        let icon = String(String.UnicodeScalarView(scalars[0..<index]))
        let name = String(String.UnicodeScalarView(scalars[index...]))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return ("", trimmed) }
        return (icon, name)
    }

    /// 自定义图标输入解析（三端统一规则）：留空 → 默认图标；「📁 工作」取前缀图标；
    /// 整段为纯 emoji → 取整段；其他输入 → 返回 nil（保持原图标不变）。
    public static func parseCustomInput(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return defaultIcon }
        let parsed = split(trimmed)
        if !parsed.icon.isEmpty { return parsed.icon }
        let scalars = Array(trimmed.unicodeScalars)
        if scalars.allSatisfy(isEmojiScalar) { return trimmed }
        return nil
    }

    private static func isEmojiScalar(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if v == 0xFE0F || v == 0xFE0E || v == 0x200D || v == 0x20E3 { return true }
        if (0x1F3FB...0x1F3FF).contains(v) { return true }
        if v > 0x7F, scalar.properties.isEmoji { return true }
        return false
    }
}

public extension TaskList {
    /// 旧数据没有独立图标时，沿用按主题色推导的图标。
    var displayIcon: String {
        icon.isEmpty ? ListIcon.themeIcon(for: themeColor) : icon
    }
}
