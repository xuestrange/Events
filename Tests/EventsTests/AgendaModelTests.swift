import Foundation
import Testing
@testable import Events

@MainActor
private final class InMemoryCalendarClient: CalendarClient {
    private struct FailedSave: LocalizedError {
        var errorDescription: String? { "Calendar unavailable" }
    }

    let sources = ["Subscription", "Home", "Work"].map { name in
        CalendarSource(id: name, title: name, account: "Test",
                       color: CalendarColor(red: 0, green: 0.5, blue: 1), writable: name != "Subscription")
    }
    var access: CalendarAccess = .full
    var defaultCalendarID: String? { "Work" }
    var items: [CalendarEvent] = []
    var failSave = false
    var pauseNextQuery = false
    private(set) var pending: CheckedContinuation<Void, Never>?
    private(set) var queries: [DateInterval] = []
    private(set) var finishedQueries = 0
    private(set) var calendarReads = 0

    func observeChanges(_ onChange: @escaping @MainActor () -> Void) {}
    func requestAccess() async throws { access = .full }

    func calendars() -> [CalendarSource] {
        #expect(access == .full)
        calendarReads += 1
        return sources
    }

    func events(in range: DateInterval) async throws -> [CalendarEvent] {
        #expect(access == .full)
        queries.append(range)
        let snapshot = items.filter { $0.start < range.end && ($0.start >= range.start || $0.end > range.start) }
        // Simulate a synchronous query that finishes even after its caller was cancelled.
        if pauseNextQuery {
            pauseNextQuery = false
            await withCheckedContinuation { pending = $0 }
        }
        finishedQueries += 1
        return snapshot
    }

    func releaseQuery() {
        pending?.resume()
        pending = nil
    }

    func save(_ draft: EventDraft) throws {
        #expect(access == .full)
        guard !failSave, let source = sources.first(where: { $0.id == draft.calendarID && $0.writable })
        else { throw FailedSave() }
        items.append(CalendarEvent(id: UUID().uuidString, calendar: source, title: draft.title,
                                   start: draft.start, end: draft.end, isAllDay: draft.isAllDay,
                                   location: draft.location, notes: draft.notes, url: nil))
    }
}

@MainActor
struct AgendaModelTests {
    private let store = InMemoryCalendarClient()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func event(on date: Date) -> CalendarEvent {
        CalendarEvent(id: "feed", calendar: store.sources[0], title: "Subscribed event",
                      start: date, end: date.addingTimeInterval(3600), isAllDay: false,
                      location: nil, notes: nil, url: nil)
    }

    private func open() -> AgendaModel {
        let now = date(3, 31, 10)
        let model = AgendaModel(store: store, calendar: calendar, now: now)
        model.show(now: now, calendar: calendar)
        return model
    }

    private func waitUntil(_ condition: () -> Bool, at location: SourceLocation = #_sourceLocation) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(condition(), "Timed out waiting for the agenda", sourceLocation: location)
    }

    @Test func settingsRememberLanguageAndKeepMondayFirst() throws {
        let suite = "EventsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        var source = calendar
        source.firstWeekday = 1
        let model = AgendaModel(store: store, calendar: source, preferences: preferences)
        for language in [AppLanguage.english, .chinese, .english] {
            model.language = language
            let reopened = AgendaModel(store: store, calendar: source, preferences: preferences)
            #expect(reopened.language == language)
            #expect(reopened.calendar.firstWeekday == 2)
            #expect(reopened.calendar.timeZone == source.timeZone)
        }
    }

    @Test func scrollingLoadsTheVisibleMonthWithoutSelectingItsCenter() async throws {
        let model = open()
        defer { model.hide() }
        let selected = date(3, 17)
        model.select(selected)
        let jumpID = model.monthJumpID
        let distant = date(9, 17)
        let meeting = event(on: date(9, 17, 12))
        store.items = [meeting]
        model.browse(to: date(4, 16))
        model.browse(to: distant)
        try await waitUntil { !model.isLoading }
        #expect(model.displayedMonth == distant)
        #expect(!model.grid.contains(selected))
        #expect(model.selection == selected)
        #expect(model.monthJumpID == jumpID)
        #expect(model.events(on: distant) == [meeting])

        model.openEvent(meeting, on: distant)
        #expect(model.selection == distant)
        #expect(!model.hasPopup)
        model.jump(to: date(12, 17))
        #expect(model.selection == date(12, 17))
    }

