import Foundation

public enum DateCodec {
    public static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let stampFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = calendar.timeZone
        return f
    }()

    private static let stampFallback: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = calendar.timeZone
        return f
    }()

    public static func day(_ date: Date) -> String { dayFormatter.string(from: date) }

    public static func date(fromDay s: String?) -> Date? {
        guard let s, s.count >= 10 else { return nil }
        return dayFormatter.date(from: String(s.prefix(10)))
    }

    public static func stamp(_ date: Date) -> String { stampFormatter.string(from: date) }

    public static func date(fromStamp s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return stampFormatter.date(from: s) ?? stampFallback.date(from: s)
    }

    private static let wireFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    private static let wireFormatterNoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    /// Sync wire format: UTC ISO8601 with milliseconds, e.g. `2026-12-24T08:00:00.000Z`.
    public static func wireStamp(_ date: Date) -> String {
        wireFormatter.string(from: date)
    }

    public static func date(fromWireStamp s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return wireFormatter.date(from: s) ?? wireFormatterNoFraction.date(from: s)
    }

    public static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    public static func addDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }
}
