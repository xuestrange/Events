import Foundation
import Testing
@testable import Events

struct MonthScrollTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()
    private let viewport: CGFloat = 620

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func strip(containing month: Date) -> MonthScrollLayout {
        MonthScrollLayout(month: month, calendar: calendar, available: viewport) { _ in [] }
    }

    @Test func initialViewportMatchesTheMonthAndSharedWeeksAppearOnlyOnce() throws {
        for month in [date(2026, 3, 8), date(2026, 4, 19), date(2026, 12, 31), date(2027, 2, 1)] {
            let layout = strip(containing: month)
            let math = CalendarMath(calendar: calendar)
            let expected = MonthLayout(grid: math.monthGrid(containing: month), month: month,
                                       calendar: calendar) { _ in [] }
            let dates = layout.rows.flatMap { $0.days.map(\.id) }
            let first = try #require(dates.first)
            #expect(dates == math.days(starting: first, count: dates.count))
            #expect(Set(dates).count == dates.count)
            #expect(layout.rows.allSatisfy { calendar.component(.weekday, from: $0.id) == 2 })
            let start = layout.initialOffset
            let end = start + viewport
            let visible = layout.rows.filter { $0.top >= start && $0.top < end - 0.01 }
            #expect(visible.flatMap { $0.days.map(\.id) } == expected.weeks.flatMap { $0.map(\.id) })
            #expect(abs(visible.map(\.height).reduce(0, +) - viewport) < 0.01)
        }
    }

    @Test func shortViewportRevealsTheLastWeekOfASixWeekMonth() throws {
        let today = date(2026, 3, 31)
        let height: CGFloat = 445
        let layout = MonthScrollLayout(month: today, calendar: calendar, available: height) { _ in [] }
        let week = try #require(layout.rows.first { $0.days.contains { $0.id == today } })
        #expect(week.top >= layout.initialOffset)
        #expect(week.top + week.height <= layout.initialOffset + height)
    }

    @Test func recenteringAcrossNewYearPreservesTheVisibleWeekAndItsFraction() throws {
        let december = strip(containing: date(2026, 12, 1))
        let january = strip(containing: date(2027, 1, 1))
        let week = try #require(december.rows.first { $0.id == date(2027, 1, 4) })
        let y = week.top + 0.3 * week.height - viewport / 2
        let newY = january.offset(preserving: y, from: december, viewport: viewport)
        let after = try #require(january.row(at: newY + viewport / 2))
        #expect(after.id == week.id)
        #expect(abs((newY + viewport / 2 - after.top) / after.height - 0.3) < 0.001)
        let back = december.offset(preserving: newY, from: january, viewport: viewport)
        #expect(abs(back - y) < 0.001)
    }

    @Test func monthJumpClampsLeapDaysAndRejectsUnsupportedYears() {
        let leap = date(2024, 2, 29)
        func target(_ year: Int, _ month: Int) -> Date? {
            MonthScrollLayout.jump(year: year, month: month, from: leap, calendar: calendar)
        }
        #expect(target(2025, 2) == date(2025, 2, 28))
        #expect(target(1, 1) == date(1, 1, 29))
        #expect(target(9999, 12) == date(9999, 12, 29))
        #expect(target(0, 12) == nil)
        #expect(target(10000, 1) == nil)
        #expect(target(2026, 13) == nil)
    }
}
