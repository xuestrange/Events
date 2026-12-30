import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AgendaModel
    @Environment(LoginItem.self) private var loginItem
    let authorize: () -> Void
    @State private var showMenuBar = false
    private var language: AppLanguage { model.language }

    private var visibleCount: Int {
        model.sources.count { !model.hidden.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(language("Settings", "设置"))
                    .font(.system(size: 19, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Picker(language("Settings section", "设置类别"), selection: $showMenuBar) {
                    Text(language("General", "通用")).tag(false)
                    Text(language("Menu Bar", "菜单栏")).tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 178)
                Spacer()
                Button(language("Done", "完成"), action: model.closeSettings)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .frame(height: 56)
            Divider()

            if showMenuBar {
                MenuBarSettings(preferences: $model.menuBar, calendar: model.calendar)
            } else {
                general
            }

            Divider()
            HStack {
                if showMenuBar {
                    Button(language("Restore Defaults", "恢复默认设置")) {
                        model.menuBar = MenuBarPreferences()
                    }
                    .disabled(model.menuBar == MenuBarPreferences())
                } else if !model.sources.isEmpty {
                    Text(language("\(visibleCount) of \(model.sources.count) shown",
                                  "已显示 \(visibleCount) 个，共 \(model.sources.count) 个"))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(language("Quit Events", "退出 Events")) { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
            .padding(.horizontal, 20)
            .frame(height: 50)
            .background(Color.primary.opacity(0.033))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(Color.eventsAccent)
        .background(Color.agendaBackground)
    }

    @ViewBuilder private var general: some View {
        HStack {
            Text(language("Language", "语言")).font(.headline)
            Spacer()
            Picker(language("Language", "语言"), selection: $model.language) {
                Text("English").tag(AppLanguage.english)
                Text("简体中文").tag(AppLanguage.chinese)
            }
            .labelsHidden()
            .pickerStyle(.segmented).fixedSize()
        }
        .padding(.horizontal, 20)
        .frame(height: 54)
        Divider()

        launchAtLogin
        Divider()

        if model.access != .full {
            AccessView(model: model, authorize: authorize)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.sources.isEmpty {
            if model.isLoading {
                ProgressView(language("Loading calendars", "正在加载日历"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(language("No calendars", "没有可用的日历"), systemImage: "calendar",
                    description: Text(language("Add a calendar in Apple Calendar to get started.", "请先在 Apple 日历中添加日历。")))
            }
        } else {
            HStack(spacing: 8) {
                Text(language("Calendars", "日历"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(language("Show All", "全部显示")) { model.setAllVisible(true) }
                    .disabled(visibleCount == model.sources.count)
                Button(language("Hide All", "全部隐藏")) { model.setAllVisible(false) }
                    .disabled(visibleCount == 0)
            }
            .controlSize(.small)
            .padding(.horizontal, 20)
            .frame(height: 44)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.sources) { source in
                        calendarToggle(source)
                        if source.id != model.sources.last?.id {
                            Divider().padding(.leading, 22)
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var launchAtLogin: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.setEnabled)) {
                Text(language("Launch at Login", "登录时自动启动"))
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .disabled(loginItem.requiresApproval)
            .help(language("Start Events in the menu bar when you log in to your Mac.",
                           "登录 Mac 时自动在菜单栏中启动 Events。"))
            if loginItem.requiresApproval || loginItem.updateFailed {
                Text(loginItem.requiresApproval
                     ? language("Allow Events in System Settings to launch at login.", "请在“系统设置”中允许 Events 在登录时启动。")
                     : language("Couldn’t change this setting. Check Login Items.", "无法更改此设置，请检查登录项。"))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(loginItem.failureReason ?? language("Check Login Items in System Settings.", "请检查“系统设置”中的登录项。"))
                Button(language("Open Login Items…", "打开登录项…"), action: SMAppService.openSystemSettingsLoginItems)
                    .buttonStyle(.link)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }

    private func calendarToggle(_ source: CalendarSource) -> some View {
        let visibility = Binding(
            get: { !model.hidden.contains(source.id) },
            set: { shown in
                if shown == model.hidden.contains(source.id) { model.toggle(source) }
            }
        )
        return Toggle(isOn: visibility) {
            HStack(spacing: 10) {
                Circle()
                    .fill(source.color.swiftUI)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.12)))
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title).font(.system(size: 14, weight: .medium))
                    if !source.account.isEmpty {
                        Text(source.account).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if !source.writable {
                    Label(language("Read-only", "只读"), systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .lineLimit(1)
            .contentShape(Rectangle())
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(minHeight: 50)
        .help([source.title, source.account, source.writable ? "" : language("Read-only", "只读")]
            .filter { !$0.isEmpty }.joined(separator: " · "))
    }
}

private struct MenuBarSettings: View {
    @Binding var preferences: MenuBarPreferences
    let calendar: Calendar
    @Environment(\.appLanguage) private var language

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Toggle(isOn: $preferences.enabled) {
                    Text(language("Show next event", "显示下一项日程"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .frame(height: 54)
                Divider()

                VStack(alignment: .leading, spacing: 20) {
                    preview
                    HStack {
                        Text(language("Show in advance", "提前显示"))
                        Spacer()
                        Picker(language("Show in advance", "提前显示"), selection: $preferences.lead) {
                            ForEach(MenuBarPreferences.Lead.allCases, id: \.self) { lead in
                                Text(lead.label(language)).tag(lead)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 143)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(language("Time", "时间"))
                        Picker(language("Time", "时间"), selection: $preferences.timeStyle) {
                            Text(language("Countdown", "倒计时")).tag(MenuBarPreferences.TimeStyle.countdown)
                            Text(language("Start time", "开始时间")).tag(MenuBarPreferences.TimeStyle.startTime)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(language("Event title", "日程标题"))
                        Picker(language("Event title", "日程标题"), selection: $preferences.titleWidth) {
                            Text(language("Hidden", "隐藏")).tag(MenuBarPreferences.TitleWidth.hidden)
                            Text(language("Short", "短")).tag(MenuBarPreferences.TitleWidth.short)
                            Text(language("Medium", "中")).tag(MenuBarPreferences.TitleWidth.medium)
                            Text(language("Long", "长")).tag(MenuBarPreferences.TitleWidth.long)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                }
                .disabled(!preferences.enabled)
                .padding(.vertical, 20)
                Divider()
                Text(language("Only upcoming timed events from visible calendars appear. When an event starts, the menu bar moves on to the next one.",
                              "仅显示已选日历中即将开始的非全天日程。日程开始后，菜单栏将自动切换到下一项。"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
            }
            .padding(.horizontal, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var preview: some View {
        let sample = Date(timeIntervalSinceReferenceDate: 0)
        let start = calendar.date(bySettingHour: 14, minute: 30, second: 0, of: sample) ?? sample
        let reminder = MenuBarReminder(
            title: language("Project planning meeting", "新项目工作计划讨论会"),
            start: start, now: start.addingTimeInterval(-12 * 60),
            calendar: calendar, language: language, preferences: preferences
        )
        return VStack(spacing: 10) {
            Text(language("Menu bar preview", "菜单栏预览")).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                Image(nsImage: MenuBarIcon.image)
                    .renderingMode(.template)
                    .accessibilityHidden(true)
                if preferences.enabled {
                    Text(reminder.text).font(Font(MenuBarReminder.font)).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 78)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }
}
