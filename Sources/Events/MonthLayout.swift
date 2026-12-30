import Foundation

/// Rows share one height across their seven dates. Give the busiest weeks first
/// use of the room left after reserving a full event preview for every week.
struct MonthLayout {
    static let minimumRow: CGFloat = 88
    static let header: CGFloat = 32
    static let spacing: CGFloat = 3
    static let extraTitleLine: CGFloat = 16

    static func cardHeight(_ event: CalendarEvent) -> CGFloat {
        // An all-day ribbon puts its label alongside the title. Timed cards
        // reserve a separate line for the range. Either can include a location.
        let base: CGFloat = event.isAllDay ? 23 : 36
        return base + (event.shortLocation == nil ? 0 : 14)
    }

    struct Day: Identifiable, Equatable {
        let id: Date
        let events: [CalendarEvent]

        var preferredHeight: CGFloat {
            events.prefix(4).reduce(MonthLayout.header) {
                $0 + MonthLayout.cardHeight($1) + MonthLayout.spacing
            }
        }

        func visibleCount(height: CGFloat) -> Int {
            var used = MonthLayout.header
            for (index, event) in events.enumerated() {
                used += MonthLayout.cardHeight(event) + MonthLayout.spacing
                if used > height { return index }
            }
            return events.count
        }
    }

    let weeks: [[Day]]

    init(grid: [Date], month: Date, calendar: Calendar, events: (Date) -> [CalendarEvent]) {
        // Exclude any complete trailing week belonging to the following month.
        let last = grid.lastIndex { calendar.isDate($0, equalTo: month, toGranularity: .month) }
        let count = last.map { $0 / 7 + 1 } ?? 0
        weeks = (0..<count).map { row in
            grid.dropFirst(row * 7).prefix(7).map { Day(id: $0, events: events($0)) }
        }
    }

    func heights(available: CGFloat) -> [CGFloat] {
        guard !weeks.isEmpty else { return [] }
        let count = CGFloat(weeks.count)
        let total = max(available, count * Self.minimumRow)
        let base = max(Self.minimumRow, floor(total / count * 0.72))
        let extra = total - base * count
        let needs = weeks.map { week in
            max(0, (week.map(\.preferredHeight).max() ?? 0) - base)
        }
        let demand = needs.reduce(0, +)
        let fraction = demand > 0 ? min(1, extra / demand) : 0
        let equal = max(0, extra - demand) / count
        return needs.map { base + $0 * fraction + equal }
    }
}

extension CalendarColor {
    /// Pick whichever of white and black has the higher contrast on this sRGB fill.
    var prefersWhiteText: Bool {
        func linear(_ component: Double) -> Double {
            let value = min(1, max(0, component))
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        return 1.05 / (luminance + 0.05) > (luminance + 0.05) / 0.05
    }
}

extension CalendarEvent {
    var shortLocation: String? {
        guard let location else { return nil }
        let text = location.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    func previewTime(on day: Date, calendar: Calendar, language: AppLanguage) -> String {
        if isAllDay { return language("All day", "全天") }
        let format = Date.FormatStyle(date: .omitted, time: .shortened, locale: language.locale,
                                      calendar: calendar, timeZone: calendar.timeZone)
        let from = start.formatted(format)
        let to = end.formatted(format)
        guard end > start, let range = calendar.dateInterval(of: .day, for: day) else { return from }
        if start < range.start && end >= range.end { return language("Continues", "跨日持续") }
        if start < range.start { return language("Until \(to)", "至 \(to)") }
        if end > range.end { return language("From \(from)", "从 \(from) 开始") }
        return "\(from)–\(to)"
    }
}
