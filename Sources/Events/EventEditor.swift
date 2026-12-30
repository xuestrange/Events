import SwiftUI

extension EventDraft {
    /// Move the draft to another date while keeping its local start time.
    mutating func move(to day: Date, calendar: Calendar) {
        let newStart = isAllDay ? calendar.startOfDay(for: day)
            : calendar.copyClock(from: start, onto: day)
        changeStart(to: newStart, calendar: calendar)
    }

    mutating func changeStart(to date: Date, calendar: Calendar) {
        if isAllDay {
            // Count through the last included day. A DST change can skip midnight,
            // making the first day begin at 01:00 and the exclusive end at 00:00.
            let offset = calendar.dateComponents([.day], from: start, to: end.addingTimeInterval(-1)).day ?? 0
            let count = max(1, offset + 1)
            start = calendar.startOfDay(for: date)
            end = calendar.startOfDay(for: calendar.date(byAdding: .day, value: count, to: start) ?? start)
        } else {
            let duration = end.timeIntervalSince(start)
            start = date
            end = date.addingTimeInterval(duration > 0 ? duration : 3600)
        }
    }

    /// The form shows an inclusive last day. EventKit stores the following midnight.
    func lastDay(calendar: Calendar) -> Date {
        calendar.startOfDay(for: end.addingTimeInterval(-1))
    }

    mutating func setLastDay(_ day: Date, calendar: Calendar) {
        if let interval = calendar.dateInterval(of: .day, for: day) { end = interval.end }
    }

    mutating func setAllDay(_ enabled: Bool, remembering timed: inout DateInterval?, calendar: Calendar) {
        guard enabled != isAllDay else { return }
        if enabled {
            timed = end > start ? DateInterval(start: start, end: end) : nil
            start = calendar.startOfDay(for: start)
            setLastDay(max(start, lastDay(calendar: calendar)), calendar: calendar)
        } else {
            let last = max(start, lastDay(calendar: calendar))
            start = calendar.copyClock(from: timed?.start, onto: start, defaultHour: 9)
            if let oldEnd = timed?.end, oldEnd == calendar.startOfDay(for: oldEnd) {
                setLastDay(last, calendar: calendar)
            } else {
                end = calendar.copyClock(from: timed?.end, onto: last, defaultHour: 10)
            }
            if end <= start { end = start.addingTimeInterval(3600) }
        }
        isAllDay = enabled
    }
}

private extension Calendar {
    func copyClock(from time: Date?, onto day: Date, defaultHour: Int = 9) -> Date {
        if let time, isDate(time, inSameDayAs: day) { return time }
        let hour = time.map { component(.hour, from: $0) } ?? defaultHour
        let minute = time.map { component(.minute, from: $0) } ?? 0
        return date(bySettingHour: hour, minute: minute, second: 0, of: day,
                    matchingPolicy: .nextTimePreservingSmallerComponents) ?? startOfDay(for: day)
    }
}

struct EventEditor: View {
    @Environment(\.appLanguage) private var language
    @Binding var draft: EventDraft
    let calendars: [CalendarSource]
    let calendar: Calendar
    let events: [CalendarEvent]
    let saveError: String?
    let onCancel: () -> Void
    let onSave: () -> Void

    @FocusState private var titleFocused: Bool
    @State private var timedInterval: DateInterval?

    private var destination: CalendarSource? {
        calendars.first { $0.id == draft.calendarID && $0.writable }
    }

    private var canSave: Bool { draft.isValid && destination != nil }

