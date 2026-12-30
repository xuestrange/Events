// Build with Tools/check-popover.sh. Uses its own NSApplication run loop and
// in-memory calendar. The previews only contain this popover's own content view.
import AppKit
import ServiceManagement
import SwiftUI

@main @MainActor
private final class CheckPopover: NSObject, NSApplicationDelegate {
    private var sawSettings = false
    private var openedLinks: [URL] = []
    private var openingAnimation: Bool?

    @objc private func willShowPopover(_ notification: Notification) {
        openingAnimation = (notification.object as? NSPopover)?.animates
    }

    @objc private func menuTracking(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu,
              menu.items.first?.title == "Settings…" else { return }
        sawSettings = true
        perform(#selector(selectSettings(_:)), with: menu, afterDelay: 0.05,
                inModes: [.eventTracking, .default])
    }

    @objc private func selectSettings(_ menu: NSMenu) {
        menu.cancelTrackingWithoutAnimation()
        menu.performActionForItem(at: 0)
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = CheckPopover()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do {
                try await exercisePopover()
                print("Event details, link handling, toolbar creation, dismissal, fixed grid, keyboard, save and cancel passed.")
                exit(EXIT_SUCCESS)
            } catch {
                print("Popover check failed", error)
                exit(EXIT_FAILURE)
            }
        }
    }

    private func verify(_ condition: Bool, line: UInt = #line) throws {
        guard condition else {
            print("Unmet expectation at line", line)
            throw CocoaError(.coderInvalidValue)
        }
    }

    private func unwrap<T>(_ value: T?, line: UInt = #line) throws -> T {
        guard let value else {
            print("Missing value at line", line)
            throw CocoaError(.coderValueNotFound)
        }
        return value
    }

    private func exercisePopover() async throws {
        let client = ExampleClient()
        let loginService = ExampleLoginService()
        let loginItem = LoginItem(service: loginService)
        let model = AgendaModel(store: client)
        model.language = .english
        // Intercept link activations. No test URL is sent to a browser or another app.
        // The 15-second refresh must use the fixture date even on a slow run.
        let status = StatusController(model: model, now: { client.now }, loginItem: loginItem, openURL: OpenURLAction { [weak self] url in
            self?.openedLinks.append(url)
            return .handled
        })
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(willShowPopover(_:)),
                           name: NSPopover.willShowNotification, object: status.popover)
        defer {
            center.removeObserver(self)
            status.popover.close()
            NSStatusBar.system.removeStatusItem(status.item)
        }
        let button = try unwrap(status.item.button)
        func openPopover() async throws {
            openingAnimation = nil
            button.performClick(nil)
            let deadline = ContinuousClock.now + .seconds(2)
            while (!status.popover.isShown || status.popover.animates) && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            try verify(status.popover.isShown && !status.popover.animates)
            try verify(openingAnimation == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            try await Task.sleep(for: .milliseconds(80))
        }
        func hasCalendarIcon() -> Bool {
            button.image === MenuBarIcon.image && MenuBarIcon.image.isTemplate
                && MenuBarIcon.image.size == NSSize(width: 18, height: 18)
                && button.imagePosition == (button.title.isEmpty ? .imageOnly : .imageLeading)
        }
        try await Task.sleep(for: .milliseconds(450))
        try verify(button.window?.isVisible == true)
        try verify(hasCalendarIcon() && button.title.isEmpty)
        try verify(status.popover.behavior == .transient)
        // The interactive app dismisses on outside clicks. Suppress that behavior
        // during capture so activity elsewhere on the Mac cannot close the fixture.
        status.popover.behavior = .applicationDefined
        try await openPopover()
        try verify(!status.popover.isDetached)
        print("Opening respects Reduce Motion. Dismissal is immediate.")
        let view = try unwrap(status.popover.contentViewController?.view)
        try verify(view.bounds.width == 420)
        func mouse(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat, in target: NSView? = nil, modifiers: NSEvent.ModifierFlags = []) throws {
            let view = target ?? view
            let window = try unwrap(view.window)
            let point = view.convert(NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil)
            let event = try unwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
            NSApp.postEvent(event, atStart: false)
        }
        func click(_ x: CGFloat, _ y: CGFloat, right: Bool = false, control: Bool = false) async throws {
            let flags: NSEvent.ModifierFlags = control ? .control : []
            try mouse(right ? .rightMouseDown : .leftMouseDown, x: x, y: y, modifiers: flags)
            try mouse(right ? .rightMouseUp : .leftMouseUp, x: x, y: y, modifiers: flags)
            try await Task.sleep(for: .milliseconds(280))
        }
        func editorFrame() -> CGRect {
            let size = PanelGeometry.editorSize(in: view.bounds.size)
            return CGRect(x: (view.bounds.width - size.width) / 2, y: (view.bounds.height - size.height) / 2,
                          width: size.width, height: size.height)
        }
        func focusTestWindow() async throws {
            // An inactive window can use the first mouse-down to regain focus.
            if !NSApp.isActive || view.window?.isKeyWindow != true {
                print("Restoring test window focus")
                NSApp.activate()
                view.window?.makeKey()
                try await Task.sleep(for: .milliseconds(280))
            }
            try verify(NSApp.isActive && view.window?.isKeyWindow == true)
        }
        func drag(from start: Double, to end: Double) async throws {
            try await focusTestWindow()
            let frame = editorFrame()
            func send(_ type: NSEvent.EventType, hour: Double) throws {
                let x = frame.minX + 20 + (frame.width - 40) * hour / 24
                try mouse(type, x: x, y: frame.minY + 177)
            }
            try send(.leftMouseDown, hour: start)
            // Give AppKit real pointer samples across several display frames.
            try await Task.sleep(for: .milliseconds(30))
            for step in 1...12 {
                try send(.leftMouseDragged, hour: start + (end - start) * Double(step) / 12)
                try await Task.sleep(for: .milliseconds(14))
            }
            try send(.leftMouseUp, hour: end)
            try await Task.sleep(for: .milliseconds(300))
        }
        func sendCommand(_ key: String, code: UInt16, modifiers: NSEvent.ModifierFlags = .command) throws {
            let window = try unwrap(view.window)
            let event = try unwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
            ))
            if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        }
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("dist/Previews", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        print("Preview directory: \(output.path)")
        func capture(_ name: String, dark: Bool = false) async throws {
            view.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try await Task.sleep(for: .milliseconds(260))
            let bitmap = try unwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let data = try unwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: output.appendingPathComponent("\(name).png"))
        }
        try await capture("Access")
        try verify(button.title.isEmpty && status.item.length == NSStatusItem.squareLength)
        await model.requestAccess()
        model.show(now: client.now)
        try await capture("Month")
        let monthWidth = view.bounds.width
        try verify(monthWidth > 700 && model.panel == nil)
        try verify(model.events(on: model.today).count == 4)
        center.addObserver(self, selector: #selector(menuTracking(_:)), name: NSMenu.didBeginTrackingNotification,
                           object: nil)
        let statusWindow = try unwrap(button.window)
        let anchor = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            let click = try unwrap(NSEvent.mouseEvent(
                with: type, location: anchor, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: statusWindow.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            NSApp.postEvent(click, atStart: false)
        }
        try await Task.sleep(for: .milliseconds(450))
        try verify(sawSettings)
        try verify(model.showingSettings && view.bounds.width == 420)
        try await capture("Settings")
        try verify(loginService.status == .notRegistered)
        try await focusTestWindow()
        try await click(380, 137)
        try verify(loginService.status == .enabled && loginItem.isEnabled)
        model.language = .chinese
        try await capture("SettingsChinese")
        try await focusTestWindow()
        try await click(380, 137)
        try verify(loginService.status == .notRegistered && !loginItem.isEnabled)
        print("Launch at Login switched on and off using a test service.")
        // Coffee is ten minutes away. Ignore the all-day event and the
        // design review already in progress.
        try verify(hasCalendarIcon() && button.title == "Coffee with Maya · 10分钟后")
        try await click(255, 28)
        model.menuBar.lead = .thirtySixHours
        try await capture("MenuBarChinese")
        try await click(380, 84)
        try verify(!model.menuBar.enabled && hasCalendarIcon() && button.title.isEmpty)
        try verify(status.item.length == NSStatusItem.squareLength)
        try await click(380, 84)
        try verify(model.menuBar.enabled)
        model.language = .english
        model.menuBar.lead = .twentyFourHours
        try await capture("MenuBar")
        print("Reminder menu item", button.title, button.bounds.width, "calendar icon", hasCalendarIcon())
        try verify(button.title == "Coffee with Maya · in 10m")
        try verify(hasCalendarIcon() && button.bounds.width > 130)
        model.menuBar.titleWidth = .hidden
        try await Task.sleep(for: .milliseconds(160))
        try verify(hasCalendarIcon() && button.title == "in 10m" && button.toolTip?.contains("Maya") == false)
        model.menuBar.timeStyle = .startTime
        try await Task.sleep(for: .milliseconds(160))
        try verify(hasCalendarIcon() && button.title.contains("10:30"))
        model.menuBar = MenuBarPreferences()
        model.language = .chinese
        try await Task.sleep(for: .milliseconds(200))
        try verify(hasCalendarIcon() && button.title == "Coffee with Maya · 10分钟后")
        print("Verified the agenda icon, next event, private title, time styles and icon-only state.")
        // Keep the anchor width fixed during the remaining language switches
        // so the window position checks measure only the popup interactions.
        model.menuBar.enabled = false
        model.closeSettings()
        try await capture("MonthChinese")
        model.language = .english
        try await Task.sleep(for: .milliseconds(350))
        func monthScroll(_ root: NSView) -> NSScrollView? {
            if let scroll = root as? NSScrollView, scroll.identifier?.rawValue == "EventsMonthScroll" {
                return scroll
            }
            for child in root.subviews {
                if let scroll = monthScroll(child) { return scroll }
            }
            return nil
        }
        func wheel(_ pixels: Int32) async throws {
            let scroll = try unwrap(monthScroll(view))
            let selected = model.selection
            let event = try unwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                           wheel1: pixels, wheel2: 0, wheel3: 0))
            scroll.scrollWheel(with: try unwrap(NSEvent(cgEvent: event)))
            try verify(!model.showsLoadingIndicator)
            try await Task.sleep(for: .milliseconds(90))
            try verify(model.selection == selected)
            let document = try unwrap(scroll.documentView)
            let viewport = scroll.contentView.bounds
            let visibleWeeks = document.subviews.filter { !$0.isHidden && $0.frame.intersects(viewport) }
                .sorted { $0.frame.minY < $1.frame.minY }
            var bottom = viewport.minY
            for week in visibleWeeks {
                try verify(week.frame.minY <= bottom + 0.5)
                bottom = week.frame.maxY
            }
            try verify(bottom >= viewport.maxY - 0.5)
        }
        let december = try unwrap(model.calendar.date(from: DateComponents(year: 2026, month: 12, day: 12)))
        model.select(december)
        try await Task.sleep(for: .milliseconds(350))
        try await capture("YearBoundary")
        let readsBeforeScroll = client.eventReads
        for _ in 0..<6 { try await wheel(-110) }
        print("Scrolled forward", model.displayedMonth)
        try verify(model.calendar.component(.year, from: model.displayedMonth) == 2027)
        try verify(!model.grid.contains(december) && model.selection == december)
        for _ in 0..<6 { try await wheel(110) }
        print("Scrolled back", model.displayedMonth)
        try verify(model.calendar.component(.year, from: model.displayedMonth) == 2026)
        try verify(model.grid.contains(december) && model.selection == december)
        try verify(client.eventReads == readsBeforeScroll)
        print("Scrolling across New Year and back preserved selection without another query.")
        // Scroll beyond the first document so recycled week views are on screen.
        for _ in 0..<6 { try await wheel(-400) }
        let february = try unwrap(model.calendar.date(from: DateComponents(year: 2027, month: 2, day: 1)))
        try verify(model.selection == december && model.displayedMonth >= february)
        func reopenOnToday() async throws {
            button.performClick(nil)
            try await Task.sleep(for: .milliseconds(180))
            try verify(!status.popover.isShown)
            try await openPopover()
            try verify(status.popover.isShown && !model.hasPopup)
            try verify(model.selection == model.today && model.displayedMonth == model.today)
            let calendarScroll = try unwrap(monthScroll(view))
            let expected = MonthScrollLayout(month: model.today, calendar: model.calendar,
                available: calendarScroll.contentView.bounds.height, events: model.events(on:))
            try verify(abs(calendarScroll.contentView.bounds.minY - expected.initialOffset) < 1)
        }
        try await reopenOnToday()
        let initialY = try unwrap(monthScroll(view)).contentView.bounds.minY
        try await wheel(-84)
        try verify(model.displayedMonth == model.today)
        let scrolledY = try unwrap(monthScroll(view)).contentView.bounds.minY
        try verify(abs(scrolledY - initialY) > 10)
        try await reopenOnToday()
        print("Reopening reset the selected date and scroll position after a year change and a partial scroll.")
        let scroll = try unwrap(monthScroll(view))
        let mainWindow = try unwrap(view.window)
        func screenGrid() -> CGRect {
            mainWindow.convertToScreen(scroll.convert(scroll.bounds, to: nil))
        }
        let initialGrid = screenGrid()
        let initialMonthFrame = mainWindow.frame
        try verify(model.calendar.firstWeekday == 2)
        try verify(view.bounds.width == monthWidth)
        let layout = MonthLayout(grid: model.grid, month: model.selection,
                                 calendar: model.calendar, events: model.events(on:))
        let heights = layout.heights(available: view.bounds.height - 91)
        let index = try unwrap(model.grid.firstIndex(of: model.selection))
        let x = 10 + (Double(index % 7) + 0.5) * (monthWidth - 20) / 7
        let y = 81 + heights.prefix(index / 7).reduce(0, +) + 16
        let tomorrow = model.week[1]
        let nextX = x + (monthWidth - 20) / 7
        try await focusTestWindow()
        try await click(nextX, y)
        try verify(model.selection == tomorrow && !model.hasPopup)
        try await capture("Today")

        // An event on an unselected day selects its date without opening.
        try await click(x, y + 26)
        try verify(!model.hasPopup && model.selection == model.today)
        try await click(nextX, y + 30)
        try verify(!model.hasPopup && model.selection == tomorrow)
        try await click(nextX, y + 30)
        try verify(model.detail?.title == "Dentist appointment")
        try await click(51, 119)
        try await click(x, y)
        try verify(!model.hasPopup && model.selection == model.today)
        // Once selected, clicking either type of event opens it immediately.
        try await click(x, y + 26)
        try verify(model.detail?.title == "Exhibition opening" && model.panel == nil)
        try verify(model.selection == model.today && model.draft == nil)
        try await capture("AllDay")
        try await click(51, 119)
        try verify(!model.hasPopup && model.selection == model.today)
        try await click(x, y + 60)
        try verify(model.detail?.title == "Project check-in" && model.panel == nil)
        try await capture("Detail")
        try verify(openedLinks.isEmpty)
        // The fixture has one inline link in the location, a dedicated URL,
        // and two separate note links. Click the rendered text itself.
        let destinations = [
            "https://example.com/map", "https://example.com/meet?room=12",
            "https://example.com/brief", "https://www.example.com/slides"
        ]
        // Block hardware pointer motion during this text hit test. The
        // synthetic events are addressed directly to the fixture window.
        mainWindow.ignoresMouseEvents = true
        // Let AppKit finish updating mouse tracking before the first link press.
        try await Task.sleep(for: .milliseconds(220))
        for offset in [0.0, 8.0] {
            for (dx, dy) in [(0.0, 19.0), (-33.0, 50.0), (30.0, 95.0), (-45.0, 112.0)] {
                try await focusTestWindow()
                let point = CGPoint(x: view.bounds.midX + dx + offset, y: view.bounds.midY + dy)
                try mouse(.leftMouseDown, x: point.x, y: point.y)
                try await Task.sleep(for: .milliseconds(70))
                try mouse(.leftMouseUp, x: point.x, y: point.y)
                try await Task.sleep(for: .milliseconds(380))
            }
            print("Intercepted sample URLs", openedLinks.map(\.absoluteString))
            try verify(openedLinks.map(\.absoluteString) == destinations)
            openedLinks.removeAll()
        }
        mainWindow.ignoresMouseEvents = false
        try verify(model.detail?.title == "Project check-in")
        try verify(mainWindow.frame == initialMonthFrame && screenGrid() == initialGrid)
        try verify(mainWindow.childWindows?.isEmpty ?? true)
        print("Direct clicks opened all-day and timed details without moving the calendar.")
        model.language = .chinese
        try await capture("Dark", dark: true)
        model.language = .english
        try await click(55, 123)
        try verify(!model.hasPopup)
        let moreX = nextX + (monthWidth - 20) / 14 - 22
        try await click(moreX, y)
        try verify(model.panel == .day && model.selection == tomorrow)
        try await capture("Agenda")
        try await click(45, 155)
        try verify(!model.hasPopup)

        // A secondary click on either a date or an event must not open an editor.
        let previousSelection = model.selection
        try await click(52, 98, right: true)
        try verify(!model.hasPopup && model.selection == previousSelection)
        try await click(nextX, y + 29, right: true)
        print("Event after secondary click: draft", model.draft != nil, "detail", model.detail != nil)
        try verify(!model.hasPopup)
        try await click(x, y, control: true)
        try verify(!model.hasPopup && model.selection == previousSelection && client.saved.isEmpty)
        try await focusTestWindow()
        try await click(nextX, y)
        try verify(model.selection == tomorrow && !model.hasPopup)
        try await click(monthWidth - 72, 28)
        let draftForTomorrow = try unwrap(model.draft)
        try verify(model.calendar.isDate(draftForTomorrow.start, inSameDayAs: tomorrow))
        try await click(49, 155)
        try verify(!model.hasPopup && model.pausedDraft == nil && client.saved.isEmpty)
        try await click(x, y)
        try verify(model.selection == model.today && !model.hasPopup)
        try await click(monthWidth - 72, 28)
        try verify(model.draft != nil && model.selection == model.today)
        try verify(mainWindow.frame == initialMonthFrame && screenGrid() == initialGrid)
        print("Secondary clicks did not create drafts. The toolbar used the selected date.")
        try await capture("ToolbarEditor")
        try await drag(from: 13, to: 14.5)
        let dragged = try unwrap(model.draft)
        print("Time bar selection", dragged.start, dragged.end)
        try verify(model.calendar.component(.hour, from: dragged.start) == 13)
        try verify(dragged.end.timeIntervalSince(dragged.start) == 5400)
        try verify(client.saved.isEmpty)
        model.draft?.title = "Design workshop"
        try await capture("Drag")
        try await drag(from: 16.75, to: 15.25)
        let adjusted = try unwrap(model.draft)
        try verify(adjusted.title == "Design workshop")
        try verify(model.calendar.component(.hour, from: adjusted.start) == 15)
        try verify(model.calendar.component(.minute, from: adjusted.start) == 15)
        try verify(adjusted.end.timeIntervalSince(adjusted.start) == 5400)
        try await drag(from: 16.75, to: 17.25)
        let extended = try unwrap(model.draft)
        try verify(extended.title == adjusted.title && extended.start == adjusted.start)
        try verify(extended.end.timeIntervalSince(adjusted.end) == 1800)
        try await click(50, 140)
        try verify(!model.hasPopup && model.pausedDraft == extended && client.saved.isEmpty)
        model.resumeDraft()
        try await Task.sleep(for: .milliseconds(180))
        try verify(model.draft == extended)
        model.cancelDraft()
        model.select(tomorrow)
        try await Task.sleep(for: .milliseconds(160))
        try sendCommand("n", code: 45)
        try await Task.sleep(for: .milliseconds(160))
        try verify(model.draft != nil)
        model.draft?.title = "Lunch with Alex"
        model.draft?.location = "Market Square"
        try await capture("NewEvent")
        model.language = .chinese
        try await capture("ChineseEditor")
        model.language = .english
        try await Task.sleep(for: .milliseconds(200))
        try verify(status.popover.isShown)
        button.performClick(nil)
        try await Task.sleep(for: .milliseconds(300))
        try verify(!status.popover.isShown && model.draft == nil)
        try verify(model.pausedDraft?.title == "Lunch with Alex")
        try await openPopover()
        try verify(model.layout == .month && model.draft == nil)
        try verify(model.selection == model.today && model.displayedMonth == model.today)
        let reopenedWidth = view.bounds.width
        let reopenedFrame = try unwrap(view.window).frame
        try await capture("Resume")
        try sendCommand("d", code: 2, modifiers: [.command, .shift])
        try await Task.sleep(for: .milliseconds(220))
        try verify(model.draft?.title == "Lunch with Alex")
        try sendCommand("\r", code: 36)
        try await Task.sleep(for: .milliseconds(160))
        try verify(client.saved.count == 1)
        try verify(model.draft == nil)
        try await Task.sleep(for: .milliseconds(100))
        try verify(model.events(on: model.selection).contains { $0.title == "Lunch with Alex" })
        model.newEvent(on: model.selection)
        try await Task.sleep(for: .milliseconds(160))
        let frame = editorFrame()
        try await click(frame.maxX - 31, frame.minY + 28)
        try await Task.sleep(for: .milliseconds(160))
        try verify(model.draft == nil && client.saved.count == 1)
        model.closePanel()
        try await Task.sleep(for: .milliseconds(250))
        try verify(view.bounds.width == reopenedWidth && view.window?.frame == reopenedFrame)
        try sendCommand("n", code: 45)
        try await Task.sleep(for: .milliseconds(200))
        try verify(model.draft != nil)
        button.performClick(nil)
        try await Task.sleep(for: .milliseconds(150))
        try await openPopover()
        try verify(model.layout == .month && model.draft == nil && model.pausedDraft == nil)
        try verify(client.saved.count == 1)

        // A second test-only view provides an outside click without sending
        // any input to the user's other applications.
        status.popover.close()
        status.popover.behavior = .transient
        let outside = NSWindow(contentRect: CGRect(x: 20, y: 35, width: 26, height: 26),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        outside.isReleasedWhenClosed = false
        outside.orderFront(nil)
        defer { outside.orderOut(nil) }
        try await openPopover()
        model.newEvent(on: model.today)
        try await Task.sleep(for: .milliseconds(150))
        let outsideView = try unwrap(outside.contentView)
        try mouse(.leftMouseDown, x: 10, y: 10, in: outsideView)
        try mouse(.leftMouseUp, x: 10, y: 10, in: outsideView)
        try await Task.sleep(for: .milliseconds(320))
        try verify(!status.popover.isShown && !model.hasPopup && client.saved.count == 1)
    }
}

