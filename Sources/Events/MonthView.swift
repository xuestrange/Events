import SwiftUI

extension CalendarColor {
    var swiftUI: Color { Color(red: red, green: green, blue: blue) }
}

extension Color {
    static var eventsAccent: Color { Color(nsColor: .systemRed) }
    static var agendaBackground: Color { Color(nsColor: .controlBackgroundColor) }
}

struct IconButton: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .help(title)
    }
}

struct HoverButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.11 : hovering ? 0.055 : 0),
                        in: RoundedRectangle(cornerRadius: 8))
            .onHover { hovering = $0 }
    }
}

struct MonthView: View {
    let model: AgendaModel
    @Environment(\.appLanguage) private var language
    @State private var choosingMonth = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if let error = model.loadError {
                notice(error, action: language("Try Again", "重试"), handler: model.refresh)
            } else if model.allHidden {
                notice(language("All calendars are hidden.", "所有日历均已隐藏。"),
                       action: language("Settings", "设置"), handler: model.openSettings)
            } else if model.sources.isEmpty && !model.isLoading {
                notice(language("No calendars found.", "未找到日历。"),
                       action: language("Settings", "设置"), handler: model.openSettings)
            }
            weekdays
            month
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button { choosingMonth = true } label: {
                HStack(spacing: 6) {
                    Text(model.displayedMonth, format: .dateTime.year().month(.wide).locale(language.locale))
                        .font(.system(size: 21, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.72)
                    Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .help(language("Jump to month and year", "跳转到指定年月"))
            .popover(isPresented: $choosingMonth, arrowEdge: .bottom) {
                MonthJumpPicker(month: model.displayedMonth, calendar: model.calendar, jump: model.jump)
                    .localized(for: model)
            }
            HStack(spacing: 2) {
                IconButton(symbol: "chevron.left", title: language("Previous month", "上个月")) { model.changeMonth(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button(language("Today", "今天"), action: model.goToToday)
                    .keyboardShortcut("t", modifiers: .command)
                    .help(language("Go to today (⌘T)", "回到今天 (⌘T)"))
                IconButton(symbol: "chevron.right", title: language("Next month", "下个月")) { model.changeMonth(1) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
            }
            Spacer(minLength: 0)
            if model.isLoading {
                ProgressView().controlSize(.small).accessibilityLabel(language("Loading calendars", "正在加载日历"))
            }
            IconButton(symbol: "arrow.clockwise", title: language("Refresh calendars (⌘R)", "刷新日历 (⌘R)"),
                       action: model.refresh)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.isLoading)
            IconButton(symbol: "gearshape", title: language("Settings (⌘,)", "设置 (⌘,)"), action: model.openSettings)
                .keyboardShortcut(",", modifiers: .command)
            Divider().frame(height: 17)
            if model.pausedDraft != nil && model.draft == nil {
                Button(language("Resume Draft", "继续编辑草稿"), action: model.resumeDraft)
                    .buttonStyle(.borderless)
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .lineLimit(1)
            }
            Button { model.newEvent(on: model.selection) } label: {
                Label(language("New Event", "新建日程"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("n", modifiers: .command)
            .disabled(model.writable.isEmpty || model.draft != nil)
            .help(model.writable.isEmpty ? language("No writable calendar", "没有可写入的日历")
                                         : language("New event on the selected date (⌘N)", "在所选日期新建日程 (⌘N)"))
        }
        .padding(.horizontal, 18)
        .frame(height: 56)
    }

    private func notice(_ text: String, action: String, handler: @escaping () -> Void) -> some View {
        HStack {
            Text(text).foregroundStyle(.secondary).lineLimit(2)
            Button(action, action: handler).buttonStyle(.borderless)
        }
        .font(.callout)
        .padding(.bottom, 6)
    }

    private var weekdays: some View {
        var calendar = model.calendar
        calendar.locale = language.locale
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                let index = (model.calendar.firstWeekday - 1 + offset) % 7
                Text(symbols[index])
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: 25)
        .padding(.horizontal, 10)
    }

    private var month: some View {
        GeometryReader { bounds in
            let layout = MonthScrollLayout(month: model.displayedMonth, calendar: model.calendar,
                                           available: bounds.size.height, events: model.events(on:))
            MonthScrollView(model: model, layout: layout, size: bounds.size, jumpID: model.monthJumpID)
        }
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.1)).allowsHitTesting(false))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

private struct MonthJumpPicker: View {
    let month: Date
    let calendar: Calendar
    let jump: (Date) -> Void
    @Environment(\.appLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editing: Bool
    @State private var year: String

    init(month: Date, calendar: Calendar, jump: @escaping (Date) -> Void) {
        self.month = month
        self.calendar = calendar
        self.jump = jump
        _year = State(initialValue: String(calendar.component(.year, from: month)))
    }

    private var selectedYear: Int? {
        guard let value = Int(year.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...9999).contains(value) else { return nil }
        return value
    }

    private var currentMonth: Int { calendar.component(.month, from: month) }

    private func choose(_ number: Int) {
        guard let selectedYear,
              let target = MonthScrollLayout.jump(year: selectedYear, month: number,
                                                  from: month, calendar: calendar) else { return }
        dismiss()
        jump(target)
    }

    var body: some View {
        let value = selectedYear ?? calendar.component(.year, from: month)
        let symbols = calendar.shortStandaloneMonthSymbols
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                IconButton(symbol: "chevron.left", title: language("Previous year", "上一年")) {
                    year = String(value - 1)
                }
                .disabled(value <= 1)
                TextField(language("Year", "年份"), text: $year)
                    .font(.title3.monospacedDigit().weight(.medium))
                    .multilineTextAlignment(.center)
                    .frame(width: 90)
                    .focused($editing)
                    .onSubmit { choose(currentMonth) }
                IconButton(symbol: "chevron.right", title: language("Next year", "下一年")) {
                    year = String(value + 1)
                }
                .disabled(value >= 9999)
            }
            if selectedYear == nil {
                Text(language("Enter a year from 1 to 9999.", "请输入 1 至 9999 之间的年份。"))
                    .font(.callout).foregroundStyle(Color.eventsAccent)
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        ForEach(1...4, id: \.self) { column in
                            let number = row * 4 + column
                            let active = number == currentMonth
                            Button { choose(number) } label: {
                                Text(symbols[number - 1])
                                    .fontWeight(active ? .semibold : .regular)
                                    .frame(width: 54, height: 30)
                                    .background(Color.eventsAccent.opacity(active ? 0.15 : 0),
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(HoverButtonStyle())
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                }
            }
            .disabled(selectedYear == nil)
            Divider()
            HStack {
                Spacer()
                Button(language("Cancel", "取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(language("Go", "跳转")) { choose(currentMonth) }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedYear == nil)
            }
        }
        .frame(width: 240)
        .padding(14)
        .onAppear { editing = true }
    }
}

struct MonthDay: View {
    @Environment(\.appLanguage) private var language
    let day: MonthLayout.Day
    let height: CGFloat
    let model: AgendaModel

    // Plain SwiftUI buttons can also fire on a secondary mouse-up on macOS.
    // Leave secondary clicks inert, while retaining keyboard activation.
    private var isSecondaryClick: Bool {
        guard let event = NSApp.currentEvent else { return false }
        switch event.type {
        case .rightMouseDown, .rightMouseUp: return true
        case .leftMouseDown, .leftMouseUp: return event.modifierFlags.contains(.control)
        default: return false
        }
    }

    private var calendar: Calendar { model.calendar }
    private var isToday: Bool { day.id == model.today }
    private var selected: Bool { day.id == model.selection }
    private var fullDate: String {
        day.id.formatted(Date.FormatStyle(date: .complete, time: .omitted, locale: language.locale,
                                          calendar: calendar, timeZone: calendar.timeZone))
    }

    private func dateLabel(compact: Bool) -> some View {
        let number = calendar.component(.day, from: day.id)
        let month = calendar.shortStandaloneMonthSymbols[calendar.component(.month, from: day.id) - 1]
        return HStack(alignment: .firstTextBaseline, spacing: compact ? 2 : 4) {
            Text(month)
                .font(.system(size: compact ? 11 : 12, weight: number == 1 ? .semibold : .medium))
                .foregroundStyle(isToday ? Color.white : number == 1 ? .primary : .secondary)
            Text(number, format: .number)
                .font(.system(size: 17, weight: selected || isToday ? .bold : .semibold).monospacedDigit())
                .foregroundStyle(isToday ? Color.white : selected ? .eventsAccent : .primary)
        }
        .lineLimit(1).fixedSize()
        .padding(.horizontal, compact ? 4 : 6)
        .frame(height: 25)
        .background(isToday ? Color.eventsAccent : .clear, in: Capsule())
    }

    var body: some View {
        GeometryReader { geometry in
            cell(compact: geometry.size.width < 124)
        }
        .frame(height: height)
    }

    private func cell(compact: Bool) -> some View {
        let visible = day.visibleCount(height: height)
        let overflow = day.events.count - visible
        let used = day.events.prefix(visible).reduce(MonthLayout.header) {
            $0 + MonthLayout.cardHeight($1) + MonthLayout.spacing
        }
        let wrapTitles = height - used >= MonthLayout.extraTitleLine * CGFloat(visible)
        return ZStack(alignment: .topLeading) {
            // Date, overflow and event actions are siblings. Clicking an event
            // never triggers the date button underneath it.
            Button {
                if !isSecondaryClick { model.select(day.id) }
            } label: {
                Color.clear.contentShape(Rectangle())
            }
            .accessibilityLabel(isToday ? language("Today, \(fullDate)", "今天，\(fullDate)") : fullDate)
            .accessibilityValue(language(day.events.count == 1 ? "1 event" : "\(day.events.count) events",
                                         "\(day.events.count) 个日程"))
            .accessibilityHint(language("Select this date", "选择此日期"))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(summary)

            VStack(alignment: .leading, spacing: MonthLayout.spacing) {
                HStack(spacing: compact ? 1 : 3) {
                    dateLabel(compact: compact).allowsHitTesting(false).accessibilityHidden(true)
                    Spacer(minLength: 0)
                    if overflow > 0 {
                        Button {
                            if !isSecondaryClick { model.openDay(day.id) }
                        } label: {
                            ViewThatFits(in: .horizontal) {
                                Text(language("+\(overflow) more", "另有 \(overflow) 项")).fixedSize()
                                Text("+\(overflow)").lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.eventsAccent)
                            .padding(.trailing, 3)
                            .frame(height: 26)
                            .contentShape(Rectangle())
                        }
                        .help(language("Show all events on \(fullDate)", "查看\(fullDate)的全部日程"))
                    } else if isToday {
                        Text(language("Today", "今天"))
                            .font(.system(size: compact ? 10 : 12, weight: .bold)).foregroundStyle(Color.eventsAccent)
                            .lineLimit(1).minimumScaleFactor(0.8).padding(.trailing, compact ? 2 : 4)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .frame(height: 26)
                ForEach(day.events.prefix(visible)) { event in
                    let info = description(of: event)
                    let action = selected ? language("Show event details", "查看日程详情")
                                          : language("Select this date first", "先选择此日期")
                    Button {
                        if !isSecondaryClick { model.openEvent(event, on: day.id) }
                    } label: {
                        MonthEvent(event: event, time: previewTime(event, compact: compact),
                                   wrapTitle: wrapTitles, compact: compact, selected: selected)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(info)
                    .accessibilityHint(action)
                    .help("\(info)\n\(action)")
                }
            }
            .padding(.horizontal, 4).padding(.top, 2)
        }
        .buttonStyle(.plain)
        .frame(height: height)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5).allowsHitTesting(false)
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 0.5).allowsHitTesting(false)
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.eventsAccent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }

    private func previewTime(_ event: CalendarEvent, compact: Bool) -> String {
        // A 24-hour range fits even the narrowest card. Preserve localized
        // all-day and continuation labels and the full times in the tooltip.
        guard compact, !event.isAllDay, event.start >= day.id, event.end > event.start,
              let dayEnd = calendar.dateInterval(of: .day, for: day.id)?.end, event.end <= dayEnd else {
            return event.previewTime(on: day.id, calendar: calendar, language: language)
        }
        func time(_ date: Date) -> String {
            if date == dayEnd { return "24:00" }
            return String(format: "%02d:%02d", calendar.component(.hour, from: date),
                          calendar.component(.minute, from: date))
        }
        return "\(time(event.start))–\(time(event.end))"
    }

    private func description(of event: CalendarEvent) -> String {
        [event.previewTime(on: day.id, calendar: calendar, language: language), event.title, event.shortLocation]
            .compactMap { $0 }.joined(separator: "  ·  ")
    }

    private var summary: String {
        let items = day.events.prefix(8).map { description(of: $0) }
        return ([fullDate] + items).joined(separator: "\n")
    }
}

private struct MonthEvent: View {
    let event: CalendarEvent
    let time: String
    let wrapTitle: Bool
    let compact: Bool
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        let color = event.calendar.color.swiftUI
        let height = MonthLayout.cardHeight(event)
        VStack(alignment: .leading, spacing: 0) {
            if event.isAllDay {
                HStack(spacing: compact ? 3 : 4) {
                    Image(systemName: "sun.max.fill").font(.system(size: compact ? 9 : 10))
                        .accessibilityLabel(time).accessibilityHidden(!compact)
                    title.frame(maxWidth: .infinity, alignment: .leading)
                    if !compact {
                        Text(time).font(.system(size: 10, weight: .semibold)).fixedSize()
                    }
                }
            } else {
                title
                Text(time)
                    .font(.system(size: 11).monospacedDigit())
                    .minimumScaleFactor(0.78)
                    .foregroundStyle(.primary.opacity(0.85))
            }
            if let location = event.shortLocation {
                HStack(spacing: 2) {
                    Image(systemName: "mappin").font(.system(size: 9))
                    Text(location).font(.system(size: 11))
                }
                .foregroundStyle(event.isAllDay ? ribbonText : .secondary)
            }
        }
        .lineLimit(1)
        .padding(.leading, event.isAllDay ? 5 : 7).padding(.trailing, event.isAllDay ? 5 : 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: height, maxHeight: height + (wrapTitle ? MonthLayout.extraTitleLine : 0))
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(event.isAllDay ? ribbonText : Color.primary)
        .background(event.isAllDay ? color : color.opacity(0.13))
        .overlay(alignment: .leading) {
            if !event.isAllDay { Rectangle().fill(color).frame(width: 3) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Color.primary.opacity(selected && hovering ? 0.36 : 0), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onHover { hovering = $0 }
    }

    private var ribbonText: Color { event.calendar.color.prefersWhiteText ? .white : .black }

    private var title: some View {
        Text(event.title)
            .font(.system(size: compact ? 11 : 12, weight: .semibold))
            .lineLimit(wrapTitle ? 2 : 1)
            .multilineTextAlignment(.leading)
    }
}
