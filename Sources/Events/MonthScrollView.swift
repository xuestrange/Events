import SwiftUI

/// Let AppKit handle wheel increments, trackpad momentum and hit testing. Only
/// recenter the document when the middle visible week enters another month.
struct MonthScrollView: NSViewRepresentable {
    let model: AgendaModel
    let layout: MonthScrollLayout
    let size: CGSize
    let jumpID: Int

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: size))
        scroll.identifier = NSUserInterfaceItemIdentifier("EventsMonthScroll")
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .none
        context.coordinator.install(in: scroll, content: self)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(scroll, content: self)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    @MainActor
    final class Coordinator: NSObject {
        private let model: AgendaModel
        private var host: NSHostingView<MonthRows>?
        private var layout: MonthScrollLayout?
        private var jumpID: Int?
        private var wheelTarget: Date?
        private var updating = false
        private var lastY: CGFloat = 0

        init(model: AgendaModel) { self.model = model }

        func install(in scroll: NSScrollView, content: MonthScrollView) {
            let host = NSHostingView(rootView: MonthRows(content: content))
            host.sizingOptions = []
            self.host = host
            let document = WeekDocument()
            document.addSubview(host)
            scroll.documentView = document
            scroll.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        }

        func uninstall() {
            NotificationCenter.default.removeObserver(self)
        }

        func update(_ scroll: NSScrollView, content: MonthScrollView) {
            guard let host, let document = scroll.documentView else { return }
            updating = true
            defer {
                lastY = scroll.contentView.bounds.minY
                updating = false
            }
            let next = content.layout
            let clip = scroll.contentView
            let fromWheel = wheelTarget.map {
                model.calendar.isDate($0, equalTo: next.month, toGranularity: .month)
            } ?? false
            let y: CGFloat
            if let layout, jumpID == content.jumpID, layout.month == next.month || fromWheel {
                y = next.offset(preserving: clip.bounds.minY, from: layout, viewport: content.size.height)
            } else {
                y = next.initialOffset
            }
            wheelTarget = nil
            jumpID = content.jumpID
            layout = next
            host.rootView = MonthRows(content: content)
            let documentSize = CGSize(width: content.size.width, height: next.height)
            if document.frame.size != documentSize {
                document.setFrameSize(documentSize)
                host.frame = document.bounds
            }
            if abs(clip.bounds.minY - y) > 0.25 {
                clip.scroll(to: CGPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(clip)
            }
        }

        @objc private func scrolled(_ notification: Notification) {
            guard !updating, !model.hasPopup, let clip = notification.object as? NSClipView,
                  clip.window != nil, clip.bounds.height > 0, abs(clip.bounds.minY - lastY) > 0.1,
                  let row = layout?.row(at: clip.bounds.midY) else { return }
            lastY = clip.bounds.minY
            let target = row.middle
            guard !model.calendar.isDate(target, equalTo: model.displayedMonth, toGranularity: .month),
                  MonthScrollLayout.isSupported(target, calendar: model.calendar) else { return }
            wheelTarget = target
            model.browse(to: target)
        }
    }
}

private final class WeekDocument: NSView {
    override var isFlipped: Bool { true }
}

private struct MonthRows: View {
    let content: MonthScrollView

    var body: some View {
        let model = content.model
        VStack(spacing: 0) {
            ForEach(content.layout.rows) { row in
                HStack(spacing: 0) {
                    ForEach(row.days) { day in
                        Group {
                            if MonthScrollLayout.isSupported(day.id, calendar: model.calendar) {
                                MonthDay(day: day, height: row.height, model: model)
                            } else {
                                Color.clear
                            }
                        }
                        .frame(width: content.size.width / 7, height: row.height)
                    }
                }
            }
        }
        .frame(width: content.size.width, height: content.layout.height, alignment: .topLeading)
        .localized(for: model)
    }
}
