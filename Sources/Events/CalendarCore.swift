import Foundation

struct CalendarColor: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
}

struct CalendarSource: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let account: String
    let color: CalendarColor
    let writable: Bool
}

struct CalendarEvent: Identifiable, Hashable, Sendable {
    let id: String
    let calendar: CalendarSource
    var title: String
    let start: Date
    /// Exclusive for both timed and all-day events.
    let end: Date
    let isAllDay: Bool
    let location: String?
    let notes: String?
    let url: URL?
}

struct EventDraft: Hashable, Sendable {
    var title: String
    var start: Date
    /// All-day events end at the start of the first unselected day.
    var end: Date
    var isAllDay: Bool
    var calendarID: String
    var location: String
    var notes: String

    var isValid: Bool {
        end > start
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !calendarID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func suggested(on day: Date, now: Date, calendarID: String, calendar: Calendar) -> Self {
        let start: Date
        if calendar.isDate(day, inSameDayAs: now), let hour = calendar.dateInterval(of: .hour, for: now) {
            let halfHour = hour.start.addingTimeInterval(30 * 60)
            start = now < halfHour ? halfHour : hour.end
        } else {
            start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? calendar.startOfDay(for: day)
        }
        return Self(
            title: "", start: start, end: start.addingTimeInterval(60 * 60),
            isAllDay: false, calendarID: calendarID, location: "", notes: ""
        )
    }
}

struct CalendarMath: Hashable, Sendable {
    let calendar: Calendar

    func monthGrid(containing date: Date) -> [Date] {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
        let offset = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        guard let first = calendar.date(byAdding: .day, value: -offset, to: month.start) else { return [] }
        return days(starting: first, count: 42)
    }

    func days(starting date: Date, count: Int) -> [Date] {
        var days: [Date] = []
        var current = date
        // Day boundaries can be 23 or 25 hours apart, or occasionally skip midnight.
        while days.count < count, let day = calendar.dateInterval(of: .day, for: current) {
            days.append(day.start)
            current = day.end
        }
        return days
    }

    func grouped(_ events: [CalendarEvent], in days: [Date]) -> [Date: [CalendarEvent]] {
        let intervals = Set(days.compactMap { calendar.dateInterval(of: .day, for: $0) })
        return grouped(events, by: intervals.sorted())
    }

    @concurrent
    func grouped(_ events: [CalendarEvent], in range: DateInterval,
                 untitled: String) async throws -> [Date: [CalendarEvent]] {
        try Task.checkCancellation()
        guard !events.isEmpty, range.start < range.end else { return [:] }
        var intervals: [DateInterval] = []
        var current = range.start
        while current < range.end, let day = calendar.dateInterval(of: .day, for: current) {
            intervals.append(day)
            current = day.end
        }
        var items = events
        for index in items.indices where items[index].title.isEmpty {
            items[index].title = untitled
        }
        try Task.checkCancellation()
        return grouped(items, by: intervals)
    }

    private func grouped(_ events: [CalendarEvent], by days: [DateInterval]) -> [Date: [CalendarEvent]] {
        var result: [Date: [CalendarEvent]] = [:]
        // Each pass visits events in start order, so a day that has ended
        // cannot contain any later event. Only walk extra days for overlaps.
        for allDay in [true, false] {
            let sorted = events.filter { $0.isAllDay == allDay }.sorted { lhs, rhs in
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                if lhs.end != rhs.end { return lhs.end < rhs.end }
                if lhs.title != rhs.title { return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending }
                return lhs.id < rhs.id
            }
            var first = 0
            for event in sorted {
                while first < days.count && days[first].end <= event.start { first += 1 }
                guard first < days.count else { break }
                for day in days[first...] {
                    // Keep zero-duration reminders on their start day. Midnight ends are exclusive.
                    guard event.start >= day.start || event.end > day.start else { break }
                    result[day.start, default: []].append(event)
                }
            }
        }
        return result
    }
}

/// Horizontal time is elapsed time in the local day. This includes both
/// occurrences of a repeated hour and leaves no gap for a skipped hour.
struct DaySchedule {
    struct Segment: Identifiable {
        let event: CalendarEvent
        let start: Double
        let end: Double
        let lane: Int
        var id: String { event.id }
    }

    let segments: [Segment]
    let laneCount: Int

    // Input is in the same all-day-first, chronological order as the agenda.
    init(events: [CalendarEvent], interval: DateInterval) {
        var ends: [Date] = []
        var segments = [Segment]()
        for event in events {
            let start = max(event.start, interval.start)
            let end = min(event.end, interval.end)
            guard start < interval.end, end >= start,
                  end > interval.start || event.start == interval.start else { continue }
            let lane = ends.firstIndex(where: { $0 <= start }) ?? ends.count
            if lane == ends.count { ends.append(end) } else { ends[lane] = end }
            segments.append(Segment(event: event,
                                    start: start.timeIntervalSince(interval.start) / interval.duration,
                                    end: end.timeIntervalSince(interval.start) / interval.duration,
                                    lane: lane))
        }
        self.segments = segments
        laneCount = ends.count
    }
}
