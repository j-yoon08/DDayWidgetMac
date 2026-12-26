import Foundation
#if canImport(DDayWidgeMac)
@testable import DDayWidgeMac
#endif
#if !STANDALONE_TESTS && canImport(XCTest)
import XCTest
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

private enum TestAssert {
    #if STANDALONE_TESTS || !canImport(XCTest)
    static var failures: [String] = []

    private static func record(_ text: String, _ message: String, file: StaticString, line: UInt) {
        let detail = message.isEmpty ? "" : " (\(message))"
        failures.append("\(file):\(line): \(text)\(detail)")
    }
    #endif

    static func equal<T: Equatable>(
        _ actual: T,
        _ expected: T,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        #if !STANDALONE_TESTS && canImport(XCTest)
        XCTAssertEqual(actual, expected, message, file: file, line: line)
        #else
        if actual != expected { record("expected \(expected), got \(actual)", message, file: file, line: line) }
        #endif
    }

    static func notEqual<T: Equatable>(
        _ lhs: T,
        _ rhs: T,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        #if !STANDALONE_TESTS && canImport(XCTest)
        XCTAssertNotEqual(lhs, rhs, message, file: file, line: line)
        #else
        if lhs == rhs { record("expected values to differ, both were \(lhs)", message, file: file, line: line) }
        #endif
    }

    static func isTrue(
        _ condition: Bool,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        #if !STANDALONE_TESTS && canImport(XCTest)
        XCTAssertTrue(condition, message, file: file, line: line)
        #else
        if !condition { record("expected true", message, file: file, line: line) }
        #endif
    }

    static func isFalse(
        _ condition: Bool,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        #if !STANDALONE_TESTS && canImport(XCTest)
        XCTAssertFalse(condition, message, file: file, line: line)
        #else
        if condition { record("expected false", message, file: file, line: line) }
        #endif
    }
}

