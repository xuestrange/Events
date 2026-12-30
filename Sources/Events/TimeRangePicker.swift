import SwiftUI

/// One horizontal bar represents the full local day, including changes to
/// daylight saving time. Only releasing a drag changes the draft.
struct TimeRangePicker: View {
    @Environment(\.appLanguage) private var language
    let day: Date
    let calendar: Calendar
    let events: [CalendarEvent]
    var selection: DateInterval?
    let choose: (DateInterval) -> Void

    @GestureState private var preview: DateInterval?
    @State private var hover: Date?
    private let trackHeight: CGFloat = 52

    var body: some View {
        let scale = TimeScale(day: day, calendar: calendar)
        let busy = DaySchedule(events: events.filter { !$0.isAllDay }, interval: scale.interval)
        VStack(spacing: 6) {
            heading
            GeometryReader { bounds in
                let width = bounds.size.width
                Canvas { context, size in
                    drawBar(&context, width: size.width, scale: scale, busy: busy)
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let fraction = point.x / max(width, 1)
                        hover = scale.selection(from: fraction, to: fraction).start
                    case .ended: hover = nil
                    }
                }
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($preview) { gesture, state, _ in
                        guard isHorizontalDrag(gesture.translation) else { state = nil; return }
                        state = scale.barSelection(from: gesture.startLocation.x, to: gesture.location.x,
                                                   width: width, editing: selection)
                    }
                    .onEnded { gesture in
                        hover = nil
                        guard isHorizontalDrag(gesture.translation) else { return }
                        choose(scale.barSelection(from: gesture.startLocation.x, to: gesture.location.x,
                                                  width: width, editing: selection))
                    })
            }
            .frame(height: trackHeight + 19)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(language("Drag across the time bar in 15-minute steps, or use the start and end fields.",
                                    "在时间条上拖动选时，每格 15 分钟。也可使用开始和结束时间输入框。"))
    }

    // A click, slight mouse jitter or vertical movement should never create an event.
    private func isHorizontalDrag(_ translation: CGSize) -> Bool {
        let distance = abs(translation.width)
        return distance >= 3 && distance > abs(translation.height)
    }

    private var heading: some View {
        let format = Date.FormatStyle(date: .omitted, time: .shortened, locale: language.locale,
                                      calendar: calendar, timeZone: calendar.timeZone)
        return HStack(spacing: 6) {
            Image(systemName: "arrow.left.and.right").foregroundStyle(Color.eventsAccent)
            if let preview {
                Text("\(preview.start.formatted(format)) – \(preview.end.formatted(format))")
                    .foregroundStyle(Color.eventsAccent)
            } else {
                Text(selection == nil ? language("Drag to add an event", "拖动以添加日程")
                                      : language("Drag to change time", "拖动以调整时间"))
            }
            Spacer(minLength: 0)
            if let hover, preview == nil {
                Text(hover, format: format).foregroundStyle(Color.eventsAccent)
            } else if let range = preview ?? selection {
                Text(range.formattedDuration(language)).foregroundStyle(.secondary)
            } else {
                Text(language("15 min steps", "每格 15 分钟")).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .lineLimit(1).minimumScaleFactor(0.8).frame(height: 20)
    }

    private func drawBar(_ context: inout GraphicsContext, width: CGFloat, scale: TimeScale, busy: DaySchedule) {
        let track = CGRect(x: 0, y: 0, width: width, height: trackHeight)
        let outline = Path(roundedRect: track, cornerRadius: 7)
        context.fill(outline, with: .color(.primary.opacity(0.045)))
        context.stroke(outline, with: .color(.primary.opacity(0.12)), lineWidth: 1)
        let steps = Int(scale.interval.duration / 900)
        for step in 0...steps {
            let date = scale.interval.start.addingTimeInterval(Double(step) * 900)
            let x = scale.fraction(for: date) * width
            let hour = calendar.component(.hour, from: date)
            let major = hour.isMultiple(of: 3) && calendar.component(.minute, from: date) == 0
            let edge = step == 0 || step == steps
            if !edge {
                let height = major ? trackHeight : step.isMultiple(of: 4) ? 12.0 : 5.0
                let mark = CGRect(x: x - 0.5, y: 0, width: 1, height: height)
                context.fill(Path(mark), with: .color(.primary.opacity(major ? 0.14 : 0.23)))
            }
            if edge || (major && x > 24 && width - x > 24) {
                let label = Text(verbatim: String(format: "%02d", step == steps ? 24 : hour))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                context.draw(label, at: CGPoint(x: min(width - 7, max(7, x)), y: trackHeight + 12))
            }
        }

        let lanes = max(1, min(5, busy.laneCount))
        let pitch = min(15, (trackHeight - 16) / CGFloat(lanes))
        for segment in busy.segments {
            let length = max(3, width * (segment.end - segment.start))
            let lane = CGFloat(min(segment.lane, lanes - 1))
            let rect = CGRect(x: min(width - length, width * segment.start),
                              y: trackHeight / 2 + 5 + (lane - CGFloat(lanes) / 2) * pitch,
                              width: length, height: pitch - 1.5)
            context.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(segment.event.calendar.color.swiftUI))
        }
        if let range = preview ?? selection {
            let left = scale.fraction(for: range.start) * width
            let right = scale.fraction(for: range.end) * width
            context.fill(Path(CGRect(x: left, y: 0, width: right - left, height: trackHeight)),
                         with: .color(.eventsAccent.opacity(0.22)))
            for x in [left, right] {
                let line = CGRect(x: x - 1, y: 0, width: 2, height: trackHeight)
                context.fill(Path(line), with: .color(.eventsAccent))
                let handle = CGRect(x: x - 2.5, y: trackHeight / 2 - 9, width: 5, height: 18)
                context.fill(Path(roundedRect: handle, cornerRadius: 2.5), with: .color(.eventsAccent))
            }
        }
        if let hover, preview == nil {
            let x = scale.fraction(for: hover) * width
            context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: trackHeight)), with: .color(.eventsAccent))
        }
    }
}

private extension DateInterval {
    func formattedDuration(_ language: AppLanguage) -> String {
        let total = Int(duration / 60)
        let hours = total / 60
        let minutes = total % 60
        if hours == 0 { return language("\(minutes) min", "\(minutes) 分钟") }
        if minutes == 0 { return language("\(hours) hr", "\(hours) 小时") }
        return language("\(hours) hr \(minutes) min", "\(hours) 小时 \(minutes) 分钟")
    }
}
