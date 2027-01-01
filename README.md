<p align="center">
  <img src="AppIcon-1024.png" width="160" alt="StayAwake app icon">
</p>

<h1 align="center">StayAwake for Mac</h1>

<p align="center">
  <strong>Keep your Mac awake for exactly as long as you need — no more, no less.</strong>
</p>

<p align="center">
  <a href="https://github.com/femisowems/stayawake/actions/workflows/build.yml"><img src="https://github.com/femisowems/stayawake/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="https://github.com/femisowems/stayawake/releases"><img src="https://img.shields.io/badge/version-v2.8.0-0f766e" alt="Version v2.8.0"></a>
  <a href="https://github.com/femisowems/stayawake/releases"><img src="https://img.shields.io/github/downloads/femisowems/stayawake/total" alt="Downloads"></a>
  <a href="https://github.com/femisowems/stayawake/blob/main/LICENSE"><img src="https://img.shields.io/github/license/femisowems/stayawake" alt="License"></a>
</p>

StayAwake is a tiny, free, open-source macOS menu bar app that prevents
your Mac — and, when you want it, its display — from sleeping for a
preset time, a custom duration, or indefinitely. It was built for a
simple, real need: keeping a Mac awake during studying, long downloads,
uploads, renders, and exports, without digging through System Settings
or leaving a `caffeinate` command running in a terminal you might close
by accident.

It uses the same underlying macOS mechanism as the system's own tools
(IOKit power assertions — the API behind `caffeinate`), in a single
Swift file with **no dependencies, no account, and no tracking**.

<!-- Screenshot placeholder: add a current screenshot of the sidebar
     Settings window (v2.7+) here, retaken on a Mac. The previous
     five-tab Settings screenshot was removed because it no longer
     matches the app. -->

## Highlights

- **Three modes** — Serious, Idle, and Break, each behaving differently
  (see the table below), started with one tap from the menu.
- **Draggable mini timer** — a capsule pill or full timer card that
  floats above your work, can be dragged anywhere, and remembers where
  you left it.
- **Sidebar Settings** with search, grouped cards, and a live preview
  of the pill and card as you change theme, form, or size.
- **Real application menus** while Settings or About is open —
  StayAwake · Edit · Modes · View · Window · Help — then back to
  menu-bar-only when the last window closes.
- **Battery safeguards on laptops**, automatically dormant on a
  desktop with no battery.
- **Designed DMG installer** (Midnight Teal) with drag-to-Applications
  layout and a bundled uninstaller.
- **One-click updates**, verified by SHA-256 before installing.
- **Scriptable** via a `stayawake://` URL scheme and a recordable
  global hotkey (⌃⌥⌘S by default).

## Modes

Tap a mode tile in the menu to start it at its default duration, or tap
a duration pill on the tile to start it for that long. Custom minutes
are available per mode, and classic no-mode presets live under
*More durations (no mode)*.

| Mode | For | Display | Mini timer | Durations |
| --- | --- | --- | --- | --- |
| **Serious** | Studying / getting work done | Held awake | Pill visible | 2h / 4h / 8h / ∞ (default 4h) |
| **Idle** | Long downloads & jobs while you're away | Monitor kept awake by default; toggle off to let the screen sleep | Quiet — menu bar only | 2h / 4h / 8h / ∞ (default 8h) |
| **Break** | Stepping away from the desk | Held awake | Pill visible, then a return nudge | 15m / 30m / 45m (default 15m) |

When a Break ends, a nudge card offers **I'm back**, **+5 min**, or
**Let it sleep**. If there's no response within the grace period
(2 minutes by default, adjustable in Settings), the session ends so
the Mac may sleep.

No-mode sessions (presets, custom minutes, hotkey, plain URL
activation) keep the classic behaviour, including the optional
*Allow display to sleep* setting for overnight jobs where the system
should keep working while the screen goes dark.

## Install

**Requirements:** macOS 11 (Big Sur) or later. Launch at login uses
macOS 13+; on older systems, add StayAwake under
**System Settings → General → Login Items** instead.

### Option A — Download the DMG installer (recommended)

