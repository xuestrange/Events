import AppKit
import Observation
import SwiftUI

@MainActor
final class StatusController: NSObject, NSPopoverDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let popover = NSPopover()
    let model: AgendaModel
    private let now: () -> Date
    private var language: AppLanguage { model.language }
    private var clockTask: Task<Void, Never>?
    private var monthSize: CGSize?

    init(model: AgendaModel, now: @escaping () -> Date = { .now }, loginItem: LoginItem = LoginItem(),
         openURL: OpenURLAction = OpenURLAction { _ in .systemAction }) {
        self.model = model
        self.now = now
        super.init()
        if let button = item.button {
            button.image = MenuBarIcon.image
            button.imagePosition = .imageOnly
            button.font = MenuBarReminder.font
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.behavior = .transient
        popover.delegate = self
        let host = NSHostingController(rootView: PopoverView(
            model: model,
            authorize: { [weak self] in self?.authorize() },
            resize: { [weak self] in self?.resize() }
        ).environment(loginItem).environment(\.openURL, openURL))
        host.sizingOptions = []
        popover.contentViewController = host
        NotificationCenter.default.addObserver(self, selector: #selector(deactivated),
            name: NSApplication.didResignActiveNotification, object: NSApp)
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(clockChanged),
            name: NSWorkspace.didWakeNotification, object: nil)
        model.startTrackingNextEvent()
        updateStatusItem()
    }

    @objc private func clockChanged() {
        model.tick(now: now(), forceRefresh: true)
        scheduleClock()
    }

    private func updateStatusItem() {
        guard let button = item.button else { return }
        let (reminder, language) = withObservationTracking {
            let reminder = model.nextMenuBarEvent.map {
                MenuBarReminder(title: $0.title, start: $0.start, now: model.now,
                                calendar: model.calendar, language: model.language, preferences: model.menuBar)
            }
            return (reminder, model.language)
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateStatusItem() }
        }

        // The text and icon share a single click target.
        let text = reminder?.text ?? ""
        if button.title != text {
            button.title = text
            button.imagePosition = text.isEmpty ? .imageOnly : .imageLeading
            item.length = text.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
        }
        let label = reminder.map { "Events · " + $0.description } ?? "Events"
        button.setAccessibilityLabel(label)
        button.toolTip = label + language(" · Right-click for Settings", " · 右键点击打开设置")
        scheduleClock()
    }

    private func scheduleClock() {
        clockTask?.cancel()
        guard popover.isShown || (model.menuBar.enabled && model.access == .full) else { return }
        // Align the countdown with the event's minute boundaries. A clock
        // tick advances cached events without polling EventKit for a list.
        let time = now()
        let start = model.nextMenuBarEvent?.start
        let delta = start?.timeIntervalSince(time) ?? -time.timeIntervalSinceReferenceDate
        let remainder = delta.truncatingRemainder(dividingBy: 60)
        let delay = remainder > 0 ? remainder : remainder + 60
        clockTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(min(delay, self?.popover.isShown == true ? 15 : 60) + 0.05)) }
            catch { return }
            guard let self else { return }
            self.model.tick(now: self.now())
            self.scheduleClock()
        }
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: language("Settings…", "设置…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: language("Quit Events", "退出 Events"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func handleClick() {
        guard let button = item.button else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let anchor = NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY : button.bounds.minY)
            contextMenu().popUp(positioning: nil, at: anchor, in: button)
        } else if popover.isShown {
            popover.close()
        } else {
            present(settings: false)
        }
    }

    @objc private func openSettings() {
        // Wait for tracking to finish so the menu doesn't dismiss the popover.
        Task { @MainActor in
            if popover.isShown { model.openSettings() }
            else { present(settings: true) }
        }
    }

    private var screenFrame: CGRect {
        let screen = item.button?.window?.screen ?? NSScreen.main
        return screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 760)
    }

    private func resize() {
        guard let monthSize else { return }
        let size: NSSize = switch model.layout {
        case .month: monthSize
        case .settings: NSSize(width: 420, height: min(578, monthSize.height))
        case .access: NSSize(width: 420, height: 340)
        }
        if popover.contentSize != size { popover.contentSize = size }
    }

    @objc private func deactivated() {
        // A transient popover handles outside clicks. Also close when the
        // user switches apps, except during the system access prompt.
        if popover.isShown && popover.behavior == .transient && !model.requesting {
            popover.close()
        }
    }

    private func present(settings: Bool) {
        guard let button = item.button else { return }
        monthSize = PanelGeometry.monthSize(screen: screenFrame)
        model.show(now: now(), settings: settings)
        resize()
        NSApp.activate()
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        scheduleClock()
    }

    private func authorize() {
        // The system consent dialog takes focus. Keep the anchor in place while it is up.
        popover.behavior = .applicationDefined
        Task {
            await model.requestAccess()
            popover.behavior = .transient
            if popover.isShown { popover.contentViewController?.view.window?.makeKey() }
        }
    }

    func popoverShouldDetach(_ popover: NSPopover) -> Bool { false }

    func popoverDidShow(_ notification: Notification) {
        // Animate opening only. A second click or an outside click should dismiss immediately.
        popover.animates = false
    }

    func popoverWillClose(_ notification: Notification) {
        monthSize = nil
        model.hide()
    }

    func popoverDidClose(_ notification: Notification) {
        scheduleClock()
    }
}
