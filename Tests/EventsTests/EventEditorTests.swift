import Foundation
import Testing
@testable import Events

struct EventEditorTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour, minute: minute))!
    }

    private func draft(_ start: Date, _ end: Date) -> EventDraft {
        EventDraft(title: "Trip", start: start, end: end, isAllDay: false,
                   calendarID: "personal", location: "", notes: "")
    }

    @Test func selectingADayKeepsTheClockAndDuration() {
        var event = draft(date(3, 9, 9, 30), date(3, 9, 11))
        event.move(to: date(3, 10), calendar: calendar)
        #expect(event.start == date(3, 10, 9, 30))
        #expect(event.end == date(3, 10, 11))
        event.changeStart(to: date(3, 10, 1, 30), calendar: calendar)
        #expect(event.end == date(3, 10, 4))
    }

    @Test func movingAnAllDaySpanKeepsDateCountAcrossBothDSTTransitions() {
        var event = draft(date(3, 9, 13), date(3, 9, 14))
        var timed: DateInterval?
        event.setAllDay(true, remembering: &timed, calendar: calendar)
        #expect(event.start == date(3, 9))
        #expect(event.end == date(3, 10))
        #expect(event.lastDay(calendar: calendar) == date(3, 9))

        event.setLastDay(date(3, 10), calendar: calendar)
        #expect(event.end == date(3, 11))
        #expect(event.end.timeIntervalSince(event.start) == 47 * 3600)
        event.move(to: date(11, 2), calendar: calendar)
        #expect(event.start == date(11, 2))
        #expect(event.end == date(11, 4))
        #expect(event.end.timeIntervalSince(event.start) == 49 * 3600)
        event.setAllDay(false, remembering: &timed, calendar: calendar)
        #expect(event.start == date(11, 2, 13))
        #expect(event.end == date(11, 3, 14))
    }

    @Test func togglingAllDayPreservesMidnightAndOvernightEndings() {
        for end in [date(4, 7), date(4, 7, 1)] {
            let original = draft(date(4, 6, 22, 30), end)
            var event = original
            var timed: DateInterval?
            event.setAllDay(true, remembering: &timed, calendar: calendar)
            #expect(event.lastDay(calendar: calendar) == (end == date(4, 7) ? date(4, 6) : date(4, 7)))
            event.setAllDay(false, remembering: &timed, calendar: calendar)
            #expect(event == original)
        }
    }

    @Test func movingFromADayThatSkippedMidnightPreservesTheLastDay() {
        var chile = calendar
        chile.timeZone = TimeZone(identifier: "America/Santiago")!
        func morning(_ day: Int) -> Date {
            chile.date(from: DateComponents(year: 2024, month: 9, day: day, hour: 9))!
        }
        var event = draft(morning(8), morning(9))
        var timed: DateInterval?
        event.setAllDay(true, remembering: &timed, calendar: chile)
        #expect(chile.component(.hour, from: event.start) == 1)
        event.move(to: morning(9), calendar: chile)
        #expect(event.start == chile.startOfDay(for: morning(9)))
        #expect(event.end == chile.startOfDay(for: morning(11)))
    }

    @Test func invalidLastDayPreventsSavingAndCanBeCorrected() {
        var event = draft(date(4, 6, 9), date(4, 6, 10))
        var timed: DateInterval?
        event.setAllDay(true, remembering: &timed, calendar: calendar)
        event.setLastDay(date(4, 5), calendar: calendar)
        #expect(!event.isValid)
        event.setLastDay(date(4, 6), calendar: calendar)
        #expect(event.isValid)
    }
}