    @Test func nearbyScrollingReusesEventsAndChecksAccess() async throws {
        store.items = [event(on: date(4, 2, 12))]
        let model = open()
        defer { model.hide() }
        try await waitUntil { !model.isLoading }

        for month in [4, 3, 2, 3] {
            model.browse(to: date(month, 15))
            #expect(!model.isLoading)
            #expect(model.events(on: date(4, 2)) == store.items)
        }
        // Leaving the cache and returning within one scroll gesture needs no read.
        model.browse(to: date(5, 15))
        #expect(model.isLoading && !model.showsLoadingIndicator)
        model.browse(to: date(3, 15))
        try await waitUntil { !model.isLoading }
        #expect(store.queries.count == 1)
        #expect(store.calendarReads == 1)

        store.access = .denied
        model.browse(to: date(4, 15))
        #expect(model.access == .denied)
        #expect(model.grouped.isEmpty)
    }

    @Test func scrollingReadsOnlyMissingDaysAndKeepsSpanningEventsOncePerDay() async throws {
        let span = CalendarEvent(id: "trip", calendar: store.sources[0], title: "Trip",
                                 start: date(2, 1), end: date(7, 1), isAllDay: true,
                                 location: nil, notes: nil, url: nil)
        let january = event(on: date(1, 15, 12))
        store.items = [january, span]
        let model = open()
        defer { model.hide() }
        try await waitUntil { !model.isLoading }
        let initial = try #require(store.queries.first)
        let original = model.grouped
        #expect(model.events(on: date(1, 15)) == [january])
        let midnight = CalendarEvent(id: "midnight", calendar: store.sources[0], title: "Reminder",
                                     start: initial.end, end: initial.end, isAllDay: false,
                                     location: nil, notes: nil, url: nil)
        store.items.append(midnight)

        model.browse(to: date(5, 15))
        try await waitUntil { !model.isLoading }
        try #require(store.queries.count == 2)
        #expect(store.queries[1].start == initial.end)
        #expect(model.events(on: date(1, 15)).isEmpty)
        #expect(model.events(on: date(6, 1)) == [span])
        #expect(model.events(on: initial.end) == [span, midnight])
        #expect(model.events(on: date(7, 1)).isEmpty)

        model.browse(to: date(3, 15))
        try await waitUntil { !model.isLoading }
        try #require(store.queries.count == 3)
        #expect(store.queries[2].start == initial.start)
        #expect(store.queries[2].end < initial.end)
        #expect(model.grouped == original)
        #expect(store.calendarReads == 1)
    }

    @Test func refreshSupersedesAnInFlightScrollRead() async throws {
        store.items = [event(on: date(7, 2, 12))]
        let model = open()
        defer {
            store.releaseQuery()
            model.hide()
        }
        try await waitUntil { !model.isLoading }
        store.pauseNextQuery = true
        model.browse(to: date(5, 15))
        try await waitUntil { store.pending != nil }
        #expect(!model.showsLoadingIndicator)

        store.items = [event(on: date(5, 2, 12))]
        model.refresh()
        #expect(model.showsLoadingIndicator)
        try await waitUntil { !model.isLoading }
        store.releaseQuery()
        try await waitUntil { store.finishedQueries == 3 }
        #expect(model.events(on: date(5, 2)) == store.items)
        #expect(model.events(on: date(7, 2)).isEmpty)
    }

    @Test func scrollingAcrossYearsKeepsDraftUntilChoosingADate() async throws {
        let model = open()
        try await waitUntil { !model.isLoading }
        model.newEvent(on: model.today)
        model.draft?.title = "Working draft"
        let draft = try #require(model.draft)
        let distant = try #require(calendar.date(from: DateComponents(year: 2032, month: 2, day: 29)))
        store.items = [event(on: distant)]
        model.browse(to: distant)
        try await waitUntil { !model.isLoading }
        #expect(model.events(on: distant) == store.items)
        #expect(model.displayedMonth == distant)
        #expect(model.selection == model.today)
        #expect(model.draft?.start == draft.start)
        #expect(model.draft?.end == draft.end)
        model.select(distant)
        #expect(model.selection == distant)
        #expect(!model.hasPopup)
        #expect(model.draft == nil)
        #expect(model.pausedDraft == draft)
        model.resumeDraft()
        #expect(model.selection == model.today)
        #expect(model.draft == draft)
        #expect(model.pausedDraft == nil)
        try await waitUntil { !model.isLoading }
        #expect(store.items.count == 1)
    }