1. Go to the [**latest release**](https://github.com/femisowems/stayawake/releases/latest)
   and download **`StayAwake.dmg`**.
2. Double-click the DMG to open the Midnight Teal installer window,
   then drag **`StayAwake`** onto the **Applications** folder in the
   window. (The **StayAwake Uninstaller** is in there too, for later.)
3. Eject the disk image, open **Applications**, and double-click
   **StayAwake**.
4. The first time only, macOS will say *"Apple could not verify
   StayAwake"*. **Don't click "Move to Trash."** Right-click
   **StayAwake** and choose **Open**, or click **Done** and follow
   *First launch* below to approve it once.
5. StayAwake is running when you see the coffee-cup icon in your
   **menu bar**. There is no window and no Dock icon — click the menu
   bar icon for modes, durations, the mini timer, and Settings.

Prefer a zip? **`StayAwake-app.zip`** on the same release page is the
same app — unzip it and drag `StayAwake.app` into **Applications**.

![Installing StayAwake — drag StayAwake.app to Applications in the Midnight Teal DMG](docs/install-midnight-teal.gif)

![StayAwake DMG installer — Midnight Teal Classic: drag StayAwake.app to Applications](docs/installer-midnight-teal.png)

*The Midnight Teal installer window (mockup): drag **StayAwake.app**
onto **Applications**; the uninstaller sits in the disk image too.*

### Option B — Build it yourself

You need the free **Xcode Command Line Tools** (for `swiftc`) — not
the full Xcode app, an Apple Developer account, or the App Store.

```sh
git clone https://github.com/femisowems/stayawake.git
cd stayawake
chmod +x build.sh
./build.sh
```

That produces **`StayAwake.app`** in the same folder, icon bundled and
ad-hoc signed. Drag it into **Applications** and double-click it. A
copy you build on your own Mac is never quarantined by Gatekeeper, so
the first-launch approval below doesn't apply.

If the build says `swiftc` is missing, run `xcode-select --install`,
wait for Apple's installer to finish, then run `./build.sh` again.

### First launch — the "Apple could not verify" dialog

StayAwake is ad-hoc signed, not signed with a paid Apple Developer ID,
and it is **not notarized** — so Gatekeeper blocks any *downloaded*
copy until you approve it once. This is expected and doesn't mean
anything is wrong with the app; the source is right here, and CI builds
each release from this exact code.

1. Click **Done** on the dialog (not "Move to Trash").
2. Open **System Settings → Privacy & Security** and scroll to the
   **Security** section.
3. Click **Open Anyway**, authenticate, then click **Open**.

macOS remembers the exception — later launches and in-place updates
open normally.

**Terminal alternative** (removes the quarantine flag that triggers
the block):

```sh
xattr -dr com.apple.quarantine /Applications/StayAwake.app
```

### Updating

StayAwake updates itself: when a new version is available it offers
**Install** (at launch if automatic checks are on, from
**Check for Updates…** in the menu, or in Settings → Updates). The
download is verified against the release's SHA-256 checksum, then the
app swaps itself and relaunches; your settings carry over. *Later*
snoozes the prompt for a day; *Skip This Version* silences it for that
release only.

### Uninstalling

Run **`StayAwake Uninstaller.app`** — it's inside the DMG, and also on
the release page as **`StayAwake-Uninstaller.zip`**. It asks first
(it never deletes anything on launch), then quits StayAwake and
removes the app plus its preferences and caches — or tick *Keep my
settings* to leave those behind for a reinstall.

![StayAwake Uninstaller — confirmation window with Keep my settings option](docs/uninstaller-midnight-teal.png)

*The uninstaller asks first — nothing is deleted on launch.*

By hand instead: quit StayAwake from its menu bar icon, drag
`StayAwake.app` from **Applications** to the Trash, and optionally run
`defaults delete io.starterdev.stayawake` in Terminal to remove its
settings.

## How to use it

Click the menu bar icon to open the menu:

| Item | What it does |
| --- | --- |
| **Serious / Idle / Break tiles** | Tap a tile for the mode's default duration, or a duration pill for that length. The running/last mode is highlighted. |
| **Custom minutes** | Start any mode — or a no-mode session — for a duration you enter. |
| **More durations (no mode)** | Classic presets: 15m / 30m / 1h / 2h / 4h / 8h / indefinitely. |
| **Show mini timer** | Bring the floating pill/card back if you hid it, in whichever form it was in. |
| **Add 15 minutes** | Extend the running timed session. |
| **Deactivate** | End the current session immediately (reads *Let it sleep* during the Break nudge). |
| **Idle: keep monitor awake** | Whether Idle holds the monitor awake (default on) or lets the screen sleep. |
| **Stop at N% battery** | Laptops only: auto-stop at your low-battery threshold while unplugged (default on, 20%). |
| **Deactivate when switching to battery** | Laptops only: end the session when unplugged (default off). |
| **Theme** | Pick the mini timer theme (see *Themes* below). |
| **Launch at login** | Start StayAwake automatically at login (macOS 13+). |
| **Settings…** (⌘,) | Open the sidebar Settings window. |
| **Check for Updates…** | Check the version feed now; flashes "✓ Up to date" in the menu bar when there's nothing new. |
| **Quit StayAwake** | Quit the app (also ends any session). |

While a session runs, the menu bar shows the coffee-cup glyph plus the
time remaining (the countdown can be turned off in Settings →
Appearance), and the mini timer shows the mode and countdown.

### The mini timer: pill and card

- **Hover** the pill to preview the full card — progress bar, end
  time, **+15 min**, **Stop**, **Hide**.
- **Click** the pill to switch to the full mini timer and keep it
  open; the card's chevron (⌄) switches back to the pill.
- **Right-click** (or Control-click) either form to switch between
  *Pill* and *Mini Timer* from a context menu, with a checkmark on
  the current form.
- **Drag** either form anywhere on screen. The spot is remembered
  across form switches, sessions, and relaunches, and the panel is
  clamped to the visible screen so it can't be lost off-edge.
  *Reset Mini-Timer Position* in Settings puts it back top-right.
- It floats above other windows, follows you across Spaces, and shows
  over full-screen apps — but never steals focus from the app you're
  working in. **Hide** only hides the panel; the session keeps
  running. Idle runs quietly with no pill.

### Application menu bar

Open **Settings…** or **About StayAwake** and StayAwake takes over the
top-of-screen menu bar like a regular app — **StayAwake** (About,
Check for Updates, Settings ⌘,, Services, Hide, Quit ⌘Q), **Edit**
(for text fields), **Modes** (start Serious/Idle/Break with durations,
Add 15 Minutes, Stop Session, Idle keep-monitor-awake, checkmark on
the running mode), **View** (Theme, Show/Hide Mini Timer), **Window**,
and **Help** — plus a Dock icon. Close the last window and both go
away, handing the menu bar back to the app you were in. There is
deliberately no File menu: StayAwake has no documents.

### Keyboard shortcut

**⌃⌥⌘S** toggles a session at your default duration, from anywhere.
Record a different shortcut (or clear it) in Settings → Shortcuts.

## Settings

**Settings…** (⌘,) opens a System Settings-style sidebar window.
Search at the top filters settings across every section — try
"battery" — and a live preview pane shows both the pill and the full
card restyling as you change theme, form, or size. Every setting
applies immediately, persists across relaunches, and ships with a
sensible default already selected.

| Section | What's there |
| --- | --- |
| **General** | Mini timer form (Pill / Full timer), show mini timer on session start, Idle keep-monitor-awake, launch at login, activate at launch, start a mode at login, activate on left-click, reset mini-timer position, restore defaults |
| **Appearance** | Six themes as swatches, mini timer size (Small / Medium / Large), menu bar countdown on/off, dim menu bar icon while off |
| **Shortcuts** | Recordable global hotkey (⌃⌥⌘S default), URL scheme reference |
| **Advanced** | Default duration, per-mode default durations, Break grace period (1/2/5/10 min) with optional repeating nudge chime, allow display to sleep (no-mode), pause while screen is locked, battery options with low-battery threshold (10–50%), end-of-session sound, session-end notifications |
| **Updates** | Current version, automatic update checks on/off, Check for Updates, About |

## Themes

Six solid colour themes — *Midnight Teal* (default, matches the icon),
*Graphite*, *Daylight*, *Amber Dusk*, *Frosted Glass*, and
*High Contrast* — switchable from the menu's **Theme** submenu, the
**View** menu, or Settings → Appearance, and remembered between
launches. Themes are solid colour sets so the countdown stays readable
against any desktop; Frosted Glass is near-opaque for the same reason
and is never the default.

## Battery and desktop behaviour

On a laptop, two safeguards protect an unattended machine:
*Stop at low battery* ends the session at your threshold (20% by
default, adjustable 10–50%) while discharging, and the optional
*Deactivate when switching to battery* ends it the moment you unplug.

On a desktop with no battery, those menu items are hidden and the
Settings controls sit dormant with an explanation — there's nothing
to guard. Everything else behaves identically.

## Automation — the `stayawake://` URL scheme

Anything that can open a URL can drive StayAwake:

| URL | Effect |
| --- | --- |
| `stayawake://activate?mode=serious&minutes=240` | Start Serious for 4 hours |
| `stayawake://activate?mode=idle` | Start Idle for its Settings default (8h) |
| `stayawake://activate?mode=break&minutes=30` | Start a 30-minute Break |
| `stayawake://activate?minutes=30` | Start a 30-minute no-mode session (any number works) |
| `stayawake://activate` | Start an indefinite session |
| `stayawake://deactivate` | End the current session |
| `stayawake://toggle` | Start (indefinite) if off, stop if on |
| `stayawake://toggle?mode=serious` | Toggle a Serious session at its default |

From Terminal:

```sh
open "stayawake://activate?mode=serious&minutes=240"
```

In **Shortcuts**, use the *Open URLs* action with one of the URLs
above to bind a session to a keyboard shortcut, a Focus mode, or a
time of day. (Native App Intents would need a full Xcode project; the
URL scheme covers the same ground for this app.)

## Updates and verification

The update checker reads a small public version feed (a GitHub gist)
carrying the latest version, download URL, and SHA-256. An install
only proceeds if the downloaded zip's checksum matches the feed, then
the app bundle is swapped and relaunched. Each release asset is the
exact build GitHub Actions compiled from this source, so you can also
verify a manual download against the workflow run's artifact digest.

## Privacy

StayAwake collects nothing, has no account, and contains no
analytics. Settings are stored locally in `UserDefaults` and are not
synced anywhere. The only network requests the app ever makes are
checking the public version feed for updates (on by default, can be
turned off in Settings → Updates) and downloading a release you choose
to install. The check is a plain file download and sends nothing
about you or your Mac. Session-end notifications, if you enable them,
are local macOS notifications.

## Limits (macOS limits, not app bugs)

- **Lid closed:** a MacBook with the lid shut sleeps no matter what —
  unless it's on a charger with an external display attached. Keep
  the lid open for unattended jobs.
- **Scheduled sleep/shutdown:** a `pmset` sleep schedule or automatic
  logout set in System Settings overrides StayAwake.
- **No fake activity:** StayAwake keeps the machine and screen awake;
  it does not simulate mouse movement or keystrokes, so apps like
  Slack or Teams may still show you as away. That is deliberate.

## Troubleshooting

**`swiftc not found` when building**
Run `xcode-select --install`, let it finish, then `./build.sh` again.

**macOS says the app can't be opened / "Apple could not verify…"**
The app is ad-hoc signed and not notarized. See *First launch* above
for the **Open Anyway** steps (or the one-line Terminal fix).

**The menu bar icon doesn't appear**
Make sure you launched the built `StayAwake.app`, not the source
files. Menu bar space can also be tight on notched MacBooks — quit
another menu bar app and relaunch StayAwake.

**The Mac still slept during a session**
Check the lid (must be open on a laptop), any `pmset` schedule
(`pmset -g sched` in Terminal shows them), and whether a battery
safeguard ended the session.

**The mini timer is somewhere awkward**
Drag it where you want it, or use *Reset Mini-Timer Position* in
Settings → General.

## Development

StayAwake is a single-file AppKit app (`main.swift`, no dependencies).
It holds IOKit power assertions (`PreventUserIdleSystemSleep`, plus
`PreventUserIdleDisplaySleep` unless display sleep is allowed) —
exactly what `caffeinate -di` does, wrapped in a menu bar UI with a
floating `NSPanel` mini timer, battery monitoring, and an expiry
timer. `build.sh` compiles it with `swiftc`, writes the `Info.plist`
(bundle ID `io.starterdev.stayawake`, `LSUIElement` so there's no Dock
icon by default, minimum macOS 11, the `stayawake` URL scheme),
bundles the icon, and ad-hoc signs the result.

```
.
├── main.swift                  # the entire app
├── build.sh                    # ./build.sh → StayAwake.app
├── tests.swift                 # pure-logic tests
├── run-tests.sh                # bash run-tests.sh
├── AppIcon.icns                # bundled app icon (all macOS sizes)
├── AppIcon-1024.png
├── docs/                       # README installer/uninstaller mockups
│   ├── installer-midnight-teal.png
│   └── uninstaller-midnight-teal.png
├── packaging/                  # DMG background, uninstaller, icons
│   ├── make-dmg.sh             # designed Midnight Teal DMG
│   ├── make-background.swift   # DMG background artwork (generated)
│   ├── Uninstaller.swift       # StayAwake Uninstaller.app
│   ├── build-uninstaller.sh
│   └── make-uninstaller-icon.swift
├── .github/workflows/build.yml # CI: tests, build, DMG + artifacts
├── LICENSE                     # MIT
└── README.md
```

CI (GitHub Actions, macOS runner) runs the logic tests and builds the
app, the designed DMG, and the uninstaller on every pull request and
every push to `main`, attaching them to the run as downloadable
artifacts. Release assets are the DMG, the updater zip
(`StayAwake-app.zip`), and `StayAwake-Uninstaller.zip`. `main` is protected:
changes land through pull requests with CI green.

Want it to stop doing X or start doing Y? Open an issue — or edit
`main.swift`; it's one file on purpose.

## License

[MIT](LICENSE).

---

Developed by StarterDev