// Never register the test executable or change the user's real login items.
@MainActor
private final class ExampleLoginService: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    func register() throws { status = .enabled }
    func unregister() throws { status = .notRegistered }
}

@MainActor
private final class ExampleClient: CalendarClient {
    var access = CalendarAccess.unknown
    let defaultCalendarID: String? = "work"
    let now = Calendar.current.date(from: DateComponents(year: 2027, month: 4, day: 14, hour: 10, minute: 20))!
    var saved = [EventDraft]()

    func requestAccess() async throws { access = .full }
    func observeChanges(_ onChange: @escaping @MainActor () -> Void) {}
    func save(_ draft: EventDraft) throws { saved.append(draft) }
    func calendars() -> [CalendarSource] {
        [
            .init(id: "work", title: "Work", account: "iCloud",
                  color: .init(red: 0.27, green: 0.41, blue: 0.98), writable: true),
            .init(id: "home", title: "Personal", account: "iCloud",
                  color: .init(red: 0.05, green: 0.71, blue: 0.52), writable: true),
            .init(id: "team", title: "Studio", account: "Subscribed",
                  color: .init(red: 0.99, green: 0.59, blue: 0.09), writable: false),
            .init(id: "family", title: "Family", account: "iCloud",
                  color: .init(red: 0.68, green: 0.37, blue: 0.96), writable: true),
        ]
    }

