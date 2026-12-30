import SwiftUI

enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case chinese = "zh-Hans"

    static var preferred: Self {
        Locale.preferredLanguages.first?.hasPrefix("zh") == true ? .chinese : .english
    }

    var locale: Locale {
        Locale(identifier: self == .chinese ? "zh_Hans_CN" : "en_US")
    }

    func callAsFunction(_ english: String, _ chinese: String) -> String {
        self == .chinese ? chinese : english
    }

    func calendar(from source: Calendar) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = source.timeZone
        calendar.locale = locale
        calendar.firstWeekday = 2
        return calendar
    }
}

extension EnvironmentValues {
    @Entry var appLanguage: AppLanguage = .english
}

extension View {
    func localized(for model: AgendaModel) -> some View {
        self.environment(\.appLanguage, model.language)
            .environment(\.locale, model.language.locale)
            .environment(\.calendar, model.calendar)
            .environment(\.timeZone, model.calendar.timeZone)
            .tint(Color.eventsAccent)
    }
}
