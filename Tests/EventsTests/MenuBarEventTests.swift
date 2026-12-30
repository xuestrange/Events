import Foundation
import Testing
@testable import Events

@MainActor
private final class MenuBarCalendar: CalendarClient {
    let sources = ["Home", "Subscribed"].map {
        CalendarSource(id: $0, title: $0, account: "Test",
                       color: CalendarColor(red: 0, green: 0.5, blue: 1), writable: $0 == "Home")
    }
    var access: CalendarAccess = .full
    var defaultCalendarID: String? { sources.first?.id }
    var items: [CalendarEvent] = []
    var changed: (@MainActor () -> Void)?
    private(set) var queries: [DateInterval] = []

    func observeChanges(_ onChange: @escaping @MainActor () -> Void) { changed = onChange }
    func calendars() -> [CalendarSource] { sources }
    func requestAccess() async throws { Issue.record("Tracking should never request access") }
    func save(_ draft: EventDraft) throws { Issue.record("Tracking should never write events") }

    func events(in range: DateInterval) async throws -> [CalendarEvent] {
        #expect(access == .full)
        queries.append(range)
        return items.filter { $0.start <= range.end && $0.end >= range.start }
    }
}

@MainActor
struct MenuBarEventTests {
    private let store = MenuBarCalendar()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    // Start just before midnight to test the lead time across dates.
    private func date(_ minutes: Int) -> Date {
        let midnight = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        return midnight.addingTimeInterval(Double(minutes - 15) * 60)
    }