    private(set) var eventReads = 0
    func events(in range: DateInterval) async throws -> [CalendarEvent] {
        eventReads += 1
        let calendar = Calendar.current
        let sources = calendars()
        func item(_ title: String, _ source: Int, _ day: Int, _ minutes: Int, _ length: Int,
                  _ place: String? = nil, url: URL? = nil, notes: String? = nil) -> CalendarEvent {
            let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now))!
            let start = date.addingTimeInterval(Double(minutes) * 60)
            let end = start.addingTimeInterval(Double(length) * 60)
            return CalendarEvent(id: "\(title)/\(day)", calendar: sources[source], title: title,
                                 start: start, end: end, isAllDay: length == 1440,
                                 location: place, notes: notes, url: url)
        }
        let added = saved.compactMap { draft -> CalendarEvent? in
            guard let source = sources.first(where: { $0.id == draft.calendarID }) else { return nil }
            return CalendarEvent(id: draft.title, calendar: source, title: draft.title, start: draft.start,
                                 end: draft.end, isAllDay: draft.isAllDay, location: draft.location,
                                 notes: draft.notes, url: nil)
        }
        return added + [
            item("Exhibition opening", 2, 0, 0, 1440),
            item("Project check-in", 0, 0, 540, 30, "Studio B · https://example.com/map",
                 url: URL(string: "https://example.com/meet?room=12"),
                 notes: "Review the brief at https://example.com/brief.\nSlides: www.example.com/slides"),
            item("Design review", 0, 0, 600, 60, "Conference room 3"),
            item("Coffee with Maya", 1, 0, 630, 45, "Oak Street Café"),
            item("Dentist appointment", 1, 1, 510, 45),
            item("Plan the summer workshop and review the speaker schedule", 0, 1, 840, 90),
            item("Team catch-up", 0, 1, 965, 30),
            item("Collect prints", 1, 1, 1035, 30),
            item("Dinner at home", 3, 1, 1140, 90),
            item("Pack for tomorrow", 1, 1, 1290, 15),
            item("Printmaking class", 2, 2, 1080, 90),
            item("Hike", 1, 4, 570, 120),
        ] + [-11, -9, -8, -7, -5, -4, -2, 7, 8, 11, 13, 14, 17].map {
            item("Meeting", abs($0) % 4, $0, 600, 30)
        }
    }
}
