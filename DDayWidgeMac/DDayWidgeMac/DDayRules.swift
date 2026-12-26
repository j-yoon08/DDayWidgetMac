import Foundation

struct EventItem: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let date: Date
    var isSelected: Bool
    let allDayDate: String?

    init(
        id: String,
        title: String,
        date: Date,
        isSelected: Bool,
        allDayDate: String? = nil
    ) {
        self.id = id
        self.title = title
        self.date = date
        self.isSelected = isSelected
        self.allDayDate = allDayDate
    }

    var isAllDay: Bool {
        allDayDate != nil
    }

    var dday: Int {
        DDayRules.dday(for: self)
    }

    var ddayText: String {
        DDayRules.ddayText(for: dday)
    }
}

struct CalendarEventInput: Equatable {
    let eventIdentifier: String?
    let title: String?
    let startDate: Date
    let isAllDay: Bool
    let occurrenceDate: Date?
    let isRecurring: Bool

    init(
        eventIdentifier: String?,
        title: String?,
        startDate: Date,
        isAllDay: Bool = false,
        occurrenceDate: Date? = nil,
        isRecurring: Bool = false
    ) {
        self.eventIdentifier = eventIdentifier
        self.title = title
        self.startDate = startDate
        self.isAllDay = isAllDay
        self.occurrenceDate = occurrenceDate
        self.isRecurring = isRecurring
    }
}

enum DDayRules {
    enum CalendarAuthorization: Equatable {
        case notDetermined
        case restricted
        case denied
        case writeOnly
        case fullAccess

        var canReadEvents: Bool {
            self == .fullAccess
        }
    }

    struct DateWindow: Equatable {
        let start: Date
        let end: Date
    }

    struct SelectionState: Equatable {
        let selectedIDs: Set<String>
        let hasInitializedSelection: Bool
    }

    struct ReconciledEvents: Equatable {
        let events: [EventItem]
        let selectionState: SelectionState
    }

    private struct UpcomingEntry {
        let item: EventItem
        let legacyEventIdentifier: String?
    }

    static let rollingWindowDays = 30
    static let defaultSelectionLimit = 5
    static let fallbackWidgetLimit = 10
    static let untitledPlaceholder = "(제목 없음)"

    private static func pad(_ value: Int, width: Int) -> String {
        let text = String(value)
        if text.count >= width { return text }
        return String(repeating: "0", count: width - text.count) + text
    }

    private static func gregorianCalendar(from calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }

    static func localCalendarDateString(for date: Date, calendar: Calendar = .current) -> String {
        let gregorian = gregorianCalendar(from: calendar)
        let components = gregorian.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return "\(pad(year, width: 4))-\(pad(month, width: 2))-\(pad(day, width: 2))"
    }

    private static func dayAnchor(for date: Date, calendar: Calendar) -> Date {
        let gregorian = gregorianCalendar(from: calendar)
        var components = gregorian.dateComponents([.era, .year, .month, .day], from: date)
        components.hour = 12
        components.minute = 0
        components.second = 0
        return gregorian.date(from: components) ?? gregorian.startOfDay(for: date)
    }

    private static func dayAnchor(forLocalDateString value: String, calendar: Calendar) -> Date? {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        let gregorian = gregorianCalendar(from: calendar)
        var components = DateComponents()
        components.era = 1
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        components.minute = 0
        components.second = 0
        guard let date = gregorian.date(from: components) else {
            return nil
        }
        let check = gregorian.dateComponents([.era, .year, .month, .day], from: date)
        guard check.era == 1, check.year == year, check.month == month, check.day == day else {
            return nil
        }
        return date
    }

    private static func effectiveDate(for item: EventItem, calendar: Calendar) -> Date {
        let gregorian = gregorianCalendar(from: calendar)
        if let allDayDate = item.allDayDate,
           let anchor = dayAnchor(forLocalDateString: allDayDate, calendar: gregorian) {
            return gregorian.startOfDay(for: anchor)
        }
        return item.date
    }

