<p align="center">
  <img src="AppIcon-1024.png" width="160" alt="StayAwake app icon">
</p>

<h1 align="center">StayAwake for Mac</h1>

<p align="center">
  <strong>Keep your Mac awake for exactly as long as you need — no more, no less.</strong>
</p>

<p align="center">
  <a href="https://github.com/femisowems/stayawake/actions/workflows/build.yml"><img src="https://github.com/femisowems/stayawake/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="https://github.com/femisowems/stayawake/releases"><img src="https://img.shields.io/badge/version-v2.7.0-0f766e" alt="Version v2.7.0"></a>
  <a href="https://github.com/femisowems/stayawake/releases"><img src="https://img.shields.io/github/downloads/femisowems/stayawake/total" alt="Downloads"></a>
  <a href="https://github.com/femisowems/stayawake/blob/main/LICENSE"><img src="https://img.shields.io/github/license/femisowems/stayawake" alt="License"></a>
</p>

StayAwake is a tiny, free, open-source macOS menu bar app that prevents your
Mac (and optionally its display) from sleeping for a preset time, a custom
duration, or indefinitely. It was built for a simple, real need: keeping a
MacBook awake during long uploads, downloads, renders, and exports while you
step away — without digging through System Settings or leaving a
`caffeinate` command running in a terminal you might close by accident.

It uses the same underlying macOS mechanism as the system's own tools
(IOKit power assertions — the API behind `caffeinate`), in a single Swift
file with **no dependencies, no account, no tracking, and nothing sent
anywhere**.

![The StayAwake mini timer in the Daylight theme](screenshot-mini-timer.png)

*The floating mini timer (Daylight theme) — always on top, with the live
countdown, the end time, and Hide / +15 min / Stop controls.*

![StayAwake Settings window](screenshot-settings.png)

*Settings (sidebar redesign in v2.7 — screenshot pending retake on a Mac):
search every setting, grouped cards, and a live preview of both the pill
and the full mini timer restyling as you pick a theme, form, or size.*

---

## Features

- **Menu bar app, no Dock icon** — a native coffee-cup glyph (SF Symbol,
  adapts to light/dark menu bars) with a live countdown while a session
  runs, a moon glyph when off. While a Settings or About window is open,
  StayAwake also gets a real application menu bar (**StayAwake · Edit ·
  Modes · View · Window · Help**) and a Dock icon; close the last window
  and it goes back to menu-bar-only. The floating pill never steals
  focus from the app you're working in.
- **Three modes** (v2.6) — one-tap tiles with duration pills at the top
  of the menu, each behaving differently:
  - **Serious** — studying / getting work done at the desk. System and
    screen held awake, mini-timer pill visible. 2h / 4h / 8h / ∞
    (default 4h).
  - **Idle** — long downloads and long-running jobs while you're away.
    System held awake and the **monitor kept awake by default** (toggle
    it off to let the screen sleep instead); quiet — menu-bar countdown
    only. 2h / 4h / 8h / ∞ (default 8h).
  - **Break** — stepping away from the desk for 15 / 30 / 45 minutes.
    When the break ends you get a gentle nudge — **I'm back**,
    **+5 min**, or **Let it sleep** — and if there's no response within
    two minutes the session ends so the Mac may sleep.
- **Preset durations** — 15 min, 30 min, 1 hour, 2 hours, 4 hours, 8 hours
  (under *More durations (no mode)*), plus custom minutes per mode and
  indefinite sessions.
- **Floating mini timer** — a capsule pill showing the mode
  and live countdown. Hovering previews the rounded card (progress bar,
  end time, **+15 min**, **Stop**, and **Hide**); **clicking the pill
  switches to the full mini timer and it stays**, and the card's chevron
  (⌄, top-right) switches back to the pill. **Right-click the pill or
  the card** to switch between *Pill* and *Mini Timer* (checkmark on
  the current form), and **drag either form anywhere** — it stays
  where you drop it, across form switches, sessions, and relaunches,
  and can never be lost off-screen. **Settings → General → Mini
  timer form** picks which form a session starts in — *Pill* (the
  default) or *Full timer* — and applies live. It is
  *truly* always on top: it floats above other windows, follows you
  across Spaces, and shows over full-screen apps. *Show mini timer*
  in the menu brings it back.
