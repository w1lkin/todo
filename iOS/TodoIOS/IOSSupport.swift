import SwiftUI
import UIKit
import UniformTypeIdentifiers
import TodoCore

struct IOSBackButton: View {
    let title: String
    var tint: Color = Color.accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .medium))
                Text(title)
                    .font(.system(size: 17))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("返回")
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

enum IOSThemeColors {
    static let palette: [(key: String, label: String)] = [
        ("blue", "蓝色"), ("purple", "紫色"), ("green", "绿色"), ("red", "红色"),
        ("orange", "橙色"), ("yellow", "黄色"), ("teal", "青色"), ("pink", "粉色"),
        ("brown", "棕色"), ("gray", "灰色")
    ]
}

enum IOSText {
    static func dayText(_ date: Date) -> String {
        let calendar = DateCodec.calendar
        let today = calendar.startOfDay(for: Date())
        let day = calendar.startOfDay(for: date)
        if day == today { return "今天" }
        if day == DateCodec.addDays(1, to: today) { return "明天" }
        if day == DateCodec.addDays(-1, to: today) { return "昨天" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = calendar.component(.year, from: day) == calendar.component(.year, from: today)
            ? "M月d日" : "yyyy年M月d日"
        return f.string(from: day)
    }

    static func dueColor(_ date: Date) -> Color {
        let today = DateCodec.startOfDay(Date())
        let day = DateCodec.startOfDay(date)
        if day < today { return .red }
        if day == today { return .accentColor }
        return .secondary
    }

    static func reminderText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = DateCodec.calendar.isDateInToday(date) ? "HH:mm" : "M月d日 HH:mm"
        return f.string(from: date)
    }

    static func createdText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f.string(from: date)
    }

    static func headerDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f.string(from: date)
    }

    static func unitLabel(_ type: RecurrenceType) -> String {
        switch type {
        case .daily: return "天"
        case .weekly: return "周"
        case .monthly: return "月"
        case .yearly: return "年"
        case .none: return ""
        }
    }

    static func isWorkdays(_ recurrence: Recurrence) -> Bool {
        recurrence.type == .weekly
            && max(1, recurrence.interval) == 1
            && recurrence.daysOfWeek.sorted() == [1, 2, 3, 4, 5]
    }

    static func recurrenceSummary(_ recurrence: Recurrence) -> String {
        if isWorkdays(recurrence) { return "工作日" }
        if recurrence.type == .weekly, max(1, recurrence.interval) == 1, !recurrence.daysOfWeek.isEmpty {
            return "每周"
        }
        if recurrence.interval > 1 {
            return "每 \(recurrence.interval) \(unitLabel(recurrence.type))"
        }
        return recurrence.type.label
    }

    static func eveningReminder(_ now: Date = Date()) -> Date {
        let calendar = DateCodec.calendar
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        if evening > now { return evening }
        let next = now.addingTimeInterval(3600)
        return calendar.date(from: calendar.dateComponents([.year, .month, .day, .hour], from: next)) ?? next
    }

    static func tomorrowMorning(_ now: Date = Date()) -> Date {
        let calendar = DateCodec.calendar
        let tomorrow = DateCodec.addDays(1, to: calendar.startOfDay(for: now))
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    static func nextMondayMorning(_ now: Date = Date()) -> Date {
        let calendar = DateCodec.calendar
        let today = calendar.startOfDay(for: now)
        let iso = (calendar.component(.weekday, from: today) + 5) % 7 + 1
        var ahead = (8 - iso) % 7
        if ahead == 0 { ahead = 7 }
        let day = DateCodec.addDays(ahead, to: today)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    static func quickDateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE HH:mm"
        return formatter.string(from: date)
    }

    static func defaultReminder(for task: TaskItem) -> Date {
        let calendar = DateCodec.calendar
        let base = task.dueDate ?? Date()
        var date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) ?? base
        if date <= Date() {
            date = calendar.date(byAdding: .day, value: 1, to: date) ?? Date().addingTimeInterval(3600)
        }
        return date
    }
}