    @Test func permissionChangesGateReadsAndClearSnapshots() async throws {
        store.access = .unknown
        store.items = [event(on: date(3, 31, 12))]
        let model = open()
        #expect(store.calendarReads == 0)
        #expect(store.queries.isEmpty)
        await model.requestAccess()
        try await waitUntil { !model.isLoading }
        #expect(model.access == .full)
        #expect(model.events(on: model.today) == store.items)
        model.detail = store.items.first
        store.access = .denied
        model.tick(now: model.now, calendar: calendar)
        #expect(model.access == .denied)
        #expect(model.sources.isEmpty)
        #expect(model.grouped.isEmpty)
        #expect(model.detail == nil)
        #expect(store.calendarReads == 1)
        #expect(store.queries.count == 1)
    }

    @Test func agendaIncludesTheSeventhDayBeyondTheMonthGrid() async throws {
        store.items = [event(on: date(4, 6, 16))]
        let model = open()
        try await waitUntil { !model.isLoading }
        #expect(model.grid.last == date(4, 5))
        #expect(model.week.last == date(4, 6))
        #expect(model.events(on: date(4, 6)) == store.items)
        model.detail = store.items.first
        model.toggle(store.sources[0])
        #expect(model.detail == nil)
        #expect(model.events(on: date(4, 6)).isEmpty)
        model.setAllVisible(true)
        #expect(model.events(on: date(4, 6)) == store.items)
        #expect(store.queries.count == 1)
    }

    @Test func savePrefersVisibleWritableCalendarsAndKeepsDraftOnFailure() async throws {
        let model = open()
        try await waitUntil { !model.isLoading }
        #expect(model.writable.map(\.id) == ["Home", "Work"])
        model.newEvent(on: model.today)
        #expect(model.draft?.calendarID == "Work")
        model.cancelDraft()
        model.toggle(store.sources[2])
        model.newEvent(on: model.today)
        #expect(model.draft?.calendarID == "Home")
        model.draft?.title = "Call"
        model.draft?.changeStart(to: date(4, 2, 10), calendar: calendar)
        #expect(model.selection == date(4, 2))
        model.setAllVisible(false)
        let original = try #require(model.draft)
        store.failSave = true
        model.save()
        #expect(model.draft == original)
        #expect(model.hasPopup)
        #expect(model.saveError == "Calendar unavailable")
        #expect(model.allHidden)
        #expect(store.items.isEmpty)
        store.failSave = false
        model.save()
        try await waitUntil { !model.isLoading }
        #expect(model.draft == nil)
        #expect(model.pausedDraft == nil)
        #expect(!model.hasPopup)
        #expect(model.saveError == nil)
        #expect(model.hidden == ["Subscription", "Work"])
        #expect(model.selection == date(4, 2))
        #expect(model.events(on: date(4, 2)).map(\.title) == ["Call"])
    }

    @Test func lateResultCannotReplaceANewerMonth() async throws {
        store.pauseNextQuery = true
        defer { store.releaseQuery() }
        store.items = [event(on: date(3, 31, 12))]
        let model = open()
        try await waitUntil { store.pending != nil }
        store.items = [event(on: date(6, 1, 12))]
        model.select(date(6, 1))
        try await waitUntil { !model.isLoading }
        store.releaseQuery()
        try await waitUntil { store.finishedQueries == 2 }
        #expect(model.events(on: date(6, 1)) == store.items)
        #expect(model.events(on: date(3, 31)).isEmpty)
        #expect(model.loadError == nil)
    }

    @Test func reopeningResetsScrollEvenWhenTodayWasAlreadySelected() {
        let model = open()
        defer { model.hide() }
        let firstOpen = model.monthJumpID
        model.hide()
        model.show(now: model.now, calendar: calendar)
        #expect(model.selection == date(3, 31))
        #expect(model.displayedMonth == model.today)
        #expect(model.monthJumpID != firstOpen)

        let reopened = model.monthJumpID
        model.goToToday()
        #expect(model.monthJumpID != reopened)
        let todayJump = model.monthJumpID
        model.jump(to: model.displayedMonth)
        #expect(model.monthJumpID != todayJump)
    }

