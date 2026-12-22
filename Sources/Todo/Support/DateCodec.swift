import Foundation

enum DateCodec {
    static let calendar: Calendar = {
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

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }

    static func date(fromDay s: String?) -> Date? {
        guard let s, s.count >= 10 else { return nil }
        return dayFormatter.date(from: String(s.prefix(10)))
    }

    static func stamp(_ date: Date) -> String { stampFormatter.string(from: date) }

    static func date(fromStamp s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return stampFormatter.date(from: s) ?? stampFallback.date(from: s)
    }

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    static func addDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }
}