- **Real sleep prevention** — IOKit power management assertions prevent
  system sleep for the whole session; display sleep is also prevented
  unless you turn it off (below).
- **Allow display to sleep** (optional, no-mode sessions) — keep the
  *system* working while letting the screen go dark, for overnight jobs.
  Mode sessions follow their own rule (above); Idle's is the
  **Idle: keep monitor awake** toggle in the menu and Settings → General.
- **Battery safeguards** (laptops only — on a desktop with no battery
  these menu items are hidden and the Settings controls sit dormant)
  - *Stop on low battery* (on by default): the session ends automatically
    if the battery reaches 20% while discharging, so an unattended laptop
    never drains itself flat.
  - *Deactivate when switching to battery* (optional): the session ends
    the moment you unplug.
- **End-of-session chime** — a soft Glass sound when a timed session
  expires, so you know it finished.
- **Settings that stick** — every preference (toggles, theme, hotkey,
  default duration) is saved and restored on relaunch, not reset every
  time you quit.
- **Scriptable** — a `stayawake://` URL scheme (see *Automation* below)
  lets Shortcuts, shell scripts, Raycast, Alfred and friends start and
  stop sessions.
- **Launch at login** — a menu toggle (macOS 13+) so StayAwake is
  already in your menu bar when you log in. Every push to this repo is
  also compiled by GitHub Actions on a macOS runner, with the built app
  attached to the run as a downloadable artifact.
- **Six panel themes** — the mini timer comes in *Midnight Teal*
  (default, matches the icon), *Graphite*, *Daylight*, *Amber Dusk*,
  *Frosted Glass*, and *High Contrast*, switchable from the menu's
  **Theme** submenu and remembered between launches. Themes are solid
  colour sets, so the countdown stays readable against any desktop —
  the old translucent HUD could wash its white text out to
  near-invisible on light backgrounds, which is why Frosted Glass is
  near-opaque and never the default.
- **A Settings window of its own** — **Settings…** (⌘,) opens a
  System Settings-style **sidebar window** (v2.7) with search across
  every setting, grouped cards, and a persistent **live preview** of
  both the pill and the full mini timer: *General* (mini timer form —
  Pill or Full timer, launch at login, activate at launch, **start a
  mode at login**, activate on left-click, mini timer on start, Idle
  keep-monitor-awake, reset mini-timer position, restore defaults),
  *Appearance* (the six themes as swatches, **mini timer size**
  Small/Medium/Large, **menu bar countdown on/off**, dimmed menu bar
  icon while off), *Shortcuts* (a recordable global hotkey, ⌃⌥⌘S by
  default, plus the URL scheme), *Advanced* (default duration,
  per-mode default durations, **Break grace period** with optional
  repeating nudge chime, display sleep, pause while the screen is
  locked, battery options with an adjustable **low-battery threshold**
  — dormant with no battery — end-of-session sound and optional
  **session-end notifications**), and *Updates* (current version,
  update status, **automatic update checks on/off**, Check for
  Updates, and the Developed by StarterDev credit). Every setting
  ships with a sensible default already selected and persists between
  launches; on an existing install the window simply shows your
  current values, and the v2.7 additions default to the previous
  behaviour.
- **One-click updates** (v2.5) — StayAwake checks a small public
  version feed at launch and on demand (**Check for Updates…** in
  the menu, or Settings → Updates). Install downloads the new
  release, verifies its SHA-256 checksum, swaps the app and
  relaunches it — no manual re-download. *Later* snoozes the
  prompt for a day; *Skip This Version* silences it for that
  release only.
- **Private by design** — no data collected, no settings synced,
  no analytics. The only network request the app ever makes is
  the update check above, and it sends nothing about you or
  your Mac.

## Requirements

- macOS 11 (Big Sur) or later
- To build from source: the free **Xcode Command Line Tools** (for
  `swiftc`). You do **not** need the full Xcode app, an Apple Developer
  account, or the App Store.

## Quick start

```sh
git clone https://github.com/femisowems/stayawake.git
cd stayawake
chmod +x build.sh
./build.sh
```

