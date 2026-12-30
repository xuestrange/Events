import SwiftUI

struct AgendaView: View {
    @Environment(\.appLanguage) private var language
    let model: AgendaModel

    var body: some View {
        let events = model.events(on: model.selection)
        VStack(spacing: 0) {
            header(count: events.count)
            Divider()
            if let error = model.loadError {
                ContentUnavailableView {
                    Label(language("Unable to load events", "无法加载日程"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button(language("Try Again", "重试"), action: model.refresh)
                }
            } else if model.isLoading && events.isEmpty {
                ProgressView(language("Loading events", "正在加载日程"))
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.sources.isEmpty {
                ContentUnavailableView(language("No calendars", "暂无日历"), systemImage: "calendar",
                    description: Text(language("Add a calendar in Apple Calendar to get started.",
                                               "请先在 Mac 的“日历”中添加日历。")))
            } else if model.allHidden {
                ContentUnavailableView(language("All calendars hidden", "已隐藏所有日历"), systemImage: "eye.slash")
            } else if events.isEmpty {
                ContentUnavailableView(language("No events scheduled", "当天暂无日程"), systemImage: "calendar")
            } else {
                DayTimeline(day: model.selection, events: events, now: model.now, calendar: model.calendar) {
                    model.detail = $0
                }
                .id(model.selection)
            }
        }
    }

    private func header(count: Int) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.selection, format: .dateTime.weekday(.wide).month(.wide).day().locale(language.locale))
                    .font(.system(size: 19, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 5) {
                    if model.selection == model.today {
                        Text(language("Today", "今天")).foregroundStyle(Color.eventsAccent)
                    }
                    if model.loadError == nil && (!model.isLoading || count > 0) {
                        if model.selection == model.today { Text("·") }
                        Text(language(count == 1 ? "1 event" : "\(count) events", "\(count) 个日程"))
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                model.newEvent(on: model.selection)
            } label: {
                Label(language("New event", "新建日程"), systemImage: "plus")
                    .labelStyle(.iconOnly)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .disabled(model.writable.isEmpty)
            .help(model.writable.isEmpty ? language("No writable calendar", "没有可写入的日历")
                                         : language("New event (⌘N)", "新建日程 (⌘N)"))
            IconButton(symbol: "xmark", title: language("Close day", "关闭日视图"), action: model.closePanel)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
    }
}

private struct DayTimeline: View {
    @Environment(\.appLanguage) private var language
    let day: Date
    let events: [CalendarEvent]
    let now: Date
    let calendar: Calendar
    let open: (CalendarEvent) -> Void

    private var clockFormat: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: language.locale,
                         calendar: calendar, timeZone: calendar.timeZone)
    }

    var body: some View {
        let allDay = events.filter(\.isAllDay)
        let timed = events.filter { !$0.isAllDay }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                if !allDay.isEmpty {
                    Section {
                        ForEach(allDay) { event in
                            Button { open(event) } label: {
                                HStack(spacing: 10) {
                                    Capsule().fill(event.calendar.color.swiftUI).frame(width: 4)
                                    eventInfo(event, active: false)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(10)
                                .background(event.calendar.color.swiftUI.opacity(0.09),
                                            in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(HoverButtonStyle())
                            .help(event.title)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 4)
                        }
                    } header: {
                        sectionHeading(language("All day", "全天"))
                    }
                }
                if !timed.isEmpty {
                    Section {
                        timeline(timed)
                    } header: {
                        sectionHeading(language("Timeline", "时间轴"))
                    }
                }
            }
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func sectionHeading(_ title: String) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Rectangle().fill(.quaternary).frame(height: 1)
        }
        .frame(height: 38)
        .padding(.horizontal, 20)
        .background(Color.agendaBackground)
    }

    // A separate row per event keeps titles and times legible even when several
    // events begin together. CalendarMath already orders them by start and end.
    @ViewBuilder private func timeline(_ timed: [CalendarEvent]) -> some View {
        let today = calendar.isDate(day, inSameDayAs: now)
        let clock: Int? = today ? (timed.firstIndex { $0.start > now } ?? timed.count) : nil
        ForEach(Array(timed.enumerated()), id: \.element.id) { index, event in
            if index == clock { nowLine(first: index == 0, last: false) }
            let active = today && event.start <= now && now < event.end
            let first = index == 0 && clock != 0
            let last = index == timed.count - 1 && clock != timed.count
            Button { open(event) } label: {
                HStack(alignment: .top, spacing: 10) {
                    times(event)
                        .frame(width: 70, alignment: .trailing)
                        .padding(.vertical, 10)
                    rail(color: event.calendar.color.swiftUI, first: first, last: last)
                    eventInfo(event, active: active)
                        .padding(.vertical, 10)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 6)
                .padding(.trailing, 9)
                .background(active ? event.calendar.color.swiftUI.opacity(0.09) : .clear,
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(HoverButtonStyle())
            .help(event.title)
            .padding(.horizontal, 12)
        }
        if clock == timed.count { nowLine(first: false, last: true) }
    }

    private func rail(color: Color, first: Bool, last: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(.quaternary).frame(width: 1, height: 13).opacity(first ? 0 : 1)
            Circle().fill(color).frame(width: 10, height: 10)
            Rectangle().fill(.quaternary).frame(width: 1).opacity(last ? 0 : 1)
        }
        .accessibilityHidden(true)
    }

    private func nowLine(first: Bool, last: Bool) -> some View {
        let time = now.formatted(clockFormat)
        return HStack(spacing: 10) {
            Text(time)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(width: 70, alignment: .trailing)
            rail(color: .eventsAccent, first: first, last: last)
            Rectangle().fill(Color.eventsAccent.opacity(0.45)).frame(height: 1)
        }
        .foregroundStyle(Color.eventsAccent)
        .padding(.leading, 18)
        .padding(.trailing, 20)
        .frame(height: 36)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(language("Now, \(time)", "当前时间，\(time)"))
    }

    private func times(_ event: CalendarEvent) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            if !calendar.isDate(event.start, inSameDayAs: day) {
                Text(event.start, format: .dateTime.month().day().locale(language.locale)).foregroundStyle(.secondary)
            }
            Text(event.start, format: clockFormat).fontWeight(.semibold)
            if event.end > event.start {
                if !calendar.isDate(event.end, inSameDayAs: day) {
                    Text(event.end, format: .dateTime.month().day().locale(language.locale)).foregroundStyle(.secondary)
                }
                Text(event.end, format: clockFormat).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12).monospacedDigit())
        .lineLimit(1).minimumScaleFactor(0.75)
    }

    private func eventInfo(_ event: CalendarEvent, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(event.title)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(3)
                if active {
                    Text(language("Now", "进行中"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.eventsAccent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.eventsAccent.opacity(0.10), in: Capsule())
                        .fixedSize()
                }
            }
            let metadata = [event.calendar.title, event.location ?? ""].filter { !$0.isEmpty }
            Text(metadata.joined(separator: "  ·  "))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
}

struct EventDetail: View {
    @Environment(\.appLanguage) private var language
    let event: CalendarEvent
    let calendar: Calendar
    let fromDay: Bool
    let back: () -> Void
    let close: () -> Void

    private func formatted(_ value: Date, date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        value.formatted(Date.FormatStyle(date: date, time: time, locale: language.locale,
                                         calendar: calendar, timeZone: calendar.timeZone))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if fromDay {
                    IconButton(symbol: "chevron.left", title: language("Back to day", "返回日视图"), action: back)
                }
                Circle().fill(event.calendar.color.swiftUI).frame(width: 10, height: 10)
                Text(event.calendar.title).font(.headline).lineLimit(1)
                Spacer(minLength: 6)
                IconButton(symbol: "xmark", title: language("Close details", "关闭详情"), action: close)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18).frame(height: 44)
            Divider()
            ViewThatFits(in: .vertical) {
                information.fixedSize(horizontal: false, vertical: true)
                ScrollView { information }
            }
        }
    }