    private static func compareItems(_ lhs: EventItem, _ rhs: EventItem, calendar: Calendar) -> Bool {
        let lhsDate = effectiveDate(for: lhs, calendar: calendar)
        let rhsDate = effectiveDate(for: rhs, calendar: calendar)
        if lhsDate != rhsDate { return lhsDate < rhsDate }
        return lhs.id < rhs.id
    }

    static func dday(for date: Date, from now: Date = Date(), calendar: Calendar = .current) -> Int {
        let gregorian = gregorianCalendar(from: calendar)
        let start = dayAnchor(for: now, calendar: gregorian)
        let target = dayAnchor(for: date, calendar: gregorian)
        return gregorian.dateComponents([.day], from: start, to: target).day ?? 0
    }

    static func dday(for item: EventItem, from now: Date = Date(), calendar: Calendar = .current) -> Int {
        let gregorian = gregorianCalendar(from: calendar)
        if let allDayDate = item.allDayDate,
           let target = dayAnchor(forLocalDateString: allDayDate, calendar: gregorian) {
            let start = dayAnchor(for: now, calendar: gregorian)
            return gregorian.dateComponents([.day], from: start, to: target).day ?? 0
        }
        return dday(for: item.date, from: now, calendar: gregorian)
    }

    static func ddayText(for dday: Int) -> String {
        if dday == 0 { return "D-DAY" }
        return dday > 0 ? "D-\(dday)" : "D+\(-dday)"
    }

    static func rollingDateWindow(
        from now: Date = Date(),
        days: Int = rollingWindowDays,
        calendar: Calendar = .current
    ) -> DateWindow {
        let start = calendar.startOfDay(for: now)
        let rawNextDay = calendar.date(byAdding: .day, value: days + 1, to: start) ?? start
        let nextDayAfterEnd = calendar.startOfDay(for: rawNextDay)
        let end = calendar.date(byAdding: .second, value: -1, to: nextDayAfterEnd) ?? nextDayAfterEnd
        return DateWindow(start: start, end: end)
    }

    static func eventID(
        eventIdentifier: String?,
        startDate: Date,
        isAllDay: Bool = false,
        occurrenceDate: Date? = nil,
        isRecurring: Bool = false,
        calendar: Calendar = .current
    ) -> String {
        let base = eventIdentifier ?? ""
        let needsOccurrenceKey = isRecurring || base.isEmpty || (occurrenceDate != nil && occurrenceDate != startDate)
        if !needsOccurrenceKey {
            return base
        }
        let anchorDate = occurrenceDate ?? startDate
        if isAllDay {
            return "\(base)@allday:\(localCalendarDateString(for: anchorDate, calendar: calendar))"
        }
        let milliseconds = Int64((anchorDate.timeIntervalSince1970 * 1000).rounded())
        return "\(base)@\(milliseconds)"
    }

    static func normalizedTitle(_ title: String?) -> String {
        guard let title = title, !title.isEmpty else {
            return untitledPlaceholder
        }
        return title
    }