    private func event(_ title: String, in minutes: Int, source: Int = 0, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: title, calendar: store.sources[source], title: title,
                      start: date(minutes), end: date(minutes + (allDay ? 1440 : 30)),
                      isAllDay: allDay, location: nil, notes: nil, url: nil)
    }

    private func waitFor(_ condition: () -> Bool, at location: SourceLocation = #_sourceLocation) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(condition(), sourceLocation: location)
    }

    @Test func closedMenuAdvancesAtStartTimeAndRespectsTheLeadTime() async throws {
        store.items = [
            event("Later", in: 45), event("Ongoing", in: -10), event("Holiday", in: 15, allDay: true),
            event("Next", in: 20), event("Distant", in: 110)
        ]
        let model = AgendaModel(store: store, calendar: calendar, now: date(0))
        model.startTrackingNextEvent()
        try await waitFor { model.nextMenuBarEvent?.title == "Next" }
        model.tick(now: date(20), calendar: calendar)
        try await waitFor { model.nextMenuBarEvent?.title == "Later" }
        model.tick(now: date(45), calendar: calendar)
        #expect(model.nextMenuBarEvent == nil)
        model.tick(now: date(51), calendar: calendar)
        try await waitFor { model.nextMenuBarEvent?.title == "Distant" }
        #expect(store.queries.allSatisfy { $0.duration <= 3 * 86400 })
    }

    @Test(arguments: [24, 36])
    func longLeadIncludesTheExactBoundaryButNotOneMinuteEarlier(hours: Int) async throws {
        let workshop = event("Workshop", in: hours * 60)
        store.items = [workshop]
        let model = AgendaModel(store: store, calendar: calendar, now: date(0))
        model.menuBar.lead = hours == 24 ? .twentyFourHours : .thirtySixHours
        #expect(MenuBarPreferences.Lead.allCases.contains(model.menuBar.lead))
        #expect(model.menuBar.lead.label(.chinese) == "\(hours) 小时")
        #expect(model.menuBar.lead.label(.english) == "\(hours) hours")
        #expect(model.menuBar.leadTime == Double(hours) * 3600)
        model.startTrackingNextEvent()
        // Wait for the query before checking that an earlier clock hides the event.
        try await waitFor { model.nextMenuBarEvent == workshop }
        model.tick(now: date(-1), calendar: calendar)
        #expect(model.nextMenuBarEvent == nil)
        model.tick(now: date(0), calendar: calendar)
        #expect(model.nextMenuBarEvent == workshop)
    }

    @Test func thirtySixHoursCanReachTheDayAfterTomorrow() {
        var settings = MenuBarPreferences()
        settings.lead = .thirtySixHours
        settings.titleWidth = .hidden
        settings.timeStyle = .startTime
        // Thursday, December 31 at 23:45 to Saturday, January 2 at 11:45.
        func reminder(_ language: AppLanguage) -> MenuBarReminder {
            MenuBarReminder(title: "Workshop", start: date(36 * 60), now: date(0), calendar: calendar,
                            language: language, preferences: settings)
        }
        #expect(reminder(.english).text.hasPrefix("Sat"))
        #expect(reminder(.english).description.contains("Sat"))
        #expect(reminder(.chinese).text.hasPrefix("后天"))
        #expect(reminder(.chinese).description.contains("后天"))
        settings.timeStyle = .countdown
        #expect(reminder(.chinese).text == "36小时后")
        #expect(reminder(.english).text == "in 36h")
    }

    @Test func browsingAwayKeepsTrackingVisibleCalendars() async throws {
        store.items = [event("Talk", in: 5, source: 1), event("Call", in: 10)]
        let model = AgendaModel(store: store, calendar: calendar, now: date(0))
        model.startTrackingNextEvent()
        model.show(now: model.now, calendar: calendar)
        defer { model.hide() }
        try await waitFor { !model.isLoading && model.nextMenuBarEvent?.title == "Talk" }
        model.changeMonth(12)
        try await waitFor { !model.isLoading }
        #expect(model.nextMenuBarEvent?.title == "Talk")
        model.toggle(store.sources[1])
        try await waitFor { model.nextMenuBarEvent?.title == "Call" }
        model.setAllVisible(false)
        #expect(model.nextMenuBarEvent == nil)
        model.setAllVisible(true)
        try await waitFor { model.nextMenuBarEvent?.title == "Talk" }
    }

    @Test func externalChangesRefreshTheClosedMenu() async throws {
        store.items = [event("Original", in: 5)]
        let model = AgendaModel(store: store, calendar: calendar, now: date(0))
        model.startTrackingNextEvent()
        model.show(now: model.now, calendar: calendar)
        try await waitFor { !model.isLoading && model.nextMenuBarEvent?.title == "Original" }
        model.hide()
        store.items = [event("Changed", in: 7)]
        store.changed?()
        try await waitFor { model.nextMenuBarEvent?.title == "Changed" }
        let query = try #require(store.queries.last)
        #expect(query.duration <= 3 * 86400)
    }

    @Test func noAccessOrDisabledRemindersHideTheEvent() async throws {
        store.items = [event("Call", in: 5)]
        store.access = .unknown
        let model = AgendaModel(store: store, calendar: calendar, now: date(0))
        model.startTrackingNextEvent()
        #expect(model.nextMenuBarEvent == nil && store.queries.isEmpty)
        store.access = .full
        model.tick(now: model.now, calendar: calendar)
        try await waitFor { model.nextMenuBarEvent?.title == "Call" }
        model.menuBar.enabled = false
        #expect(model.nextMenuBarEvent == nil)
        model.menuBar.enabled = true
        try await waitFor { model.nextMenuBarEvent?.title == "Call" }
        store.access = .denied
        model.tick(now: model.now, calendar: calendar)
        #expect(model.nextMenuBarEvent == nil)
    }

    @Test func menuBarChoicesPersistAndTakeEffectImmediately() async throws {
        let suite = "EventsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        store.items = [event("Workshop", in: 30)]
        let model = AgendaModel(store: store, calendar: calendar, now: date(0), preferences: preferences)
        model.startTrackingNextEvent()
        try await waitFor { model.nextMenuBarEvent != nil }
        model.menuBar.lead = .quarterHour
        #expect(model.nextMenuBarEvent == nil)
        model.tick(now: date(15), calendar: calendar)
        #expect(model.nextMenuBarEvent?.title == "Workshop")
        model.menuBar.titleWidth = .hidden
        model.menuBar.timeStyle = .startTime
        model.menuBar.enabled = false
        let restored = AgendaModel(store: store, preferences: preferences)
        #expect(restored.menuBar == model.menuBar)
    }

    @Test func longTitlesAreClippedAndHiddenTitlesStayOutOfDescriptions() {
        let title = "客户讨论会\n" + String(repeating: "👩🏽‍💻", count: 30)
        var settings = MenuBarPreferences()
        settings.titleWidth = .short
        func reminder(_ language: AppLanguage) -> MenuBarReminder {
            MenuBarReminder(title: title, start: date(70), now: date(0), calendar: calendar,
                            language: language, preferences: settings)
        }
        #expect(reminder(.english).text.hasSuffix("… · in 1h 10m"))
        #expect(!reminder(.english).text.contains("\n"))
        #expect(reminder(.chinese).description.contains("明天"))
        settings.titleWidth = .hidden
        #expect(reminder(.chinese).text == "1小时10分钟后")
        #expect(!reminder(.chinese).description.contains("客户"))
        settings.timeStyle = .startTime
        #expect(reminder(.english).text.hasPrefix("Tomorrow "))
    }
}