That compiles the app and produces **`StayAwake.app`** in the same folder,
with its icon bundled and an ad-hoc code signature applied.

If the build says `swiftc` is missing, install the Command Line Tools
first, wait for Apple's installer to finish, then run `./build.sh` again:

```sh
xcode-select --install
```

## Installing on your MacBook

**Watch the install** (about a minute) — downloading the release, the one-time Gatekeeper approval, and the first launch:

<img width="960" height="540" alt="stayawake-install-guide" src="https://github.com/user-attachments/assets/a01be673-9363-436d-8f44-569d6372c056" />

▶ [Watch the same walkthrough as a video with narration (0:46)](https://github.com/user-attachments/assets/11c11a02-1045-41e9-add3-c08383c72a2b)

### Option A — Download the ready-made app (no Terminal needed)

1. Go to the [**latest release**](https://github.com/femisowems/stayawake/releases/latest)
   and download **`StayAwake-app.zip`**. It lands in your **Downloads**
   folder.
2. Double-click `StayAwake-app.zip` to unzip it. You now have
   **`StayAwake.app`**.
3. Drag **`StayAwake.app`** into your **Applications** folder.
4. Open **Applications** and double-click **StayAwake**.
5. The first time only, macOS will say *"Apple could not verify
   StayAwake"* — this is expected for a free app that isn't notarized.
   **Don't click "Move to Trash."** Click **Done**, then go to
   **System Settings → Privacy & Security**, scroll to the **Security**
   section, click **Open Anyway**, and confirm with **Open**. The full
   walkthrough, with a Terminal alternative, is in *First launch*
   below. You only do this once — later launches and updates open
   normally.
6. StayAwake is running when you see ☕ (or 💤 while it's off) in your
   **menu bar** at the top-right of the screen. There is no window and
   no Dock icon — click the menu bar icon for durations, the mini
   timer, and Settings.

Optional: to have StayAwake start by itself when you log in, open its
menu and turn on **Launch at login** (macOS 13+), or add it under
**System Settings → General → Login Items** on older systems.

### Option B — Build it yourself

Follow *Quick start* above to produce `StayAwake.app`, then drag it
into **Applications** and double-click it. A copy you build on your own
Mac is never blocked by Gatekeeper, so step 5 above doesn't apply.

### Updating

From v2.5 on, StayAwake updates itself: when a new version is
available it offers **Install** (in the launch prompt, from
**Check for Updates…** in the menu, or in Settings → Updates).
The download is verified against the release's SHA-256 checksum,
then the app swaps itself and relaunches. Your settings carry
over — they're stored outside the app.

Updating *from* v2.4 or earlier is manual one last time (those
versions have no updater): download the newer release, quit
StayAwake from its menu bar icon, drag the new `StayAwake.app`
into **Applications** and choose **Replace**, then launch it
again.

### Uninstalling

Quit StayAwake from its menu bar icon, then drag `StayAwake.app` from
**Applications** to the Trash. To remove its settings too, run
`defaults delete io.starterdev.stayawake` in Terminal.

## First launch — the "Apple could not verify" dialog

If you downloaded a prebuilt `StayAwake.app` (for example the artifact
from a CI run) instead of building it yourself, the first launch will
likely show:

> **"StayAwake" Not Opened** — Apple could not verify "StayAwake" is
> free of malware that may harm your Mac or compromise your privacy.

This is expected, and it does not mean anything is wrong with the app.
StayAwake is signed with an ad-hoc signature, not a paid Apple Developer
ID, and it is not notarized — so Gatekeeper blocks any *downloaded* copy
until you approve it once. The source is right here in this repo; the
build takes one command, and CI builds it from this exact code.

**Do not click "Move to Trash."** Click **Done**, then approve it once:

1. Open **System Settings → Privacy & Security**.
2. Scroll to the **Security** section. You will see a line saying
   "StayAwake" was blocked to protect your Mac.
3. Click **Open Anyway**, authenticate (Touch ID or password), then
   click **Open** in the confirmation dialog.

StayAwake launches, and macOS remembers the exception — every later
launch, including updates you replace in place in Applications, opens
normally.

**Terminal alternative** (same result, one command — it removes the
"downloaded from the internet" quarantine flag that triggers the block):

```sh
xattr -dr com.apple.quarantine /Applications/StayAwake.app
```

**Skip the dialog entirely:** build from source instead (see *Quick
start*). An app compiled on your own Mac is never quarantined, so it
opens without any of this.

## How to use it

Click the menu bar icon to open the menu:

| Action | What it does |
| --- | --- |
| **Serious / Idle / Break tiles** | Tap a duration pill (2h/4h/8h/∞ for Serious & Idle, 15m/30m/45m for Break) to start that mode for that long; tap the tile itself for the mode's default. The running/last mode is highlighted. |
| **Custom minutes →** | Start any mode (or a no-mode session) for a duration you enter. |
| **More durations (no mode) →** | The classic presets: 15m / 30m / 1h / 2h / 4h / 8h / indefinitely. |
| **Show mini timer** | Bring the floating pill/card back if you hid it, in whichever form it was in. |
| **Add 15 minutes** | Extend the running timed session. |
| **Deactivate** | End the current session immediately. |
| **Idle: keep monitor awake** | Toggle: Idle holds the monitor awake (default on) or lets the screen sleep. |
| **Stop at 20% battery** | Laptop only (hidden on a desktop): auto-stop at 20% battery while unplugged (default on). |
| **Deactivate when switching to battery** | Laptop only: end the session when unplugged (default off). |
| **Theme →** | Pick the mini timer's theme: Midnight Teal, Graphite, Daylight, Amber Dusk, Frosted Glass, or High Contrast. |
| **Launch at login** | Toggle automatic start at login (macOS 13+). The menu also shows the current version at the top. |
| **Settings…** (⌘,) | Open the Settings window: General (incl. Idle monitor toggle), Appearance (theme swatches with a live preview), Shortcuts (recordable global hotkey, ⌃⌥⌘S by default), Advanced (default + per-mode durations, pause while locked, battery options, end-of-session sound), and Updates. |
| **Check for Updates…** | Check the version feed now; offers a one-click install when a newer version exists, and flashes "✓ Up to date" in the menu bar when it doesn't. |
| **Quit StayAwake** | Quit the app (also ends any session). |

While a session runs, the menu bar shows ☕ plus the time remaining, and
the mini-timer pill shows the mode and countdown — hover to
preview the card with the progress bar and exact end time, or click the
pill to switch to the full mini timer for good (the card's ⌄ chevron
switches back; Settings → General → *Mini timer form* sets the starting
form). **Right-click** the pill or card to switch forms, and **drag**
either one anywhere on screen — the spot is remembered. Use
**+15 min** on the card to extend a session without reopening the menu, or
**Stop** to end it on the spot. Idle runs quietly with no pill; Break ends
with the I'm back / +5 min / Let it sleep nudge.

Open **Settings…** (or **About StayAwake**) and StayAwake takes over the
top-of-screen menu bar like a regular app — **StayAwake** (About, Check
for Updates, Settings ⌘,, Services, Hide, Quit ⌘Q), **Edit** (for text
fields), **Modes** (start Serious/Idle/Break with durations, Add 15
Minutes, Stop Session, the Idle keep-monitor-awake toggle, with a
checkmark on the running mode), **View** (Theme, Show/Hide Mini Timer),
**Window**, and **Help** — plus a Dock icon. Close the last window and
both go away again, handing the menu bar back to the app you were in.
Hovering or clicking the pill never does this: it stays non-activating
so your study/work app keeps focus.

### Good to know

- Closing the mini timer panel (**Hide**) does **not** end the session —
  the countdown in the menu bar keeps running.
- The Dock icon and application menus only appear while a Settings or
  About window is open; the rest of the time StayAwake is menu-bar-only.
- Quitting the app, shutting down, or closing the lid ends a session.
- Settings apply immediately and persist across relaunches — set them
  once.

## Automation — the `stayawake://` URL scheme

StayAwake registers a URL scheme, so anything that can open a URL can
drive it:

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

In **Shortcuts**, use the *Open URLs* action with one of the URLs above —
that is the easiest way to bind a session to a keyboard shortcut, a Focus
mode, or a time of day. (Native App Intents would need a full Xcode
project; the URL scheme covers the same ground for this app.)

## Limits (these are macOS limits, not app bugs)

- **Lid closed:** with the lid shut, a MacBook sleeps no matter what —
  unless it is on a charger with an external display attached. Keep the
  lid open for unattended jobs.
- **Scheduled sleep/shutdown:** a `pmset` sleep schedule or automatic
  logout set in System Settings overrides StayAwake.
- **No fake activity:** StayAwake keeps the machine and screen awake; it
  does not simulate mouse movement or keystrokes, so apps like Slack or
  Teams may still show you as away. That is deliberate.

## Troubleshooting

**`swiftc not found` when building**
Run `xcode-select --install`, let it finish, then `./build.sh` again.

**macOS says the app can't be opened / "Apple could not verify…"**
The app is ad-hoc signed, not notarized by Apple. On current macOS the
dialog has no Open button — see *First launch* above for the
**Open Anyway** steps (or the one-line Terminal fix).

**The menu bar icon doesn't appear**
Make sure you launched the built `StayAwake.app` (not the source files).
Menu bar space can also be tight on notched MacBooks — quit another menu
bar app and relaunch StayAwake.

**The Mac still slept during a session**
Check the lid (must be open on a laptop), any `pmset` schedule
(`pmset -g sched` in Terminal shows them), and whether the battery
safeguard ended the session at 20%.

**I want it to stop doing X / start doing Y**
Open an issue — or edit `main.swift`; it is one file on purpose.

## How it works

StayAwake is a single-file AppKit app (`main.swift`). It holds
an IOKit power assertion (`IOPMAssertionCreateWithName`) of type
`PreventUserIdleSystemSleep` for the session, plus
`PreventUserIdleDisplaySleep` unless display sleep is allowed — exactly
what the built-in `caffeinate -di` command does, wrapped in a menu bar UI
with a countdown, a floating `NSPanel` mini timer (`.floating` level,
`canJoinAllSpaces` + `fullScreenAuxiliary`), battery monitoring, and an
expiry timer. The toggles persist in `UserDefaults`, and the
`stayawake://` URL scheme arrives as standard open-URL Apple Events.
`build.sh` compiles it with `swiftc`, writes the
`Info.plist` (bundle ID `io.starterdev.stayawake`, `LSUIElement` so there
is no Dock icon, minimum macOS 11, the `stayawake` URL scheme), bundles
the icon, and ad-hoc signs the result. Since v2.5 the update checker
reads a public version feed (a GitHub gist) and verifies each download
by SHA-256 before swapping the bundle; the app's pure logic is covered
by `tests.swift`, which CI runs before every build.

## Project layout

```
.
├── main.swift     # the entire app
├── build.sh       # one-command build: ./build.sh → StayAwake.app
├── tests.swift    # logic tests (CI runs them before the build)
├── run-tests.sh   # bash run-tests.sh
├── AppIcon.icns   # bundled app icon (all macOS sizes)
├── AppIcon-1024.png
├── screenshot-mini-timer.png   # the floating mini timer (Daylight)
├── screenshot-settings.png     # Settings → Appearance, live theme preview
├── .github/workflows/build.yml   # CI: logic tests, then compiles the app on every push
├── LICENSE        # MIT
└── README.md
```

## Downloading vs building

Either way works. The [Releases page](https://github.com/femisowems/stayawake/releases/latest)
carries a prebuilt `StayAwake.app` for every version — the exact build
GitHub Actions compiled from this source (each release asset's digest
matches its workflow run's artifact, so you can verify it yourself).
Building from source instead takes one command (see *Quick start*) and
has one advantage: macOS only quarantines *downloaded* files, so a copy
you compiled yourself skips the Gatekeeper first-launch dialog
entirely.

## Privacy

StayAwake collects nothing and stores nothing beyond its own toggle
states. There is no analytics and no account. Since v2.5 the app makes
exactly one kind of network request: checking a small public version
feed for updates (and downloading a release you choose to install).
The check sends nothing about you or your Mac — it is a plain file
download.

---

Built by StarterDev for
a single job: a Mac that stays awake while the work finishes.