    @Test func refreshAndSettingsKeepTheBrowsedMonthUntilTheNextOpening() {
        let model = open()
        defer { model.hide() }
        let firstOpen = model.monthJumpID
        model.browse(to: date(9, 15))
        model.tick(now: model.now, calendar: calendar, forceRefresh: true)
        model.openSettings()
        model.closeSettings()
        #expect(model.selection == model.today)
        #expect(model.displayedMonth == date(9, 15))
        #expect(model.monthJumpID == firstOpen)

        model.hide()
        model.show(now: date(4, 1, 1), calendar: calendar)
        #expect(model.selection == date(4, 1))
        #expect(model.displayedMonth == model.today)
        #expect(model.monthJumpID != firstOpen)
    }

    @Test func reopeningStartsOnTodayAndWaitsForExplicitResume() async throws {
        let model = open()
        try await waitUntil { !model.isLoading }
        model.tick(now: date(4, 1), calendar: calendar)
        #expect(model.selection == date(4, 1))
        model.newEvent(on: date(4, 5))
        model.draft?.title = "Dinner"
        model.hide()
        #expect(model.draft == nil)
        model.resumeDraft()
        #expect(model.draft == nil)
        model.show(now: date(4, 2), calendar: calendar)
        #expect(model.layout == .month)
        #expect(!model.hasPopup)
        #expect(model.selection == date(4, 2))
        #expect(model.draft == nil)
        #expect(model.pausedDraft?.title == "Dinner")
        model.resumeDraft()
        #expect(model.selection == date(4, 5))
        #expect(model.draft?.title == "Dinner")
        model.cancelDraft()
        #expect(model.pausedDraft == nil)
        model.hide()
        model.show(now: date(4, 2), calendar: calendar)
        #expect(model.selection == date(4, 2))
        #expect(store.items.isEmpty)
        try await waitUntil { !model.isLoading }
    }

    @Test func todayAndDismissalDiscardEmptyEditorsWithoutReplacingTypedText() throws {
        let model = open()
        defer { model.hide() }
        model.newEvent(on: date(4, 2))
        model.draft?.notes = "  \n"
        model.hide()
        model.show(now: model.now, calendar: calendar)
        #expect(model.layout == .month)
        #expect(model.pausedDraft == nil)

        model.newEvent(on: date(4, 2))
        model.draft?.notes = "Check room booking"
        let typed = try #require(model.draft)
        model.goToToday()
        #expect(model.layout == .month)
        #expect(model.selection == model.today)
        #expect(model.pausedDraft == typed)
        model.newEvent(on: model.today)
        #expect(model.draft?.notes.isEmpty == true)
        model.closePanel()
        #expect(model.draft == nil)
        #expect(model.pausedDraft == typed)
        model.resumeDraft()
        #expect(model.draft == typed)
        model.cancelDraft()
        #expect(model.pausedDraft == nil)
        #expect(store.items.isEmpty)
    }

    @Test func restoringCalendarAccessDoesNotReopenAnEditor() {
        let model = open()
        defer { model.hide() }
        model.select(model.today)
        model.newEvent(on: model.today)
        model.draft?.location = "Courtyard"
        store.access = .denied
        model.refresh()
        #expect(model.layout == .access)
        model.resumeDraft()
        #expect(model.draft == nil)
        store.access = .full
        model.refresh()
        #expect(model.layout == .month)
        #expect(model.draft == nil)
        #expect(model.pausedDraft?.location == "Courtyard")
        #expect(store.items.isEmpty)
    }

    @Test func selectingDatesDoesNotOpenPopupsAndDayDetailsReturnToTheTimeline() {
        let model = open()
        defer { model.hide() }
        #expect(model.layout == .month)
        #expect(model.panel == nil)
        model.changeMonth(1)
        #expect(model.selection == date(4, 30))
        #expect(model.layout == .month)
        model.select(date(4, 21, 14))
        #expect(model.selection == date(4, 21))
        #expect(!model.hasPopup)
        model.openDay(model.selection)
        #expect(model.layout == .month)
        #expect(model.hasPopup)
        #expect(model.panel == .day)
        model.detail = event(on: date(4, 21, 14))
        model.detail = nil
        #expect(model.hasPopup)
        #expect(model.panel == .day)
        model.closePanel()
        #expect(!model.hasPopup)
        #expect(model.layout == .month)
        #expect(model.selection == date(4, 21))
    }

