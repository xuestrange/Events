import Foundation
import Testing
@testable import Events

struct CalendarCoreTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private var math: CalendarMath { CalendarMath(calendar: calendar) }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour, minute: minute))!
    }

    private func event(_ id: String, _ start: Date, _ end: Date, allDay: Bool = false) -> CalendarEvent {
        let source = CalendarSource(
            id: "feed", title: "Feed", account: "Test",
            color: CalendarColor(red: 0, green: 0, blue: 1), writable: false
        )
        return CalendarEvent(
            id: id, calendar: source, title: id, start: start, end: end, isAllDay: allDay,
            location: nil, notes: nil, url: nil
        )
    }

    @Test func gridHonorsFirstWeekdayAndLeapDay() {
        let grid = math.monthGrid(containing: date(2, 16, 13))
        #expect(grid.count == 42)
        #expect(grid.first == date(1, 29))
        #expect(grid.contains(date(2, 29)))
        #expect(grid.last == date(3, 10))
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        #expect(CalendarMath(calendar: sundayFirst).monthGrid(containing: date(2, 1)).first == date(1, 28))
        #expect(math.monthGrid(containing: date(1, 15)).first == date(1, 1))
    }

    @Test func consecutiveDaysFollowLocalTimeAcrossDST() {
        #expect(math.days(starting: date(3, 9, 23), count: 3) == [date(3, 9), date(3, 10), date(3, 11)])
        #expect(math.days(starting: date(11, 2), count: 3) == [date(11, 2), date(11, 3), date(11, 4)])
        #expect(math.days(starting: date(1, 1), count: 0).isEmpty)
    }

    @Test func eventsSpanExactlyTheDaysTheyTouch() {
        let events = [
            event("point", date(3, 10), date(3, 10)),
            event("earlier", date(3, 9, 7), date(3, 9, 9)),
            event("overnight", date(3, 9, 23), date(3, 10, 4)),
            event("midnight", date(3, 10, 23), date(3, 11)),
            event("multi", date(3, 8), date(3, 11), allDay: true),
            event("overlap", date(3, 10, 3), date(3, 10, 7)),
        ]
        let groups = math.grouped(events, in: [date(3, 9, 10), date(3, 10), date(3, 11)])
        #expect(groups[date(3, 9)]?.map(\.id) == ["multi", "earlier", "overnight"])
        #expect(groups[date(3, 10)]?.map(\.id) == ["multi", "overnight", "point", "overlap", "midnight"])
        #expect(groups.count == 2)
    }

    @Test func groupingHandlesSparseRepeatedDaysAndKeepsAgendaOrder() {
        let days = [date(11, 5, 18), date(11, 3, 10), date(11, 3), date(11, 1)]
        let events = [
            event("last", date(11, 5), date(11, 6), allDay: true),
            event("span", date(10, 31), date(11, 5)),
            event("skipped", date(11, 4, 12), date(11, 5)),
            event("point", date(11, 5), date(11, 5)),
            event("later", date(11, 6), date(11, 7)),
            event("B", date(11, 3, 23), date(11, 4)),
            event("A", date(11, 3, 23), date(11, 4)),
        ]
        let groups = math.grouped(events, in: days)
        #expect(groups.count == 3)
        #expect(groups[date(11, 1)]?.map(\.id) == ["span"])
        #expect(groups[date(11, 3)]?.map(\.id) == ["span", "A", "B"])
        #expect(groups[date(11, 5)]?.map(\.id) == ["last", "point"])
        #expect(math.grouped(events, in: []).isEmpty)
    }

    @Test func snapshotUsesLocalDaysAndExclusiveRangeEnd() async throws {
        let range = DateInterval(start: date(3, 9), end: date(3, 12))
        var unnamed = event("untitled", date(3, 11), date(3, 11))
        unnamed.title = ""
        let events = [
            unnamed,
            event("span", date(3, 8), date(3, 13), allDay: true),
            event("outside", range.end, range.end)
        ]
        let groups = try await math.grouped(events, in: range, untitled: "无标题日程")
        #expect(Set(groups.keys) == [date(3, 9), date(3, 10), date(3, 11)])
        #expect(groups[date(3, 11)]?.map(\.title) == ["span", "无标题日程"])
        #expect(events[0].title.isEmpty)
    }

    @Test func suggestionsUseTheNextHalfHourOrMorningOnTheSelectedDate() {
        func suggested(_ day: Date, now: Date) -> EventDraft {
            EventDraft.suggested(on: day, now: now, calendarID: "work", calendar: calendar)
        }
        #expect(suggested(date(3, 9), now: date(3, 9, 10, 14)).start == date(3, 9, 10, 30))
        #expect(suggested(date(3, 9), now: date(3, 9, 10, 30)).start == date(3, 9, 11))
        #expect(suggested(date(3, 9), now: date(3, 9, 23, 55)).start == date(3, 10))
        #expect(suggested(date(3, 10), now: date(3, 10, 1, 55)).start == date(3, 10, 3))
        let future = suggested(date(3, 11), now: date(3, 10))
        #expect(future.start == date(3, 11, 9))
        #expect(future.end == date(3, 11, 10))
    }

    @Test func weeklyBarsClipOvernightEventsAndReuseLanesAcrossDST() throws {
        let interval = try #require(calendar.dateInterval(of: .day, for: date(3, 10)))
        let items = [
            event("all", date(3, 9), date(3, 11), allDay: true),
            event("night", date(3, 9, 22), date(3, 10, 3)),
            event("overlap", date(3, 10, 1), date(3, 10, 4)),
            event("next", date(3, 10, 3), date(3, 11, 8)),
            event("tomorrow", date(3, 11), date(3, 11, 8)),
        ]
        let plan = DaySchedule(events: items, interval: interval)
        #expect(plan.laneCount == 3)
        #expect(plan.segments.map(\.lane) == [0, 1, 2, 1])
        #expect(plan.segments[1].start == 0)
        #expect(plan.segments[1].end == 2.0 / 23)
        #expect(plan.segments[3].end == 1)
    }

    @Test func savingRequiresTitleCalendarAndPositiveDuration() {
        var draft = EventDraft.suggested(on: date(1, 3), now: date(1, 2), calendarID: "work", calendar: calendar)
        draft.title = "  \n"
        #expect(!draft.isValid)
        draft.title = "Meeting"
        #expect(draft.isValid)
        draft.calendarID = ""
        #expect(!draft.isValid)
        draft.calendarID = "work"
        draft.end = draft.start
        #expect(!draft.isValid)
    }
}