struct IOSEmptyStateView: View {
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
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(onDark ? Color.white.opacity(0.9) : Color.secondary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(onDark ? Color.white.opacity(0.65) : Color.secondary.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct IOSListBackgroundView: View {
    var color: String = "blue"

    private struct Palette {
        let sky: [Color]
        let far: [Color]
        let mid: [Color]
        let near: [Color]
    }

    private static func rgb(_ color: Color) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
    }

    private static func mix(_ a: Color, _ b: Color, _ ratio: CGFloat) -> Color {
        let t = min(1, max(0, ratio))
        let (r1, g1, b1, a1) = rgb(a)
        let (r2, g2, b2, a2) = rgb(b)
        return Color(red: r1 + (r2 - r1) * t,
                     green: g1 + (g2 - g1) * t,
                     blue: b1 + (b2 - b1) * t,
                     opacity: a1 + (a2 - a1) * t)
    }

    private static func palette(for name: String) -> Palette {
        let accent = Color.todoTheme(name)
        let strong = mix(accent, .black, 0.35)
        let soft = mix(accent, .white, 0.80)
        let horizon = Color(red: 0.97, green: 0.92, blue: 0.76)
        return Palette(
            sky: [
                strong,
                mix(strong, accent, 0.55),
                accent,
                mix(accent, .white, 0.55),
                mix(soft, horizon, 0.42)
            ],
            far: [
                mix(strong, Color(red: 0.11, green: 0.23, blue: 0.33), 0.40),
                mix(strong, Color(red: 0.06, green: 0.13, blue: 0.20), 0.62)
            ],
            mid: [
                mix(strong, Color(red: 0.08, green: 0.16, blue: 0.25), 0.52),
                mix(strong, Color(red: 0.04, green: 0.08, blue: 0.13), 0.74)
            ],
            near: [
                mix(strong, Color(red: 0.04, green: 0.09, blue: 0.15), 0.64),
                mix(strong, Color(red: 0.02, green: 0.04, blue: 0.08), 0.84)
            ]
        )
    }

    var body: some View {
        let palette = Self.palette(for: color)
        Canvas { context, size in
            let w = size.width
            let h = size.height

            let sky = Gradient(colors: palette.sky)
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(sky,
                                      startPoint: .zero,
                                      endPoint: CGPoint(x: w * 0.55, y: h * 0.68))
            )

            var generator = IOSSeededGenerator(seed: 20261222)
            for _ in 0..<80 {
                let x = CGFloat.random(in: 0...w, using: &generator)
                let y = CGFloat.random(in: 0...(h * 0.42), using: &generator)
                let r = CGFloat.random(in: 0.5...1.6, using: &generator)
                let alpha = Double.random(in: 0.18...0.65, using: &generator)
                let dot = Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r))
                context.fill(dot, with: .color(.white.opacity(alpha)))
            }

            let glow = Gradient(colors: [
                Color(red: 1.0, green: 0.93, blue: 0.72).opacity(0.85),
                Color(red: 1.0, green: 0.93, blue: 0.72).opacity(0.0)
            ])
            let glowRect = CGRect(x: w * 0.05, y: h * 0.45, width: w * 0.9, height: h * 0.28)
            context.fill(Path(ellipseIn: glowRect),
                         with: .radialGradient(glow,
                                               center: CGPoint(x: glowRect.midX, y: glowRect.midY),
                                               startRadius: 2,
                                               endRadius: w * 0.45))

            var far = Path()
            far.move(to: CGPoint(x: 0, y: h * 0.60))
            far.addCurve(to: CGPoint(x: w * 0.16, y: h * 0.55),
                         control1: CGPoint(x: w * 0.05, y: h * 0.57),
                         control2: CGPoint(x: w * 0.10, y: h * 0.54))
            far.addCurve(to: CGPoint(x: w * 0.34, y: h * 0.58),
                         control1: CGPoint(x: w * 0.22, y: h * 0.53),
                         control2: CGPoint(x: w * 0.28, y: h * 0.60))
            far.addCurve(to: CGPoint(x: w * 0.55, y: h * 0.56),
                         control1: CGPoint(x: w * 0.42, y: h * 0.56),
                         control2: CGPoint(x: w * 0.48, y: h * 0.54))
            far.addCurve(to: CGPoint(x: w * 0.78, y: h * 0.60),
                         control1: CGPoint(x: w * 0.64, y: h * 0.57),
                         control2: CGPoint(x: w * 0.70, y: h * 0.61))
            far.addCurve(to: CGPoint(x: w, y: h * 0.57),
                         control1: CGPoint(x: w * 0.86, y: h * 0.57),
                         control2: CGPoint(x: w * 0.93, y: h * 0.54))
            far.addLine(to: CGPoint(x: w, y: h))
            far.addLine(to: CGPoint(x: 0, y: h))
            far.closeSubpath()
            context.fill(far, with: .linearGradient(
                Gradient(colors: palette.far),
                startPoint: CGPoint(x: 0, y: h * 0.53),
                endPoint: CGPoint(x: 0, y: h * 0.75)))

            var mid = Path()
            mid.move(to: CGPoint(x: 0, y: h * 0.68))
            mid.addCurve(to: CGPoint(x: w * 0.30, y: h * 0.64),
                         control1: CGPoint(x: w * 0.10, y: h * 0.65),
                         control2: CGPoint(x: w * 0.20, y: h * 0.61))
            mid.addCurve(to: CGPoint(x: w * 0.62, y: h * 0.72),
                         control1: CGPoint(x: w * 0.44, y: h * 0.67),
                         control2: CGPoint(x: w * 0.52, y: h * 0.75))
            mid.addCurve(to: CGPoint(x: w, y: h * 0.68),
                         control1: CGPoint(x: w * 0.75, y: h * 0.69),
                         control2: CGPoint(x: w * 0.88, y: h * 0.65))
            mid.addLine(to: CGPoint(x: w, y: h))
            mid.addLine(to: CGPoint(x: 0, y: h))
            mid.closeSubpath()
            context.fill(mid, with: .linearGradient(
                Gradient(colors: palette.mid),
                startPoint: CGPoint(x: 0, y: h * 0.62),
                endPoint: CGPoint(x: 0, y: h * 0.85)))

            var near = Path()
            near.move(to: CGPoint(x: 0, y: h * 0.80))
            near.addCurve(to: CGPoint(x: w * 0.36, y: h * 0.78),
                          control1: CGPoint(x: w * 0.12, y: h * 0.78),
                          control2: CGPoint(x: w * 0.24, y: h * 0.74))
            near.addCurve(to: CGPoint(x: w * 0.72, y: h * 0.87),
                          control1: CGPoint(x: w * 0.52, y: h * 0.83),
                          control2: CGPoint(x: w * 0.60, y: h * 0.90))
            near.addCurve(to: CGPoint(x: w, y: h * 0.82),
                          control1: CGPoint(x: w * 0.86, y: h * 0.84),
                          control2: CGPoint(x: w * 0.93, y: h * 0.80))
            near.addLine(to: CGPoint(x: w, y: h))
            near.addLine(to: CGPoint(x: 0, y: h))
            near.closeSubpath()
            context.fill(near, with: .linearGradient(
                Gradient(colors: palette.near),
                startPoint: CGPoint(x: 0, y: h * 0.76),
                endPoint: CGPoint(x: 0, y: h)))

            var ridges = Path()
            ridges.move(to: CGPoint(x: w * 0.08, y: h * 0.86))
            ridges.addCurve(to: CGPoint(x: w * 0.42, y: h * 0.91),
                            control1: CGPoint(x: w * 0.20, y: h * 0.89),
                            control2: CGPoint(x: w * 0.30, y: h * 0.93))
            ridges.move(to: CGPoint(x: w * 0.52, y: h * 0.94))
            ridges.addCurve(to: CGPoint(x: w * 0.90, y: h * 0.92),
                            control1: CGPoint(x: w * 0.64, y: h * 0.92),
                            control2: CGPoint(x: w * 0.78, y: h * 0.95))
            context.stroke(ridges, with: .color(.white.opacity(0.16)), lineWidth: 1)
        }
        .ignoresSafeArea()
    }
}

private struct IOSSeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

struct IOSJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
