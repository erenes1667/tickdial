<p align="center">
  <img src="docs/media/icon.png" width="96" alt="">
</p>

<h1 align="center">Tickdial</h1>

<p align="center">
  Your next meeting in the Mac menu bar, counting down on a dial of your day. One click to join.
</p>

<p align="center">
  <a href="https://github.com/erenes1667/tickdial/releases/latest/download/Tickdial.zip"><b>Download for macOS 15 or later</b></a>
  · free and open source · Apple silicon and Intel
</p>

<p align="center">
  <img src="docs/media/demo.gif" width="360" alt="Tickdial counting down to a meeting: the menu bar text, the day dial, rolling digits that turn amber and then red, the Join button and the Yes, No, Maybe control">
</p>

<p align="center"><sub>Demo with a made-up company and made-up meetings. The clock is sped up between moments.</sub></p>

## What it does

- The menu bar says `Design review in 1h 19m` before a meeting and `Design review 42m` during it, and shows today's date when nothing is left. A "time only" setting shows just `42m`.
- Click it for a dial of your day: every meeting is a block on a ring, with the wait to the next one burning down. In the last five minutes the whole ring becomes the countdown.
- The color follows the clock: blue, then amber from ten minutes, then red from one. The Join button grows and starts to glow. With Reduce Motion on, things fade instead of moving.
- Join takes one click. Zoom opens in the Zoom app, Teams in the Teams app, Google Meet and anything else in your browser.
- Today and tomorrow are listed underneath, with Join on each row. Today holds the whole day: the next meeting is marked with its countdown, and anything running says Now with the time left.
- If you want them, you can answer invites with [Yes / No / Maybe](#yes--no--maybe-optional) and start a [Granola](#granola-optional) note for the meeting.
- Three seconds before a meeting starts, a [countdown pop-up](#countdown-pop-up) drops from the menu bar and turns into the join button.
- It follows your light or dark appearance and can open at login.

<p align="center">
  <img src="docs/media/menubar-dark.png" width="412" alt="The menu bar in four states: next meeting, during a meeting, time only, and the date when nothing is left">
  <img src="docs/media/menubar-light.png" width="412" alt="The same four states in a light menu bar">
</p>

<p align="center">
  <img src="docs/media/panel-dark.png" width="280" alt="The panel in dark appearance, 1 hour 19 minutes before a meeting">
  <img src="docs/media/panel-light.png" width="280" alt="The panel in light appearance">
  <img src="docs/media/panel-last-minutes-dark.png" width="280" alt="The last five minutes: an amber countdown ring and a solid Join button">
</p>

## Countdown pop-up

<p align="center">
  <img src="docs/media/pop.gif" width="320" alt="A drop falls from the menu bar, counts 3, 2, 1, 0, and pinches into two buttons, in dark and light appearance">
</p>

Three seconds before a meeting starts, a drop falls out of the menu bar under Tickdial and counts `3 2 1 0`, squashing harder on each beat. "0" lands on the start itself, holds for a moment, and the drop bursts into two buttons:

- **Join:** the meeting app's icon (Zoom, Google Meet or Teams).
- **+ notes**, if you use [Granola](#granola-optional): the same icon with a Granola badge, which joins and starts the note.

Point at a button and it lights up. When it leaves, it pulls back up into the menu bar.

A meeting with no join link gets the countdown only. It never takes the keyboard, and it leaves after a minute, when you press a button, press Escape, click elsewhere, or join some other way. Declined invites get none, and neither does a meeting that began while the Mac was asleep.

In Settings you can turn it off or count down from five. With Reduce Motion on it fades instead of moving. To see it now, with a made-up meeting six seconds away whose buttons join nothing:

```sh
open -n ~/Applications/Tickdial.app --args --pop-dry-run   # /Applications/… if that is where you put it
```

## Install

1. [Download `Tickdial.zip`](https://github.com/erenes1667/tickdial/releases/latest/download/Tickdial.zip) and unzip it.
2. Drag **Tickdial** into your **Applications** folder.
3. Open it. macOS will refuse the first time, because the app is not signed with a paid Apple developer certificate:
   - click **Done** on the warning,
   - open **System Settings → Privacy & Security**, scroll down to the line about Tickdial and click **Open Anyway**,
   - open Tickdial again and confirm.

   If you prefer the Terminal, this does the same thing:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Tickdial.app
   ```

You can also [build it yourself](#build-from-source), which avoids the warning.

## First run

A welcome window asks for calendar access, then lets you tick the calendars to show. Click **Done** and the countdown appears in the menu bar. There is no Dock icon.

Tickdial reads the calendars the Mac's **Calendar** app already has. For a Google, Microsoft 365 or other account, add it in **System Settings → Internet Accounts** with Calendars switched on, and it appears in the list.

Change anything later: click the countdown, then the gear (or press `⌘,` while the panel is open).

<p align="center">
  <img src="docs/media/settings-dark.png" width="360" alt="The settings window: calendars, menu bar style, day ring hours, invite answers, Granola and open at login">
</p>

If you don't see the item, your menu bar may be full: macOS hides what doesn't fit. Hold `⌘` and drag other icons off, or switch them off under **System Settings → Menu Bar**.

## Permissions

| Tickdial asks for | Why |
|---|---|
| **Calendars (full access)** | To read your events. macOS has no read-only choice for apps that need to read. Tickdial never creates, changes or deletes events through the Mac's calendar. |
| **Login item** (your choice) | So the countdown is there after a restart. |

No account, no analytics, no network calls of its own. The only things that leave the app are the links you click and, if you set it up, the answer you send through `gws`.

## Join

Tickdial looks at the event's address, location and notes:

| Link | Opens in |
|---|---|
| Zoom | the Zoom app (the browser if the app can't take it) |
| Microsoft Teams | the Teams app for `meetup-join` links, otherwise the browser |
| Google Meet | your browser |
| Any other link in the event's address or location | your browser |

## Yes / No / Maybe (optional)

macOS does not let apps answer invites through the calendar, so this uses [`gws`](https://github.com/googleworkspace/cli), a command line tool for Google Workspace (not an officially supported Google product). It works for Google Calendar invites. The control stays hidden until you set it up.

1. Install the tool:

   ```sh
   npm install -g @googleworkspace/cli    # or: brew install googleworkspace-cli
   ```

2. Sign in with your own Google account, with calendar access. `gws` needs a Google Cloud OAuth client of your own; its [setup guide](https://github.com/googleworkspace/cli#authentication) walks you through it.

   ```sh
   gws auth setup                # once; needs the gcloud CLI, see the guide for the manual way
   gws auth login -s calendar
   ```

3. In Tickdial's settings, switch on **Show Yes / No / Maybe**. `gws` is found in the usual places (Homebrew, npm, nvm, cargo); if yours is elsewhere, enter its path. **Google calendar** is `primary` unless your invites are on another calendar, in which case enter that calendar's ID (usually an email address).

What a click does: finds that one event instance by its calendar UID and start time, sends the guest list back with only your own status changed, and asks Google not to email anyone (`sendUpdates: none`). `gws` keeps your sign-in; Tickdial stores no keys or tokens.

## Granola (optional)

If [Granola](https://www.granola.ai) is installed, the next meeting gets **Granola note** and **Join + Granola** buttons. They use Granola's own link for a calendar event: it opens the note for that meeting, or starts one, and begins transcribing. If Granola doesn't have that calendar connected you get an empty note. Switch the buttons off in settings.

## Build from source

Needs macOS 15 or later and either Xcode 26 or later, or just the Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/erenes1667/tickdial.git
cd tickdial
./test.sh               # unit tests
./build.sh --install    # universal build into ~/Applications, and launch
```

| Command | Does |
|---|---|
| `./build.sh` | `dist/Tickdial.app`, for Apple silicon and Intel |
| `./build.sh --zip` | also `dist/Tickdial.zip` |
| `./run.sh --list` | what the installed app sees today and tomorrow |
| `./run.sh --join-dry-run [title]` | the link Join would open |
| `./run.sh --rsvp-dry-run <title> yes\|no\|maybe` | finds the Google event (read only) and prints the change it would make |
| `./scripts/demo.sh` | rebuilds the screenshots and demo film from made-up data (needs `ffmpeg`) |
| `./scripts/make-icon.sh` | rebuilds the app icon from its code |

`build.sh --install` signs your build with its bundle ID as the whole identity, so rebuilding keeps the calendar permission. Anything else on your Mac signed with that ID would get it too; the release download is not signed this way.

Notes for contributors:

- Everything that moves is a pure function of a clock (`Motion.swift`), so the demo renderer draws exactly what the app draws.
- With only the Command Line Tools, SwiftUI's `@State` macro is unavailable; UI state lives in `AppModel`.

## License

[MIT](LICENSE).

## Credits

Built by [@erenes1667](https://github.com/erenes1667) with [Claude Code](https://claude.com/claude-code). Invite answers go through [googleworkspace/cli](https://github.com/googleworkspace/cli). App icons on the Join buttons are read from the apps installed on your Mac. Zoom, Google Meet, Microsoft Teams and Granola are trademarks of their owners; Tickdial is not affiliated with them.
