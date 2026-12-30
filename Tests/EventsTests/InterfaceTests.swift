import Foundation
import Testing
@testable import Events

struct InterfaceTests {
    @Test func bothLanguagesStartOnMondayWithoutChangingTimeZones() throws {
        var source = Calendar(identifier: .gregorian)
        source.firstWeekday = 1
        source.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let month = try #require(source.date(from: DateComponents(year: 2027, month: 8, day: 1)))
        for language in AppLanguage.allCases {
            let calendar = language.calendar(from: source)
            let grid = CalendarMath(calendar: calendar).monthGrid(containing: month)
            #expect(calendar.firstWeekday == 2)
            #expect(calendar.timeZone == source.timeZone)
            #expect(calendar.component(.weekday, from: grid[0]) == 2)
            #expect(grid[6] == month)
        }
    }

    @Test func editorAlwaysFitsInsideTheUnchangedCalendar() {
        for width: CGFloat in [1024, 1280, 1440, 1920, 2560] {
            for height: CGFloat in [588, 710, 1080] {
                let screen = CGRect(x: -width, y: 35, width: width, height: height)
                let month = PanelGeometry.monthSize(screen: screen)
                let editor = PanelGeometry.editorSize(in: month)
                #expect(month.width <= screen.width - 56)
                #expect(month.height <= screen.height - 52)
                #expect(editor.height <= month.height - 40)
                #expect(editor.width <= month.width - 40)
                #expect(editor.width >= 390)
            }
        }
    }

    private var scale: TimeScale {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return TimeScale(day: Date(timeIntervalSince1970: 0), calendar: calendar)
    }

    @Test func barDragsSnapInBothDirectionsAndReplaceTheRange() {
        // A 360-point day maps four minutes to each point.
        let morning = scale.barSelection(from: 173, to: 196, width: 360, editing: nil)
        #expect(morning == DateInterval(start: scale.interval.start.addingTimeInterval(41400), duration: 5400))
        let afternoon = scale.barSelection(from: 240, to: 210, width: 360, editing: morning)
        #expect(afternoon == DateInterval(start: scale.interval.start.addingTimeInterval(14 * 3600), duration: 7200))
        #expect(scale.barSelection(from: 370, to: -5, width: 360, editing: afternoon) == scale.interval)
    }

    @Test func nearestBarHandlePreservesManuallyEnteredMinutes() {
        let short = DateInterval(start: scale.interval.start.addingTimeInterval(12 * 3600 + 7 * 60), duration: 900)
        // At 12:07–12:22 both handles are within six points of either drag.
        let left = scale.barSelection(from: 182, to: -1, width: 360, editing: short)
        #expect(left.start == scale.interval.start)
        #expect(left.end == short.end)
        let right = scale.barSelection(from: 185, to: 362, width: 360, editing: short)
        #expect(right.start == short.start)
        #expect(right.end == scale.interval.end)
    }

    @Test func barHandlesStopBeforeCrossing() {
        let range = scale.barSelection(from: 180, to: 210, width: 360, editing: nil)
        let left = scale.barSelection(from: 174, to: 290, width: 360, editing: range)
        #expect(left.end == range.end && left.duration == 900)
        let right = scale.barSelection(from: 216, to: 135, width: 360, editing: range)
        #expect(right.start == range.start && right.duration == 900)
    }
}
