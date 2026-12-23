import Foundation

public enum RecurrenceService {
    public static func nextDueDate(after due: Date, rule: Recurrence, now: Date,
                            calendar: Calendar = DateCodec.calendar) -> Date {
        let anchor = calendar.startOfDay(for: due)
        let threshold = max(anchor, calendar.startOfDay(for: now))
        switch rule.type {
        case .none:
            return anchor
        case .daily:
            let interval = max(1, rule.interval)
            let days = calendar.dateComponents([.day], from: anchor, to: threshold).day ?? 0
            let steps = days / interval + 1
            return calendar.date(byAdding: .day, value: steps * interval, to: anchor) ?? anchor
        case .weekly:
            let interval = max(1, rule.interval)
            let days = rule.daysOfWeek.isEmpty ? [isoWeekday(anchor, calendar)] : rule.daysOfWeek
            let anchorWeekStart = startOfWeek(anchor, calendar)
            var candidate = anchor
            while true {
                candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
                let weekDays = calendar.dateComponents([.day], from: anchorWeekStart, to: startOfWeek(candidate, calendar)).day ?? 0
                let weeks = weekDays / 7
                if candidate > threshold, weeks % interval == 0, days.contains(isoWeekday(candidate, calendar)) {
                    return candidate
                }
            }
        case .monthly:
            let interval = max(1, rule.interval)
            let ac = calendar.dateComponents([.year, .month, .day], from: anchor)
            let day = ac.day ?? 1
            let anchorIndex = (ac.year ?? 0) * 12 + ((ac.month ?? 1) - 1)
            let tc = calendar.dateComponents([.year, .month], from: threshold)
            let thresholdIndex = (tc.year ?? 0) * 12 + ((tc.month ?? 1) - 1)
            var k = max(1, (thresholdIndex - anchorIndex) / interval)
            while true {
                let index = anchorIndex + k * interval
                let year = index / 12
                let month = index % 12 + 1
                var comps = DateComponents(year: year, month: month, day: 1)
                guard let first = calendar.date(from: comps),
                      let range = calendar.range(of: .day, in: .month, for: first) else { return anchor }
                comps.day = min(day, range.count)
                if let candidate = calendar.date(from: comps), candidate > threshold { return candidate }
                k += 1
            }
        case .yearly:
            let interval = max(1, rule.interval)
            let ac = calendar.dateComponents([.year, .month, .day], from: anchor)
            let month = ac.month ?? 1
            let day = ac.day ?? 1
            let thresholdYear = calendar.component(.year, from: threshold)
            var k = max(1, (thresholdYear - (ac.year ?? 0)) / interval)
            while true {
                let year = (ac.year ?? 0) + k * interval
                var comps = DateComponents(year: year, month: month, day: 1)
                guard let first = calendar.date(from: comps),
                      let range = calendar.range(of: .day, in: .month, for: first) else { return anchor }
                comps.day = min(day, range.count)
                if let candidate = calendar.date(from: comps), candidate > threshold { return candidate }
                k += 1
            }
        }
    }

    public static func nextInstance(of task: TaskItem, newId: String, now: Date = Date(),
                             calendar: Calendar = DateCodec.calendar) -> TaskItem? {
        guard task.recurrence.isActive else { return nil }
        let baseDue = task.dueDate ?? calendar.startOfDay(for: now)
        let nextDue = nextDueDate(after: baseDue, rule: task.recurrence, now: now, calendar: calendar)
        let offset = task.reminderAt.map { $0.timeIntervalSince(baseDue) }
        var next = task
        next.id = newId
        next.position = ""
        next.dueDate = nextDue
        next.reminderAt = offset.map { nextDue.addingTimeInterval($0) }
        next.myDayDate = nil
        next.myDayPosition = nil
        next.completedAt = nil
        next.createdAt = now
        next.updatedAt = now
        next.deletedAt = nil
        next.source = "recurrence"
        return next
    }

    private static func isoWeekday(_ date: Date, _ calendar: Calendar) -> Int {
        let weekday = calendar.component(.weekday, from: date)
        return (weekday + 5) % 7 + 1
    }

    private static func startOfWeek(_ date: Date, _ calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let offset = isoWeekday(day, calendar) - 1
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }
}
