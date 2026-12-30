import Foundation
import Testing
@testable import Events

struct TimeScaleTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func clampsPositionsAndDragsToTheSelectedDay() {
        let scale = TimeScale(day: date(1, 31, 14), calendar: calendar)
        #expect(scale.interval == DateInterval(start: date(1, 31), end: date(2, 1)))
        #expect(scale.fraction(for: date(1, 30)) == 0)
        #expect(scale.fraction(for: date(1, 31, 12)) == 0.5)
        #expect(scale.fraction(for: date(2, 1, 2)) == 1)
        #expect(scale.selection(from: 1.1, to: -0.2) == scale.interval)
    }

    @Test func roundsEachEndpointToTheNearestQuarterHourInEitherDirection() {
        let scale = TimeScale(day: date(1, 2), calendar: calendar)
        let a = scale.fraction(for: date(1, 2, 9, 7))
        let b = scale.fraction(for: date(1, 2, 10, 38))
        let expected = DateInterval(start: date(1, 2, 9), end: date(1, 2, 10, 45))
        #expect(scale.selection(from: a, to: b) == expected)
        #expect(scale.selection(from: b, to: a) == expected)
    }

    @Test func shortDragsAlwaysSelectOneSlotWithinTheDay() {
        let scale = TimeScale(day: date(1, 2), calendar: calendar)
        #expect(scale.selection(from: -1, to: 0) == DateInterval(start: date(1, 2), duration: 900))
        #expect(scale.selection(from: 0.501, to: 0.499) == DateInterval(start: date(1, 2, 12), duration: 900))
        #expect(scale.selection(from: 0.999, to: 1.1) == DateInterval(start: date(1, 2, 23, 45), end: date(1, 3)))
    }

    @Test func springForwardSkipsTheMissingHour() {
        let scale = TimeScale(day: date(3, 10), calendar: calendar)
        #expect(scale.interval.duration == 23 * 3600)
        #expect(scale.fraction(for: date(3, 10, 3)) == 2.0 / 23)
        let span = scale.selection(from: 1.75 / 23, to: 2.0 / 23)
        #expect(span.start == date(3, 10, 1, 45))
        #expect(span.end == date(3, 10, 3))
        #expect(span.duration == 900)
    }

    @Test func fallBackCanSelectBothOccurrencesOfTheSameClockTime() {
        let scale = TimeScale(day: date(11, 3), calendar: calendar)
        #expect(scale.interval.duration == 25 * 3600)
        let span = scale.selection(from: 2.5 / 25, to: 1.5 / 25)
        #expect(span.duration == 3600)
        for date in [span.start, span.end] {
            #expect(calendar.component(.hour, from: date) == 1)
            #expect(calendar.component(.minute, from: date) == 30)
        }
        #expect(scale.fraction(for: span.start) == 1.5 / 25)
        #expect(scale.fraction(for: span.end) == 2.5 / 25)
        #expect(scale.selection(from: 1, to: 1).end == date(11, 4))
    }
}
