import AppKit

struct MenuBarPreferences: Codable, Equatable {
    enum TimeStyle: String, Codable { case countdown, startTime }
    enum TitleWidth: Int, Codable, CaseIterable {
        case hidden = 0, short = 76, medium = 122, long = 182
    }
    enum Lead: Int, Codable, CaseIterable {
        case quarterHour = 15, halfHour = 30, hour = 60, twoHours = 120, fourHours = 240, eightHours = 480
        case twentyFourHours = 1440, thirtySixHours = 2160

        var duration: TimeInterval { TimeInterval(rawValue * 60) }

        func label(_ language: AppLanguage) -> String {
            if rawValue < 60 { return language("\(rawValue) minutes", "\(rawValue) 分钟") }
            let hours = rawValue / 60
            return language(hours == 1 ? "1 hour" : "\(hours) hours", "\(hours) 小时")
        }
    }

    var enabled = true
    var lead = Lead.hour
    var timeStyle = TimeStyle.countdown
    var titleWidth = TitleWidth.medium
    var leadTime: TimeInterval { lead.duration }
    static let maximumLeadTime = Lead.allCases.map(\.duration).max() ?? 0
}

/// The menu and the settings preview share the same sizing and formatting.
struct MenuBarReminder {
    static var font: NSFont { .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular) }
    let text: String
    let description: String

    init(title: String, start: Date, now: Date, calendar: Calendar,
         language: AppLanguage, preferences: MenuBarPreferences) {
        let raw = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let fullTitle = raw.isEmpty ? language("Untitled event", "无标题日程") : raw
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: language.locale,
                                    calendar: calendar, timeZone: calendar.timeZone).format(start)
        let when: String
        if calendar.isDate(start, inSameDayAs: now) {
            when = time
        } else if let tomorrow = calendar.dateInterval(of: .day, for: now)?.end,
                  calendar.isDate(start, inSameDayAs: tomorrow) {
            when = language("Tomorrow \(time)", "明天 \(time)")
        } else {
            let weekday = Date.FormatStyle(locale: language.locale, calendar: calendar,
                                           timeZone: calendar.timeZone).weekday(.abbreviated).format(start)
            when = language("\(weekday) \(time)", "后天 \(time)")
        }
        let stamp = preferences.timeStyle == .countdown
            ? Self.countdown(seconds: start.timeIntervalSince(now), language: language) : when
        if preferences.titleWidth == .hidden {
            text = stamp
            description = language("Next event · \(when)", "下一项日程 · \(when)")
        } else {
            text = Self.clipped(fullTitle, width: CGFloat(preferences.titleWidth.rawValue)) + " · " + stamp
            description = fullTitle + " · " + when
        }
    }

    private static func countdown(seconds: TimeInterval, language: AppLanguage) -> String {
        if seconds < 60 { return language("in <1m", "不到1分钟后") }
        let minutes = Int(ceil(seconds / 60))
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return language("in \(m)m", "\(m)分钟后") }
        if m == 0 { return language("in \(h)h", "\(h)小时后") }
        return language("in \(h)h \(m)m", "\(h)小时\(m)分钟后")
    }

    // Measure the rendered width so Chinese text and emoji stay within the
    // same budget as English. Swift's prefix preserves complete characters.
    private static func clipped(_ title: String, width: CGFloat) -> String {
        let attributes = [NSAttributedString.Key.font: font]
        func fits(_ text: String) -> Bool {
            (text as NSString).size(withAttributes: attributes).width <= width
        }
        if fits(title) { return title }
        var low = 0, high = min(80, title.count)
        while low < high {
            let mid = (low + high + 1) / 2
            if fits(String(title.prefix(mid)) + "…") { low = mid }
            else { high = mid - 1 }
        }
        return title.prefix(low).trimmingCharacters(in: .whitespaces) + "…"
    }
}
