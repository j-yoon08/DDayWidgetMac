import WidgetKit
import SwiftUI
import EventKit

typealias WidgetEventItem = EventItem

struct DDayEntry: TimelineEntry {
    let date: Date
    let items: [WidgetEventItem]
}

struct Provider: TimelineProvider {
    private let appGroup = "group.markwise.DDayWidgeMac"

    private var sharedJSONURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("selected_events.json")
    }

    func placeholder(in context: Context) -> DDayEntry {
        DDayEntry(date: .now, items: [
            WidgetEventItem(id: "1", title: "정보보안기사 시험", date: .now, isSelected: true),
            WidgetEventItem(id: "2", title: "팀 프로젝트 발표", date: .now.addingTimeInterval(86400), isSelected: true)
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (DDayEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DDayEntry>) -> Void) {
        let entry = loadEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func loadEntry() -> DDayEntry {
        let now = Date()
        let cal = Calendar.current
        let jsonData = sharedJSONURL.flatMap { try? Data(contentsOf: $0) }
        let items = DDayRules.resolveWidgetItems(
            jsonData: jsonData,
            fallbackEvents: {
                let store = EKEventStore()
                let window = DDayRules.rollingDateWindow(from: now, calendar: cal)
                let predicate = store.predicateForEvents(withStart: window.start, end: window.end, calendars: nil)
                return store.events(matching: predicate).map {
                    CalendarEventInput(
                        eventIdentifier: $0.eventIdentifier,
                        title: $0.title,
                        startDate: $0.startDate,
                        isAllDay: $0.isAllDay,
                        occurrenceDate: $0.occurrenceDate,
                        isRecurring: $0.hasRecurrenceRules || $0.isDetached
                    )
                }
            },
            now: now,
            calendar: cal
        )

        return DDayEntry(date: now, items: items)
    }
}

struct DDayWidgetMacWidgetEntryView: View {
    var entry: Provider.Entry
    @Environment(\.widgetFamily) var family

    private func color(for dday: Int) -> Color {
        if dday <= 3 && dday >= 0 { return .red }
        if dday <= 7 && dday >= 0 { return .orange }
        return .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemLarge ? 8 : 8) {
            if entry.items.isEmpty {
                Spacer()
                Text("일정 없음")
                    .font(.headline)
                Spacer()
            } else {
                let first = entry.items[0]
                Text(first.title)
                    .font(family == .systemLarge ? .title3.weight(.bold) : .headline)
                    .lineLimit(1)
                    .padding(.bottom, family == .systemLarge ? -4 : -1)

                Text(first.ddayText)
                    .font(.system(size: family == .systemSmall ? 30 : (family == .systemLarge ? 64 : 38), weight: .black))
                    .foregroundStyle(color(for: first.dday))
                    .padding(.top, family == .systemLarge ? -10 : -2)

                if family != .systemSmall {
                    Divider()
                    let extraCount = family == .systemLarge ? 8 : 2
                    ForEach(Array(entry.items.dropFirst().prefix(extraCount).enumerated()), id: \.offset) { _, item in
                        HStack {
                            Text(item.title).lineLimit(1)
                            Spacer()
                            Text(item.ddayText)
                                .fontWeight(.semibold)
                                .foregroundStyle(color(for: item.dday))
                        }
                        .font(family == .systemLarge ? .callout : .caption)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(family == .systemLarge ? 12 : 16)
        .padding(.top, family == .systemLarge ? 3 : 2)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct DDayWidgetMacWidget: Widget {
    let kind: String = "DDayWidgetMacWidgetV19"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            DDayWidgetMacWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("캘린더 D-DAY")
        .description("앱에서 선택한 향후 30일 일정을 표시합니다.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct DDayWidgetMacLargeWidget: Widget {
    let kind: String = "DDayWidgetMacWidgetLargeV18"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            DDayWidgetMacWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("캘린더 D-DAY (Large)")
        .description("앱에서 선택한 향후 30일 일정을 더 많이 표시합니다.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}
