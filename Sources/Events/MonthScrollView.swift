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
        context.coordinator.install(in: scroll)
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
        private var layout: MonthScrollLayout?
        private var jumpID: Int?
        private var wheelTarget: Date?
        private var updating = false
        private var lastY: CGFloat = 0

        init(model: AgendaModel) { self.model = model }

        func install(in scroll: NSScrollView) {
            scroll.documentView = WeekDocument()
            scroll.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        }

        func uninstall() {
            NotificationCenter.default.removeObserver(self)
        }

        func update(_ scroll: NSScrollView, content: MonthScrollView) {
            guard let document = scroll.documentView as? WeekDocument else { return }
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
            let documentSize = CGSize(width: content.size.width, height: next.height)
            if document.frame.size != documentSize {
                document.setFrameSize(documentSize)
            }
            if abs(clip.bounds.minY - y) > 0.25 {
                clip.scroll(to: CGPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(clip)
            }
            document.update(next, model: model, viewport: clip.bounds)
        }

        @objc private func scrolled(_ notification: Notification) {
            guard !updating, let clip = notification.object as? NSClipView,
                  clip.window != nil, clip.bounds.height > 0, abs(clip.bounds.minY - lastY) > 0.1,
                  let layout, let document = clip.documentView as? WeekDocument else { return }
            lastY = clip.bounds.minY
            document.fill(layout, model: model, viewport: clip.bounds)
            guard !model.hasPopup, let row = layout.row(at: clip.bounds.midY) else { return }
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
    private var hosts: [Date: NSHostingView<WeekRow>] = [:]
    private var spare: [NSHostingView<WeekRow>] = []

    // A month boundary moves most weeks without changing their contents.
    // Keep the hosts for shared weeks. Recycle the others so the pool never
    // grows beyond the largest three-month document.
    func update(_ layout: MonthScrollLayout, model: AgendaModel, viewport: CGRect) {
        let firstLayout = hosts.isEmpty
        for (id, host) in hosts {
            guard let row = layout.rows.first(where: { $0.id == id }) else {
                host.isHidden = true
                spare.append(host)
                hosts[id] = nil
                continue
            }
            let frame = CGRect(x: 0, y: row.top, width: bounds.width, height: row.height)
            if host.frame.size != frame.size || host.rootView.days != row.days {
                host.rootView = WeekRow(days: row.days, size: frame.size, model: model)
            }
            if host.frame != frame { host.frame = frame }
        }
        fill(layout, model: model, viewport: firstLayout ? bounds : viewport)
    }

    // Keep half a viewport ready in each direction. A large wheel step
    // can skip several weeks, so always cover the entire new viewport.
    func fill(_ layout: MonthScrollLayout, model: AgendaModel, viewport: CGRect) {
        let visible = viewport.insetBy(dx: 0, dy: -viewport.height / 2)
        for row in layout.rows where row.top < visible.maxY && row.top + row.height > visible.minY {
            guard hosts[row.id] == nil else { continue }
            let frame = CGRect(x: 0, y: row.top, width: bounds.width, height: row.height)
            let content = WeekRow(days: row.days, size: frame.size, model: model)
            let host: NSHostingView<WeekRow>
            if let recycled = spare.popLast() {
                host = recycled
                host.rootView = content
                host.isHidden = false
            } else {
                host = NSHostingView(rootView: content)
                host.sizingOptions = []
                addSubview(host)
            }
            host.frame = frame
            hosts[row.id] = host
        }
    }
}

private struct WeekRow: View {
    let days: [MonthLayout.Day]
    let size: CGSize
    let model: AgendaModel

    var body: some View {
        let columnWidth = size.width / 7
        HStack(spacing: 0) {
            ForEach(days.indices, id: \.self) { index in
                let day = days[index]
                Group {
                    if MonthScrollLayout.isSupported(day.id, calendar: model.calendar) {
                        MonthDay(day: day, height: size.height, compact: columnWidth < 124, model: model)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: columnWidth, height: size.height)
            }
        }
        .localized(for: model)
    }
}
