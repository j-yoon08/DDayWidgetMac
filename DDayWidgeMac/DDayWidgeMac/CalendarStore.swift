import Foundation
import Combine
import EventKit
import WidgetKit

final class CalendarStore: ObservableObject {
    @Published var monthEvents: [EventItem] = []

    private let store = EKEventStore()
    private let selectedIDsKey = "widget.selectedEventIDs"
    private let hasInitializedSelectionKey = "widget.hasInitializedSelection"
    private let appGroup = "group.markwise.DDayWidgeMac"

    private var localDefaults: UserDefaults { .standard }

    private var sharedJSONURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("selected_events.json")
    }

    private var calendarAuthorization: DDayRules.CalendarAuthorization {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            if status == .fullAccess { return .fullAccess }
            if status == .writeOnly { return .writeOnly }
            if status == .notDetermined { return .notDetermined }
            if status == .restricted { return .restricted }
            return .denied
        } else {
            if status == .authorized { return .fullAccess }
            if status == .notDetermined { return .notDetermined }
            if status == .restricted { return .restricted }
            return .denied
        }
    }

    func requestAccessIfNeeded() {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in
                if granted {
                    DispatchQueue.main.async {
                        self.loadMonthEvents()
                    }
                }
            }
        } else {
            store.requestAccess(to: .event) { granted, _ in
                if granted {
                    DispatchQueue.main.async {
                        self.loadMonthEvents()
                    }
                }
            }
        }
    }

    func loadMonthEvents() {
        let now = Date()
        let cal = Calendar.current
        let storedSelectedIDs = Set(localDefaults.stringArray(forKey: selectedIDsKey) ?? [])
        let hasInitialized = localDefaults.bool(forKey: hasInitializedSelectionKey)

        guard let result = DDayRules.loadEvents(
            authorization: calendarAuthorization,
            fetchEvents: {
                let window = DDayRules.rollingDateWindow(from: now, calendar: cal)
                let predicate = self.store.predicateForEvents(withStart: window.start, end: window.end, calendars: nil)
                return self.store.events(matching: predicate).map { e in
                    CalendarEventInput(
                        eventIdentifier: e.eventIdentifier,
                        title: e.title,
                        startDate: e.startDate,
                        isAllDay: e.isAllDay,
                        occurrenceDate: e.occurrenceDate,
                        isRecurring: e.hasRecurrenceRules || e.isDetached
                    )
                }
            },
            storedSelectedIDs: storedSelectedIDs,
            hasInitializedSelection: hasInitialized,
            now: now,
            calendar: cal
        ) else {
            monthEvents = []
            return
        }

        localDefaults.set(Array(result.selectionState.selectedIDs), forKey: selectedIDsKey)
        localDefaults.set(result.selectionState.hasInitializedSelection, forKey: hasInitializedSelectionKey)

        monthEvents = result.events
        persistWidgetPayload(for: result, hadInitializedSelection: hasInitialized, now: now, calendar: cal)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func toggleSelection(_ item: EventItem) {
        let now = Date()
        let cal = Calendar.current
        let storedSelectedIDs = Set(localDefaults.stringArray(forKey: selectedIDsKey) ?? [])
        let result = DDayRules.toggleSelection(
            itemID: item.id,
            events: monthEvents,
            storedSelectedIDs: storedSelectedIDs
        )

        localDefaults.set(Array(result.selectionState.selectedIDs), forKey: selectedIDsKey)
        localDefaults.set(result.selectionState.hasInitializedSelection, forKey: hasInitializedSelectionKey)

        monthEvents = result.events

        persistWidgetPayload(for: result, hadInitializedSelection: true, now: now, calendar: cal)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func persistWidgetPayload(
        for result: DDayRules.ReconciledEvents,
        hadInitializedSelection: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard let url = sharedJSONURL else { return }
        if let data = DDayRules.encodeWidgetPayload(from: result, now: now, calendar: calendar) {
            try? data.write(to: url, options: .atomic)
        } else if hadInitializedSelection {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
