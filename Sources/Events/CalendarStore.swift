import AppKit
import EventKit

enum CalendarAccess: Equatable, Sendable {
    case unknown, denied, restricted, writeOnly, full

    fileprivate static var current: Self {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .unknown
        case .denied: .denied
        case .restricted: .restricted
        case .writeOnly: .writeOnly
        case .fullAccess: .full
        @unknown default: .restricted
        }
    }
}

enum CalendarStoreError: LocalizedError {
    case accessRequired, invalidDraft, calendarUnavailable

    var errorDescription: String? { message(.english) }

    func message(_ language: AppLanguage) -> String {
        switch self {
        case .accessRequired:
            language("Full Calendar access is required to view and add events.", "需要日历的完全访问权限才能查看和添加日程。")
        case .invalidDraft:
            language("Enter a title and choose an end time after the start.", "请输入标题，并将结束时间设在开始时间之后。")
        case .calendarUnavailable:
            language("You can no longer add events to that calendar. Choose another one.", "无法向此日历添加日程，请选择其他日历。")
        }
    }
}

@MainActor
protocol CalendarClient: AnyObject {
    var access: CalendarAccess { get }
    var defaultCalendarID: String? { get }
    func requestAccess() async throws
    func observeChanges(_ onChange: @escaping @MainActor () -> Void)
    func calendars() -> [CalendarSource]
    func events(in range: DateInterval) async throws -> [CalendarEvent]
    func save(_ draft: EventDraft) throws
}

@MainActor
final class CalendarStore: CalendarClient {
    private let store = EKEventStore()
    private var reader: EventReader?
    private var lastAccess = CalendarAccess.current
    private var observer: (any NSObjectProtocol)?

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    var access: CalendarAccess {
        let current = CalendarAccess.current
        if current != lastAccess {
            lastAccess = current
            // Discard objects from the previous grant, including a store that
            // was previously limited to write-only access.
            reader = nil
            store.reset()
        }
        return current
    }

    func requestAccess() async throws {
        guard access == .unknown || access == .writeOnly else { return }
        _ = try await store.requestFullAccessToEvents()
    }

    func observeChanges(_ onChange: @escaping @MainActor () -> Void) {
        let center = NotificationCenter.default
        if let observer { center.removeObserver(observer) }
        // The long-lived writer receives external as well as local changes.
        // Observing just this store prevents the reader from triggering itself.
        observer = center.addObserver(forName: .EKEventStoreChanged, object: store, queue: nil) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.reader = nil
                onChange()
            }
        }
    }

    func calendars() -> [CalendarSource] {
        guard access == .full else { return [] }
        return store.calendars(for: .event).map(calendarSource).sorted { lhs, rhs in
            if lhs.account != rhs.account {
                return lhs.account.localizedStandardCompare(rhs.account) == .orderedAscending
            }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    var defaultCalendarID: String? {
        guard access == .full, let calendar = store.defaultCalendarForNewEvents,
              isWritable(calendar) else { return nil }
        return calendar.calendarIdentifier
    }

    func events(in range: DateInterval) async throws -> [CalendarEvent] {
        try Task.checkCancellation()
        guard access == .full else { throw CalendarStoreError.accessRequired }
        let reader = self.reader ?? EventReader()
        self.reader = reader
        let events = try await reader.events(in: range)
        try Task.checkCancellation()
        guard access == .full else { throw CalendarStoreError.accessRequired }
        return events
    }

    func save(_ draft: EventDraft) throws {
        guard access == .full else { throw CalendarStoreError.accessRequired }
        guard draft.isValid else { throw CalendarStoreError.invalidDraft }
        // Recheck the destination in case an account changed while the editor was open.
        guard let calendar = store.calendar(withIdentifier: draft.calendarID), isWritable(calendar) else {
            throw CalendarStoreError.calendarUnavailable
        }

        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        event.isAllDay = draft.isAllDay
        event.startDate = draft.start
        event.endDate = draft.end
        if !draft.location.isEmpty { event.location = draft.location }
        if !draft.notes.isEmpty { event.notes = draft.notes }
        do {
            try store.save(event, span: .thisEvent, commit: true)
            // The immediate post-save fetch can precede EventKit's notification.
            reader = nil
        } catch {
            // Never carry a failed insertion into a later commit. The editor
            // retains a value draft, so the user can retry without data loss.
            store.reset()
            throw error
        }
    }
}

// An EventKit query is synchronous. Keep its store and all fetched objects on this
// actor, returning only value snapshots to the main actor.
private actor EventReader {
    private lazy var store = EKEventStore()

    func events(in range: DateInterval) throws -> [CalendarEvent] {
        try Task.checkCancellation()
        guard CalendarAccess.current == .full else { throw CalendarStoreError.accessRequired }
        guard range.duration > 0 else { return [] }
        let predicate = store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil)
        var sources: [String: CalendarSource] = [:]
        var events: [CalendarEvent] = []
        var seen: Set<String> = []
        for event in store.events(matching: predicate) {
            try Task.checkCancellation()
            guard event.status != .canceled,
                  event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true,
                  let calendar = event.calendar, let start = event.startDate, let end = event.endDate
            else { continue }

            let key = calendar.calendarIdentifier
            let source = sources[key, default: calendarSource(calendar)]
            sources[key] = source
            // A moved occurrence retains its original occurrenceDate.
            let occurrence = event.occurrenceDate ?? start
            let id = "\(key)/\(event.calendarItemIdentifier)/\(occurrence.timeIntervalSinceReferenceDate)"
            guard seen.insert(id).inserted else { continue }
            let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            events.append(CalendarEvent(
                id: id, calendar: source, title: title,
                start: start, end: end, isAllDay: event.isAllDay,
                location: event.location, notes: event.notes, url: event.url
            ))
        }
        return events
    }
}

private func isWritable(_ calendar: EKCalendar) -> Bool {
    calendar.allowsContentModifications && !calendar.isSubscribed && calendar.allowedEntityTypes.contains(.event)
}

private func calendarSource(_ calendar: EKCalendar) -> CalendarSource {
    let color = calendar.color?.usingColorSpace(.sRGB)
        ?? NSColor(srgbRed: 0.25, green: 0.5, blue: 0.95, alpha: 1)
    return CalendarSource(
        id: calendar.calendarIdentifier,
        title: calendar.title,
        account: calendar.source?.title ?? "",
        color: CalendarColor(
            red: color.redComponent,
            green: color.greenComponent,
            blue: color.blueComponent
        ),
        writable: isWritable(calendar)
    )
}
