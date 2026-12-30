import SwiftUI

/// A compact strip per day lets a busy week fit without scrolling.
struct WeekView: View {
    @Environment(\.appLanguage) private var language
    let model: AgendaModel
    private let labelWidth: CGFloat = 90
    private let countWidth: CGFloat = 24

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Color.clear.frame(width: labelWidth)
                HStack(spacing: 0) {
                    ForEach(0...4, id: \.self) { tick in
                        if tick > 0 { Spacer() }
                        Text(verbatim: String(format: "%02d", tick * 6))
                    }
                }
                .padding(.horizontal, -6)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
                Color.clear.frame(width: countWidth)
            }
            .frame(height: 24)
            .padding(.horizontal, 10)
            ForEach(model.week, id: \.self) { day in
                if let interval = model.calendar.dateInterval(of: .day, for: day) {
                    row(day: day, range: interval)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .padding(.top, 4)
    }

    private func row(day: Date, range: DateInterval) -> some View {
        let events = model.events(on: day)
        let today = day == model.today
        let date = Date.FormatStyle(date: .complete, time: .omitted, locale: language.locale,
                                    calendar: model.calendar, timeZone: model.calendar.timeZone)
        return Button {
            model.openDay(day)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        if today { Text(language("Today", "今天")) }
                        else { Text(day, format: .dateTime.weekday(.wide).locale(language.locale)) }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(today ? Color.eventsAccent : .primary)
                    Text(day, format: .dateTime.month().day().locale(language.locale)).foregroundStyle(.secondary)
                        .font(.system(size: 12))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: labelWidth, alignment: .leading)
                strip(events, range: range, today: today)
                Text(events.count, format: .number)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(events.isEmpty ? .tertiary : .secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: countWidth, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(today ? Color.eventsAccent.opacity(0.055) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(HoverButtonStyle())
        .accessibilityLabel(day.formatted(date))
        .accessibilityValue(language(events.count == 1 ? "1 event" : "\(events.count) events",
                                     "\(events.count) 个日程"))
        .accessibilityHint(language("Show this day's timeline", "显示当天的日程时间轴"))
        .help(summary(events, on: day))
    }

    private func summary(_ events: [CalendarEvent], on day: Date) -> String {
        if events.isEmpty { return language("No events", "没有日程") }
        var lines = events.prefix(8).map {
            let time = $0.previewTime(on: day, calendar: model.calendar, language: language)
            return "\(time)   \($0.title)"
        }
        if events.count > 8 { lines.append(language("+\(events.count - 8) more", "另有 \(events.count - 8) 项")) }
        return lines.joined(separator: "\n")
    }

    private func strip(_ events: [CalendarEvent], range: DateInterval, today: Bool) -> some View {
        let schedule = DaySchedule(events: events, interval: range)
        let lanes = max(1, min(schedule.laneCount, 6))
        let pitch = min(12.0, 36.0 / Double(lanes))
        return GeometryReader { geometry in
            let width = geometry.size.width
            let center = geometry.size.height / 2
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.04))
                ForEach([6, 12, 18], id: \.self) { hour in
                    if let tick = model.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: range.start) {
                        Rectangle().fill(.primary.opacity(0.10)).frame(width: 1)
                            .offset(x: width * tick.timeIntervalSince(range.start) / range.duration)
                    }
                }
                ForEach(schedule.segments) { block in
                    let barWidth = max(3, width * (block.end - block.start))
                    let lane = min(lanes - 1, block.lane)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(block.event.calendar.color.swiftUI)
                        .frame(width: barWidth, height: pitch - 2)
                        .offset(x: min(width - barWidth, width * block.start),
                                y: center + (Double(lane) - Double(lanes) / 2) * pitch + 1)
                }
                if today {
                    Rectangle().fill(Color.eventsAccent).frame(width: 1.5)
                        .offset(x: width * model.now.timeIntervalSince(range.start) / range.duration)
                }
            }
        }
        .frame(height: 36)
    }
}
