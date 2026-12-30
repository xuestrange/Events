import Foundation

/// A local day laid out by elapsed time, including both copies of a repeated hour.
struct TimeScale {
    let interval: DateInterval
    private static let step: TimeInterval = 15 * 60

    init(day: Date, calendar: Calendar) {
        interval = calendar.dateInterval(of: .day, for: day)
            ?? DateInterval(start: calendar.startOfDay(for: day), duration: 24 * 60 * 60)
    }

    func fraction(for date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(interval.start) / interval.duration))
    }

    private func snap(_ fraction: Double) -> TimeInterval {
        let seconds = min(1, max(0, fraction)) * interval.duration
        return min(interval.duration, (seconds / Self.step).rounded() * Self.step)
    }

    func selection(from: Double, to: Double) -> DateInterval {
        let length = interval.duration
        let a = snap(from)
        let b = snap(to)
        // At the right edge, a single slot must end at the next day's start.
        let start = min(min(a, b), max(0, length - Self.step))
        let end = min(length, max(max(a, b), start + Self.step))
        return DateInterval(start: interval.start.addingTimeInterval(start),
                            end: interval.start.addingTimeInterval(end))
    }

    /// Use the initial mouse position to pick a handle, even when a short
    /// event puts both handles within reach. Keep the other time exact.
    func barSelection(from startX: CGFloat, to endX: CGFloat, width: CGFloat,
                      editing: DateInterval?) -> DateInterval {
        guard width > 0 else { return editing ?? selection(from: 0, to: 0) }
        if let editing, editing.start >= interval.start, editing.end <= interval.end,
           editing.duration > 0 {
            let left = abs(startX - fraction(for: editing.start) * width)
            let right = abs(startX - fraction(for: editing.end) * width)
            if min(left, right) <= 6 {
                let position = snap(endX / width)
                let step = Self.step
                if left <= right {
                    let end = editing.end.timeIntervalSince(interval.start)
                    let latest = max(0, floor(end / step) - 1) * step
                    let start = interval.start.addingTimeInterval(min(position, latest))
                    return DateInterval(start: start, end: editing.end)
                }
                let start = editing.start.timeIntervalSince(interval.start)
                let earliest = min(interval.duration, (ceil(start / step) + 1) * step)
                let end = interval.start.addingTimeInterval(max(position, earliest))
                return DateInterval(start: editing.start, end: end)
            }
        }
        return selection(from: startX / width, to: endX / width)
    }
}
