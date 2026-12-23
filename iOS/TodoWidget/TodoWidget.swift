import SwiftUI
import UIKit
import WidgetKit

struct TodoWidgetEntry: TimelineEntry {
    let date: Date
    let selectionId: String
    let snapshot: WidgetSnapshot
}

struct TodoTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TodoWidgetEntry {
        TodoWidgetEntry(
            date: Date(),
            selectionId: TodoWidgetLoader.myDayID,
            snapshot: .placeholder
        )
    }

    func snapshot(for configuration: TodoWidgetConfigurationIntent, in context: Context) async -> TodoWidgetEntry {
        makeEntry(configuration: configuration)
    }

    func timeline(for configuration: TodoWidgetConfigurationIntent, in context: Context) async -> Timeline<TodoWidgetEntry> {
        let entry = makeEntry(configuration: configuration)
        let next = nextRefreshDate(from: entry.date)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func makeEntry(configuration: TodoWidgetConfigurationIntent) -> TodoWidgetEntry {
        let id = configuration.list?.id ?? TodoWidgetLoader.myDayID
        return TodoWidgetEntry(
            date: Date(),
            selectionId: id,
            snapshot: TodoWidgetLoader.load(selectionId: id)
        )
    }

    private func nextRefreshDate(from date: Date) -> Date {
        let calendar = Calendar.current
        let nextHour = calendar.nextDate(
            after: date,
            matching: DateComponents(minute: 0, second: 0),
            matchingPolicy: .nextTime
        )
        return nextHour ?? date.addingTimeInterval(30 * 60)
    }
}

struct TodoWidget: Widget {
    let kind = "TodoWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: TodoWidgetConfigurationIntent.self,
            provider: TodoTimelineProvider()
        ) { entry in
            TodoWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    Color.white
                }
        }
        .configurationDisplayName("我的一天")
        .description("在小组件中查看我的一天或任意列表的任务")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private enum WidgetTheme {
    static func accent(_ name: String) -> Color {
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

    static func headerGradient(_ name: String) -> LinearGradient {
        let color = accent(name)
        return LinearGradient(
            colors: [color, color.opacity(0.88)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

struct TodoWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodoWidgetEntry

    private var maxTasks: Int {
        switch family {
        case .systemSmall: return 1
        case .systemMedium: return 2
        default: return 6
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            taskList
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white)
    }

    private var header: some View {
        HStack(spacing: 8) {
            headerIcon
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.snapshot.title)
                    .font(.system(size: family == .systemSmall ? 16 : 20, weight: .bold))
                    .lineLimit(1)
                if family != .systemSmall {
                    Text(entry.snapshot.dateText)
                        .font(.system(size: 12))
                        .opacity(0.92)
                }
            }
            Spacer(minLength: 0)
            if family != .systemSmall {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
            }
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetTheme.headerGradient(entry.snapshot.themeColor))
    }

    @ViewBuilder
    private var headerIcon: some View {
        if let emoji = entry.snapshot.emoji {
            Text(emoji)
                .font(.system(size: family == .systemSmall ? 18 : 22))
                .frame(width: 26, height: 26)
        } else if let symbol = entry.snapshot.symbolName {
            Image(systemName: symbol)
                .font(.system(size: family == .systemSmall ? 18 : 22, weight: .medium))
                .frame(width: 26, height: 26)
        }
    }

    @ViewBuilder
    private var taskList: some View {
        if entry.snapshot.tasks.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                Text("没有待办任务")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entry.snapshot.tasks.prefix(maxTasks).enumerated()), id: \.element.id) { index, task in
                    WidgetTaskRow(task: task, accent: WidgetTheme.accent(entry.snapshot.themeColor))
                    if index < entry.snapshot.tasks.prefix(maxTasks).count - 1 {
                        Divider()
                            .padding(.leading, family == .systemSmall ? 12 : 40)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        }
    }
}

private struct WidgetTaskRow: View {
    let task: WidgetTask
    let accent: Color

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "circle")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(Color(uiColor: .systemGray2))
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                metaRow
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var metaRow: some View {
        HStack(spacing: 4) {
            if task.showListName {
                Text(task.listEmoji)
                    .font(.system(size: 12))
                Text(task.listName)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                separator
            }
            if let due = task.dueText {
                HStack(spacing: 2) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11))
                    Text(due)
                        .font(.system(size: 12))
                }
                .foregroundStyle(dueColor)
                separator
            }
            if task.hasReminder {
                Image(systemName: "bell")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
                if task.recurrenceText != nil {
                    separator
                }
            }
            if let recurrence = task.recurrenceText {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10))
                    Text(recurrence)
                        .font(.system(size: 12))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.secondary)
            }
        }
    }

    private var dueColor: Color {
        switch task.dueStyle {
        case .today: return accent
        case .overdue: return Color.red
        case .normal, .none: return Color.secondary
        }
    }

    private var separator: some View {
        Text("·")
            .font(.system(size: 12))
            .foregroundStyle(Color.secondary.opacity(0.8))
    }
}