    private var information: some View {
        VStack(alignment: .leading, spacing: 14) {
            detailText(EventLinks.attributed(event.title)).font(.title2.weight(.semibold))
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.start, format: .dateTime.weekday().month().day().year().locale(language.locale))
                    if event.isAllDay {
                        let last = calendar.startOfDay(for: event.end.addingTimeInterval(-1))
                        if last > calendar.startOfDay(for: event.start) {
                            let end = formatted(last, date: .long, time: .omitted)
                            Text(language("through \(end)", "至 \(end)"))
                        }
                        Text(language("All day", "全天")).foregroundStyle(.secondary)
                    } else {
                        let sameDay = calendar.isDate(event.start, inSameDayAs: event.end)
                        let start = formatted(event.start, date: .omitted, time: .shortened)
                        let end = formatted(event.end, date: sameDay ? .omitted : .abbreviated, time: .shortened)
                        Text("\(start) – \(end)")
                    }
                }
            } icon: { Image(systemName: "clock") }
            .textSelection(.enabled)
            if let location = event.location, !location.isEmpty {
                Label {
                    detailText(EventLinks.attributed(location))
                } icon: { Image(systemName: "mappin.and.ellipse") }
            }
            if let url = event.url {
                Label {
                    detailText(EventLinks.attributed(url: url))
                } icon: { Image(systemName: "link") }
            }
            if let notes = event.notes, !notes.isEmpty {
                Divider()
                detailText(EventLinks.attributed(notes))
            }
        }
        .tint(Color(nsColor: .linkColor))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    @ViewBuilder private func detailText(_ value: AttributedString) -> some View {
        // macOS text selection can consume the first click on an inline link.
        // Keep linked fields copyable without competing for the primary click.
        if value.runs.contains(where: { $0.link != nil }) {
            Text(value)
                .contextMenu {
                    Button(language("Copy Text", "拷贝文本")) {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(String(value.characters), forType: .string)
                    }
                }
        } else {
            Text(value).textSelection(.enabled)
        }
    }
}
