import SwiftUI

struct PopoverView: View {
    let model: AgendaModel
    let authorize: () -> Void
    let resize: () -> Void

    var body: some View {
        Group {
            if model.showingSettings {
                SettingsView(model: model, authorize: authorize)
            } else if model.access != .full {
                AccessView(model: model, authorize: authorize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MonthView(model: model)
                    .allowsHitTesting(!model.hasPopup)
                    .accessibilityHidden(model.hasPopup)
                    .disabled(model.hasPopup)
                    .overlay {
                        if model.hasPopup {
                            GeometryReader { bounds in
                                CalendarPopup(model: model, size: bounds.size)
                            }
                        }
                    }
            }
        }
        .onChange(of: model.layout) { resize() }
        .onChange(of: model.language) { resize() }
        .background(Color.agendaBackground)
        .localized(for: model)
    }
}

/// The backing calendar never changes size. Clicking the backdrop consumes
/// the click, so it cannot also select the date or event behind the popup.
private struct CalendarPopup: View {
    let model: AgendaModel
    let size: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    private var language: AppLanguage { model.language }

    var body: some View {
        let visible = appeared || reduceMotion
        ZStack {
            Color.black.opacity(visible ? 0.12 : 0)
                .accessibilityHidden(true)
            content
                .background(PopupBoundary(dismiss: model.closePanel))
                .background(Color.agendaBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.primary.opacity(0.13)).allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.22), radius: 18, y: 7)
                .scaleEffect(visible ? 1 : 0.975)
                .opacity(visible ? 1 : 0)
                .padding(20)
        }
        .frame(width: size.width, height: size.height)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                appeared = true
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let draft = model.draft {
            // A disappearing field can still read its binding during the final layout pass.
            let binding = Binding(
                get: { model.draft ?? draft },
                set: { if model.draft != nil { model.draft = $0 } }
            )
            let editor = PanelGeometry.editorSize(in: size)
            EventEditor(draft: binding, calendars: model.writable, calendar: model.calendar,
                        events: model.events(on: model.selection),
                        saveError: model.saveError, onCancel: model.cancelDraft, onSave: model.save)
                .frame(width: editor.width, height: editor.height)
        } else if let event = model.detail {
            EventDetail(event: event, calendar: model.calendar, fromDay: model.panel == .day,
                        back: { model.detail = nil }, close: model.closePanel)
                .frame(width: min(370, size.width - 40))
        } else if model.panel == .week {
            VStack(spacing: 0) {
                HStack {
                    Text(model.selection == model.today
                         ? language("Next 7 days", "未来七天") : language("7-day overview", "七天概览"))
                        .font(.system(size: 19, weight: .semibold))
                    Spacer()
                    IconButton(symbol: "xmark", title: language("Close week", "关闭七天概览"),
                               action: model.closePanel)
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 20)
                .frame(height: 56)
                Divider()
                WeekView(model: model)
            }
            .frame(width: min(486, size.width - 40), height: min(476, size.height - 40))
        } else if model.panel == .day {
            AgendaView(model: model)
                .frame(width: min(432, size.width - 40), height: min(506, size.height - 40))
        }
    }
}

/// Detect both primary and secondary mouse downs outside the rendered card.
/// Scope this to the current popover so menus and native pickers stay usable.
private struct PopupBoundary: NSViewRepresentable {
    let dismiss: () -> Void

    final class Boundary: NSView {
        var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Boundary {
        let boundary = Boundary()
        boundary.monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak boundary] event in
            guard let boundary, let window = boundary.window, event.window === window,
                  !boundary.bounds.contains(boundary.convert(event.locationInWindow, from: nil))
            else { return event }
            dismiss()
            return nil
        }
        return boundary
    }

    func updateNSView(_ view: Boundary, context: Context) {}

    static func dismantleNSView(_ view: Boundary, coordinator: ()) {
        if let monitor = view.monitor { NSEvent.removeMonitor(monitor) }
        view.monitor = nil
    }
}

struct AccessView: View {
    let model: AgendaModel
    let authorize: () -> Void
    private var language: AppLanguage { model.language }

    private var message: String {
        switch model.access {
        case .unknown:
            language("Allow full access to see your events and subscriptions in the month view and add events to your calendars.",
                     "允许完全访问日历后，你可以在月视图中查看日程和订阅的日历，也可以添加新日程。")
        case .writeOnly:
            language("Your current permission only allows adding events. Choose Full Access to see your schedule here.",
                     "当前权限仅允许添加日程。请选择“完全访问”以查看已有日程。")
        case .denied:
            language("In Privacy & Security, open Calendars and choose Full Access for Events. Reopen this menu to see your schedule.",
                     "请前往“隐私与安全性”中的“日历”，为 Events 选择“完全访问”，然后重新打开此菜单。")
        case .restricted:
            language("Calendar access is restricted on this Mac. Check Screen Time or contact your administrator.",
                     "此 Mac 已限制日历访问。请检查“屏幕使用时间”或联系管理员。")
        case .full: ""
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 42, weight: .light))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.eventsAccent)
            Text(model.access == .unknown ? language("Connect to Calendar", "连接日历")
                                          : language("Calendar access", "日历访问权限"))
                .font(.title2.weight(.semibold))
            Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error = model.loadError {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            if model.requesting {
                ProgressView().controlSize(.small)
            } else if model.access == .unknown {
                Button(language("Allow Calendar Access", "允许访问日历"), action: authorize)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else if model.access == .denied || model.access == .writeOnly {
                Button(language("Open Calendar Settings", "打开日历权限设置")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button(language("Check Again", "重新检查"), action: model.refresh).buttonStyle(.borderless)
            }
            if !model.showingSettings {
                Button("English / 简体中文", action: model.openSettings).buttonStyle(.borderless)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 36)
    }
}
