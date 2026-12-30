import AppKit

@main @MainActor
enum EventsApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = EventsDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class EventsDelegate: NSObject, NSApplicationDelegate {
    private var status: StatusController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditingCommands()
        let model = AgendaModel(store: CalendarStore(), preferences: .standard)
        status = StatusController(model: model)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if let status, status.popover.isShown { status.model.tick() }
    }

    // Accessory apps have no visible main menu. Provide standard responder-chain
    // commands so text fields in the popover get the same shortcuts as other apps.
    private func installEditingCommands() {
        let menu = NSMenu()
        let appMenu = NSMenu(title: "Events")
        appMenu.addItem(withTitle: "Quit Events", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "Events", action: nil, keyEquivalent: "").submenu = appMenu
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu
    }
}
