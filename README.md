# ![Events — Apple Calendar in your Mac menu bar](docs/images/events.webp)

<p align="center">
  <strong>macOS 27+</strong> · Swift 6.4 · SwiftUI · EventKit · No third-party dependencies
</p>
<p align="center">
  <a href="https://github.com/xuestrange/Events/releases/latest"><strong>Download for Mac</strong></a> ·
  <a href="#get-started">Get started</a> ·
  <a href="#menu-bar">Menu bar</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#development">Development</a> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

**Events** puts your next appointment beside the clock and a full month of Apple Calendar events one click away. Open it to see today, find a free stretch of time, or add an event. Click outside and the calendar slips away.

## A day in Events

Thursday has six appointments. Is there room for a 90-minute workshop? Click **+1 more** on April 15 to see the whole day. The gap between the dentist and the afternoon meeting is wide open.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/timeline-dark.webp">
    <img width="48%" src="docs/images/timeline.webp" alt="Thursday’s timeline with a gap between 9:15 AM and 2 PM">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/editor-dark.webp">
    <img width="48%" src="docs/images/editor.webp" alt="New event editor with a design workshop selected from 11 AM to 12:30 PM">
  </picture>
</p>

Click **+** in the timeline, or select a date and press <kbd>⌘</kbd> <kbd>N</kbd>. Drag across the time bar from **11 AM to 12:30 PM**. The colored marks show existing appointments. Pick a writable calendar and choose **Add Event**. The workshop appears in Apple Calendar.

- **Browse the month.** Scroll through weeks without changing the selected date, or click the month heading to jump to a year and month. Weeks start on Monday. Solid ribbons mark all-day events. Timed cards show the time and, when space allows, the location.
- **Join a meeting.** Select the date, then click an event to open its [details](docs/images/links.png). Meeting links and web addresses in the title, location, URL field, and notes are clickable.
- **Adjust the timing.** The bar snaps to 15-minute steps. Drag either handle, or use **Starts** and **Ends** for exact times and overnight events. For all-day events, **Through** includes the last day.

> **Drafts** · Click outside the editor to pause a draft containing a title, location, or notes. **Resume Draft** brings back the latest one. Drafts live in memory and disappear when you quit. **Cancel** discards the open draft.

## Get started

### Download for Apple silicon

On **macOS 27 or later**, [download Events 1.5.2 for Apple silicon](https://github.com/xuestrange/Events/releases/download/v1.5.2/Events-1.5.2-macOS-arm64.zip), unzip it, and move `Events.app` to Applications. Quit any running copy before replacing it. Open Events from Applications.

The app is ad hoc signed and has not been notarized by Apple. macOS may block the downloaded app. The [release page](https://github.com/xuestrange/Events/releases/tag/v1.5.2) includes a SHA-256 checksum. You can also build a local copy from source.

### Build from source

Use Xcode with **Swift 6.4** and the **macOS 27 SDK**. Clone the repository, then run the build script. Quit any running copy before rebuilding.

```sh
git clone https://github.com/xuestrange/Events.git
cd Events
bash build.sh
open dist/Events.app
```

The build script creates a sandboxed, locally signed app. Rebuilding may prompt macOS to ask for calendar access again.

### First launch

1. Click the calendar icon in the menu bar. Events runs without a Dock icon.
2. Choose **Allow Calendar Access** and grant **Full Access** so Events can read your schedule and save new events. You can review this under **System Settings → Privacy & Security → Calendars**.
3. Right-click the icon and choose **Settings → General**. Select calendars, switch between English and Simplified Chinese, or enable **Launch at Login**. If macOS requests approval, choose **Open Login Items…**.

## Menu bar

**Coffee with Maya · in 10m** tells you what’s next while the calendar is closed. By default, the next timed event appears one hour before it starts. Once it begins, Events looks for the next one. When nothing is coming up, only the calendar icon remains.

Open [Settings → Menu Bar](docs/images/menu-bar.png) to preview your changes.

| Control | Choices |
| --- | --- |
| Show in advance | 15 or 30 minutes, or 1, 2, 4, 8, 24, or 36 hours |
| Time | Countdown or local start time |
| Event title | Short, medium, long, or hidden from both the menu bar and tooltip |
| Show next event | Turn it off for the calendar icon alone |

Only timed events from visible calendars appear beside the icon. All-day events stay in the month view. Every time you reopen Events, the calendar returns to today.

## Calendar access and sync

Events uses the same calendar store as Apple Calendar through [EventKit](Sources/Events/CalendarStore.swift). It displays subscribed calendars and saves events to calendars you can write to. Saving to a hidden calendar makes it visible again. Your calendar account handles sync across devices.

Language, calendar visibility, and menu bar preferences are stored locally. Events listens for calendar changes and refreshes upcoming events while the popover is closed if the menu bar reminder is enabled. The screenshots here use fictional events.

## Shortcuts

With the calendar open, use these shortcuts for everyday actions.

| Keys | Action | Keys | Action |
| --- | --- | --- | --- |
| <kbd>⌘N</kbd> | New event | <kbd>⌘T</kbd> | Go to today |
| <kbd>⌘↩</kbd> | Save the new event | <kbd>⌘←</kbd> / <kbd>⌘→</kbd> | Previous / next month |
| <kbd>⇧⌘D</kbd> | Resume a draft | <kbd>⌘R</kbd> | Refresh calendars |
| <kbd>⌘,</kbd> | Settings | <kbd>⌘Q</kbd> | Quit Events |

## Development

Open [Package.swift](Package.swift) in Xcode. [StatusController](Sources/Events/StatusController.swift) owns the AppKit menu bar item and popover. [AgendaModel](Sources/Events/AgendaModel.swift) coordinates event loading, filters, drafts, and the upcoming event. [MonthView](Sources/Events/MonthView.swift) and [EventEditor](Sources/Events/EventEditor.swift) provide the SwiftUI interface.

```sh
bash build.sh test
bash Tools/check-popover.sh
```

The second command needs a graphical macOS session. It runs a temporary menu bar item with sample calendars and a simulated login service, then writes previews to `dist/Previews/`. It leaves your calendars and login items untouched.
