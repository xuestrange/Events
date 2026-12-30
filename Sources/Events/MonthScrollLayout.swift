import Foundation

/// A bounded strip of weeks. The current month fits the available space using
/// the same per-week budgeting as a single page. Its neighbours supply the
/// scroll buffer, excluding any week already shown on the current page.
struct MonthScrollLayout {
    struct Row: Identifiable {
        let days: [MonthLayout.Day]
        let top: CGFloat
        let height: CGFloat
        var id: Date { days[0].id }
        var middle: Date { days[3].id }
    }

    let month: Date
    let rows: [Row]
    let height: CGFloat
    let initialOffset: CGFloat

    init(month date: Date, calendar: Calendar, available: CGFloat, events: (Date) -> [CalendarEvent]) {
        let month = calendar.dateInterval(of: .month, for: date)?.start ?? date
        self.month = month
        let math = CalendarMath(calendar: calendar)
        func page(_ date: Date) -> MonthLayout {
            MonthLayout(grid: math.monthGrid(containing: date), month: date, calendar: calendar, events: events)
        }
        let current = page(month)
        let focus = calendar.startOfDay(for: date)
        var rows: [Row] = []
        var y: CGFloat = 0
        var offset: CGFloat = 0
        for delta in -1...1 {
            guard let adjacent = calendar.date(byAdding: .month, value: delta, to: month),
                  Self.isSupported(adjacent, calendar: calendar) else { continue }
            let layout = delta == 0 ? current : page(adjacent)
            if delta == 0 { offset = y }
            for (days, height) in zip(layout.weeks, layout.heights(available: available)) {
                guard days.count == 7 else { continue }
                if delta < 0, days.first?.id == current.weeks.first?.first?.id { continue }
                if delta > 0, days.first?.id == current.weeks.last?.first?.id { continue }
                // A six-week month can exceed the height of a small display.
                // Keep the focused week visible without shifting a month that fits.
                if delta == 0, days.contains(where: { $0.id == focus }) {
                    offset = max(offset, min(y, y + height - available))
                }
                rows.append(Row(days: days, top: y, height: height))
                y += height
            }
        }
        self.rows = rows
        height = y
        initialOffset = offset
    }

    static func isSupported(_ date: Date, calendar: Calendar) -> Bool {
        calendar.component(.era, from: date) == 1 && (1...9999).contains(calendar.component(.year, from: date))
    }

    static func jump(year: Int, month: Int, from date: Date, calendar: Calendar) -> Date? {
        guard (1...9999).contains(year), (1...12).contains(month) else { return nil }
        let delta = (year - calendar.component(.year, from: date)) * 12
            + month - calendar.component(.month, from: date)
        return calendar.date(byAdding: .month, value: delta, to: date)
    }

    func row(at y: CGFloat) -> Row? {
        rows.last { $0.top <= y }
    }

    /// When refreshing event heights or recycling the scroll buffer, keep the
    /// same part of the same week under the viewport's centre.
    func offset(preserving y: CGFloat, from old: Self, viewport: CGFloat) -> CGFloat {
        if month == old.month, abs(y - old.initialOffset) < 1 { return initialOffset }
        let center = y + viewport / 2
        guard let before = old.row(at: center), let after = rows.first(where: { $0.id == before.id })
        else { return initialOffset }
        let fraction = (center - before.top) / before.height
        return max(0, min(height - viewport, after.top + fraction * after.height - viewport / 2))
    }
}
