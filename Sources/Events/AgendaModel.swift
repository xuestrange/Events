import Foundation
import Observation

@MainActor @Observable
final class AgendaModel {
    private let store: any CalendarClient
    private let preferences: UserDefaults?
    private static let languageKey = "displayLanguage"
    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            preferences?.set(language.rawValue, forKey: Self.languageKey)
            calendar = language.calendar(from: calendar)
            if isOpen { refresh() }
        }
    }
    private static let hiddenKey = "hiddenCalendars"
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    @ObservationIgnored private var loadedRange: DateInterval?
    @ObservationIgnored private var pendingRange: DateInterval?
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var tracksNextEvent = false
    @ObservationIgnored private var upcomingTask: Task<Void, Never>?
    private var upcomingEvents: [CalendarEvent] = []
    private static let menuBarKey = "menuBarPreferences"
    var menuBar: MenuBarPreferences {
        didSet {
            guard menuBar != oldValue else { return }
            preferences?.set(try? JSONEncoder().encode(menuBar), forKey: Self.menuBarKey)
            if tracksNextEvent && menuBar.enabled != oldValue.enabled { refreshUpcoming() }
        }
    }

    private(set) var calendar: Calendar
    private(set) var now: Date
    private(set) var selection: Date
    private(set) var access: CalendarAccess
    private(set) var sources: [CalendarSource] = []
    private(set) var hidden: Set<String>
    private(set) var grouped: [Date: [CalendarEvent]] = [:]
    private enum MonthLoad { case reload, navigate, scroll }
    private var loading: MonthLoad?
    var isLoading: Bool { loading != nil }
    var showsLoadingIndicator: Bool { isLoading && loading != .scroll }
    private(set) var requesting = false
    private var loadIssue: (any Error)?
    private var saveIssue: (any Error)?
    var loadError: String? { loadIssue.map(message) }
    var saveError: String? { saveIssue.map(message) }

    private func message(_ error: any Error) -> String {
        (error as? CalendarStoreError)?.message(language) ?? error.localizedDescription
    }

    // A visible date may belong to the previous or next month. Selecting it
    // should not move the grid underneath the pointer.
    private(set) var displayedMonth: Date
    // The popover can reuse a partially scrolled month even when the dates
    // haven't changed. Advance this only for an explicit scroll reset.
    private(set) var monthJumpID = 0
    enum Panel { case day, week }
    enum Layout { case access, settings, month }
    private(set) var panel: Panel?
    private(set) var showingSettings = false
    var layout: Layout {
        if showingSettings { return .settings }
        if access != .full { return .access }
        return .month
    }
    var hasPopup: Bool { detail != nil || draft != nil || panel != nil }
    private var canPresent: Bool { isOpen && layout == .month && store.access == .full }
    private(set) var pausedDraft: EventDraft?
    var draft: EventDraft? {
        didSet {
            saveIssue = nil
            guard let draft, !calendar.isDate(selection, inSameDayAs: draft.start) else { return }
            selection = calendar.startOfDay(for: draft.start)
            displayedMonth = selection
            if access == .full { refreshMonth(.navigate) }
        }
    }
    var detail: CalendarEvent?

    init(store: any CalendarClient, calendar: Calendar = .current, now: Date = .now,
         preferences: UserDefaults? = nil) {
        let language = preferences?.string(forKey: Self.languageKey).flatMap(AppLanguage.init(rawValue:)) ?? .preferred
        menuBar = preferences?.data(forKey: Self.menuBarKey).flatMap {
            try? JSONDecoder().decode(MenuBarPreferences.self, from: $0)
        } ?? MenuBarPreferences()
        self.language = language
        self.store = store
        self.calendar = language.calendar(from: calendar)
        self.now = now
        let day = calendar.startOfDay(for: now)
        selection = day
        displayedMonth = day
        self.preferences = preferences
        hidden = Set(preferences?.stringArray(forKey: Self.hiddenKey) ?? [])
        access = store.access
        store.observeChanges { [weak self] in self?.scheduleRefresh() }
    }

    private var math: CalendarMath { CalendarMath(calendar: calendar) }
    var grid: [Date] { math.monthGrid(containing: displayedMonth) }
    var week: [Date] { math.days(starting: selection, count: 7) }
    var today: Date { calendar.startOfDay(for: now) }
    var nextMenuBarEvent: CalendarEvent? {
        guard menuBar.enabled, access == .full else { return nil }
        let limit = now.addingTimeInterval(menuBar.leadTime)
        return upcomingEvents.first { $0.start > now && $0.start <= limit && !hidden.contains($0.calendar.id) }
    }

    var writable: [CalendarSource] { sources.filter(\.writable) }
    var allHidden: Bool { !sources.isEmpty && sources.allSatisfy { hidden.contains($0.id) } }

    func events(on day: Date) -> [CalendarEvent] {
        guard let events = grouped[day] else { return [] }
        return hidden.isEmpty ? events : events.filter { !hidden.contains($0.calendar.id) }
    }

    func startTrackingNextEvent() {
        guard !tracksNextEvent else { return }
        tracksNextEvent = true
        refreshUpcoming()
    }

    func show(now: Date = .now, calendar: Calendar = .current, settings: Bool = false) {
        closePanel()
        isOpen = true
        self.now = now
        self.calendar = language.calendar(from: calendar)
        showingSettings = settings
        selection = today
        displayedMonth = today
        monthJumpID &+= 1
        refresh()
    }

    func openSettings() {
        closePanel()
        showingSettings = true
    }
    func closeSettings() { showingSettings = false }

    func closePanel() {
        pauseDraft()
        detail = nil
        panel = nil
    }

    func toggleWeek() {
        guard canPresent, draft == nil else { return }
        detail = nil
        panel = panel == .week ? nil : .week
    }

    func hide() {
        isOpen = false
        closePanel()
        if !tracksNextEvent || !menuBar.enabled { changeTask?.cancel() }
        cancelMonthLoad()
    }

    func tick(now: Date = .now, calendar: Calendar = .current, forceRefresh: Bool = false) {
        let calendar = language.calendar(from: calendar)
        // Today can remain selected while the user browses a different month.
        let followingToday = selection == today &&
            self.calendar.isDate(displayedMonth, equalTo: today, toGranularity: .month)
        let newContext = self.calendar != calendar
        let newDay = today != calendar.startOfDay(for: now)
        self.now = now
        guard forceRefresh || newContext || newDay || access != store.access else { return }
        self.calendar = calendar
        if followingToday && !hasPopup {
            selection = today
            displayedMonth = today
        } else {
            selection = calendar.startOfDay(for: selection)
            displayedMonth = calendar.startOfDay(for: displayedMonth)
        }
        refresh()
    }

    func select(_ day: Date) {
        moveSelection(to: day, keepVisibleMonth: true)
    }

    func openDay(_ day: Date) {
        guard canPresent else { return }
        select(day)
        panel = .day
    }

    func openEvent(_ event: CalendarEvent, on day: Date) {
        guard canPresent, !hasPopup else { return }
        // A multi-day event can appear in several cells. Use the clicked
        // cell's date, even when the event started on a different day.
        guard calendar.isDate(selection, inSameDayAs: day) else {
            select(day)
            return
        }
        detail = event
    }

    func goToToday() {
        moveSelection(to: today)
        monthJumpID &+= 1
    }

    private func moveSelection(to day: Date, keepVisibleMonth: Bool = false) {
        closePanel()
        selection = calendar.startOfDay(for: day)
        // The scrolling document contains the current month and both adjacent
        // months. Explicit navigation and more distant dates change the page.
        if !keepVisibleMonth || !isAdjacentMonth(selection) {
            displayedMonth = selection
        }
        if access == .full { refreshMonth(.navigate) }
    }

    private func isAdjacentMonth(_ day: Date) -> Bool {
        guard let from = calendar.dateInterval(of: .month, for: displayedMonth)?.start,
              let to = calendar.dateInterval(of: .month, for: day)?.start,
              let distance = calendar.dateComponents([.month], from: from, to: to).month else { return false }
        return abs(distance) == 1
    }

    func changeMonth(_ delta: Int) {
        if let day = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            browse(to: day, selectDay: true)
        }
    }

    func jump(to day: Date) {
        browse(to: day, selectDay: true)
        monthJumpID &+= 1
    }

    // Scrolling supplies the date at the viewport's center to update the
    // header and event query. Only explicit month navigation selects it.
    func browse(to day: Date, selectDay: Bool = false) {
        guard MonthScrollLayout.isSupported(day, calendar: calendar),
              !calendar.isDate(day, equalTo: displayedMonth, toGranularity: .month) else { return }
        if selectDay && draft == nil {
            moveSelection(to: day)
        } else {
            displayedMonth = calendar.startOfDay(for: day)
            refreshMonth(selectDay ? .navigate : .scroll)
        }
    }

    func toggle(_ source: CalendarSource) {
        if !hidden.insert(source.id).inserted { hidden.remove(source.id) }
        persistFilters()
    }

    func setAllVisible(_ visible: Bool) {
        hidden = visible ? [] : Set(sources.map(\.id))
        persistFilters()
    }

    private func persistFilters() {
        preferences?.set(hidden.sorted(), forKey: Self.hiddenKey)
        if let detail, hidden.contains(detail.calendar.id) { self.detail = nil }
    }

    func requestAccess() async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        do {
            try await store.requestAccess()
            refresh()
        } catch {
            refresh()
            loadIssue = error
        }
    }

    // The scrolling document shows three months. Keep another month on
    // either side, including partial weeks and the last date's 7-day agenda.
    private func monthRange(neighbors: Int) -> DateInterval? {
        guard let month = calendar.dateInterval(of: .month, for: displayedMonth),
              let first = calendar.date(byAdding: .month, value: -neighbors, to: month.start),
              let limit = calendar.date(byAdding: .month, value: neighbors, to: month.end),
              let start = calendar.date(byAdding: .day, value: -6, to: first),
              let end = calendar.date(byAdding: .day, value: 12, to: limit) else { return nil }
        return DateInterval(start: calendar.startOfDay(for: start), end: calendar.startOfDay(for: end))
    }

    private func scheduleRefresh() {
        guard isOpen || (tracksNextEvent && menuBar.enabled) else { return }
        changeTask?.cancel()
        changeTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            self?.refresh()
        }
    }

    // Cover every possible lead time until the next local midnight refresh.
    // The lead is elapsed time even when the local day is 23 or 25 hours.
    private func refreshUpcoming() {
        upcomingTask?.cancel()
        guard tracksNextEvent, menuBar.enabled, store.access == .full,
              let day = calendar.dateInterval(of: .day, for: now) else {
            upcomingEvents = []
            return
        }
        let range = DateInterval(start: day.start, end: day.end.addingTimeInterval(MenuBarPreferences.maximumLeadTime))
        upcomingTask = Task { [weak self, store] in
            let events = try? await store.events(in: range)
            guard !Task.isCancelled, let self else { return }
            guard store.access == .full, let events else {
                self.upcomingEvents = []
                return
            }
            self.upcomingEvents = events.filter { !$0.isAllDay && $0.start >= range.start && $0.start < range.end }
                .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        }
    }

    func refresh() {
        refreshUpcoming()
        refreshMonth(.reload)
    }

    private func cancelMonthLoad() {
        loadTask?.cancel()
        loadTask = nil
        pendingRange = nil
        loading = nil
    }

    private func refreshMonth(_ reason: MonthLoad) {
        let currentAccess = store.access
        let reload = reason == .reload || currentAccess != access
        if currentAccess != access { access = currentAccess }
        if loadIssue != nil { loadIssue = nil }
        guard access == .full else {
            cancelMonthLoad()
            upcomingTask?.cancel()
            upcomingEvents = []
            closePanel()
            sources = []
            grouped = [:]
            loadedRange = nil
            return
        }
        guard isOpen else { return }
        if reload {
            // EventKit changes, saves, context changes and explicit refreshes
            // invalidate even dates we already hold. Keep the grid until replacement.
            loadedRange = nil
            sources = store.calendars()
        } else if let required = monthRange(neighbors: 1) {
            if loadedRange?.covers(required) == true {
                if pendingRange != nil { cancelMonthLoad() }
                return
            }
            if pendingRange?.covers(required) == true { return }
        }
        guard let target = monthRange(neighbors: 2) else { cancelMonthLoad(); return }
        loadTask?.cancel()
        let request = target.missingEdge(outside: loadedRange)
        let untitled = language("Untitled event", "无标题日程")
        pendingRange = target
        loading = reason
        loadTask = Task { [weak self, store, math] in
            do {
                if reason == .scroll { try await Task.sleep(for: .milliseconds(100)) }
                try Task.checkCancellation()
                let snapshot = try await store.events(in: request)
                try Task.checkCancellation()
                var groups = try await math.grouped(snapshot, in: request, untitled: untitled)
                try Task.checkCancellation()
                guard let self else { return }
                guard store.access == .full else { self.refresh(); return }
                if request != target {
                    // Merge whole days. An event spanning the seam appears once
                    // on each side, even if EventKit returned it in both queries.
                    for (day, events) in self.grouped where day >= target.start && day < target.end {
                        groups[day] = events
                    }
                }
                if self.grouped != groups { self.grouped = groups }
                self.loadedRange = target
                if let detail = self.detail {
                    self.detail = self.events(on: self.selection).first { $0.id == detail.id }
                }
                self.pendingRange = nil
                self.loading = nil
            } catch {
                guard !Task.isCancelled, let self else { return }
                if store.access != .full { self.refresh(); return }
                self.pendingRange = nil
                self.loading = nil
                self.loadIssue = error
            }
        }
    }

    func newEvent(on day: Date) {
        guard canPresent, draft == nil else { return }
        let options = writable
        guard !options.isEmpty else { return }
        select(day)
        let defaultID = store.defaultCalendarID
        let visible = options.filter { !hidden.contains($0.id) }
        let preferred = visible.first { $0.id == defaultID } ?? visible.first
            ?? options.first { $0.id == defaultID } ?? options.first
        saveIssue = nil
        draft = EventDraft.suggested(on: day, now: now, calendarID: preferred?.id ?? "", calendar: calendar)
    }

    // Dismissing an empty editor must not replace a typed draft.
    private func pauseDraft() {
        guard let draft else { return }
        if [draft.title, draft.location, draft.notes].contains(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) {
            pausedDraft = draft
        }
        self.draft = nil
    }

    func resumeDraft() {
        guard canPresent, draft == nil, let pausedDraft else { return }
        moveSelection(to: pausedDraft.start)
        self.pausedDraft = nil
        draft = pausedDraft
    }

    func cancelDraft() {
        draft = nil
        closePanel()
    }

    func save() {
        guard let draft, draft.isValid else { return }
        do {
            try store.save(draft)
            if hidden.remove(draft.calendarID) != nil { persistFilters() }
            cancelDraft()
            refresh()
        } catch {
            saveIssue = error
            if store.access != .full { refresh() }
            else { sources = store.calendars() }
        }
    }
}

private extension DateInterval {
    func covers(_ other: DateInterval) -> Bool {
        start <= other.start && end >= other.end
    }

    // A sliding window normally gains just one contiguous strip of days.
    // For a distant jump or a full refresh, read the whole new window.
    func missingEdge(outside cached: DateInterval?) -> DateInterval {
        guard let cached else { return self }
        if cached.start <= start, start < cached.end, cached.end < end {
            return DateInterval(start: cached.end, end: end)
        }
        if start < cached.start, cached.start < end, end <= cached.end {
            return DateInterval(start: start, end: cached.start)
        }
        return self
    }
}