    private static func upcomingEntries(
        from rawEvents: [CalendarEventInput],
        isSelected: Bool,
        now: Date,
        calendar: Calendar
    ) -> [UpcomingEntry] {
        var identifierCounts: [String: Int] = [:]
        for raw in rawEvents {
            if let identifier = raw.eventIdentifier, !identifier.isEmpty {
                identifierCounts[identifier, default: 0] += 1
            }
        }

        struct Candidate {
            let baseID: String
            let legacyEventIdentifier: String?
            let title: String
            let date: Date
            let effectiveDate: Date
            let allDayDate: String?
            let occurrenceAnchor: Date
            let isAllDay: Bool
        }

        let candidates: [Candidate] = rawEvents
            .filter { dday(for: $0.startDate, from: now, calendar: calendar) >= 0 }
            .map { raw in
                let hasDuplicateIdentifier = raw.eventIdentifier.map { (identifierCounts[$0] ?? 0) > 1 } ?? false
                let effectiveIsRecurring = raw.isRecurring || hasDuplicateIdentifier
                let baseID = eventID(
                    eventIdentifier: raw.eventIdentifier,
                    startDate: raw.startDate,
                    isAllDay: raw.isAllDay,
                    occurrenceDate: raw.occurrenceDate,
                    isRecurring: effectiveIsRecurring,
                    calendar: calendar
                )
                let allDayDate = raw.isAllDay ? localCalendarDateString(for: raw.startDate, calendar: calendar) : nil
                let effectiveDate = raw.isAllDay ? calendar.startOfDay(for: raw.startDate) : raw.startDate
                return Candidate(
                    baseID: baseID,
                    legacyEventIdentifier: raw.eventIdentifier,
                    title: normalizedTitle(raw.title),
                    date: raw.startDate,
                    effectiveDate: effectiveDate,
                    allDayDate: allDayDate,
                    occurrenceAnchor: raw.occurrenceDate ?? raw.startDate,
                    isAllDay: raw.isAllDay
                )
            }
            .sorted { lhs, rhs in
                if lhs.effectiveDate != rhs.effectiveDate { return lhs.effectiveDate < rhs.effectiveDate }
                if lhs.baseID != rhs.baseID { return lhs.baseID < rhs.baseID }
                if lhs.title != rhs.title { return lhs.title < rhs.title }
                if lhs.date != rhs.date { return lhs.date < rhs.date }
                if lhs.occurrenceAnchor != rhs.occurrenceAnchor { return lhs.occurrenceAnchor < rhs.occurrenceAnchor }
                return !lhs.isAllDay && rhs.isAllDay
            }

        var usedIDs: Set<String> = []
        var baseCounts: [String: Int] = [:]

        return candidates.map { candidate in
            var count = baseCounts[candidate.baseID, default: 0] + 1
            var uniqueID = count == 1 ? candidate.baseID : "\(candidate.baseID)#\(count)"
            while usedIDs.contains(uniqueID) {
                count += 1
                uniqueID = "\(candidate.baseID)#\(count)"
            }
            baseCounts[candidate.baseID] = count
            usedIDs.insert(uniqueID)

            return UpcomingEntry(
                item: EventItem(
                    id: uniqueID,
                    title: candidate.title,
                    date: candidate.date,
                    isSelected: isSelected,
                    allDayDate: candidate.allDayDate
                ),
                legacyEventIdentifier: candidate.legacyEventIdentifier
            )
        }
    }

