import Foundation
import Testing
@testable import Events

/// Simulates one record in the shared Calendar database, including changes
/// initiated outside the app. No EventKit access is needed.
@MainActor
private final class NotifyingCalendar: CalendarClient {
    private let source = CalendarSource(
        id: "home", title: "Home", account: "Test",
        color: CalendarColor(red: 1, green: 0, blue: 0), writable: true
    )
    private var changed: (@MainActor () -> Void)?
    private(set) var record: CalendarEvent?
    private(set) var reads = 0
    private(set) var writes = 0
    var access: CalendarAccess = .full
    var defaultCalendarID: String? { source.id }

    func requestAccess() async throws {}
    func observeChanges(_ onChange: @escaping @MainActor () -> Void) { changed = onChange }
    func calendars() -> [CalendarSource] { [source] }

    func events(in range: DateInterval) async throws -> [CalendarEvent] {
        reads += 1
        guard let record, range.contains(record.start) else { return [] }
        return [record]
    }

    func save(_ draft: EventDraft) throws {
        writes += 1
        change(title: draft.title, start: draft.start, end: draft.end)
    }

    func change(title: String?, start: Date, end: Date) {
        record = title.map {
            CalendarEvent(id: "event", calendar: source, title: $0, start: start, end: end,
                          isAllDay: false, location: nil, notes: nil, url: nil)
        }
        changed?()
    }
}

@MainActor
struct CalendarSyncTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let store = NotifyingCalendar()

    private func waitFor(_ condition: () -> Bool, at location: SourceLocation = #_sourceLocation) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(condition(), sourceLocation: location)
    }

    @Test func externalChangesRefreshDetailsAndRemoveDeletedRecords() async throws {
        let model = AgendaModel(store: store, calendar: calendar, now: now)
        model.show(now: now, calendar: calendar)
        defer { model.hide() }
        try await waitFor { !model.isLoading }
        let end = now.addingTimeInterval(1800)
        for title in ["First", "Second", "Third"] {
            store.change(title: title, start: now, end: end)
        }
        try await waitFor { model.events(on: model.today).first?.title == "Third" }
        #expect(store.reads == 2)
        model.detail = store.record
        store.change(title: "Renamed", start: now, end: end)
        try await waitFor { model.detail?.title == "Renamed" }
        store.change(title: nil, start: now, end: end)
        try await waitFor { model.detail == nil && model.events(on: model.today).isEmpty }
        #expect(store.writes == 0)
    }

    @Test func saveNotificationCannotDuplicateAnEventAndReopeningFetchesChanges() async throws {
        let model = AgendaModel(store: store, calendar: calendar, now: now)
        model.show(now: now, calendar: calendar)
        defer { model.hide() }
        try await waitFor { !model.isLoading }
        model.newEvent(on: model.today)
        model.draft?.title = "New"
        model.save()
        try await waitFor { !model.isLoading && model.events(on: model.selection).count == 1 }
        let saved = try #require(store.record)
        #expect(saved.title == "New")
        let immediateReads = store.reads
        store.change(title: saved.title, start: saved.start, end: saved.end)
        try await waitFor { store.reads > immediateReads && !model.isLoading }
        #expect(model.events(on: model.selection) == [saved])
        model.hide()
        let reads = store.reads
        store.change(title: "Changed elsewhere", start: now, end: now.addingTimeInterval(1800))
        try await Task.sleep(for: .milliseconds(300))
        #expect(store.reads == reads)
        model.show(now: now, calendar: calendar)
        try await waitFor { !model.isLoading }
        #expect(model.events(on: model.today).map(\.title) == ["Changed elsewhere"])
        #expect(store.writes == 1)
    }
}