    @Test func eventClickSelectsTheDayBeforeOpeningDetails() async throws {
        let meeting = event(on: date(4, 2, 12))
        store.items = [meeting]
        let model = open()
        defer { model.hide() }
        try await waitUntil { !model.isLoading }
        let page = model.displayedMonth
        model.openEvent(meeting, on: date(4, 2))
        #expect(model.selection == date(4, 2))
        #expect(!model.hasPopup)
        #expect(model.displayedMonth == page)
        model.openEvent(meeting, on: date(4, 2))
        #expect(model.layout == .month)
        #expect(model.hasPopup)
        #expect(model.detail == meeting)
        #expect(model.panel == nil)
        #expect(model.draft == nil)
        #expect(model.selection == date(4, 2))
        #expect(model.displayedMonth == page)
        model.select(date(4, 3))
        #expect(!model.hasPopup)
        #expect(model.selection == date(4, 3))
        #expect(model.displayedMonth == page)
        model.openEvent(meeting, on: date(4, 2))
        #expect(!model.hasPopup)
        model.openEvent(meeting, on: date(4, 2))
        #expect(model.detail == meeting)
        store.items.removeAll()
        model.refresh()
        try await waitUntil { !model.isLoading }
        #expect(!model.hasPopup)
        #expect(model.displayedMonth == page)
    }

    @Test func multiDayEventChecksTheClickedCellRatherThanTheStartDay() {
        let model = open()
        defer { model.hide() }
        let span = CalendarEvent(id: "overnight", calendar: store.sources[0], title: "Travel",
                                 start: date(3, 31, 23), end: date(4, 1, 8), isAllDay: false,
                                 location: nil, notes: nil, url: nil)
        model.openEvent(span, on: date(4, 1))
        #expect(!model.hasPopup)
        #expect(model.selection == date(4, 1))
        model.openEvent(span, on: date(4, 1))
        #expect(model.detail == span)
    }

    @Test func editingAnAdjacentDateKeepsTheMonthInPlaceAndLeavesNoPopup() async throws {
        let model = open()
        defer { model.hide() }
        try await waitUntil { !model.isLoading }
        let page = model.displayedMonth
        let day = date(4, 2)
        model.openDay(day)
        model.newEvent(on: day)
        #expect(model.panel == nil)
        #expect(model.hasPopup)
        #expect(model.displayedMonth == page)
        model.cancelDraft()
        #expect(!model.hasPopup)
        #expect(model.displayedMonth == page)
        #expect(store.items.isEmpty)
        model.newEvent(on: day)
        model.draft?.title = "April event"
        model.save()
        try await waitUntil { !model.isLoading }
        #expect(!model.hasPopup)
        #expect(model.displayedMonth == page)
        #expect(model.events(on: day).map(\.title) == ["April event"])
        model.changeMonth(1)
        #expect(model.displayedMonth == date(4, 30))
        model.goToToday()
        #expect(model.displayedMonth == model.today)
    }

    @Test func weekCanBeToggledOrReplacedByASelectedDay() {
        let model = open()
        defer { model.hide() }
        model.toggleWeek()
        #expect(model.layout == .month)
        #expect(model.hasPopup)
        #expect(model.panel == .week)
        model.openSettings()
        #expect(model.layout == .settings)
        #expect(!model.hasPopup)
        model.closeSettings()
        #expect(model.layout == .month)
        #expect(!model.hasPopup)
        model.toggleWeek()
        model.toggleWeek()
        #expect(!model.hasPopup)
        model.toggleWeek()
        model.openDay(date(4, 2))
        #expect(model.panel == .day)
        #expect(model.selection == date(4, 2))
        model.hide()
        model.show(now: model.now, calendar: calendar)
        #expect(model.layout == .month)
        #expect(!model.hasPopup)
    }

    @Test func settingsDismissAllPopupsAndDoNotReopenTheEditor() throws {
        let model = open()
        defer { model.hide() }
        model.openDay(date(4, 2))
        model.newEvent(on: model.selection)
        model.draft?.title = "Lunch"
        model.draft?.location = "Courtyard"
        let original = try #require(model.draft)
        model.openSettings()
        #expect(model.layout == .settings)
        model.resumeDraft()
        #expect(model.draft == nil)
        model.closeSettings()
        #expect(model.layout == .month)
        #expect(!model.hasPopup)
        #expect(model.pausedDraft == original)
        model.resumeDraft()
        #expect(model.draft == original)
        model.toggleWeek()
        #expect(model.panel == nil)
        model.draft?.title = "Lunch with team"
        #expect(model.draft?.title == "Lunch with team")
        model.cancelDraft()
        #expect(!model.hasPopup)
        #expect(model.selection == date(4, 2))
        #expect(store.items.isEmpty)
    }
}