    static func reconcileEvents(
        rawEvents: [CalendarEventInput],
        storedSelectedIDs: Set<String>,
        hasInitializedSelection: Bool,
        defaultLimit: Int = defaultSelectionLimit,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReconciledEvents {
        let entries = upcomingEntries(
            from: rawEvents,
            isSelected: false,
            now: now,
            calendar: calendar
        )

        let validIDs = Set(entries.map { $0.item.id })
        var prunedSelectedIDs = storedSelectedIDs.intersection(validIDs)
        if !hasInitializedSelection && !storedSelectedIDs.isEmpty {
            for entry in entries {
                if let legacyID = entry.legacyEventIdentifier,
                   !legacyID.isEmpty,
                   storedSelectedIDs.contains(legacyID) {
                    prunedSelectedIDs.insert(entry.item.id)
                }
            }
        }

        let finalSelectedIDs: Set<String>
        let finalInitialized: Bool

        if !prunedSelectedIDs.isEmpty {
            finalSelectedIDs = prunedSelectedIDs
            finalInitialized = true
        } else if hasInitializedSelection && storedSelectedIDs.isEmpty {
            finalSelectedIDs = []
            finalInitialized = true
        } else if !hasInitializedSelection && entries.isEmpty {
            finalSelectedIDs = storedSelectedIDs
            finalInitialized = false
        } else {
            let defaults = Set(entries.prefix(defaultLimit).map { $0.item.id })
            finalSelectedIDs = defaults
            finalInitialized = !defaults.isEmpty
        }

        let mapped = entries.map { entry -> EventItem in
            var item = entry.item
            item.isSelected = finalSelectedIDs.contains(item.id)
            return item
        }

        return ReconciledEvents(
            events: mapped,
            selectionState: SelectionState(
                selectedIDs: finalSelectedIDs,
                hasInitializedSelection: finalInitialized
            )
        )
    }

    static func loadEvents(
        authorization: CalendarAuthorization,
        fetchEvents: () -> [CalendarEventInput],
        storedSelectedIDs: Set<String>,
        hasInitializedSelection: Bool,
        defaultLimit: Int = defaultSelectionLimit,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReconciledEvents? {
        guard authorization.canReadEvents else {
            return nil
        }
        return reconcileEvents(
            rawEvents: fetchEvents(),
            storedSelectedIDs: storedSelectedIDs,
            hasInitializedSelection: hasInitializedSelection,
            defaultLimit: defaultLimit,
            now: now,
            calendar: calendar
        )
    }

    static func toggleSelection(
        itemID: String,
        events: [EventItem],
        storedSelectedIDs: Set<String>
    ) -> ReconciledEvents {
        let validIDs = Set(events.map { $0.id })
        var nextSelectedIDs = storedSelectedIDs.intersection(validIDs)
        if nextSelectedIDs.contains(itemID) {
            nextSelectedIDs.remove(itemID)
        } else if validIDs.contains(itemID) {
            nextSelectedIDs.insert(itemID)
        }

        let updatedEvents = events.map { item -> EventItem in
            var copy = item
            copy.isSelected = nextSelectedIDs.contains(item.id)
            return copy
        }

        return ReconciledEvents(
            events: updatedEvents,
            selectionState: SelectionState(
                selectedIDs: nextSelectedIDs,
                hasInitializedSelection: true
            )
        )
    }

    static func widgetItems(
        from items: [EventItem],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EventItem] {
        items
            .filter { $0.isSelected && dday(for: $0, from: now, calendar: calendar) >= 0 }
            .sorted { compareItems($0, $1, calendar: calendar) }
    }

    static func encodeWidgetPayload(
        from reconciled: ReconciledEvents,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Data? {
        guard reconciled.selectionState.hasInitializedSelection else {
            return nil
        }
        let selected = widgetItems(from: reconciled.events, now: now, calendar: calendar)
        return try? JSONEncoder().encode(selected)
    }

    static func decodeWidgetItems(
        from data: Data,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EventItem]? {
        guard let decoded = try? JSONDecoder().decode([EventItem].self, from: data) else {
            return nil
        }
        let upcoming = widgetItems(from: decoded, now: now, calendar: calendar)
        if upcoming.isEmpty && decoded.contains(where: { $0.isSelected }) {
            return nil
        }
        return upcoming
    }

    static func fallbackWidgetItems(
        from rawEvents: [CalendarEventInput],
        limit: Int = fallbackWidgetLimit,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EventItem] {
        Array(
            upcomingEntries(from: rawEvents, isSelected: true, now: now, calendar: calendar)
                .prefix(limit)
                .map { $0.item }
        )
    }

    static func resolveWidgetItems(
        jsonData: Data?,
        fallbackEvents: () -> [CalendarEventInput],
        limit: Int = fallbackWidgetLimit,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EventItem] {
        if let jsonData = jsonData,
           let items = decodeWidgetItems(from: jsonData, now: now, calendar: calendar) {
            return items
        }
        return fallbackWidgetItems(from: fallbackEvents(), limit: limit, now: now, calendar: calendar)
    }
}