private enum DDayRulesTestCases {
    static func makeCalendar(timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static let utcCalendar: Calendar = makeCalendar(timeZone: TimeZone(secondsFromGMT: 0)!)

    static func makeDate(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int = 0,
        _ minute: Int = 0,
        _ second: Int = 0,
        calendar: Calendar = utcCalendar
    ) -> Date {
        let components = DateComponents(
            timeZone: calendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
        return calendar.date(from: components)!
    }

    // Defect 2(a): Explicitly unchecking all events must survive timer/refresh reloads.
    static func testExplicitEmptySelectionPersistsOnReload() {
        let now = makeDate(2026, 4, 1, 10, 0, 0)
        let rawEvents = [
            CalendarEventInput(eventIdentifier: "e1", title: "일정 1", startDate: makeDate(2026, 4, 2, 9, 0, 0)),
            CalendarEventInput(eventIdentifier: "e2", title: "일정 2", startDate: makeDate(2026, 4, 3, 9, 0, 0))
        ]

        let initial = DDayRules.reconcileEvents(
            rawEvents: rawEvents,
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(initial.selectionState.selectedIDs.count, 2)
        TestAssert.isTrue(initial.selectionState.hasInitializedSelection)

        let afterFirstUncheck = DDayRules.toggleSelection(
            itemID: initial.events[0].id,
            events: initial.events,
            storedSelectedIDs: initial.selectionState.selectedIDs
        )
        let afterAllUnchecked = DDayRules.toggleSelection(
            itemID: afterFirstUncheck.events[1].id,
            events: afterFirstUncheck.events,
            storedSelectedIDs: afterFirstUncheck.selectionState.selectedIDs
        )
        TestAssert.isTrue(afterAllUnchecked.selectionState.selectedIDs.isEmpty)
        TestAssert.isTrue(afterAllUnchecked.selectionState.hasInitializedSelection)

        let reloaded = DDayRules.reconcileEvents(
            rawEvents: rawEvents,
            storedSelectedIDs: afterAllUnchecked.selectionState.selectedIDs,
            hasInitializedSelection: afterAllUnchecked.selectionState.hasInitializedSelection,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isTrue(reloaded.selectionState.selectedIDs.isEmpty, "reload must not auto-reselect after explicit clear")
        TestAssert.isTrue(reloaded.selectionState.hasInitializedSelection)
        TestAssert.isTrue(reloaded.events.allSatisfy { !$0.isSelected })
    }

    // Defect 2(a): Valid empty JSON from app must stay empty on widget without EventKit fallback.
    static func testWidgetKeepsEmptyDecodedJSONWithoutFallback() throws {
        let now = makeDate(2026, 4, 1, 10, 0, 0)
        let emptyJSON = try JSONEncoder().encode([EventItem]())
        var fallbackCalled = false
        let fallbackRaw = [
            CalendarEventInput(eventIdentifier: "f1", title: "미선택 일정", startDate: makeDate(2026, 4, 2, 9, 0, 0))
        ]

        let resolved = DDayRules.resolveWidgetItems(
            jsonData: emptyJSON,
            fallbackEvents: {
                fallbackCalled = true
                return fallbackRaw
            },
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isTrue(resolved.isEmpty, "widget must preserve empty selection when JSON decoded")
        TestAssert.isFalse(fallbackCalled, "widget must not run fallback when JSON decoded cleanly")

        let invalidJSON = Data("corrupted".utf8)
        let recovered = DDayRules.resolveWidgetItems(
            jsonData: invalidJSON,
            fallbackEvents: {
                fallbackCalled = true
                return fallbackRaw
            },
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isTrue(fallbackCalled, "widget should fall back when JSON cannot be decoded")
        TestAssert.equal(recovered.count, 1)
        TestAssert.equal(recovered[0].title, "미선택 일정")
    }

    // Defect 2(b): Month/window rollover prunes expired IDs and seeds defaults for new events.
    static func testExpiredSelectionIDsArePrunedAndReseededOnMonthChange() {
        let now = makeDate(2026, 5, 1, 9, 0, 0)
        let oldEventID = DDayRules.eventID(eventIdentifier: "apr-1", startDate: makeDate(2026, 4, 10, 9, 0, 0))
        let newEvents = [
            CalendarEventInput(eventIdentifier: "may-1", title: "5월 일정 1", startDate: makeDate(2026, 5, 2, 9, 0, 0)),
            CalendarEventInput(eventIdentifier: "may-2", title: "5월 일정 2", startDate: makeDate(2026, 5, 5, 9, 0, 0))
        ]

        let rolled = DDayRules.reconcileEvents(
            rawEvents: newEvents,
            storedSelectedIDs: [oldEventID],
            hasInitializedSelection: true,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isFalse(rolled.selectionState.selectedIDs.contains(oldEventID), "expired ID must be pruned")
        TestAssert.equal(rolled.selectionState.selectedIDs.count, 2, "new month events should receive default selection")
        TestAssert.isTrue(rolled.events.allSatisfy { $0.isSelected })
        TestAssert.equal(DDayRules.widgetItems(from: rolled.events, now: now, calendar: utcCalendar).count, 2)

        // Partial expiration keeps remaining valid selections and drops only stale IDs.
        let keptID = rolled.events[0].id
        let partial = DDayRules.reconcileEvents(
            rawEvents: newEvents,
            storedSelectedIDs: [oldEventID, keptID],
            hasInitializedSelection: true,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(partial.selectionState.selectedIDs, [keptID])
        TestAssert.isTrue(partial.events[0].isSelected)
        TestAssert.isFalse(partial.events[1].isSelected)
    }

    // First load with no events (e.g. before permission) must not lock out initial defaults.
    static func testUninitializedEmptyLoadAllowsInitialDefaultsLater() {
        let now = makeDate(2026, 4, 1, 9, 0, 0)
        let beforeGrant = DDayRules.reconcileEvents(
            rawEvents: [],
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isFalse(beforeGrant.selectionState.hasInitializedSelection)
        TestAssert.isTrue(beforeGrant.selectionState.selectedIDs.isEmpty)

        let rawEvents = (1...6).map { day in
            CalendarEventInput(
                eventIdentifier: "e\(day)",
                title: "일정 \(day)",
                startDate: makeDate(2026, 4, day, 9, 0, 0)
            )
        }
        let afterGrant = DDayRules.reconcileEvents(
            rawEvents: rawEvents,
            storedSelectedIDs: beforeGrant.selectionState.selectedIDs,
            hasInitializedSelection: beforeGrant.selectionState.hasInitializedSelection,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isTrue(afterGrant.selectionState.hasInitializedSelection)
        TestAssert.equal(afterGrant.selectionState.selectedIDs.count, DDayRules.defaultSelectionLimit)
    }

    // Defect 3: Rolling window from today to +30 days includes tomorrow on month-end.
    static func testRollingDateWindowIncludesTomorrowOnMonthEnd() {
        let monthEndNow = makeDate(2026, 3, 31, 22, 30, 0)
        let window = DDayRules.rollingDateWindow(from: monthEndNow, calendar: utcCalendar)

        TestAssert.equal(window.start, makeDate(2026, 3, 31, 0, 0, 0))
        TestAssert.equal(window.end, makeDate(2026, 4, 30, 23, 59, 59))

        let todayAllDay = makeDate(2026, 3, 31, 0, 0, 0)
        let tomorrow = makeDate(2026, 4, 1, 9, 0, 0)
        let day30 = makeDate(2026, 4, 30, 23, 0, 0)
        let yesterday = makeDate(2026, 3, 30, 23, 59, 59)
        let day31 = makeDate(2026, 5, 1, 0, 0, 0)

        TestAssert.isTrue(window.start <= todayAllDay && todayAllDay <= window.end)
        TestAssert.isTrue(window.start <= tomorrow && tomorrow <= window.end, "month-end window must include D-1 tomorrow")
        TestAssert.isTrue(window.start <= day30 && day30 <= window.end)
        TestAssert.isFalse(window.start <= yesterday && yesterday <= window.end)
        TestAssert.isFalse(window.start <= day31 && day31 <= window.end)
    }

    // Defect 3: Past events (dday < 0) are excluded from widget items and fallback so items[0] is upcoming.
    static func testPastEventsExcludedFromWidgetAndFallback() throws {
        let now = makeDate(2026, 3, 15, 14, 0, 0)
        let pastDate = makeDate(2026, 3, 2, 10, 0, 0)
        let todayMorning = makeDate(2026, 3, 15, 0, 0, 0)
        let futureDate = makeDate(2026, 3, 20, 10, 0, 0)

        let storedItems = [
            EventItem(id: "past", title: "지난 일정", date: pastDate, isSelected: true),
            EventItem(id: "future", title: "예정 일정", date: futureDate, isSelected: true),
            EventItem(id: "today", title: "오늘 일정", date: todayMorning, isSelected: true),
            EventItem(id: "unselected", title: "미선택", date: makeDate(2026, 3, 16, 10, 0, 0), isSelected: false)
        ]

        let widgetItems = DDayRules.widgetItems(from: storedItems, now: now, calendar: utcCalendar)
        TestAssert.equal(widgetItems.map { $0.id }, ["today", "future"])
        if let first = widgetItems.first {
            TestAssert.equal(DDayRules.dday(for: first.date, from: now, calendar: utcCalendar), 0)
        }

        let encoded = try JSONEncoder().encode(storedItems)
        let decoded = DDayRules.decodeWidgetItems(from: encoded, now: now, calendar: utcCalendar)
        TestAssert.equal(decoded?.map { $0.id }, ["today", "future"] as [String]?)

        let fallback = DDayRules.fallbackWidgetItems(
            from: [
                CalendarEventInput(eventIdentifier: "p", title: "지난 일정", startDate: pastDate),
                CalendarEventInput(eventIdentifier: "f", title: "예정 일정", startDate: futureDate),
                CalendarEventInput(eventIdentifier: "t", title: "오늘 일정", startDate: todayMorning)
            ],
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(fallback.map { $0.title }, ["오늘 일정", "예정 일정"])
        TestAssert.equal(DDayRules.ddayText(for: 0), "D-DAY")
        TestAssert.equal(DDayRules.ddayText(for: 5), "D-5")
        TestAssert.equal(DDayRules.ddayText(for: -3), "D+3")
    }

    // Defect 5: Recurring event occurrences with same eventIdentifier have distinct IDs and toggle independently.
    static func testRecurringEventOccurrencesHaveUniqueIDsAndToggleIndependently() {
        let now = makeDate(2026, 4, 1, 8, 0, 0)
        let firstDate = makeDate(2026, 4, 1, 9, 0, 0)
        let secondDate = makeDate(2026, 4, 8, 9, 0, 0)
        let rawEvents = [
            CalendarEventInput(eventIdentifier: "recurring-weekly", title: "주간 회의", startDate: firstDate),
            CalendarEventInput(eventIdentifier: "recurring-weekly", title: "주간 회의", startDate: secondDate)
        ]

        let reconciled = DDayRules.reconcileEvents(
            rawEvents: rawEvents,
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(reconciled.events.count, 2)
        TestAssert.notEqual(reconciled.events[0].id, reconciled.events[1].id, "occurrences must have unique IDs")
        TestAssert.isTrue(reconciled.events[0].isSelected)
        TestAssert.isTrue(reconciled.events[1].isSelected)

        let toggled = DDayRules.toggleSelection(
            itemID: reconciled.events[0].id,
            events: reconciled.events,
            storedSelectedIDs: reconciled.selectionState.selectedIDs
        )
        TestAssert.isFalse(toggled.events[0].isSelected, "toggled occurrence should deselect")
        TestAssert.isTrue(toggled.events[1].isSelected, "other occurrence must remain selected")

        let fallback = DDayRules.fallbackWidgetItems(from: rawEvents, now: now, calendar: utcCalendar)
        TestAssert.equal(fallback.count, 2)
        TestAssert.notEqual(fallback[0].id, fallback[1].id)
    }

    // Defect 5: Nil and empty titles fall back to placeholder without force-unwrapping.
    static func testNilAndEmptyEventTitlesFallbackSafely() {
        let now = makeDate(2026, 4, 1, 8, 0, 0)
        let rawEvents = [
            CalendarEventInput(eventIdentifier: "nil-title", title: nil, startDate: makeDate(2026, 4, 1, 9, 0, 0)),
            CalendarEventInput(eventIdentifier: "empty-title", title: "", startDate: makeDate(2026, 4, 2, 9, 0, 0)),
            CalendarEventInput(eventIdentifier: "named", title: "발표", startDate: makeDate(2026, 4, 3, 9, 0, 0))
        ]

        let reconciled = DDayRules.reconcileEvents(
            rawEvents: rawEvents,
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(reconciled.events.map { $0.title }, ["(제목 없음)", "(제목 없음)", "발표"])

        let fallback = DDayRules.fallbackWidgetItems(from: rawEvents, now: now, calendar: utcCalendar)
        TestAssert.equal(fallback.map { $0.title }, ["(제목 없음)", "(제목 없음)", "발표"])
    }

    // REVIEW2 Defect 1: Upgrading from legacy plain eventIdentifier preserves selection (even across pre-permission empty load).
    static func testLegacyPlainEventIDSelectionPreservedOnUpgrade() {
        let now = makeDate(2026, 4, 1, 9, 0, 0)
        let rawEvents = (1...6).map { day in
            CalendarEventInput(
                eventIdentifier: "ev-\(day)",
                title: "일정 \(day)",
                startDate: makeDate(2026, 4, day, 9, 0, 0)
            )
        }

        let beforeGrant = DDayRules.reconcileEvents(
            rawEvents: [],
            storedSelectedIDs: ["ev-6"],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(beforeGrant.selectionState.selectedIDs, ["ev-6"])
        TestAssert.isFalse(beforeGrant.selectionState.hasInitializedSelection)

        let upgraded = DDayRules.reconcileEvents(
            rawEvents: rawEvents,
            storedSelectedIDs: beforeGrant.selectionState.selectedIDs,
            hasInitializedSelection: beforeGrant.selectionState.hasInitializedSelection,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(upgraded.selectionState.selectedIDs, ["ev-6"], "legacy plain eventIdentifier must be preserved")
        TestAssert.isTrue(upgraded.selectionState.hasInitializedSelection)
        TestAssert.equal(upgraded.events.filter { $0.isSelected }.map { $0.id }, ["ev-6"])
    }

    // REVIEW2 Defect 1: Upgrading with a legacy plain recurring eventIdentifier migrates to compound occurrence IDs.
    static func testLegacyPlainRecurringEventIDMigratedOnUpgrade() {
        let now = makeDate(2026, 4, 1, 8, 0, 0)
        let otherEvents = (1...5).map { day in
            CalendarEventInput(
                eventIdentifier: "other-\(day)",
                title: "기타 \(day)",
                startDate: makeDate(2026, 4, day, 9, 0, 0)
            )
        }
        let recurringEvents = [
            CalendarEventInput(
                eventIdentifier: "rec-weekly",
                title: "주간 회의",
                startDate: makeDate(2026, 4, 7, 9, 0, 0),
                occurrenceDate: makeDate(2026, 4, 7, 9, 0, 0),
                isRecurring: true
            ),
            CalendarEventInput(
                eventIdentifier: "rec-weekly",
                title: "주간 회의",
                startDate: makeDate(2026, 4, 14, 9, 0, 0),
                occurrenceDate: makeDate(2026, 4, 14, 9, 0, 0),
                isRecurring: true
            )
        ]

        let upgraded = DDayRules.reconcileEvents(
            rawEvents: otherEvents + recurringEvents,
            storedSelectedIDs: ["rec-weekly"],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(upgraded.events.filter { $0.isSelected }.map { $0.title }, ["주간 회의", "주간 회의"])
        TestAssert.equal(upgraded.selectionState.selectedIDs.count, 2)
        TestAssert.isFalse(upgraded.selectionState.selectedIDs.contains("rec-weekly"))
        TestAssert.isTrue(upgraded.selectionState.hasInitializedSelection)
    }

    // REVIEW2 Defect 2: Uninitialized load must not emit empty JSON that blocks widget fallback.
    static func testUninitializedLoadDoesNotEmitWidgetJSON() {
        let now = makeDate(2026, 4, 1, 9, 0, 0)
        let beforeGrant = DDayRules.reconcileEvents(
            rawEvents: [],
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )

        let uninitializedPayload = DDayRules.encodeWidgetPayload(from: beforeGrant, now: now, calendar: utcCalendar)
        TestAssert.isTrue(uninitializedPayload == nil, "uninitialized load must not persist empty JSON")

        var fallbackCalled = false
        let resolved = DDayRules.resolveWidgetItems(
            jsonData: uninitializedPayload,
            fallbackEvents: {
                fallbackCalled = true
                return [CalendarEventInput(eventIdentifier: "f1", title: "폴백 일정", startDate: makeDate(2026, 4, 2, 9, 0, 0))]
            },
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isTrue(fallbackCalled)
        TestAssert.equal(resolved.map { $0.title }, ["폴백 일정"])

        let initialized = DDayRules.reconcileEvents(
            rawEvents: [CalendarEventInput(eventIdentifier: "e1", title: "일정 1", startDate: makeDate(2026, 4, 2, 9, 0, 0))],
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        let explicitEmpty = DDayRules.toggleSelection(
            itemID: initialized.events[0].id,
            events: initialized.events,
            storedSelectedIDs: initialized.selectionState.selectedIDs
        )
        let emptyPayload = DDayRules.encodeWidgetPayload(from: explicitEmpty, now: now, calendar: utcCalendar)
        TestAssert.isTrue(emptyPayload != nil, "explicit empty selection must persist [] JSON")

        var fallbackOnExplicitEmpty = false
        let resolvedEmpty = DDayRules.resolveWidgetItems(
            jsonData: emptyPayload,
            fallbackEvents: {
                fallbackOnExplicitEmpty = true
                return [CalendarEventInput(eventIdentifier: "f1", title: "폴백 일정", startDate: makeDate(2026, 4, 2, 9, 0, 0))]
            },
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isFalse(fallbackOnExplicitEmpty)
        TestAssert.isTrue(resolvedEmpty.isEmpty)
    }

    // REVIEW2 Defect 3: Widget must fall back when all stored selected events have expired.
    static func testWidgetFallsBackWhenAllStoredSelectedItemsExpired() throws {
        let expiredItems = [
            EventItem(id: "e1", title: "지난 일정", date: makeDate(2026, 4, 2, 9, 0, 0), isSelected: true)
        ]
        let expiredJSON = try JSONEncoder().encode(expiredItems)
        let now = makeDate(2026, 4, 3, 9, 0, 0)

        let decoded = DDayRules.decodeWidgetItems(from: expiredJSON, now: now, calendar: utcCalendar)
        TestAssert.isTrue(decoded == nil, "all-expired stored selection must return nil so widget falls back")

        var fallbackCalled = false
        let resolved = DDayRules.resolveWidgetItems(
            jsonData: expiredJSON,
            fallbackEvents: {
                fallbackCalled = true
                return [
                    CalendarEventInput(eventIdentifier: "e2", title: "다음 일정", startDate: makeDate(2026, 4, 5, 9, 0, 0))
                ]
            },
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isTrue(fallbackCalled)
        TestAssert.equal(resolved.map { $0.title }, ["다음 일정"])
    }

    // REVIEW2 Defect 4(a): All-day events preserve IDs and D-Day across westward time zone shifts.
    static func testAllDayEventSurvivesWestwardTimeZoneShift() {
        let seoul = makeCalendar(timeZone: TimeZone(secondsFromGMT: 9 * 3600)!)
        let singapore = makeCalendar(timeZone: TimeZone(secondsFromGMT: 8 * 3600)!)

        let nowInSeoul = makeDate(2026, 4, 10, 12, 0, 0, calendar: seoul)
        let seoulEvents = [
            CalendarEventInput(
                eventIdentifier: "allday-single",
                title: "자격증 시험",
                startDate: makeDate(2026, 4, 15, 0, 0, 0, calendar: seoul),
                isAllDay: true
            ),
            CalendarEventInput(
                eventIdentifier: "allday-rec",
                title: "정기 휴무",
                startDate: makeDate(2026, 4, 15, 0, 0, 0, calendar: seoul),
                isAllDay: true,
                occurrenceDate: makeDate(2026, 4, 15, 0, 0, 0, calendar: seoul),
                isRecurring: true
            ),
            CalendarEventInput(
                eventIdentifier: "allday-rec",
                title: "정기 휴무",
                startDate: makeDate(2026, 4, 22, 0, 0, 0, calendar: seoul),
                isAllDay: true,
                occurrenceDate: makeDate(2026, 4, 22, 0, 0, 0, calendar: seoul),
                isRecurring: true
            )
        ]

        let seoulReconciled = DDayRules.reconcileEvents(
            rawEvents: seoulEvents,
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: nowInSeoul,
            calendar: seoul
        )
        let april22 = seoulReconciled.events.first { $0.allDayDate == "2026-04-22" }!
        let selectedInSeoul = DDayRules.toggleSelection(
            itemID: april22.id,
            events: seoulReconciled.events,
            storedSelectedIDs: seoulReconciled.selectionState.selectedIDs
        )
        let jsonData = DDayRules.encodeWidgetPayload(from: selectedInSeoul, now: nowInSeoul, calendar: seoul)!

        let nowInSingapore = makeDate(2026, 4, 15, 9, 0, 0, calendar: singapore)
        let decodedInSingapore = DDayRules.decodeWidgetItems(from: jsonData, now: nowInSingapore, calendar: singapore)
        TestAssert.equal(decodedInSingapore?.count, 2, "all-day events must not vanish as dday -1 after moving west")
        if let items = decodedInSingapore {
            for item in items {
                TestAssert.equal(DDayRules.dday(for: item, from: nowInSingapore, calendar: singapore), 0)
            }
        }

        let singaporeEvents = [
            CalendarEventInput(
                eventIdentifier: "allday-single",
                title: "자격증 시험",
                startDate: makeDate(2026, 4, 15, 0, 0, 0, calendar: singapore),
                isAllDay: true
            ),
            CalendarEventInput(
                eventIdentifier: "allday-rec",
                title: "정기 휴무",
                startDate: makeDate(2026, 4, 15, 0, 0, 0, calendar: singapore),
                isAllDay: true,
                occurrenceDate: makeDate(2026, 4, 15, 0, 0, 0, calendar: singapore),
                isRecurring: true
            ),
            CalendarEventInput(
                eventIdentifier: "allday-rec",
                title: "정기 휴무",
                startDate: makeDate(2026, 4, 22, 0, 0, 0, calendar: singapore),
                isAllDay: true,
                occurrenceDate: makeDate(2026, 4, 22, 0, 0, 0, calendar: singapore),
                isRecurring: true
            )
        ]
        let reconciledInSingapore = DDayRules.reconcileEvents(
            rawEvents: singaporeEvents,
            storedSelectedIDs: selectedInSeoul.selectionState.selectedIDs,
            hasInitializedSelection: true,
            now: nowInSingapore,
            calendar: singapore
        )
        TestAssert.equal(
            reconciledInSingapore.selectionState.selectedIDs,
            selectedInSeoul.selectionState.selectedIDs,
            "all-day IDs and selections must stay intact across time zone shifts"
        )
        TestAssert.equal(reconciledInSingapore.events.filter { $0.isSelected }.count, 2)

        let legacyDate = makeDate(2026, 4, 16, 9, 0, 0, calendar: singapore)
        let legacyJSON = Data("[{\"id\":\"legacy-1\",\"title\":\"구버전\",\"date\":\(legacyDate.timeIntervalSinceReferenceDate),\"isSelected\":true}]".utf8)
        let decodedLegacy = DDayRules.decodeWidgetItems(from: legacyJSON, now: nowInSingapore, calendar: singapore)
        TestAssert.equal(decodedLegacy?.map { $0.id }, ["legacy-1"] as [String]?)
    }

    // REVIEW2 Defect 4(b): Midnight DST spring-forward must not leak rolling window into day +31.
    static func testRollingDateWindowHandlesMidnightDSTWithoutDay31Leak() {
        guard let havanaTimeZone = TimeZone(identifier: "America/Havana") else {
            TestAssert.isTrue(false, "America/Havana time zone should be available")
            return
        }
        let havana = makeCalendar(timeZone: havanaTimeZone)
        let now = makeDate(2026, 3, 8, 12, 0, 0, calendar: havana)
        let window = DDayRules.rollingDateWindow(from: now, calendar: havana)

        let endComponents = havana.dateComponents([.year, .month, .day, .hour, .minute, .second], from: window.end)
        TestAssert.equal(endComponents.year, 2026)
        TestAssert.equal(endComponents.month, 4)
        TestAssert.equal(endComponents.day, 7, "window.end must stop at day +30, not leak into day +31")
        TestAssert.equal(endComponents.hour, 23)
        TestAssert.equal(endComponents.minute, 59)
        TestAssert.equal(endComponents.second, 59)

        let day31Early = makeDate(2026, 4, 8, 0, 30, 0, calendar: havana)
        TestAssert.isFalse(window.start <= day31Early && day31Early <= window.end)
        TestAssert.equal(DDayRules.dday(for: window.end, from: now, calendar: havana), 30)
        TestAssert.equal(DDayRules.dday(for: makeDate(2026, 3, 9, 0, 30, 0, calendar: havana), from: now, calendar: havana), 1)
    }

    // REVIEW2 Defect 5: Editing time of a non-recurring event must preserve its selection.
    static func testNonRecurringTimeEditPreservesSelection() {
        let now = makeDate(2026, 4, 1, 9, 0, 0)
        let initialRaw = [
            CalendarEventInput(eventIdentifier: "single-1", title: "치과 예약", startDate: makeDate(2026, 4, 2, 14, 0, 0)),
            CalendarEventInput(eventIdentifier: "single-2", title: "저녁 약속", startDate: makeDate(2026, 4, 3, 18, 0, 0))
        ]
        let initial = DDayRules.reconcileEvents(
            rawEvents: initialRaw,
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        let onlyFirst = DDayRules.toggleSelection(
            itemID: initial.events[1].id,
            events: initial.events,
            storedSelectedIDs: initial.selectionState.selectedIDs
        )
        TestAssert.equal(onlyFirst.selectionState.selectedIDs, ["single-1"])

        let editedRaw = [
            CalendarEventInput(eventIdentifier: "single-1", title: "치과 예약", startDate: makeDate(2026, 4, 2, 15, 0, 0)),
            CalendarEventInput(eventIdentifier: "single-2", title: "저녁 약속", startDate: makeDate(2026, 4, 3, 18, 0, 0))
        ]
        let afterEdit = DDayRules.reconcileEvents(
            rawEvents: editedRaw,
            storedSelectedIDs: onlyFirst.selectionState.selectedIDs,
            hasInitializedSelection: onlyFirst.selectionState.hasInitializedSelection,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(afterEdit.selectionState.selectedIDs, ["single-1"], "editing time of non-recurring event must keep selection")
        TestAssert.isTrue(afterEdit.events[0].isSelected)
        TestAssert.isFalse(afterEdit.events[1].isSelected)
    }

    // REVIEW2 Defect 5: Detached recurring occurrence uses occurrenceDate; identical IDs get deterministic suffixes.
    static func testDetachedOccurrenceAndIdenticalStartDateIDCollisions() {
        let now = makeDate(2026, 4, 1, 8, 0, 0)
        let sameStart = makeDate(2026, 4, 8, 9, 0, 0)

        let recurringMoved = [
            CalendarEventInput(
                eventIdentifier: "rec-1",
                title: "주간 회의 (이동)",
                startDate: sameStart,
                occurrenceDate: makeDate(2026, 4, 1, 9, 0, 0),
                isRecurring: true
            ),
            CalendarEventInput(
                eventIdentifier: "rec-1",
                title: "주간 회의",
                startDate: sameStart,
                occurrenceDate: sameStart,
                isRecurring: true
            )
        ]
        let recReconciled = DDayRules.reconcileEvents(
            rawEvents: recurringMoved,
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(recReconciled.events.count, 2)
        TestAssert.equal(Set(recReconciled.events.map { $0.id }).count, 2, "occurrences sharing startDate must not collide")

        let movedItem = recReconciled.events.first { $0.title == "주간 회의 (이동)" }!
        let toggled = DDayRules.toggleSelection(
            itemID: movedItem.id,
            events: recReconciled.events,
            storedSelectedIDs: recReconciled.selectionState.selectedIDs
        )
        let recurringMovedAgain = [
            CalendarEventInput(
                eventIdentifier: "rec-1",
                title: "주간 회의 (이동)",
                startDate: makeDate(2026, 4, 8, 11, 0, 0),
                occurrenceDate: makeDate(2026, 4, 1, 9, 0, 0),
                isRecurring: true
            ),
            CalendarEventInput(
                eventIdentifier: "rec-1",
                title: "주간 회의",
                startDate: sameStart,
                occurrenceDate: sameStart,
                isRecurring: true
            )
        ]
        let afterSecondMove = DDayRules.reconcileEvents(
            rawEvents: recurringMovedAgain,
            storedSelectedIDs: toggled.selectionState.selectedIDs,
            hasInitializedSelection: true,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.equal(afterSecondMove.events.filter { $0.isSelected }.map { $0.title }, ["주간 회의"])

        let collidingA = [
            CalendarEventInput(eventIdentifier: nil, title: "B 일정", startDate: sameStart),
            CalendarEventInput(eventIdentifier: nil, title: "A 일정", startDate: sameStart)
        ]
        let collidingB = [collidingA[1], collidingA[0]]

        let recA = DDayRules.reconcileEvents(rawEvents: collidingA, storedSelectedIDs: [], hasInitializedSelection: false, now: now, calendar: utcCalendar)
        let recB = DDayRules.reconcileEvents(rawEvents: collidingB, storedSelectedIDs: [], hasInitializedSelection: false, now: now, calendar: utcCalendar)
        TestAssert.equal(Set(recA.events.map { $0.id }).count, 2, "nil-identifier events at same startDate must get distinct IDs")
        TestAssert.equal(recA.events.map { $0.id }, recB.events.map { $0.id }, "collision disambiguation must be deterministic")

        let fallbackColliding = DDayRules.fallbackWidgetItems(from: collidingA, now: now, calendar: utcCalendar)
        TestAssert.equal(Set(fallbackColliding.map { $0.id }).count, 2)
    }

    // REVIEW2 Defect 7: Year-end, leap-year, and non-UTC rolling window / D-Day coverage.
    static func testRollingDateWindowAndDDayAcrossYearEndAndLeapYear() {
        let seoul = makeCalendar(timeZone: TimeZone(secondsFromGMT: 9 * 3600)!)

        let yearEndNow = makeDate(2026, 12, 31, 22, 0, 0, calendar: seoul)
        let yearEndWindow = DDayRules.rollingDateWindow(from: yearEndNow, calendar: seoul)
        TestAssert.equal(yearEndWindow.start, makeDate(2026, 12, 31, 0, 0, 0, calendar: seoul))
        TestAssert.equal(yearEndWindow.end, makeDate(2027, 1, 30, 23, 59, 59, calendar: seoul))
        TestAssert.equal(DDayRules.dday(for: makeDate(2027, 1, 1, 0, 15, 0, calendar: seoul), from: yearEndNow, calendar: seoul), 1)
        TestAssert.equal(DDayRules.dday(for: makeDate(2027, 1, 30, 23, 0, 0, calendar: seoul), from: yearEndNow, calendar: seoul), 30)

        let leapNow = makeDate(2028, 2, 1, 10, 0, 0, calendar: seoul)
        let leapWindow = DDayRules.rollingDateWindow(from: leapNow, calendar: seoul)
        TestAssert.equal(leapWindow.end, makeDate(2028, 3, 2, 23, 59, 59, calendar: seoul))
        TestAssert.equal(DDayRules.dday(for: makeDate(2028, 2, 29, 9, 0, 0, calendar: seoul), from: leapNow, calendar: seoul), 28)
        TestAssert.equal(DDayRules.dday(for: makeDate(2028, 3, 1, 9, 0, 0, calendar: seoul), from: leapNow, calendar: seoul), 29)

        let nonLeapNow = makeDate(2027, 2, 1, 10, 0, 0, calendar: seoul)
        let nonLeapWindow = DDayRules.rollingDateWindow(from: nonLeapNow, calendar: seoul)
        TestAssert.equal(nonLeapWindow.end, makeDate(2027, 3, 3, 23, 59, 59, calendar: seoul))
        TestAssert.equal(DDayRules.dday(for: makeDate(2027, 3, 1, 9, 0, 0, calendar: seoul), from: nonLeapNow, calendar: seoul), 28)
    }

    // REVIEW3 Defect 1: Unauthorized loads must skip fetching and preserve stored selection until full access returns.
    static func testUnauthorizedLoadSkipsFetchAndPreservesSelection() {
        let now = makeDate(2026, 4, 1, 9, 0, 0)
        let rawEvents = (1...6).map { day in
            CalendarEventInput(
                eventIdentifier: "ev-\(day)",
                title: "일정 \(day)",
                startDate: makeDate(2026, 4, day, 9, 0, 0)
            )
        }
        let storedSelectedIDs: Set<String> = ["ev-6"]
        let hasInitialized = true

        let blockedStatuses: [DDayRules.CalendarAuthorization] = [
            .notDetermined,
            .denied,
            .restricted,
            .writeOnly
        ]
        for status in blockedStatuses {
            var fetchCalled = false
            let result = DDayRules.loadEvents(
                authorization: status,
                fetchEvents: {
                    fetchCalled = true
                    return []
                },
                storedSelectedIDs: storedSelectedIDs,
                hasInitializedSelection: hasInitialized,
                now: now,
                calendar: utcCalendar
            )
            TestAssert.isTrue(result == nil, "unauthorized load (\(status)) must not overwrite selection or widget JSON")
            TestAssert.isFalse(fetchCalled, "unauthorized load (\(status)) must not fetch events")
        }

        var grantedFetchCalled = false
        let granted = DDayRules.loadEvents(
            authorization: .fullAccess,
            fetchEvents: {
                grantedFetchCalled = true
                return rawEvents
            },
            storedSelectedIDs: storedSelectedIDs,
            hasInitializedSelection: hasInitialized,
            now: now,
            calendar: utcCalendar
        )
        TestAssert.isTrue(grantedFetchCalled)
        TestAssert.isTrue(granted != nil)
        if let granted = granted {
            TestAssert.equal(granted.selectionState.selectedIDs, ["ev-6"])
            TestAssert.isTrue(granted.selectionState.hasInitializedSelection)
            TestAssert.equal(granted.events.filter { $0.isSelected }.map { $0.id }, ["ev-6"])
            TestAssert.isTrue(DDayRules.encodeWidgetPayload(from: granted, now: now, calendar: utcCalendar) != nil)
        }
    }

    // REVIEW3 Defect 2: All-day date serialization and D-Day calculation stay Gregorian across non-Gregorian calendars.
    static func testAllDayEventsUseGregorianDateInNonGregorianCalendars() {
        let seoulTZ = TimeZone(secondsFromGMT: 9 * 3600)!
        let singaporeTZ = TimeZone(secondsFromGMT: 8 * 3600)!
        let seoulGregorian = makeCalendar(timeZone: seoulTZ)
        let singaporeGregorian = makeCalendar(timeZone: singaporeTZ)

        var chineseSeoul = Calendar(identifier: .chinese)
        chineseSeoul.timeZone = seoulTZ
        var chineseSingapore = Calendar(identifier: .chinese)
        chineseSingapore.timeZone = singaporeTZ
        var buddhistSeoul = Calendar(identifier: .buddhist)
        buddhistSeoul.timeZone = seoulTZ
        var japaneseSeoul = Calendar(identifier: .japanese)
        japaneseSeoul.timeZone = seoulTZ

        let eventStart = makeDate(2026, 4, 15, 0, 0, 0, calendar: seoulGregorian)
        let nowInSeoul = makeDate(2026, 4, 15, 9, 0, 0, calendar: seoulGregorian)
        let nowInSingapore = makeDate(2026, 4, 15, 9, 0, 0, calendar: singaporeGregorian)
        let allDayInput = CalendarEventInput(
            eventIdentifier: "allday-1",
            title: "종일 일정",
            startDate: eventStart,
            isAllDay: true
        )

        // ISO Gregorian YYYY-MM-DD regardless of system calendar.
        TestAssert.equal(DDayRules.localCalendarDateString(for: eventStart, calendar: chineseSeoul), "2026-04-15")
        TestAssert.equal(DDayRules.localCalendarDateString(for: eventStart, calendar: buddhistSeoul), "2026-04-15")
        TestAssert.equal(DDayRules.localCalendarDateString(for: eventStart, calendar: japaneseSeoul), "2026-04-15")

        // Chinese lunar calendar: same-day all-day event must not vanish or drift across cycles/time zones.
        let chineseReconciled = DDayRules.reconcileEvents(
            rawEvents: [allDayInput],
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: nowInSeoul,
            calendar: chineseSeoul
        )
        TestAssert.equal(chineseReconciled.events.first?.allDayDate, "2026-04-15" as String?)
        if let item = chineseReconciled.events.first {
            TestAssert.equal(DDayRules.dday(for: item, from: nowInSeoul, calendar: chineseSeoul), 0)
        }
        let chinesePayload = DDayRules.encodeWidgetPayload(from: chineseReconciled, now: nowInSeoul, calendar: chineseSeoul)
        TestAssert.isTrue(chinesePayload != nil)
        if let data = chinesePayload {
            let decodedInChinese = DDayRules.decodeWidgetItems(from: data, now: nowInSeoul, calendar: chineseSeoul)
            TestAssert.equal(decodedInChinese?.map { $0.id }, ["allday-1"] as [String]?)
            if let item = decodedInChinese?.first {
                TestAssert.equal(DDayRules.dday(for: item, from: nowInSeoul, calendar: chineseSeoul), 0)
            }
            let decodedInChineseSingapore = DDayRules.decodeWidgetItems(from: data, now: nowInSingapore, calendar: chineseSingapore)
            TestAssert.equal(decodedInChineseSingapore?.map { $0.id }, ["allday-1"] as [String]?)
            if let item = decodedInChineseSingapore?.first {
                TestAssert.equal(DDayRules.dday(for: item, from: nowInSingapore, calendar: chineseSingapore), 0)
            }
        }

        // Chinese leap month (2025-07-20 non-leap month 6 -> 2025-08-01 leap month 6, +12 days).
        let beforeLeap = makeDate(2025, 7, 20, 9, 0, 0, calendar: seoulGregorian)
        let nonLeapSameDay = makeDate(2025, 7, 2, 0, 0, 0, calendar: seoulGregorian)
        let inLeapMonth = makeDate(2025, 8, 1, 0, 0, 0, calendar: seoulGregorian)
        TestAssert.equal(DDayRules.dday(for: inLeapMonth, from: beforeLeap, calendar: chineseSeoul), 12)
        let leapAllDay = EventItem(id: "leap-1", title: "윤달 일정", date: inLeapMonth, isSelected: true, allDayDate: "2025-08-01")
        TestAssert.equal(DDayRules.dday(for: leapAllDay, from: beforeLeap, calendar: chineseSeoul), 12)
        TestAssert.notEqual(
            DDayRules.eventID(eventIdentifier: "rec", startDate: nonLeapSameDay, isAllDay: true, isRecurring: true, calendar: chineseSeoul),
            DDayRules.eventID(eventIdentifier: "rec", startDate: inLeapMonth, isAllDay: true, isRecurring: true, calendar: chineseSeoul)
        )

        // Buddhist <-> Gregorian switch must preserve D-Day without 543-year shift.
        let buddhistReconciled = DDayRules.reconcileEvents(
            rawEvents: [allDayInput],
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: nowInSeoul,
            calendar: buddhistSeoul
        )
        let buddhistPayload = DDayRules.encodeWidgetPayload(from: buddhistReconciled, now: nowInSeoul, calendar: buddhistSeoul)
        TestAssert.isTrue(buddhistPayload != nil)
        if let data = buddhistPayload {
            let decodedInGregorian = DDayRules.decodeWidgetItems(from: data, now: nowInSeoul, calendar: seoulGregorian)
            TestAssert.equal(decodedInGregorian?.map { $0.id }, ["allday-1"] as [String]?)
            if let item = decodedInGregorian?.first {
                TestAssert.equal(DDayRules.dday(for: item, from: nowInSeoul, calendar: seoulGregorian), 0)
            }
        }

        let gregorianReconciled = DDayRules.reconcileEvents(
            rawEvents: [allDayInput],
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: nowInSeoul,
            calendar: seoulGregorian
        )
        let gregorianPayload = DDayRules.encodeWidgetPayload(from: gregorianReconciled, now: nowInSeoul, calendar: seoulGregorian)
        TestAssert.isTrue(gregorianPayload != nil)
        if let data = gregorianPayload {
            let decodedInBuddhist = DDayRules.decodeWidgetItems(from: data, now: nowInSeoul, calendar: buddhistSeoul)
            TestAssert.equal(decodedInBuddhist?.map { $0.id }, ["allday-1"] as [String]?)
            if let item = decodedInBuddhist?.first {
                TestAssert.equal(DDayRules.dday(for: item, from: nowInSeoul, calendar: buddhistSeoul), 0)
            }
        }

        // Japanese calendar must not drop era when round-tripping all-day events.
        let japaneseReconciled = DDayRules.reconcileEvents(
            rawEvents: [allDayInput],
            storedSelectedIDs: [],
            hasInitializedSelection: false,
            now: nowInSeoul,
            calendar: japaneseSeoul
        )
        let japanesePayload = DDayRules.encodeWidgetPayload(from: japaneseReconciled, now: nowInSeoul, calendar: japaneseSeoul)
        TestAssert.isTrue(japanesePayload != nil)
        if let data = japanesePayload {
            let decodedInJapanese = DDayRules.decodeWidgetItems(from: data, now: nowInSeoul, calendar: japaneseSeoul)
            TestAssert.equal(decodedInJapanese?.map { $0.id }, ["allday-1"] as [String]?)
            if let item = decodedInJapanese?.first {
                TestAssert.equal(DDayRules.dday(for: item, from: nowInSeoul, calendar: japaneseSeoul), 0)
            }
        }
    }
}

#if !STANDALONE_TESTS && canImport(XCTest)
final class DDayRulesTests: XCTestCase {
    func testExplicitEmptySelectionPersistsOnReload() { DDayRulesTestCases.testExplicitEmptySelectionPersistsOnReload() }
    func testWidgetKeepsEmptyDecodedJSONWithoutFallback() throws { try DDayRulesTestCases.testWidgetKeepsEmptyDecodedJSONWithoutFallback() }
    func testExpiredSelectionIDsArePrunedAndReseededOnMonthChange() { DDayRulesTestCases.testExpiredSelectionIDsArePrunedAndReseededOnMonthChange() }
    func testUninitializedEmptyLoadAllowsInitialDefaultsLater() { DDayRulesTestCases.testUninitializedEmptyLoadAllowsInitialDefaultsLater() }
    func testRollingDateWindowIncludesTomorrowOnMonthEnd() { DDayRulesTestCases.testRollingDateWindowIncludesTomorrowOnMonthEnd() }
    func testPastEventsExcludedFromWidgetAndFallback() throws { try DDayRulesTestCases.testPastEventsExcludedFromWidgetAndFallback() }
    func testRecurringEventOccurrencesHaveUniqueIDsAndToggleIndependently() { DDayRulesTestCases.testRecurringEventOccurrencesHaveUniqueIDsAndToggleIndependently() }
    func testNilAndEmptyEventTitlesFallbackSafely() { DDayRulesTestCases.testNilAndEmptyEventTitlesFallbackSafely() }
    func testLegacyPlainEventIDSelectionPreservedOnUpgrade() { DDayRulesTestCases.testLegacyPlainEventIDSelectionPreservedOnUpgrade() }
    func testLegacyPlainRecurringEventIDMigratedOnUpgrade() { DDayRulesTestCases.testLegacyPlainRecurringEventIDMigratedOnUpgrade() }
    func testUninitializedLoadDoesNotEmitWidgetJSON() { DDayRulesTestCases.testUninitializedLoadDoesNotEmitWidgetJSON() }
    func testWidgetFallsBackWhenAllStoredSelectedItemsExpired() throws { try DDayRulesTestCases.testWidgetFallsBackWhenAllStoredSelectedItemsExpired() }
    func testAllDayEventSurvivesWestwardTimeZoneShift() { DDayRulesTestCases.testAllDayEventSurvivesWestwardTimeZoneShift() }
    func testRollingDateWindowHandlesMidnightDSTWithoutDay31Leak() { DDayRulesTestCases.testRollingDateWindowHandlesMidnightDSTWithoutDay31Leak() }
    func testNonRecurringTimeEditPreservesSelection() { DDayRulesTestCases.testNonRecurringTimeEditPreservesSelection() }
    func testDetachedOccurrenceAndIdenticalStartDateIDCollisions() { DDayRulesTestCases.testDetachedOccurrenceAndIdenticalStartDateIDCollisions() }
    func testRollingDateWindowAndDDayAcrossYearEndAndLeapYear() { DDayRulesTestCases.testRollingDateWindowAndDDayAcrossYearEndAndLeapYear() }
    func testUnauthorizedLoadSkipsFetchAndPreservesSelection() { DDayRulesTestCases.testUnauthorizedLoadSkipsFetchAndPreservesSelection() }
    func testAllDayEventsUseGregorianDateInNonGregorianCalendars() { DDayRulesTestCases.testAllDayEventsUseGregorianDateInNonGregorianCalendars() }
}
#else
@main
enum DDayRulesTestRunner {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            ("testExplicitEmptySelectionPersistsOnReload", DDayRulesTestCases.testExplicitEmptySelectionPersistsOnReload),
            ("testWidgetKeepsEmptyDecodedJSONWithoutFallback", DDayRulesTestCases.testWidgetKeepsEmptyDecodedJSONWithoutFallback),
            ("testExpiredSelectionIDsArePrunedAndReseededOnMonthChange", DDayRulesTestCases.testExpiredSelectionIDsArePrunedAndReseededOnMonthChange),
            ("testUninitializedEmptyLoadAllowsInitialDefaultsLater", DDayRulesTestCases.testUninitializedEmptyLoadAllowsInitialDefaultsLater),
            ("testRollingDateWindowIncludesTomorrowOnMonthEnd", DDayRulesTestCases.testRollingDateWindowIncludesTomorrowOnMonthEnd),
            ("testPastEventsExcludedFromWidgetAndFallback", DDayRulesTestCases.testPastEventsExcludedFromWidgetAndFallback),
            ("testRecurringEventOccurrencesHaveUniqueIDsAndToggleIndependently", DDayRulesTestCases.testRecurringEventOccurrencesHaveUniqueIDsAndToggleIndependently),
            ("testNilAndEmptyEventTitlesFallbackSafely", DDayRulesTestCases.testNilAndEmptyEventTitlesFallbackSafely),
            ("testLegacyPlainEventIDSelectionPreservedOnUpgrade", DDayRulesTestCases.testLegacyPlainEventIDSelectionPreservedOnUpgrade),
            ("testLegacyPlainRecurringEventIDMigratedOnUpgrade", DDayRulesTestCases.testLegacyPlainRecurringEventIDMigratedOnUpgrade),
            ("testUninitializedLoadDoesNotEmitWidgetJSON", DDayRulesTestCases.testUninitializedLoadDoesNotEmitWidgetJSON),
            ("testWidgetFallsBackWhenAllStoredSelectedItemsExpired", DDayRulesTestCases.testWidgetFallsBackWhenAllStoredSelectedItemsExpired),
            ("testAllDayEventSurvivesWestwardTimeZoneShift", DDayRulesTestCases.testAllDayEventSurvivesWestwardTimeZoneShift),
            ("testRollingDateWindowHandlesMidnightDSTWithoutDay31Leak", DDayRulesTestCases.testRollingDateWindowHandlesMidnightDSTWithoutDay31Leak),
            ("testNonRecurringTimeEditPreservesSelection", DDayRulesTestCases.testNonRecurringTimeEditPreservesSelection),
            ("testDetachedOccurrenceAndIdenticalStartDateIDCollisions", DDayRulesTestCases.testDetachedOccurrenceAndIdenticalStartDateIDCollisions),
            ("testRollingDateWindowAndDDayAcrossYearEndAndLeapYear", DDayRulesTestCases.testRollingDateWindowAndDDayAcrossYearEndAndLeapYear),
            ("testUnauthorizedLoadSkipsFetchAndPreservesSelection", DDayRulesTestCases.testUnauthorizedLoadSkipsFetchAndPreservesSelection),
            ("testAllDayEventsUseGregorianDateInNonGregorianCalendars", DDayRulesTestCases.testAllDayEventsUseGregorianDateInNonGregorianCalendars)
        ]

        var failedTests = 0
        for (name, test) in tests {
            TestAssert.failures = []
            do {
                try test()
            } catch {
                TestAssert.failures.append("unexpected error: \(error)")
            }

            if TestAssert.failures.isEmpty {
                print("PASS \(name)")
            } else {
                failedTests += 1
                print("FAIL \(name)")
                for failure in TestAssert.failures {
                    print("  \(failure)")
                }
            }
        }

        print("Ran \(tests.count) tests, \(failedTests) failed.")
        exit(failedTests == 0 ? 0 : 1)
    }
}
#endif