    private var issue: String? {
        if destination == nil {
            return language("Choose a calendar you can add events to.", "请选择一个可添加日程的日历。")
        }
        if draft.end <= draft.start {
            return draft.isAllDay
                ? language("The last day must be on or after the start date.", "结束日期不能早于开始日期。")
                : language("The end time must be after the start time.", "结束时间必须晚于开始时间。")
        }
        return saveError
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(language("New event", "新建日程"))
                    .font(.system(size: 19, weight: .semibold))
                Spacer()
                Toggle(language("All-day", "全天"), isOn: Binding(
                    get: { draft.isAllDay },
                    set: { draft.setAllDay($0, remembering: &timedInterval, calendar: calendar) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                IconButton(symbol: "xmark", title: language("Cancel event", "取消新建日程"), action: onCancel)
            }
            .padding(.horizontal, 20)
            .frame(height: 56)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    TextField(language("Event title", "日程标题"), text: $draft.title)
                        .textFieldStyle(.plain)
                        .font(.system(size: 18, weight: .medium))
                        .focused($titleFocused)
                        .onSubmit { if canSave { onSave() } }
                    Divider()
                    if !draft.isAllDay {
                        TimeRangePicker(day: draft.start, calendar: calendar, events: events,
                                        selection: draft.end > draft.start
                                            ? DateInterval(start: draft.start, end: draft.end) : nil) { range in
                            var revised = draft
                            revised.start = range.start
                            revised.end = range.end
                            draft = revised
                        }
                    }
                    dates
                    Divider()
                    calendarPicker
                    Label {
                        TextField(language("Location", "地点"), text: $draft.location)
                    } icon: {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(.secondary)
                    }
                    Label {
                        TextField(language("Notes", "备注"), text: $draft.notes, axis: .vertical)
                            .lineLimit(2...5)
                    } icon: {
                        Image(systemName: "note.text")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if let issue {
                    Label(issue, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Spacer()
                    Button(language("Cancel", "取消"), action: onCancel)
                        .keyboardShortcut(.cancelAction)
                    Button(language("Add Event", "添加日程"), action: onSave)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!canSave)
                        .help(language("Add Event (⌘↩)", "添加日程 (⌘↩)"))
                }
                .controlSize(.large)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
        }
        .onAppear { titleFocused = true }
    }

    private var dates: some View {
        let components: DatePickerComponents = draft.isAllDay ? .date : [.date, .hourAndMinute]
        let starts = language("Starts", "开始")
        let ends = draft.isAllDay ? language("Through", "结束（含当天）") : language("Ends", "结束")
        return VStack(spacing: 12) {
            LabeledContent(starts) {
                DatePicker(starts, selection: Binding(
                    get: { draft.start },
                    set: { draft.changeStart(to: $0, calendar: calendar) }
                ), displayedComponents: components)
                .labelsHidden()
            }
            LabeledContent(ends) {
                DatePicker(ends, selection: Binding(
                    get: { draft.isAllDay ? draft.lastDay(calendar: calendar) : draft.end },
                    set: { date in
                        if draft.isAllDay { draft.setLastDay(date, calendar: calendar) }
                        else { draft.end = date }
                    }
                ), displayedComponents: components)
                .labelsHidden()
            }
            if !draft.isAllDay {
                LabeledContent(language("Duration", "时长")) {
                    HStack(spacing: 6) {
                        ForEach([15, 30, 60, 120], id: \.self) { minutes in
                            let seconds = TimeInterval(minutes * 60)
                            let selected = draft.end.timeIntervalSince(draft.start) == seconds
                            let duration = minutes < 60
                                ? language("\(minutes) min", "\(minutes) 分钟")
                                : language("\(minutes / 60) hr", "\(minutes / 60) 小时")
                            Button(duration) {
                                draft.end = draft.start.addingTimeInterval(seconds)
                            }
                            .tint(selected ? Color.accentColor : .secondary)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .datePickerStyle(.stepperField)
    }

    private var calendarPicker: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(destination?.color.swiftUI ?? .secondary)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Picker(language("Calendar", "日历"), selection: $draft.calendarID) {
                if destination == nil {
                    Text(language("Select a calendar", "选择日历")).tag(draft.calendarID)
                }
                ForEach(calendars.filter(\.writable)) { source in
                    Text(source.account.isEmpty ? source.title : "\(source.title) · \(source.account)")
                        .tag(source.id)
                }
            }
            .pickerStyle(.menu)
            .lineLimit(1)
            .disabled(!calendars.contains(where: \.writable))
        }
    }
}
