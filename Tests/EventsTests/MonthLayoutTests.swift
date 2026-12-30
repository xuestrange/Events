import Foundation
import Testing
@testable import Events

struct MonthLayoutTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    private func layout(_ month: Int, items: [Date: [CalendarEvent]] = [:]) -> MonthLayout {
        let selection = date(month, 15)
        let grid = CalendarMath(calendar: calendar).monthGrid(containing: selection)
        return MonthLayout(grid: grid, month: selection, calendar: calendar) { items[$0] ?? [] }
    }

    private func event(_ start: Date, _ end: Date, allDay: Bool = false, location: String? = nil) -> CalendarEvent {
        let source = CalendarSource(id: "work", title: "Work", account: "Test",
                                    color: CalendarColor(red: 0, green: 0.5, blue: 1), writable: true)
        return CalendarEvent(id: "\(start)", calendar: source, title: "Meeting",
                             start: start, end: end, isAllDay: allDay,
                             location: location, notes: nil, url: nil)
    }

    private func events(_ count: Int, on day: Date, location: String? = nil) -> [CalendarEvent] {
        return (0..<count).map { index in
            let start = day.addingTimeInterval(TimeInterval(9 + index) * 3600)
            return event(start, start.addingTimeInterval(3600), location: location)
        }
    }

    @Test func onlyWeeksContainingTheSelectedMonthAreShown() {
        let april = layout(4)
        #expect(april.weeks.count == 5)
        #expect(april.weeks.allSatisfy { $0.count == 7 })
        #expect(april.weeks.first?.first?.id == date(3, 30))
        #expect(april.weeks.last?.last?.id == date(5, 3))

        // March actually needs all six weeks with Monday as the first weekday.
        let march = layout(3)
        #expect(march.weeks.count == 6)
        #expect(march.weeks.last?.last?.id == date(4, 5))
    }

    @Test func busiestWeeksGetMoreRoomWithinTheAvailableHeight() throws {
        let busy = date(4, 6)
        let lighter = date(4, 13)
        let april = layout(4, items: [
            busy: events(6, on: busy, location: "Office"),
            lighter: events(3, on: lighter),
        ])
        let heights = april.heights(available: 590)
        try #require(heights.count == 5)
        #expect(abs(heights.reduce(0, +) - 590) < 0.001)
        #expect(heights[1] > heights[2])
        #expect(heights[2] > heights[0])
        #expect(heights[0] == heights[3])
        #expect(heights.allSatisfy { $0 >= MonthLayout.minimumRow })

        let short = april.heights(available: 300)
        #expect(short == Array(repeating: MonthLayout.minimumRow, count: 5))
        let day = try #require(april.weeks[1].first)
        #expect(day.visibleCount(height: MonthLayout.minimumRow) == 1)
        #expect(day.events.count == 6)
    }

    @Test func overflowCountsOnlyCompleteCardsIncludingTheirLocations() {
        let day = date(4, 6)
        let items = events(3, on: day, location: "Office")
        let cell = MonthLayout.Day(id: day, events: items)
        let card = MonthLayout.cardHeight(items[0]) + MonthLayout.spacing
        let twoCards = MonthLayout.header + 2 * card
        #expect(cell.visibleCount(height: twoCards - 1) == 1)
        #expect(cell.visibleCount(height: twoCards) == 2)
        #expect(cell.visibleCount(height: cell.preferredHeight) == 3)
        let blank = events(1, on: day, location: "  \n")[0]
        #expect(MonthLayout.cardHeight(blank) < MonthLayout.cardHeight(items[0]))
    }

    @Test func compactAllDayRibbonsLeaveSpaceForTimedEvents() {
        let day = date(4, 6)
        let allDay = event(day, date(4, 7), allDay: true)
        let withLocation = event(day, date(4, 7), allDay: true, location: "Office")
        let timed = events(1, on: day)[0]
        #expect(MonthLayout.cardHeight(allDay) < MonthLayout.cardHeight(timed))
        #expect(MonthLayout.cardHeight(allDay) < MonthLayout.cardHeight(withLocation))
        let cell = MonthLayout.Day(id: day, events: [allDay, timed, withLocation])
        let mixed = MonthLayout.header + 2 * MonthLayout.spacing
            + MonthLayout.cardHeight(allDay) + MonthLayout.cardHeight(timed)
        #expect(cell.visibleCount(height: mixed - 1) == 1)
        #expect(cell.visibleCount(height: mixed) == 2)
        #expect(cell.visibleCount(height: cell.preferredHeight) == 3)
    }

    @Test func ribbonContrastFollowsCalendarColor() {
        #expect(CalendarColor(red: 0.08, green: 0.07, blue: 0.83).prefersWhiteText)
        #expect(!CalendarColor(red: 1, green: 0.85, blue: 0.1).prefersWhiteText)
        #expect(!CalendarColor(red: 0, green: 0.8, blue: 0).prefersWhiteText)
    }

    @Test func localizedPreviewsDistinguishAllDayFromTimedContinuations() {
        let day = date(4, 6)
        let holiday = event(day, date(4, 7), allDay: true)
        #expect(holiday.previewTime(on: day, calendar: calendar, language: .english) == "All day")
        #expect(holiday.previewTime(on: day, calendar: calendar, language: .chinese) == "全天")

        let long = event(day.addingTimeInterval(-3600), date(4, 7).addingTimeInterval(3600))
        #expect(long.previewTime(on: day, calendar: calendar, language: .english) == "Continues")
        #expect(long.previewTime(on: day, calendar: calendar, language: .chinese) != "全天")
        #expect(long.previewTime(on: date(4, 5), calendar: calendar, language: .english).hasPrefix("From "))
        #expect(long.previewTime(on: date(4, 7), calendar: calendar, language: .chinese).hasPrefix("至 "))
        #expect(events(1, on: day)[0].previewTime(on: day, calendar: calendar, language: .chinese).contains("–"))
    }
}
