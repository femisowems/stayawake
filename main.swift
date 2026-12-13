// StayAwake for Mac — native version of the Library app.
// Single-file AppKit app: menu bar item + floating always-on-top mini timer.
//
// Features:
//   - Three modes (v2.6): Serious (studying / getting work done),
//     Idle (long downloads / jobs, monitor kept awake by default)
//     and Break (stepping away, with an end-of-break nudge) —
//     one-tap tiles with duration pills in the menu. Desktop-first:
//     battery options hide on a Mac with no battery.
//   - Preset durations 15m / 30m / 1h / 2h / 4h / 8h, custom minutes, indefinite
//   - IOKit power assertions keep the Mac (and optionally the display) awake
//   - Floating mini timer: a capsule pill (mode + countdown) in a
//     corner; hover previews the rounded card, clicking the pill
//     switches to the full mini timer and it stays (the card's
//     chevron switches back), and Settings picks which form a
//     session starts in (v2.6.1); drag the pill or card anywhere
//     and it stays where you drop it, right-click either form to
//     switch between Pill and Mini Timer (v2.6.2) —
//     level .floating, joins all Spaces, visible over other apps
//     and in full screen, draggable, with countdown/elapsed,
//     progress bar, end time, +15 min and Stop
//   - Low-battery guard: auto-stop at <= 20% while discharging (on by default)
//   - Optional: deactivate when switching to battery; allow display to sleep
//   - The three toggles persist in UserDefaults across relaunches
//   - URL scheme for automation: stayawake://activate?minutes=30,
//     stayawake://deactivate, stayawake://toggle (works from Shortcuts,
//     scripts, Raycast, Alfred…)
//   - Launch at login toggle (SMAppService, macOS 13+; older systems use
//     System Settings → Login Items) and a version line in the menu
//   - Application menu bar (v2.6): a real StayAwake · Edit · Modes ·
//     View · Window · Help menu while a Settings/About window is open
//     (activation policy switches to .regular, Dock icon appears), back
//     to menu-bar-only when the last window closes. The pill/card never
//     steals focus from the app you're working in.
//   - Six panel themes (Midnight Teal default, Graphite, Daylight,
//     Amber Dusk, Frosted Glass, High Contrast) in a Theme submenu,
//     persisted in UserDefaults
//   - End-of-session chime
//   - Settings window (v2.7 sidebar redesign, Variation A):
//     System Settings-style sidebar (General, Appearance,
//     Shortcuts, Advanced, Updates) with search across every
//     setting, grouped cards, and a persistent live preview of
//     both the pill and the full mini timer. Theme swatches, a
//     recordable global hotkey (default ⌃⌥⌘S), per-mode default
//     durations, reset mini-timer position, restore defaults,
//     and a "Developed by StarterDev" credit. Every setting
//     persists and ships with a sensible default pre-selected.
//   - One-click updates (v2.5): a public version feed is checked at
//     launch and on demand (menu item, plus a fifth Settings tab);
//     Install downloads the new release, verifies its SHA-256, swaps
//     the app bundle and relaunches. Power-assertion and hotkey
//     registration failures are checked and surfaced (also v2.5),
//     and battery readings come from IOKit power sources instead
//     of a pmset subprocess.
//
// Build with ./build.sh (swiftc, Xcode Command Line Tools). No dependencies.

import Cocoa
import Carbon
import IOKit.pwr_mgt
import IOKit.ps
import ServiceManagement
import UserNotifications

// MARK: Pure helpers (shared with tests.swift)

/// "0:00" under an hour, "1:00:00" at an hour and beyond;
/// negative input clamps to zero.
func formatDuration(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
    return String(format: "%d:%02d", s / 60, s % 60)
}

/// The custom-duration field: a positive whole number of minutes,
/// or nil for anything else (empty, zero, negative, non-numeric).
func parseCustomMinutes(_ text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let value = Int(trimmed), value > 0 else { return nil }
    return value
}

/// Battery charge as a percentage, clamped to 0...100; nil when
/// the capacity figures are unusable.
func batteryPercent(current: Int, max: Int) -> Int? {
    guard max > 0, current >= 0 else { return nil }
    return min(100, Int((Double(current) / Double(max) * 100).rounded()))
}

/// Dotted-version compare for the update feed: true when
/// `candidate` is strictly newer than `current`. Missing
/// components count as 0, so "2.5" and "2.5.0" are equal.
func isNewerVersion(_ candidate: String, than current: String) -> Bool {
    let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
    let b = current.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(a.count, b.count) {
        let x = i < a.count ? a[i] : 0
        let y = i < b.count ? b[i] : 0
        if x != y { return x > y }
    }
    return false
}

/// The three session modes (v2.6). Each differs in behaviour, not
/// just name: Serious holds system + display awake with the pill
/// visible; Idle holds the system (and, by default, the monitor)
/// awake quietly for long downloads/jobs; Break holds the Mac for
/// a short window, then nudges — and lets it sleep if there's no
/// response within the grace period.
enum StayAwakeMode: String, CaseIterable, Equatable, Hashable {
    case serious
    case idle
    case breakMode = "break"

    var title: String {
        switch self {
        case .serious: return "Serious"
        case .idle: return "Idle"
        case .breakMode: return "Break"
        }
    }
    var tagline: String {
        switch self {
        case .serious: return "Studying / getting work done"
        case .idle: return "Long downloads & jobs"
        case .breakMode: return "Stepping away from the desk"
        }
    }
    var symbolName: String {
        switch self {
        case .serious: return "book.fill"
        case .idle: return "arrow.down.circle.fill"
        case .breakMode: return "pause.circle.fill"
        }
    }
    /// Duration pills offered for the mode, in minutes; 0 = indefinite.
    var durations: [Int] {
        switch self {
        case .serious, .idle: return [120, 240, 480, 0]
        case .breakMode: return [15, 30, 45]
        }
    }
    /// Factory default duration in minutes (user-adjustable in Settings).
    var factoryDefaultMinutes: Int {
        switch self {
        case .serious: return 240
        case .idle: return 480
        case .breakMode: return 15
        }
    }
    /// Whether the mini-timer pill shows when a session starts.
    /// Idle is quiet: menu-bar countdown only.
    var showsPanelOnStart: Bool { self != .idle }
    /// Short pill label for a duration: "15m", "2h", "∞".
    static func durationLabel(_ minutes: Int) -> String {
        if minutes <= 0 { return "∞" }
        if minutes % 60 == 0 { return "\(minutes / 60)h" }
        return "\(minutes)m"
    }
}

/// Whether the display may sleep during a session. Mode sessions
/// decide for themselves: Serious and Break always hold the
/// display; Idle follows the keep-monitor-awake toggle (on by
/// default). No-mode sessions keep the legacy global toggle.
func displaySleepAllowed(mode: StayAwakeMode?, allowDisplaySleep: Bool,
                         idleKeepScreenAwake: Bool) -> Bool {
    switch mode {
    case .some(.serious), .some(.breakMode): return false
    case .some(.idle): return !idleKeepScreenAwake
    case .none: return allowDisplaySleep
    }
}

/// Battery controls only make sense on a Mac with a battery;
/// on a desktop they hide (menu) / sit dormant (Settings).
func batteryControlsVisible(hasBattery: Bool) -> Bool { hasBattery }

/// Break end-of-session phases: still running, nudging (waiting
/// for I'm back / +5 / Let it sleep), or grace expired — at
/// which point the session ends and the Mac may sleep.
enum BreakPhase { case running, nudging, expired }
let breakGraceSeconds = 120
func breakPhase(secondsPastDeadline: Int, graceSeconds: Int = breakGraceSeconds) -> BreakPhase {
    if secondsPastDeadline < 0 { return .running }
    if secondsPastDeadline < graceSeconds { return .nudging }
    return .expired
}

/// Resolve a requested duration for a mode: an explicit positive
/// value wins; indefinite (0) is honoured for Serious/Idle but a
/// Break always has a real length, so it falls back to the mode
/// default — as does a missing value.
func resolvedMinutes(mode: StayAwakeMode, requested: Int?, modeDefault: Int) -> Int {
    guard let requested else { return modeDefault }
    if requested > 0 { return requested }
    return mode == .breakMode ? modeDefault : 0
}

/// Parse a stayawake:// URL into (action, mode, minutes).
/// Backward compatible: stayawake://activate?minutes=30 still
/// works with no mode; mode=serious|idle|break is the v2.6 form.
func parseStayAwakeURL(_ url: URL) -> (action: String, mode: StayAwakeMode?, minutes: Int?) {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    let mode = items.first(where: { $0.name == "mode" })?.value
        .flatMap { StayAwakeMode(rawValue: $0.lowercased()) }
    let minutes = items.first(where: { $0.name == "minutes" })?.value.flatMap { Int($0) }
    return (url.host ?? "", mode, minutes)
}

/// Panel theme names in menu order. Midnight Teal is the default;
/// Frosted Glass and High Contrast are extras, never the default.
let panelThemeNames = ["Midnight Teal", "Graphite", "Daylight",
                       "Amber Dusk", "Frosted Glass", "High Contrast"]

/// Top-level application menus (Variation A, approved Dec 12).
/// Deliberately no File menu — StayAwake has no documents.
let appMenuTitles = ["StayAwake", "Edit", "Modes", "View", "Window", "Help"]

/// Activation policy state machine: StayAwake is a menu-bar agent
/// (.accessory, no Dock icon, previous app owns the menu bar)
/// except while a real window (Settings/About) is open or a modal
/// alert is up — then it is a regular app that owns the menu bar
/// and shows a Dock icon. The floating pill/card never counts:
/// interacting with it must not steal focus from the app Femi is
/// studying/working in.
func isRegularActivation(realWindowCount: Int, modalCount: Int) -> Bool {
    realWindowCount > 0 || modalCount > 0
}

/// Derived state for the Modes application menu: which mode gets
/// the checkmark, whether Add 15 / Stop are enabled, and the Idle
/// keep-monitor-awake toggle position.
struct ModesMenuState: Equatable {
    let checkedMode: StayAwakeMode?
    let add15Enabled: Bool
    let stopEnabled: Bool
    let idleKeepMonitorAwake: Bool
}

func modesMenuState(hasSession: Bool, isActive: Bool, isIndefinite: Bool,
                    breakNudging: Bool, currentMode: StayAwakeMode?,
                    idleKeepScreenAwake: Bool) -> ModesMenuState {
    ModesMenuState(
        checkedMode: hasSession ? currentMode : nil,
        // Add 15 needs a live, timed session that isn't already
        // in the Break nudge (paused-for-lock has no assertions,
        // so isActive is false there too).
        add15Enabled: hasSession && isActive && !isIndefinite && !breakNudging,
        stopEnabled: hasSession,
        idleKeepMonitorAwake: idleKeepScreenAwake)
}

/// Full duration title for the Modes menu submenus:
/// "Indefinitely", "15 minutes", "1 hour", "4 hours".
func modeDurationTitle(_ minutes: Int) -> String {
    if minutes <= 0 { return "Indefinitely" }
    if minutes == 60 { return "1 hour" }
    if minutes % 60 == 0 { return "\(minutes / 60) hours" }
    return "\(minutes) minutes"
}

/// The two mini-timer forms (v2.6.1): the capsule pill and the
/// full rounded card. Settings picks which form a session starts
/// in; clicking the pill switches to the full timer and it stays,
/// the card's chevron switches back to the pill.
enum MiniTimerForm: String, CaseIterable, Equatable {
    case pill
    case full

    var title: String {
        switch self {
        case .pill: return "Pill"
        case .full: return "Full timer"
        }
    }
}

/// UserDefaults key for the Settings mini-timer form choice.
let miniTimerFormDefaultsKey = "miniTimerForm"

/// Stored form choice -> form. Anything missing or unrecognised
/// (including every pre-2.6.1 install) means Pill, so existing
/// behaviour is unchanged until the user chooses otherwise.
func resolvedMiniTimerForm(fromStored value: String?) -> MiniTimerForm {
    value.flatMap { MiniTimerForm(rawValue: $0) } ?? .pill
}

/// Mini-timer form state machine. The card shows when any of
/// these holds: the Break nudge is up (it always pins the card),
/// the user pinned it open (clicked the pill, or the Settings
/// default is Full timer), or the mouse is hovering the pill as
/// a preview. Collapsing via the card's chevron suppresses the
/// hover preview until the mouse leaves and re-enters, so the
/// click that collapses doesn't instantly re-expand under the
/// cursor. Hide/Show leave the form untouched.
struct MiniTimerFormState: Equatable {
    private(set) var defaultForm: MiniTimerForm
    private(set) var pinnedExpanded: Bool
    private(set) var hovering = false
    private(set) var hoverSuppressed = false
    private(set) var nudging = false

    init(defaultForm: MiniTimerForm = .pill) {
        self.defaultForm = defaultForm
        pinnedExpanded = defaultForm == .full
    }

    var isExpanded: Bool { nudging || pinnedExpanded || hovering }

    /// A new session starts in the Settings default form.
    mutating func sessionStarted() {
        pinnedExpanded = defaultForm == .full
        hovering = false
        hoverSuppressed = false
        nudging = false
    }

    /// Session over: back to the default form for next time.
    mutating func sessionEnded() { sessionStarted() }

    /// Clicking the pill switches to the full mini timer, pinned:
    /// mouse-exit no longer collapses it.
    mutating func pillClicked() {
        pinnedExpanded = true
        hoverSuppressed = false
    }

    /// The card's chevron switches back to the pill. The hover
    /// preview stays suppressed until the mouse leaves, so the
    /// collapsing click doesn't re-expand it under the cursor.
    mutating func collapseClicked() {
        pinnedExpanded = false
        hovering = false
        hoverSuppressed = true
    }

    /// Hover preview: only while a session runs and the preview
    /// isn't suppressed by a just-clicked collapse.
    mutating func mouseEntered(hasSession: Bool) {
        if hasSession && !hoverSuppressed { hovering = true }
    }

    mutating func mouseExited() {
        hovering = false
        hoverSuppressed = false
    }

    /// The Break nudge always pins the card open, whatever the
    /// current form, until it is answered.
    mutating func nudgeStarted() { nudging = true }

    /// Nudge answered (+5 min): back to the toggled/default form.
    /// Hover is suppressed so a Pill-default card collapses at
    /// once even though the mouse is still over it.
    mutating func nudgeResolved() {
        nudging = false
        hovering = false
        hoverSuppressed = true
    }

    /// Settings default changed: it becomes the current form too
    /// (applied live when the panel is visible), with the same
    /// hover suppression when collapsing to the pill.
    mutating func settingsDefaultChanged(to form: MiniTimerForm) {
        defaultForm = form
        pinnedExpanded = form == .full
        if form == .pill {
            hovering = false
            hoverSuppressed = true
        }
    }

    /// Hide/Show retain the current form exactly as it was.
    mutating func panelHidden() {}
    mutating func panelShown() {}

    /// Right-click menu pick (v2.6.2): Mini Timer pins the card
    /// open, Pill collapses back (hover suppressed, like the
    /// chevron). The Break nudge keeps the card pinned whatever
    /// is picked, until it is answered.
    mutating func contextMenuPicked(_ form: MiniTimerForm) {
        switch form {
        case .full: pillClicked()
        case .pill: if !nudging { collapseClicked() }
        }
    }
}

/// Which form the right-click menu checkmarks: whatever is on
/// screen right now — the card (pinned, hover preview, or the
/// Break nudge) reads as Mini Timer, the capsule as Pill.
func contextMenuCheckedForm(isExpanded: Bool) -> MiniTimerForm {
    isExpanded ? .full : .pill
}

// MARK: Settings sidebar (v2.7, pure helpers)

/// Settings sections in sidebar order (Variation A). The same
/// five areas the old five-tab window had — this is a redesign,
/// not a behaviour change, so every control keeps its wiring.
enum SettingsSection: String, CaseIterable, Equatable {
    case general, appearance, shortcuts, advanced, updates

    var title: String {
        switch self {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .shortcuts: return "Shortcuts"
        case .advanced: return "Advanced"
        case .updates: return "Updates"
        }
    }
    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintpalette"
        case .shortcuts: return "command"
        case .advanced: return "slider.horizontal.3"
        case .updates: return "arrow.down.circle"
        }
    }
}

/// One searchable setting: a stable id, its section, the label
/// shown in the window, and extra search words. The catalog is
/// the inventory the sidebar search filters, and the tests pin
/// it against the old five tabs so nothing is lost in the
/// redesign.
struct SettingsCatalogItem: Equatable {
    let id: String
    let section: SettingsSection
    let title: String
    let keywords: String
}

let settingsCatalog: [SettingsCatalogItem] = [
    .init(id: "miniTimerForm", section: .general,
          title: "Mini timer form", keywords: "pill full timer capsule"),
    .init(id: "showPanelOnStart", section: .general,
          title: "Show the mini timer when a session starts",
          keywords: "panel floating visible"),
    .init(id: "idleKeepScreenAwake", section: .general,
          title: "Idle: keep the monitor awake",
          keywords: "idle display screen download monitor"),
    .init(id: "launchAtLogin", section: .general,
          title: "Launch at login", keywords: "startup login boot open"),
    .init(id: "activateAtLaunch", section: .general,
          title: "Activate at launch", keywords: "startup start session"),
    .init(id: "activateOnLeftClick", section: .general,
          title: "Activate on left-click",
          keywords: "click menu bar toggle"),
    .init(id: "startModeAtLogin", section: .general,
          title: "Start a mode at login",
          keywords: "login startup mode serious idle break launch"),
    .init(id: "resetPanelPosition", section: .general,
          title: "Reset mini-timer position",
          keywords: "reset position drag anchor corner move"),
    .init(id: "restoreDefaults", section: .general,
          title: "Restore defaults",
          keywords: "reset factory defaults preferences"),
    .init(id: "theme", section: .appearance,
          title: "Mini timer theme",
          keywords: "theme colour color swatch midnight teal graphite daylight amber dusk frosted glass high contrast"),
    .init(id: "miniTimerSize", section: .appearance,
          title: "Mini timer size",
          keywords: "size small medium large pill card scale"),
    .init(id: "menuBarCountdown", section: .appearance,
          title: "Show countdown in menu bar",
          keywords: "menu bar countdown timer text glyph"),
    .init(id: "dimIconWhenOff", section: .appearance,
          title: "Dim the menu bar icon while StayAwake is off",
          keywords: "dim icon menu bar"),
    .init(id: "hotkey", section: .shortcuts,
          title: "Activate/deactivate StayAwake shortcut",
          keywords: "hotkey keyboard shortcut record global"),
    .init(id: "urlScheme", section: .shortcuts,
          title: "URL scheme automation",
          keywords: "url stayawake shortcuts raycast alfred script"),
    .init(id: "defaultDuration", section: .advanced,
          title: "Default duration",
          keywords: "duration minutes hours indefinite"),
    .init(id: "seriousDefault", section: .advanced,
          title: "Serious default duration",
          keywords: "serious mode duration"),
    .init(id: "idleDefault", section: .advanced,
          title: "Idle default duration",
          keywords: "idle mode duration"),
    .init(id: "breakDefault", section: .advanced,
          title: "Break default duration",
          keywords: "break mode duration"),
    .init(id: "breakGrace", section: .advanced,
          title: "Break grace period",
          keywords: "break grace nudge minutes wait"),
    .init(id: "nudgeRepeat", section: .advanced,
          title: "Repeat break nudge chime",
          keywords: "break nudge repeat chime sound"),
    .init(id: "allowDisplaySleep", section: .advanced,
          title: "Allow display to sleep while awake",
          keywords: "display screen sleep dark no-mode"),
    .init(id: "pauseOnLock", section: .advanced,
          title: "Pause while the screen is locked",
          keywords: "lock screen pause"),
    .init(id: "offOnBattery", section: .advanced,
          title: "Deactivate when switching to battery",
          keywords: "battery unplug power laptop"),
    .init(id: "lowBatteryGuard", section: .advanced,
          title: "Stop at low battery",
          keywords: "battery low guard percent laptop threshold"),
    .init(id: "lowBatteryThreshold", section: .advanced,
          title: "Low-battery threshold",
          keywords: "battery threshold percent slider guard laptop"),
    .init(id: "chimeOnEnd", section: .advanced,
          title: "Play a sound when a session ends",
          keywords: "chime sound end session"),
    .init(id: "sessionEndNotifications", section: .advanced,
          title: "Notify when a session ends",
          keywords: "notification notify alert session end break"),
    .init(id: "autoUpdateChecks", section: .updates,
          title: "Check for updates automatically",
          keywords: "automatic update check launch"),
    .init(id: "updates", section: .updates,
          title: "Check for Updates",
          keywords: "update version upgrade install"),
]

/// Search filter: every whitespace-separated word in the query
/// must appear in the item's title, section title, or keywords
/// (case-insensitive). An empty query matches everything, so
/// clearing the search field restores the full window.
func settingsSearchResults(query: String) -> [SettingsCatalogItem] {
    let words = query.lowercased()
        .split(whereSeparator: { $0.isWhitespace }).map(String.init)
    guard !words.isEmpty else { return settingsCatalog }
    return settingsCatalog.filter { item in
        let haystack = "\(item.title) \(item.section.title) \(item.keywords)"
            .lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }
}

/// Sections that have at least one setting matching the query,
/// in sidebar order.
func settingsSectionsMatching(query: String) -> [SettingsSection] {
    let matched = Set(settingsSearchResults(query: query).map(\.section))
    return SettingsSection.allCases.filter { matched.contains($0) }
}

/// Factory defaults for "Restore defaults" — the values a fresh
/// install starts with, already selected. Restoring assigns
/// these through the same properties (and therefore the same
/// UserDefaults keys) the controls use.
struct SettingsFactoryDefaults: Equatable {
    let allowDisplaySleep = false
    let offOnBattery = false
    let lowBatteryGuard = true
    let activateAtLaunch = false
    let activateOnLeftClick = false
    let showPanelOnStart = true
    let defaultMinutes = 0
    let dimIconWhenOff = true
    let pauseOnLock = false
    let chimeOnEnd = true
    let hotkeyKeyCode = 1        // S
    let hotkeyModifiers = 6400   // ⌃⌥⌘
    let idleKeepScreenAwake = true
    let seriousDefaultMinutes = StayAwakeMode.serious.factoryDefaultMinutes
    let idleDefaultMinutes = StayAwakeMode.idle.factoryDefaultMinutes
    let breakDefaultMinutes = StayAwakeMode.breakMode.factoryDefaultMinutes
    let startModeAtLogin: StayAwakeMode? = nil
    let menuBarCountdown = true
    let breakGraceMinutes = 2
    let nudgeRepeatChime = false
    let lowBatteryThreshold = 20
    let autoUpdateChecks = true
    let sessionEndNotifications = false
    let miniTimerSize = MiniTimerSize.medium
    let themeName = panelThemeNames[0]
    let miniTimerForm = MiniTimerForm.pill
    let lastMode = StayAwakeMode.serious
}

let settingsFactoryDefaults = SettingsFactoryDefaults()

// MARK: Quick-win settings (v2.7, pure helpers)

/// Mini timer size: Medium is the pre-2.7 pill/card size;
/// Small/Large scale both forms (and their fonts) around it.
enum MiniTimerSize: String, CaseIterable, Equatable {
    case small, medium, large
    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }
    var scale: CGFloat {
        switch self {
        case .small: return 0.85
        case .medium: return 1.0
        case .large: return 1.18
        }
    }
    var pillSize: NSSize {
        NSSize(width: 232 * scale, height: 44 * scale)
    }
    var cardSize: NSSize {
        NSSize(width: 320 * scale, height: 188 * scale)
    }
}

func resolvedMiniTimerSize(fromStored value: String?) -> MiniTimerSize {
    value.flatMap { MiniTimerSize(rawValue: $0) } ?? .medium
}

/// Start-a-mode-at-login choice; missing/unrecognised means
/// None, preserving pre-2.7 launch behaviour.
func resolvedStartModeAtLogin(fromStored value: String?) -> StayAwakeMode? {
    value.flatMap { StayAwakeMode(rawValue: $0) }
}

/// What launching the app should start: a chosen mode-at-login
/// supersedes the older plain Activate at launch; with no mode
/// chosen, Activate at launch behaves exactly as before.
struct LaunchSessionDecision: Equatable {
    let mode: StayAwakeMode?
    let plainActivate: Bool
}

func launchSessionDecision(startMode: StayAwakeMode?,
                           activateAtLaunch: Bool) -> LaunchSessionDecision {
    LaunchSessionDecision(mode: startMode,
                          plainActivate: startMode == nil && activateAtLaunch)
}

/// Menu bar title with the countdown toggle: off leaves the
/// glyph only (or the coffee fallback when no glyph resolved).
func menuBarCountdownTitle(showCountdown: Bool, hasImage: Bool,
                           countdownText: String) -> String {
    if showCountdown {
        return hasImage ? countdownText : "☕ " + countdownText
    }
    return hasImage ? "" : "☕"
}

/// Break grace choices in minutes; anything else stored means
/// the pre-2.7 hardcoded 2 minutes.
let breakGraceChoices = [1, 2, 5, 10]
func resolvedBreakGraceMinutes(stored: Int?) -> Int {
    guard let stored, breakGraceChoices.contains(stored) else { return 2 }
    return stored
}

/// Nudge chime repeat: every 30 seconds through the grace
/// period, only when the repeat toggle is on.
func shouldRepeatNudgeChime(enabled: Bool, secondsSinceLastChime: Int) -> Bool {
    enabled && secondsSinceLastChime >= 30
}

/// Low-battery threshold slider range; stored values clamp
/// into it, missing means the pre-2.7 hardcoded 20%.
func resolvedLowBatteryThreshold(stored: Int?) -> Int {
    guard let stored else { return 20 }
    return min(50, max(10, stored))
}

// MARK: Panel drag + position (v2.6.2, pure helpers)

/// Movement (points) before a press on the pill/card counts as
/// a drag instead of a click, so click-to-pin and the card
/// buttons keep working exactly as before.
let panelDragThreshold: CGFloat = 4

func isDragMovement(from start: NSPoint, to current: NSPoint,
                    threshold: CGFloat = panelDragThreshold) -> Bool {
    hypot(current.x - start.x, current.y - start.y) > threshold
}

/// UserDefaults keys for the dragged panel position, stored as
/// the panel's top-right anchor point (the corner form switches
/// grow/shrink from), so pill <-> card never jumps corners.
let panelAnchorXDefaultsKey = "miniTimerAnchorX"
let panelAnchorYDefaultsKey = "miniTimerAnchorY"

/// Stored anchor -> point. Missing or non-finite values (every
/// pre-2.6.2 install) mean no saved position: the panel starts
/// at the default top-right spot.
func resolvedPanelAnchor(storedX: Double?, storedY: Double?) -> NSPoint? {
    guard let storedX, let storedY, storedX.isFinite, storedY.isFinite
    else { return nil }
    return NSPoint(x: storedX, y: storedY)
}

/// Default panel position: the top-right anchor (16pt inset)
/// of a screen's visible frame — where the pill/card starts on
/// a fresh install, and where "Reset mini-timer position"
/// puts it back.
func defaultPanelAnchor(visibleFrame: NSRect) -> NSPoint {
    NSPoint(x: visibleFrame.maxX - 16, y: visibleFrame.maxY - 16)
}

/// Clamp a panel frame fully inside one of the visible screen
/// frames: the screen it overlaps most, or — when it overlaps
/// none (display unplugged, resolution changed) — the screen
/// whose centre is nearest. The panel can never be dropped or
/// restored somewhere it can't be seen or grabbed.
func clampedPanelFrame(_ frame: NSRect, visibleFrames: [NSRect]) -> NSRect {
    guard !visibleFrames.isEmpty else { return frame }
    func overlapArea(_ visible: NSRect) -> CGFloat {
        let hit = frame.intersection(visible)
        return hit.isNull ? 0 : hit.width * hit.height
    }
    func centreDistance(_ visible: NSRect) -> CGFloat {
        hypot(frame.midX - visible.midX, frame.midY - visible.midY)
    }
    let target = visibleFrames.max { a, b in
        let (oa, ob) = (overlapArea(a), overlapArea(b))
        if oa != ob { return oa < ob }
        return centreDistance(a) > centreDistance(b)
    }!
    var clamped = frame
    clamped.origin.x = min(max(frame.origin.x, target.minX),
                           max(target.minX, target.maxX - frame.width))
    clamped.origin.y = min(max(frame.origin.y, target.minY),
                           max(target.minY, target.maxY - frame.height))
    return clamped
}

/// Frame for a form size grown/shrunk from the top-right anchor
/// (expanding grows left/down from where the pill sits,
/// collapsing shrinks back to the same corner), clamped on
/// screen.
func anchoredPanelFrame(anchor: NSPoint, size: NSSize,
                        visibleFrames: [NSRect]) -> NSRect {
    clampedPanelFrame(
        NSRect(x: anchor.x - size.width, y: anchor.y - size.height,
               width: size.width, height: size.height),
        visibleFrames: visibleFrames)
}

/// Manual press tracking shared by the pill, the card buttons
/// and the card background: a press that moves past the drag
/// threshold drags the panel and never fires a click on
/// release; a press that stays put is a click. Returns whether
/// it dragged and where the mouse was released (window coords).
func trackPanelDrag(start: NSPoint, window: NSWindow?,
                    onBegan: (NSPoint) -> Void,
                    onMoved: (NSPoint) -> Void,
                    onEnded: () -> Void) -> (dragged: Bool, upLocation: NSPoint) {
    var dragging = false
    while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
        if next.type == .leftMouseUp {
            if dragging { onEnded() }
            return (dragging, next.locationInWindow)
        }
        let location = NSEvent.mouseLocation
        if !dragging && isDragMovement(from: start, to: location) {
            dragging = true
            onBegan(start)
        }
        if dragging { onMoved(location) }
    }
    return (dragging, .zero)
}

/// A button that can also drag the panel: press-and-move past
/// the threshold drags (the click never fires), a plain press
/// clicks as usual. Used for the pill and every card button,
/// so the whole surface is grabbable.
final class PanelDragButton: NSButton {
    var onDragBegan: ((NSPoint) -> Void)?
    var onDragMoved: ((NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        isHighlighted = true
        let result = trackPanelDrag(
            start: NSEvent.mouseLocation, window: window,
            onBegan: { [weak self] start in
                self?.isHighlighted = false
                self?.onDragBegan?(start)
            },
            onMoved: { [weak self] location in self?.onDragMoved?(location) },
            onEnded: { [weak self] in self?.onDragEnded?() })
        isHighlighted = false
        if !result.dragged,
           bounds.contains(convert(result.upLocation, from: nil)) {
            sendAction(action, to: target)
        }
    }
}

/// The card/pill background: same drag tracking, no click
/// action of its own.
final class PanelContentView: NSView {
    var onDragBegan: ((NSPoint) -> Void)?
    var onDragMoved: ((NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        _ = trackPanelDrag(
            start: NSEvent.mouseLocation, window: window,
            onBegan: { [weak self] start in self?.onDragBegan?(start) },
            onMoved: { [weak self] location in self?.onDragMoved?(location) },
            onEnded: { [weak self] in self?.onDragEnded?() })
    }
}

/// Labels and the progress bar sit on the card background but
/// must not swallow presses: hit-testing passes through to the
/// content view, so dragging works from anywhere on the card.
final class PassThroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Top-down coordinates for the Settings content/preview panes
/// and grouped cards, so rows stack in reading order.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Settings window root: reports layout passes (window resize)
/// so the sidebar/content/preview columns can be re-framed.
final class SettingsRootView: NSView {
    var onLayout: (() -> Void)?
    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// A grouped card in the Settings content pane. Draws with
/// dynamic system colours so light/dark appearance follows the
/// system without restyling; search matches get an accent ring.
final class SettingsGroupView: FlippedView {
    var highlighted = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        if highlighted {
            NSColor.controlAccentColor.setStroke()
            path.lineWidth = 1.5
        } else {
            NSColor.separatorColor.setStroke()
            path.lineWidth = 1
        }
        path.stroke()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, URLSessionDownloadDelegate, NSMenuDelegate, NSWindowDelegate, NSMenuItemValidation, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    // MARK: State
    private var statusItem: NSStatusItem!
    private var assertionID: IOPMAssertionID = 0
    private var displayAssertionID: IOPMAssertionID = 0
    private var startedAt: Date?
    private var deadline: Date?
    private var totalSeconds: Int = 0
    private var timer: Timer?
    private var tickCount: Int = 0

    // Lazily-cached UI helpers (v2.5.1) — updateUI() runs once a
    // second while a session is active, and building a DateFormatter
    // and re-resolving SF Symbols on every tick was the app's main
    // per-tick allocation cost. Both are now created once and reused.
    private lazy var endTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter
    }()
    private lazy var activeMenuBarImage: NSImage? = menuBarImage(active: true)
    private lazy var inactiveMenuBarImage: NSImage? = menuBarImage(active: false)
    /// The whole-second value tick() last painted; a tick that lands
    /// in the same second as the previous one skips the repaint.
    private var lastRenderedSecond: Int?

    // Settings — persisted to UserDefaults whenever they change, and
    // reloaded at launch, so the toggles survive quitting the app.
    private var allowDisplaySleep = false {
        didSet { UserDefaults.standard.set(allowDisplaySleep, forKey: "allowDisplaySleep") }
    }
    private var offOnBattery = false {
        didSet { UserDefaults.standard.set(offOnBattery, forKey: "offOnBattery") }
    }
    private var lowBatteryGuard = true {
        didSet { UserDefaults.standard.set(lowBatteryGuard, forKey: "lowBatteryGuard") }
    }

    // Settings-window settings (v2.4) — same persistence pattern. The
    // defaults below are what a fresh install starts with, already
    // selected; on an existing install the window simply reflects the
    // values already stored, so nothing resets.
    private var activateAtLaunch = false {
        didSet { UserDefaults.standard.set(activateAtLaunch, forKey: "activateAtLaunch") }
    }
    private var activateOnLeftClick = false {
        didSet { UserDefaults.standard.set(activateOnLeftClick, forKey: "activateOnLeftClick") }
    }
    private var showPanelOnStart = true {
        didSet { UserDefaults.standard.set(showPanelOnStart, forKey: "showPanelOnStart") }
    }
    /// Default duration in minutes; 0 means indefinitely.
    private var defaultMinutes = 0 {
        didSet { UserDefaults.standard.set(defaultMinutes, forKey: "defaultMinutes") }
    }
    private var dimIconWhenOff = true {
        didSet { UserDefaults.standard.set(dimIconWhenOff, forKey: "dimIconWhenOff") }
    }
    private var pauseOnLock = false {
        didSet { UserDefaults.standard.set(pauseOnLock, forKey: "pauseOnLock") }
    }
    private var chimeOnEnd = true {
        didSet { UserDefaults.standard.set(chimeOnEnd, forKey: "chimeOnEnd") }
    }
    // Quick-win settings (v2.7) — every default preserves the
    // pre-2.7 behaviour for existing installs.
    private var startModeAtLogin: StayAwakeMode? {
        didSet {
            UserDefaults.standard.set(startModeAtLogin?.rawValue ?? "",
                                      forKey: "startModeAtLogin")
        }
    }
    private var menuBarCountdown = true {
        didSet { UserDefaults.standard.set(menuBarCountdown, forKey: "menuBarCountdown") }
    }
    private var breakGraceMinutes = 2 {
        didSet { UserDefaults.standard.set(breakGraceMinutes, forKey: "breakGraceMinutes") }
    }
    private var nudgeRepeatChime = false {
        didSet { UserDefaults.standard.set(nudgeRepeatChime, forKey: "nudgeRepeatChime") }
    }
    private var lowBatteryThreshold = 20 {
        didSet { UserDefaults.standard.set(lowBatteryThreshold, forKey: "lowBatteryThreshold") }
    }
    private var autoUpdateChecks = true {
        didSet { UserDefaults.standard.set(autoUpdateChecks, forKey: "autoUpdateChecks") }
    }
    private var sessionEndNotifications = false {
        didSet {
            UserDefaults.standard.set(sessionEndNotifications,
                                      forKey: "sessionEndNotifications")
        }
    }
    private var lastNudgeChimeAt: Date?
    /// Global hotkey: Carbon key code + Carbon modifier mask.
    /// Default is ⌃⌥⌘S (key code 1, modifiers 4096+2048+256 = 6400).
    /// A key code of -1 means no shortcut is set.
    private var hotkeyKeyCode = 1 {
        didSet { UserDefaults.standard.set(hotkeyKeyCode, forKey: "hotkeyKeyCode") }
    }
    private var hotkeyModifiers = 6400 {
        didSet { UserDefaults.standard.set(hotkeyModifiers, forKey: "hotkeyModifiers") }
    }
    // Mode settings (v2.6). Idle keeps the monitor awake by
    // default — on a desktop there's no battery to save, and
    // watching a download land is the point. Per-mode defaults
    // are what the tile tap (and a mode URL with no minutes) use.
    private var idleKeepScreenAwake = true {
        didSet { UserDefaults.standard.set(idleKeepScreenAwake, forKey: "idleKeepScreenAwake") }
    }
    private var seriousDefaultMinutes = StayAwakeMode.serious.factoryDefaultMinutes {
        didSet { UserDefaults.standard.set(seriousDefaultMinutes, forKey: "seriousDefaultMinutes") }
    }
    private var idleDefaultMinutes = StayAwakeMode.idle.factoryDefaultMinutes {
        didSet { UserDefaults.standard.set(idleDefaultMinutes, forKey: "idleDefaultMinutes") }
    }
    private var breakDefaultMinutes = StayAwakeMode.breakMode.factoryDefaultMinutes {
        didSet { UserDefaults.standard.set(breakDefaultMinutes, forKey: "breakDefaultMinutes") }
    }
    /// The mode of the running session; nil for a legacy no-mode
    /// session (hotkey / left-click / plain preset).
    private var currentMode: StayAwakeMode?
    /// Minutes the running session was started with (0 =
    /// indefinite), for the Modes menu duration checkmark.
    private var currentSessionMinutes = 0
    /// Last mode started — its tile stays highlighted while off.
    private var lastMode: StayAwakeMode = .serious {
        didSet { UserDefaults.standard.set(lastMode.rawValue, forKey: "lastMode") }
    }
    /// Break nudge state: deadline passed, waiting out the grace
    /// period for I'm back / +5 min / Let it sleep.
    private var breakNudging = false
    private var breakGraceDeadline: Date?
    /// Whether this Mac has a battery (false on a desktop).
    /// Refreshed whenever the menu is built.
    private var hasBattery = false

    func defaultMinutes(for mode: StayAwakeMode) -> Int {
        switch mode {
        case .serious: return seriousDefaultMinutes
        case .idle: return idleDefaultMinutes
        case .breakMode: return breakDefaultMinutes
        }
    }

    // MARK: Panel themes
    // The mini timer used to be a translucent HUD with white text, which
    // washed out to near-invisible in light surroundings. Themes are now
    // solid, explicit colour sets — readable in any environment — and the
    // chosen one persists like the other settings.
    private struct PanelTheme {
        let name: String
        let background: NSColor
        let primaryText: NSColor
        let secondaryText: NSColor
        let accent: NSColor
        let track: NSColor
        let buttonBackground: NSColor
        let buttonText: NSColor
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private let themes: [PanelTheme] = [
        PanelTheme(name: panelThemeNames[0],           // default — matches the app icon
                   background: rgb(0.05, 0.20, 0.20),
                   primaryText: .white,
                   secondaryText: rgb(1, 1, 1, 0.65),
                   accent: rgb(0.96, 0.65, 0.14),   // amber
                   track: rgb(1, 1, 1, 0.18),
                   buttonBackground: rgb(1, 1, 1, 0.24),
                   buttonText: .white),
        PanelTheme(name: panelThemeNames[1],
                   background: rgb(0.11, 0.11, 0.12),
                   primaryText: .white,
                   secondaryText: rgb(1, 1, 1, 0.60),
                   accent: rgb(0.37, 0.36, 0.90),   // indigo
                   track: rgb(1, 1, 1, 0.16),
                   buttonBackground: rgb(1, 1, 1, 0.22),
                   buttonText: .white),
        PanelTheme(name: panelThemeNames[2],
                   background: rgb(0.98, 0.97, 0.94),
                   primaryText: rgb(0.10, 0.10, 0.10),
                   secondaryText: rgb(0, 0, 0, 0.55),
                   accent: rgb(0.05, 0.45, 0.44),   // teal
                   track: rgb(0, 0, 0, 0.10),
                   buttonBackground: rgb(0, 0, 0, 0.12),
                   buttonText: rgb(0.10, 0.10, 0.10)),
        PanelTheme(name: panelThemeNames[3],
                   background: rgb(0.17, 0.10, 0.03),
                   primaryText: rgb(1.0, 0.96, 0.91),
                   secondaryText: rgb(1, 0.96, 0.91, 0.60),
                   accent: rgb(1.0, 0.70, 0.25),    // warm amber
                   track: rgb(1, 1, 1, 0.15),
                   buttonBackground: rgb(1, 1, 1, 0.20),
                   buttonText: rgb(1.0, 0.96, 0.91)),
        // Frosted Glass is an extra, never the default: the old
        // translucent HUD washed out on light backgrounds, so this
        // stays near-opaque with dark text to remain readable.
        PanelTheme(name: panelThemeNames[4],
                   background: rgb(0.93, 0.96, 0.97, 0.94),
                   primaryText: rgb(0.07, 0.14, 0.16),
                   secondaryText: rgb(0.07, 0.14, 0.16, 0.62),
                   accent: rgb(0.02, 0.47, 0.45),   // deep teal
                   track: rgb(0, 0, 0, 0.12),
                   buttonBackground: rgb(1, 1, 1, 0.65),
                   buttonText: rgb(0.07, 0.14, 0.16)),
        PanelTheme(name: panelThemeNames[5],
                   background: .black,
                   primaryText: .white,
                   secondaryText: rgb(1, 1, 1, 0.85),
                   accent: rgb(1.0, 0.85, 0.0),     // yellow
                   track: rgb(1, 1, 1, 0.35),
                   buttonBackground: .white,
                   buttonText: .black),
    ]

    private var themeName = panelThemeNames[0] {
        didSet { UserDefaults.standard.set(themeName, forKey: "panelTheme") }
    }
    private var currentTheme: PanelTheme {
        themes.first(where: { $0.name == themeName }) ?? themes[0]
    }

    var isActive: Bool { assertionID != 0 }
    var isIndefinite: Bool { isActive && deadline == nil }
    /// A session exists (started, not yet deactivated) — unlike isActive
    /// this stays true while paused for a locked screen, when the power
    /// assertions are temporarily released.
    var hasSession: Bool { startedAt != nil }

    // MARK: Update checker + one-click install (v2.5)

    // Ported from ClipKeep's updater: a tiny public gist carries
    // the latest version, its release-zip URL and the zip's
    // SHA-256; the installer verifies the checksum before swapping
    // the bundle. The feed check is the only network request the
    // app ever makes, and it sends nothing about the user.
    static let updateFeedURL = "https://gist.githubusercontent.com/femisowems/4ad10fc3c50a2cf11fc922d1893fbd78/raw/stayawake-version.json"
    private var availableUpdate: (version: String, url: String, sha256: String?)?
    private var downloadTask: URLSessionDownloadTask?
    private var downloadSession: URLSession?
    private var pendingUpdateVersion: String?
    private var pendingUpdateSHA256: String?
    private var updateWindow: NSPanel?
    private var updateLabel: NSTextField?
    private var updateBar: NSProgressIndicator?
    private var updateCloseButton: NSButton?
    private var statusFlashGeneration = 0
    private var updateStatusText = "Updates are checked automatically at launch."
    private var updateSnoozedUntil: Date {
        get { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "updateSnoozedUntil")) }
        set { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: "updateSnoozedUntil") }
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.7.0"
    }

    func checkForUpdate(manual: Bool = false) {
        guard let feed = URL(string: Self.updateFeedURL) else { return }
        var request = URLRequest(url: feed)
        request.timeoutInterval = 6
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      // "latest" is the canonical key; "version" is
                      // accepted too (a feed published with only the
                      // wrong key once broke ClipKeep's checks).
                      let latest = (obj["latest"] as? String) ?? (obj["version"] as? String),
                      let url = obj["url"] as? String, !url.isEmpty
                else {
                    if manual {
                        self.updateStatusText = "Couldn't check for updates just now."
                        self.refreshSettingsControls()
                        let alert = NSAlert()
                        alert.messageText = "Couldn't check for updates"
                        alert.informativeText = "The version feed couldn't be reached. Check your connection and try again."
                        alert.addButton(withTitle: "OK")
                        self.runModalAlert(alert)
                    }
                    return
                }
                let sha = obj["sha256"] as? String
                if isNewerVersion(latest, than: self.currentVersion) {
                    self.availableUpdate = (latest, url, sha)
                    self.updateStatusText = "StayAwake \(latest) is available — choose Install to update."
                    let dismissed = UserDefaults.standard.string(forKey: "dismissedUpdateVersion") == latest
                    let snoozed = Date() < self.updateSnoozedUntil
                    if manual || (!dismissed && !snoozed) { self.promptForUpdate() }
                } else {
                    self.availableUpdate = nil
                    self.updateStatusText = "You're up to date (StayAwake \(self.currentVersion))."
                    if manual { self.flashUpToDate() }
                }
                self.refreshSettingsControls()
            }
        }.resume()
    }

    private func promptForUpdate() {
        guard let upd = availableUpdate else { return }
        let alert = NSAlert()
        alert.messageText = "StayAwake \(upd.version) is available"
        alert.informativeText = "You're running StayAwake \(currentVersion). Install downloads the update, verifies it against the feed's checksum, swaps the app and relaunches it — your settings carry over."
        alert.addButton(withTitle: "Install")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        switch runModalAlert(alert) {
        case .alertFirstButtonReturn:
            startUpdateDownload()
        case .alertSecondButtonReturn:
            updateSnoozedUntil = Date().addingTimeInterval(24 * 3600)
        default:
            UserDefaults.standard.set(upd.version, forKey: "dismissedUpdateVersion")
        }
    }

    /// A manual check that finds nothing still answers: the menu
    /// bar title flashes "✓ Up to date" for a couple of seconds,
    /// then the normal display restores itself.
    private func flashUpToDate() {
        guard let button = statusItem?.button else { return }
        statusFlashGeneration += 1
        let generation = statusFlashGeneration
        button.image = nil
        button.title = "✓ Up to date"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self, self.statusFlashGeneration == generation else { return }
            self.updateUI()
        }
    }

    @objc private func updateCheckClicked() { checkForUpdate(manual: true) }

    private func startUpdateDownload() {
        guard downloadTask == nil,
              let upd = availableUpdate, let url = URL(string: upd.url) else { return }
        pendingUpdateVersion = upd.version
        pendingUpdateSHA256 = upd.sha256
        showUpdatePanel(message: "Downloading StayAwake \(upd.version)…")
        updateBar?.isIndeterminate = false
        updateBar?.doubleValue = 0
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        downloadSession = session
        downloadTask = session.downloadTask(with: url)
        downloadTask?.resume()
    }

    private func showUpdatePanel(message: String) {
        if updateWindow == nil {
            let w = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 118),
                            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
            w.title = "StayAwake Update"
            w.level = .floating
            w.isReleasedWhenClosed = false
            let label = NSTextField(wrappingLabelWithString: message)
            label.frame = NSRect(x: 20, y: 64, width: 320, height: 38)
            w.contentView?.addSubview(label)
            let bar = NSProgressIndicator(frame: NSRect(x: 20, y: 38, width: 320, height: 16))
            bar.style = .bar
            bar.minValue = 0
            bar.maxValue = 100
            w.contentView?.addSubview(bar)
            let close = NSButton(title: "Close", target: self, action: #selector(closeUpdatePanel))
            close.frame = NSRect(x: 268, y: 6, width: 72, height: 26)
            close.bezelStyle = .rounded
            close.isHidden = true
            w.contentView?.addSubview(close)
            updateWindow = w
            updateLabel = label
            updateBar = bar
            updateCloseButton = close
        }
        updateLabel?.stringValue = message
        updateBar?.isHidden = false
        updateCloseButton?.isHidden = true
        updateWindow?.center()
        updateWindow?.orderFrontRegardless()
    }

    @objc private func closeUpdatePanel() { updateWindow?.orderOut(nil) }

    private func updateFailed(_ message: String) {
        downloadTask = nil
        downloadSession = nil
        if updateWindow == nil { showUpdatePanel(message: "") }
        updateLabel?.stringValue = "Update failed: \(message)"
        updateBar?.isHidden = true
        updateCloseButton?.isHidden = false
        updateStatusText = "The last update attempt failed: \(message)"
        refreshSettingsControls()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let pct = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        updateBar?.isIndeterminate = false
        updateBar?.doubleValue = pct * 100
        updateLabel?.stringValue = "Downloading StayAwake \(pendingUpdateVersion ?? "")… \(Int(pct * 100))%"
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let version = pendingUpdateVersion ?? "update"
        updateLabel?.stringValue = "Installing StayAwake \(version)…"
        updateBar?.isIndeterminate = true
        do {
            try installDownloadedUpdate(zipAt: location, version: version, expectedSHA256: pendingUpdateSHA256)
        } catch {
            updateFailed(error.localizedDescription)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { updateFailed(error.localizedDescription) }
        if downloadTask != nil {
            downloadTask = nil
            downloadSession = nil
        }
    }

    // SHA-256 of a file via the system shasum tool — the app
    // already shells out to ditto for the unzip, so this adds no
    // new linked dependency. Lowercase hex, or nil on failure.
    private func sha256(ofFile url: URL) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
        p.arguments = ["-a", "256", url.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let out = String(data: data, encoding: .utf8) else { return nil }
        return out.split(separator: " ").first.map(String.init)?.lowercased()
    }

    // Replace the running app with the downloaded one: unzip to
    // a staging folder, then a detached script waits for this
    // process to exit, swaps the bundles (keeping a backup until
    // the new one is in place), and relaunches. When the feed
    // published a sha256 for this release, the download is
    // verified against it first and a mismatch aborts the
    // install before anything is unzipped or swapped.
    private func installDownloadedUpdate(zipAt zipURL: URL, version: String, expectedSHA256: String?) throws {
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("stayawake-update-\(version)")
        try? fm.removeItem(at: stage)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        // The download task's temp file vanishes when this
        // delegate returns, so move it into staging first.
        let stagedZip = stage.appendingPathComponent("update.zip")
        try fm.copyItem(at: zipURL, to: stagedZip)
        if let expected = expectedSHA256, !expected.isEmpty {
            guard let actual = sha256(ofFile: stagedZip), actual == expected.lowercased() else {
                throw NSError(domain: "StayAwakeUpdate", code: 3, userInfo: [NSLocalizedDescriptionKey: "checksum mismatch — the download was discarded"])
            }
        }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", stagedZip.path, stage.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else {
            throw NSError(domain: "StayAwakeUpdate", code: 1, userInfo: [NSLocalizedDescriptionKey: "couldn't unzip the download"])
        }
        let newApp = stage.appendingPathComponent("StayAwake.app")
        guard fm.fileExists(atPath: newApp.path) else {
            throw NSError(domain: "StayAwakeUpdate", code: 2, userInfo: [NSLocalizedDescriptionKey: "the download didn't contain the app"])
        }
        let current = Bundle.main.bundlePath
        let backup = current + ".bak"
        let script = """
        #!/bin/bash
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.3; done
        rm -rf "\(backup)"
        mv "\(current)" "\(backup)"
        if mv "\(newApp.path)" "\(current)"; then
          rm -rf "\(backup)"
          open "\(current)"
        else
          mv "\(backup)" "\(current)"
          open "\(newApp.path)"
        fi
        """
        let scriptURL = stage.appendingPathComponent("swap.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/bin/bash")
        run.arguments = [scriptURL.path]
        try run.run()
        NSApp.terminate(nil)
    }

    // MARK: Settings window / hotkey / lock-pause state
    /// The status-item (tiles) menu — not NSApp.mainMenu, which is
    /// the application menu bar built in buildAppMenu().
    private var mainMenu: NSMenu?
    // Application menu bar / activation state (v2.6). Real windows
    // (Settings, About) and modal alerts make StayAwake a regular
    // app; everything else (status menu, pill/card, update panel)
    // leaves it a menu-bar agent. See isRegularActivation.
    private var settingsOpen = false
    private var aboutOpen = false
    private var modalDepth = 0
    // Sidebar Settings window (v2.7, Variation A).
    private var settingsSidebarTable: NSTableView?
    private var settingsSearchField: NSSearchField?
    private var settingsContentHeading: NSTextField?
    private var settingsScrollView: NSScrollView?
    private var settingsSelectedSection: SettingsSection = .general
    private var settingsSectionDocuments: [SettingsSection: NSView] = [:]
    private var settingsSearchDocument: NSView?
    private var settingsNoResultsLabel: NSTextField?
    /// One grouped card in the Settings content pane. Search
    /// reparents matching groups into the search document and
    /// clearing the search restores them to their sections, so
    /// the live controls are never duplicated.
    private struct SettingsGroup {
        let view: NSView
        let section: SettingsSection
        let itemIDs: [String]
        let height: CGFloat
    }
    private var settingsGroups: [SettingsGroup] = []
    private var settingsWindowWasShown = false
    private var previewPillBG: NSView?
    private var previewPillLabel: NSTextField?
    private var previewFormCaption: NSTextField?
    private var settingsSidebarView: NSView?
    private var settingsContentView: NSView?
    private var settingsPreviewView: NSView?
    private var settingsDividerViews: [NSView] = []
    private var settingsSuppressSidebarSelection = false
    private var modeStartItems: [StayAwakeMode: NSMenuItem] = [:]
    private var modeDurationItems: [(mode: StayAwakeMode, minutes: Int, item: NSMenuItem)] = []
    private var appAdd15Item: NSMenuItem?
    private var appStopItem: NSMenuItem?
    private var appIdleToggleItem: NSMenuItem?
    private var appThemeItems: [NSMenuItem] = []
    private var appShowHideTimerItem: NSMenuItem?
    private var appWindowTimerItem: NSMenuItem?
    private var pausedForLock = false
    private var lockPausedAt: Date?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandlerRef: EventHandlerRef?
    private var hotkeyFailureReported = false
    private var settingsWindow: NSWindow?
    private var genLaunchLoginBox: NSButton?
    private var genActivateAtLaunchBox: NSButton?
    private var genLeftClickBox: NSButton?
    private var genShowPanelBox: NSButton?
    private var genIdleScreenBox: NSButton?
    private var miniTimerFormPopup: NSPopUpButton?
    private var modeDefaultPopups: [NSPopUpButton] = []
    private var batteryCaptionLabel: NSTextField?
    private var advDurationPopup: NSPopUpButton?
    private var advDisplaySleepBox: NSButton?
    private var advPauseLockBox: NSButton?
    private var advOffBatteryBox: NSButton?
    private var advLowBatteryBox: NSButton?
    private var advChimeBox: NSButton?
    private var updatesStatusLabel: NSTextField?
    private var startModePopup: NSPopUpButton?
    private var menuBarCountdownBox: NSButton?
    private var miniTimerSizeControl: NSSegmentedControl?
    private var breakGracePopup: NSPopUpButton?
    private var nudgeRepeatBox: NSButton?
    private var lowBatterySlider: NSSlider?
    private var lowBatteryValueLabel: NSTextField?
    private var autoUpdateBox: NSButton?
    private var notifyBox: NSButton?
    private var notifyCaptionLabel: NSTextField?
    private var appDimIconBox: NSButton?
    private var swatchButtons: [NSButton] = []
    private var previewBG: NSView?
    private var previewTitle: NSTextField?
    private var previewTime: NSTextField?
    private var previewStatus: NSTextField?
    private var previewTrack: NSView?
    private var previewFill: NSView?
    private var previewPills: [(NSView, NSTextField)] = []
    private var shortcutButton: NSButton?
    private var recordingMonitor: Any?
    private let durationChoices: [(String, Int)] = [
        ("Indefinitely", 0), ("15 minutes", 15), ("30 minutes", 30),
        ("1 hour", 60), ("2 hours", 120), ("4 hours", 240), ("8 hours", 480),
    ]

    // MARK: Mini timer panel UI
    private var panel: NSPanel?
    private var panelView: NSView?
    private var titleLabel: NSTextField?
    private var timeLabel: NSTextField?
    private var statusLabel: NSTextField?
    private var endLabel: NSTextField?
    private var progressTrack: NSView?
    private var progressFill: NSView?
    private var panelButtons: [NSButton] = []
    /// Capsule-pill state (v2.6): collapsed shows mode + countdown.
    /// Form switching (v2.6.1): hover previews the card, clicking
    /// the pill pins the full mini timer open, the card's chevron
    /// collapses back to the pill, and the Settings default picks
    /// the starting form. The Break nudge pins the card open
    /// until answered. See MiniTimerFormState.
    private var pillButton: NSButton?
    private var collapseButton: NSButton?
    private var panelExpanded = false
    private var formState = MiniTimerFormState()
    /// Settings mini-timer form default (v2.6.1), persisted like
    /// the other settings; changing it applies live to a visible
    /// panel. Defaults to Pill — pre-2.6.1 behaviour.
    private var miniTimerForm = MiniTimerForm.pill {
        didSet {
            guard oldValue != miniTimerForm else { return }
            UserDefaults.standard.set(miniTimerForm.rawValue,
                                      forKey: miniTimerFormDefaultsKey)
            formState.settingsDefaultChanged(to: miniTimerForm)
            if panel?.isVisible == true { applyPanelForm() }
        }
    }
    private var pillText = "☕ StayAwake"
    /// Mini timer size (v2.7): Medium is the original size;
    /// changing it rescales a visible panel in place (same
    /// top-right anchor, clamped on screen) and the Settings
    /// preview.
    private var miniTimerSize = MiniTimerSize.medium {
        didSet {
            guard oldValue != miniTimerSize else { return }
            UserDefaults.standard.set(miniTimerSize.rawValue,
                                      forKey: "miniTimerSize")
            if panel != nil { setPanelExpanded(formState.isExpanded) }
            stylePreview()
        }
    }
    private var pillSize: NSSize { miniTimerSize.pillSize }
    private var cardSize: NSSize { miniTimerSize.cardSize }
    /// Dragged position (v2.6.2): the panel's top-right anchor,
    /// persisted across form switches, sessions and relaunches.
    /// Nil until the panel first shows (saved anchor or the
    /// default top-right spot).
    private var panelAnchor: NSPoint?
    private var dragStartMouse: NSPoint?
    private var dragStartAnchor: NSPoint?
    /// Right-click Pill / Mini Timer menu (v2.6.2), shared by
    /// the pill, the card background and every card button;
    /// rebuilt on open so checkmarks are always current.
    private var panelContextMenu: NSMenu?

    // MARK: Lifecycle
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Restore the saved toggles (lowBatteryGuard defaults to on, so
        // only override it when a value was actually stored).
        let defaults = UserDefaults.standard
        allowDisplaySleep = defaults.bool(forKey: "allowDisplaySleep")
        offOnBattery = defaults.bool(forKey: "offOnBattery")
        if defaults.object(forKey: "lowBatteryGuard") != nil {
            lowBatteryGuard = defaults.bool(forKey: "lowBatteryGuard")
        }
        if let savedTheme = defaults.string(forKey: "panelTheme"),
           themes.contains(where: { $0.name == savedTheme }) {
            themeName = savedTheme
        }
        // v2.4 settings: plain bools default to false; the ones whose
        // default is true (and the hotkey) only override when stored.
        activateAtLaunch = defaults.bool(forKey: "activateAtLaunch")
        activateOnLeftClick = defaults.bool(forKey: "activateOnLeftClick")
        pauseOnLock = defaults.bool(forKey: "pauseOnLock")
        defaultMinutes = defaults.integer(forKey: "defaultMinutes")
        if defaults.object(forKey: "showPanelOnStart") != nil {
            showPanelOnStart = defaults.bool(forKey: "showPanelOnStart")
        }
        if defaults.object(forKey: "dimIconWhenOff") != nil {
            dimIconWhenOff = defaults.bool(forKey: "dimIconWhenOff")
        }
        if defaults.object(forKey: "chimeOnEnd") != nil {
            chimeOnEnd = defaults.bool(forKey: "chimeOnEnd")
        }
        if defaults.object(forKey: "hotkeyKeyCode") != nil {
            hotkeyKeyCode = defaults.integer(forKey: "hotkeyKeyCode")
        }
        if defaults.object(forKey: "hotkeyModifiers") != nil {
            hotkeyModifiers = defaults.integer(forKey: "hotkeyModifiers")
        }
        // Mode settings (v2.6): Idle keep-monitor-awake defaults
        // on; per-mode defaults only override when stored.
        if defaults.object(forKey: "idleKeepScreenAwake") != nil {
            idleKeepScreenAwake = defaults.bool(forKey: "idleKeepScreenAwake")
        }
        if defaults.object(forKey: "seriousDefaultMinutes") != nil {
            seriousDefaultMinutes = defaults.integer(forKey: "seriousDefaultMinutes")
        }
        if defaults.object(forKey: "idleDefaultMinutes") != nil {
            idleDefaultMinutes = defaults.integer(forKey: "idleDefaultMinutes")
        }
        if defaults.object(forKey: "breakDefaultMinutes") != nil {
            breakDefaultMinutes = defaults.integer(forKey: "breakDefaultMinutes")
        }
        if let savedMode = defaults.string(forKey: "lastMode"),
           let mode = StayAwakeMode(rawValue: savedMode) {
            lastMode = mode
        }
        // Mini-timer form default (v2.6.1): missing/unrecognised
        // stored values mean Pill (see resolvedMiniTimerForm(fromStored:)).
        miniTimerForm = resolvedMiniTimerForm(
            fromStored: defaults.string(forKey: miniTimerFormDefaultsKey))
        // Quick-win settings (v2.7): defaults preserve current
        // behaviour, so only override when actually stored.
        startModeAtLogin = resolvedStartModeAtLogin(
            fromStored: defaults.string(forKey: "startModeAtLogin"))
        if defaults.object(forKey: "menuBarCountdown") != nil {
            menuBarCountdown = defaults.bool(forKey: "menuBarCountdown")
        }
        breakGraceMinutes = resolvedBreakGraceMinutes(
            stored: defaults.object(forKey: "breakGraceMinutes") as? Int)
        nudgeRepeatChime = defaults.bool(forKey: "nudgeRepeatChime")
        lowBatteryThreshold = resolvedLowBatteryThreshold(
            stored: defaults.object(forKey: "lowBatteryThreshold") as? Int)
        if defaults.object(forKey: "autoUpdateChecks") != nil {
            autoUpdateChecks = defaults.bool(forKey: "autoUpdateChecks")
        }
        sessionEndNotifications = defaults.bool(forKey: "sessionEndNotifications")
        miniTimerSize = resolvedMiniTimerSize(
            fromStored: defaults.string(forKey: "miniTimerSize"))
        // Dragged panel position (v2.6.2): restored when stored;
        // clamped into a visible screen when the panel shows, so
        // a display change can never strand it off-screen.
        panelAnchor = resolvedPanelAnchor(
            storedX: defaults.object(forKey: panelAnchorXDefaultsKey) as? Double,
            storedY: defaults.object(forKey: panelAnchorYDefaultsKey) as? Double)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        hasBattery = batteryInfo().0 != nil
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // The application menu bar exists from launch; it only
        // becomes visible when a real window activates the app
        // (see updateActivationPolicy).
        buildAppMenu()
        // The standard About panel isn't ours to delegate, so
        // watch for its close by title to drop back to accessory.
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillCloseNotification(_:)),
            name: NSWindow.willCloseNotification, object: nil)
        buildMenu()
        // Clicks are handled manually so "Activate on left-click" can
        // toggle instead of opening the menu (right-click always opens
        // the menu; see statusItemClicked).
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        updateUI()
        registerHotkey()
        // Pause-while-locked observers.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenLocked),
            name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenUnlocked),
            name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        // No tick timer is created here (v2.5.1): the timer is
        // scoped to the session — activate() starts it and
        // deactivate() stops it — so an idle, off StayAwake no
        // longer wakes the run loop twice a second for nothing.
        // Start a mode at login (v2.7) supersedes plain
        // Activate at launch when a mode is chosen.
        let launchDecision = launchSessionDecision(
            startMode: startModeAtLogin, activateAtLaunch: activateAtLaunch)
        if let mode = launchDecision.mode {
            activate(mode: mode)
        } else if launchDecision.plainActivate {
            activate(minutes: defaultMinutes)
        }
        // Silent update check shortly after launch (v2.5),
        // unless automatic checks are off (v2.7); the prompt
        // itself is suppressed while snoozed or dismissed.
        if autoUpdateChecks {
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                self?.checkForUpdate()
            }
        }
    }

    // MARK: URL scheme — stayawake://activate?mode=serious&minutes=240,
    // stayawake://activate?minutes=30 (legacy, no mode), /deactivate, /toggle
    // Registered in Info.plist by build.sh. Lets Shortcuts (via "Open
    // URLs"), shell scripts, Raycast, Alfred etc. drive the app.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { handleURL(url) }
    }

    private func handleURL(_ url: URL) {
        guard url.scheme == "stayawake" else { return }
        let parsed = parseStayAwakeURL(url)
        switch parsed.action {
        case "activate":
            if let mode = parsed.mode {
                activate(mode: mode, minutes: parsed.minutes)
            } else {
                activate(minutes: parsed.minutes ?? 0) // no minutes = indefinite
            }
        case "deactivate", "stop":
            deactivate()
        case "toggle":
            if hasSession {
                deactivate()
            } else if let mode = parsed.mode {
                activate(mode: mode, minutes: parsed.minutes)
            } else {
                activate(minutes: parsed.minutes ?? 0)
            }
        default:
            break // stayawake:// on its own just launches the app
        }
    }

    // MARK: Power assertions
    /// Creates the sleep-prevention assertions. Returns false when
    /// macOS refuses the system assertion — a session cannot work
    /// without it, and since v2.5 the result is checked and
    /// surfaced instead of silently leaving the Mac able to sleep
    /// while the UI claims a session is running.
    @discardableResult
    private func createAssertions() -> Bool {
        let systemResult = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "StayAwake is keeping this Mac awake" as CFString,
            &assertionID)
        guard systemResult == kIOReturnSuccess else {
            assertionID = 0
            NSLog("StayAwake: system-sleep assertion failed (IOPM error \(systemResult))")
            return false
        }
        let displayMaySleep = displaySleepAllowed(
            mode: currentMode, allowDisplaySleep: allowDisplaySleep,
            idleKeepScreenAwake: idleKeepScreenAwake)
        if !displayMaySleep {
            let displayResult = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "StayAwake is keeping the display awake" as CFString,
                &displayAssertionID)
            if displayResult != kIOReturnSuccess {
                // The system stays awake regardless; only the
                // display guarantee is lost, so log it and go on.
                displayAssertionID = 0
                NSLog("StayAwake: display-sleep assertion failed (IOPM error \(displayResult))")
            }
        }
        return true
    }

    /// Tells the user a session couldn't (or can no longer) hold
    /// the Mac awake, and stops the session so the UI never claims
    /// otherwise.
    private func sleepAssertionFailed() {
        deactivate()
        let alert = NSAlert()
        alert.messageText = "StayAwake couldn't keep this Mac awake"
        alert.informativeText = "macOS refused the sleep-prevention request, so the session has been stopped. Please try again — if it keeps happening, restarting the Mac usually clears it."
        alert.addButton(withTitle: "OK")
        runModalAlert(alert)
    }

    private func releaseAssertions() {
        if assertionID != 0 { IOPMAssertionRelease(assertionID); assertionID = 0 }
        if displayAssertionID != 0 { IOPMAssertionRelease(displayAssertionID); displayAssertionID = 0 }
    }

    // MARK: Session control
    /// Starts the once-a-second session tick (v2.5.1). The display
    /// only ever shows whole seconds, so a 1s interval loses
    /// nothing over the old 0.5s one and halves the wake-ups; the
    /// tolerance lets the run loop coalesce the fire with other
    /// timers. Guarded so re-activating mid-session never stacks
    /// a second timer.
    private func startTickTimer() {
        guard timer == nil else { return }
        let t = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        t.tolerance = 0.1
        timer = t
    }

    private func stopTickTimer() {
        timer?.invalidate()
        timer = nil
        tickCount = 0
        lastRenderedSecond = nil
    }

    func activate(minutes: Int, mode: StayAwakeMode? = nil) {
        currentMode = mode
        currentSessionMinutes = minutes
        if let mode { lastMode = mode }
        breakNudging = false
        breakGraceDeadline = nil
        releaseAssertions()
        pausedForLock = false
        lockPausedAt = nil
        guard createAssertions() else { sleepAssertionFailed(); return }
        startedAt = Date()
        if minutes > 0 {
            totalSeconds = minutes * 60
            deadline = Date().addingTimeInterval(TimeInterval(totalSeconds))
        } else {
            totalSeconds = 0
            deadline = nil
        }
        // Every session starts in the Settings default form.
        formState.sessionStarted()
        // Idle is quiet (menu-bar countdown only); Serious and
        // Break show the mini timer. No-mode sessions keep the old
        // show-on-start setting.
        let show = mode.map { $0.showsPanelOnStart && showPanelOnStart } ?? showPanelOnStart
        if show { showPanel() } else { panel?.orderOut(nil) }
        startTickTimer()
        buildMenu()
        updateUI()
    }

    /// Start a mode session: explicit minutes win, otherwise the
    /// mode's Settings default (see resolvedMinutes).
    func activate(mode: StayAwakeMode, minutes: Int? = nil) {
        activate(minutes: resolvedMinutes(mode: mode, requested: minutes,
                                          modeDefault: defaultMinutes(for: mode)),
                 mode: mode)
    }

    func deactivate(chime: Bool = false) {
        stopTickTimer()
        releaseAssertions()
        pausedForLock = false
        lockPausedAt = nil
        startedAt = nil
        deadline = nil
        totalSeconds = 0
        currentMode = nil
        currentSessionMinutes = 0
        breakNudging = false
        breakGraceDeadline = nil
        formState.sessionEnded()
        panelExpanded = formState.isExpanded
        panel?.orderOut(nil)
        if chime { NSSound(named: NSSound.Name("Glass"))?.play() }
        buildMenu()
        updateUI()
    }

    /// Toggle using the default duration — the hotkey and the
    /// activate-on-left-click behaviour both go through here.
    func toggleDefault() {
        if hasSession { deactivate() } else { activate(minutes: defaultMinutes) }
    }

    @objc func add15() {
        guard isActive, !breakNudging, let current = deadline else { return }
        deadline = current.addingTimeInterval(15 * 60)
        totalSeconds += 15 * 60
        updateUI()
    }

    /// Session-end / Break-nudge notification (v2.7), only when
    /// the toggle is on. Authorization is requested when the
    /// toggle is first enabled (see notifyToggled); posting
    /// without it is a silent no-op in macOS, never a crash.
    private func postSessionNotification(title: String, body: String) {
        guard sessionEndNotifications else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(
            identifier: "stayawake-session-\(UUID().uuidString)",
            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func tick() {
        guard isActive else { return }
        tickCount += 1
        if let deadline, Date() >= deadline {
            if currentMode == .breakMode {
                // Break over: nudge first (I'm back / +5 min /
                // Let it sleep) and hold the Mac through the
                // grace period; no response means deactivate so
                // the Mac may sleep instead of staying awake.
                let past = Int(Date().timeIntervalSince(deadline))
                switch breakPhase(secondsPastDeadline: past,
                                  graceSeconds: breakGraceMinutes * 60) {
                case .running:
                    break
                case .nudging:
                    if !breakNudging {
                        breakNudging = true
                        breakGraceDeadline = deadline.addingTimeInterval(
                            TimeInterval(breakGraceMinutes * 60))
                        if chimeOnEnd { NSSound(named: NSSound.Name("Glass"))?.play() }
                        lastNudgeChimeAt = Date()
                        postSessionNotification(
                            title: "Break over",
                            body: "Back from your break? StayAwake lets the Mac sleep if there's no response.")
                        formState.nudgeStarted()
                        showPanel()
                        buildMenu()
                        updateUI()
                    }
                case .expired:
                    deactivate()
                    return
                }
                // Repeat the nudge chime every 30s through the
                // grace period when that toggle is on (v2.7).
                if breakNudging, chimeOnEnd, let last = lastNudgeChimeAt,
                   shouldRepeatNudgeChime(
                       enabled: nudgeRepeatChime,
                       secondsSinceLastChime: Int(Date().timeIntervalSince(last))) {
                    NSSound(named: NSSound.Name("Glass"))?.play()
                    lastNudgeChimeAt = Date()
                }
            } else {
                postSessionNotification(
                    title: "StayAwake session ended",
                    body: currentMode.map { "Your \($0.title) session has finished." }
                        ?? "Your timed session has finished.")
                deactivate(chime: chimeOnEnd)
                return
            }
        }
        // Battery checks roughly every 10 seconds (10 ticks at 1s).
        if tickCount % 10 == 0 {
            let (percent, onBattery) = batteryInfo()
            if offOnBattery && onBattery {
                deactivate()
                return
            }
            if lowBatteryGuard && onBattery, let percent, percent <= lowBatteryThreshold {
                deactivate()
                return
            }
        }
        // Repaint only when the displayed whole second has changed
        // (v2.5.1) — the countdown renders whole seconds, so a tick
        // that lands in the same second has nothing new to draw.
        let displaySecond: Int
        if breakNudging, let grace = breakGraceDeadline {
            displaySecond = Int(grace.timeIntervalSinceNow)
        } else if let deadline {
            displaySecond = Int(deadline.timeIntervalSinceNow)
        } else if let startedAt {
            displaySecond = Int(Date().timeIntervalSince(startedAt))
        } else {
            displaySecond = 0
        }
        if displaySecond != lastRenderedSecond {
            lastRenderedSecond = displaySecond
            updateUI()
        }
    }

    /// Returns (percent charged if readable, true if currently
    /// drawing from battery). Reads the power-source snapshot from
    /// IOKit (v2.5) — the old version spawned /usr/bin/pmset and
    /// blocked on it every 10 seconds. A Mac with no battery (a
    /// desktop) reports (nil, false).
    private func batteryInfo() -> (Int?, Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return (nil, false) }
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let maxCapacity = desc[kIOPSMaxCapacityKey] as? Int
            else { continue }
            let onBattery = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSBatteryPowerValue
            return (batteryPercent(current: current, max: maxCapacity), onBattery)
        }
        return (nil, false)
    }

    // MARK: Floating mini timer panel (the "always on top" part)
    private func makePanelIfNeeded() {
        guard panel == nil else { return }
        let rect = NSRect(origin: .zero, size: cardSize)
        let p = NSPanel(contentRect: rect,
                        styleMask: [.nonactivatingPanel, .borderless],
                        backing: .buffered,
                        defer: false)
        p.level = .floating                                   // always on top
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // Dragging is manual (v2.6.2): press-and-move past a
        // small threshold drags from the pill, the card
        // background or any button, without firing clicks.
        p.isMovableByWindowBackground = false
        p.hidesOnDeactivate = false
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true

        // Solid themed surface (replaces the old translucent HUD view,
        // whose white text washed out against light backgrounds).
        let effect = PanelContentView(frame: rect)
        wirePanelDrag(effect)
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true
        p.contentView = effect
        panelView = effect

        func label(_ frame: NSRect, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
            let field = PassThroughLabel(frame: frame)
            field.isEditable = false
            field.isBezeled = false
            field.drawsBackground = false
            field.textColor = color
            field.font = .systemFont(ofSize: size, weight: weight)
            effect.addSubview(field)
            return field
        }

        let title = label(NSRect(x: 16, y: 156, width: 220, height: 20),
                          size: 13, weight: .semibold, color: .white)
        title.stringValue = "☕ StayAwake"
        titleLabel = title

        let time = label(NSRect(x: 16, y: 108, width: 288, height: 42),
                         size: 30, weight: .bold, color: .white)
        time.font = .monospacedDigitSystemFont(ofSize: 30, weight: .bold)
        time.stringValue = "0:00"
        timeLabel = time

        statusLabel = label(NSRect(x: 16, y: 90, width: 288, height: 16),
                            size: 12, weight: .regular, color: NSColor(white: 1, alpha: 0.65))
        endLabel = label(NSRect(x: 16, y: 48, width: 288, height: 16),
                         size: 12, weight: .regular, color: NSColor(white: 1, alpha: 0.65))

        // Custom progress bar (track + fill) so the theme controls its
        // colours exactly — NSProgressIndicator can't be tinted reliably.
        let track = PassThroughView(frame: NSRect(x: 16, y: 70, width: 288, height: 10))
        track.wantsLayer = true
        track.layer?.cornerRadius = 5
        let fill = PassThroughView(frame: NSRect(x: 0, y: 0, width: 0, height: 10))
        fill.wantsLayer = true
        fill.layer?.cornerRadius = 5
        track.addSubview(fill)
        effect.addSubview(track)
        progressTrack = track
        progressFill = fill

        func button(_ title: String, x: CGFloat, action: Selector) -> NSButton {
            let b = PanelDragButton(title: title, target: self, action: action)
            wirePanelDrag(b)
            b.frame = NSRect(x: x, y: 12, width: 64, height: 26)
            b.bezelStyle = .rounded
            b.isBordered = true
            effect.addSubview(b)
            panelButtons.append(b)
            return b
        }
        _ = button("Hide", x: 16, action: #selector(hidePanel))
        _ = button("+15 min", x: 168, action: #selector(add15Clicked))
        _ = button("Stop", x: 240, action: #selector(stopClicked))

        // Collapse-to-pill chevron in the card header (v2.6.1):
        // the way back from a pinned full mini timer to the pill.
        // Hidden during the Break nudge, which pins the card.
        let collapse = PanelDragButton(title: "⌄", target: self,
                                       action: #selector(collapseClicked))
        wirePanelDrag(collapse)
        collapse.frame = NSRect(x: 276, y: 152, width: 28, height: 24)
        collapse.bezelStyle = .rounded
        collapse.toolTip = "Collapse to pill"
        collapse.setAccessibilityLabel("Collapse to pill")
        effect.addSubview(collapse)
        collapseButton = collapse

        // The collapsed capsule pill is one big borderless button:
        // mode + countdown; hover previews the card, click switches
        // to the full mini timer and it stays.
        let pill = PanelDragButton(title: pillText, target: self, action: #selector(pillClicked))
        wirePanelDrag(pill)
        pill.frame = effect.bounds
        pill.autoresizingMask = [.width, .height]
        pill.isBordered = false
        pill.bezelStyle = .rounded
        effect.addSubview(pill)
        pillButton = pill
        // Hover previews the card and leaving collapses the
        // preview — unless the card is pinned open (pill clicked,
        // Full-timer default, or the Break nudge).
        effect.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil))
        // Right-click (or Control-click) anywhere on the pill or
        // card offers Pill / Mini Timer (v2.6.2). One shared
        // menu; menuNeedsUpdate rebuilds it on open.
        let contextMenu = NSMenu()
        contextMenu.delegate = self
        contextMenu.autoenablesItems = false
        panelContextMenu = contextMenu
        effect.menu = contextMenu
        pill.menu = contextMenu
        collapse.menu = contextMenu
        for button in panelButtons { button.menu = contextMenu }
        applyTheme()

        // Position: the dragged anchor restored from last time,
        // or the default spot — top-right of the main screen,
        // below the menu bar. setPanelExpanded clamps either
        // into a visible screen.
        if panelAnchor == nil, let screen = NSScreen.main {
            let visible = screen.visibleFrame
            panelAnchor = NSPoint(x: visible.maxX - 16, y: visible.maxY - 16)
        }
        panel = p
        setPanelExpanded(formState.isExpanded)
    }

    /// Lay out the card contents for the current mini timer
    /// size (v2.7): every frame and font scales proportionally
    /// from the Medium (320×188) layout, so Small/Large keep
    /// the same proportions and the anchor/clamp logic in
    /// setPanelExpanded stays correct at each size.
    private func layoutPanelContents() {
        let k = miniTimerSize.scale
        func scaled(_ x: CGFloat, _ y: CGFloat,
                    _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: x * k, y: y * k, width: w * k, height: h * k)
        }
        titleLabel?.frame = scaled(16, 156, 220, 20)
        titleLabel?.font = .systemFont(ofSize: 13 * k, weight: .semibold)
        timeLabel?.frame = scaled(16, 108, 288, 42)
        timeLabel?.font = .monospacedDigitSystemFont(ofSize: 30 * k, weight: .bold)
        statusLabel?.frame = scaled(16, 90, 288, 16)
        statusLabel?.font = .systemFont(ofSize: 12 * k)
        endLabel?.frame = scaled(16, 48, 288, 16)
        endLabel?.font = .systemFont(ofSize: 12 * k)
        progressTrack?.frame = scaled(16, 70, 288, 10)
        progressTrack?.layer?.cornerRadius = 5 * k
        progressFill?.layer?.cornerRadius = 5 * k
        if let track = progressTrack, let fill = progressFill {
            let fraction = track.frame.width > 0
                ? fill.frame.width / track.frame.width : 0
            fill.frame = NSRect(x: 0, y: 0,
                                width: track.frame.width * fraction,
                                height: track.frame.height)
        }
        for (button, x) in zip(panelButtons, [16.0, 168.0, 240.0]) {
            button.frame = scaled(CGFloat(x), 12, 64, 26)
        }
        collapseButton?.frame = scaled(276, 152, 28, 24)
    }

    /// Repaint the whole panel from the current theme.
    private func applyTheme() {
        let theme = currentTheme
        panelView?.layer?.backgroundColor = theme.background.cgColor
        titleLabel?.textColor = theme.primaryText
        timeLabel?.textColor = theme.primaryText
        statusLabel?.textColor = theme.secondaryText
        endLabel?.textColor = theme.secondaryText
        progressTrack?.layer?.backgroundColor = theme.track.cgColor
        progressFill?.layer?.backgroundColor = theme.accent.cgColor
        for button in panelButtons {
            button.bezelColor = theme.buttonBackground
            // contentTintColor alone does NOT recolor a push button's
            // title — v2.2's dark themes shipped black labels on dark
            // pills because of this. Set the title colour explicitly
            // via attributedTitle, which the button cell always honours.
            let title = button.title
            button.attributedTitle = NSAttributedString(
                string: title,
                attributes: [.foregroundColor: theme.buttonText,
                             .font: NSFont.systemFont(ofSize: 13 * miniTimerSize.scale)])
            button.contentTintColor = theme.buttonText
        }
        if let collapse = collapseButton {
            collapse.bezelColor = theme.buttonBackground
            collapse.attributedTitle = NSAttributedString(
                string: "⌄",
                attributes: [.foregroundColor: theme.buttonText,
                             .font: NSFont.systemFont(ofSize: 14 * miniTimerSize.scale, weight: .semibold)])
            collapse.contentTintColor = theme.buttonText
        }
        panelView?.layer?.cornerRadius = panelExpanded ? 14 * miniTimerSize.scale : pillSize.height / 2
        paintPill()
    }

    /// Pill text with a mode-coloured dot: amber Serious, blue
    /// Idle, green Break, theme accent for no-mode sessions.
    private func paintPill() {
        guard let pill = pillButton else { return }
        let theme = currentTheme
        let dotColor: NSColor
        switch currentMode {
        case .some(.serious): dotColor = Self.rgb(0.96, 0.65, 0.14)
        case .some(.idle): dotColor = Self.rgb(0.35, 0.65, 1.0)
        case .some(.breakMode): dotColor = Self.rgb(0.35, 0.85, 0.45)
        case .none: dotColor = theme.accent
        }
        let text = NSMutableAttributedString(
            string: "● ",
            attributes: [.foregroundColor: dotColor,
                         .font: NSFont.systemFont(ofSize: 13 * miniTimerSize.scale, weight: .semibold)])
        text.append(NSAttributedString(
            string: pillText,
            attributes: [.foregroundColor: theme.primaryText,
                         .font: NSFont.monospacedDigitSystemFont(ofSize: 14 * miniTimerSize.scale, weight: .semibold)]))
        pill.attributedTitle = text
    }

    /// Card buttons relabel for the Break nudge: the same three
    /// buttons become I'm back / +5 min / Let it sleep.
    private func refreshPanelButtons() {
        let titles = breakNudging ? ["I'm back", "+5 min", "Let it sleep"]
                                  : ["Hide", "+15 min", "Stop"]
        for (button, title) in zip(panelButtons, titles) { button.title = title }
    }

    /// Resize pill <-> card from the top-right anchor, so
    /// expanding grows left/down from where the pill sits and
    /// collapsing shrinks back to the same corner — wherever
    /// the user dragged it (v2.6.2). Always clamped fully into
    /// a visible screen.
    private func setPanelExpanded(_ expanded: Bool) {
        panelExpanded = expanded
        makePanelIfNeeded()
        guard let panel, let panelView else { return }
        let size = expanded ? cardSize : pillSize
        let anchor = panelAnchor
            ?? NSPoint(x: panel.frame.maxX, y: panel.frame.maxY)
        let frame = anchoredPanelFrame(
            anchor: anchor, size: size,
            visibleFrames: NSScreen.screens.map(\.visibleFrame))
        panel.setFrame(frame, display: true)
        // Clamping may have moved the anchor (display change):
        // keep the stored anchor in step with what's on screen.
        panelAnchor = NSPoint(x: frame.maxX, y: frame.maxY)
        panelView.frame = NSRect(origin: .zero, size: size)
        layoutPanelContents()
        pillButton?.isHidden = expanded
        for view in [titleLabel, timeLabel, statusLabel, endLabel, progressTrack] as [NSView?] {
            view?.isHidden = !expanded
        }
        for button in panelButtons { button.isHidden = !expanded }
        // No collapsing out of the Break nudge — it pins the card
        // until answered.
        collapseButton?.isHidden = !expanded || breakNudging
        refreshPanelButtons()
        applyTheme()
    }

    /// Render the panel in whatever form the state machine says.
    /// No-ops before the panel exists, so Settings changes and
    /// hover events never create it just to resize it.
    private func applyPanelForm() {
        guard panel != nil else { return }
        setPanelExpanded(formState.isExpanded)
    }

    /// Clicking the pill switches to the full mini timer, pinned
    /// open until the card's chevron collapses it back.
    @objc private func pillClicked() {
        formState.pillClicked()
        applyPanelForm()
    }
    @objc private func collapseClicked() {
        guard !breakNudging else { return }
        formState.collapseClicked()
        applyPanelForm()
    }
    @objc func mouseEntered(with event: NSEvent) {
        guard dragStartMouse == nil else { return }
        formState.mouseEntered(hasSession: hasSession)
        if hasSession { applyPanelForm() }
    }
    @objc func mouseExited(with event: NSEvent) {
        // No collapsing a hover preview mid-drag (the panel is
        // clamped at an edge while the mouse runs past it);
        // panelDragEnded settles the hover state on drop.
        guard dragStartMouse == nil else { return }
        formState.mouseExited()
        applyPanelForm()
    }

    // MARK: Dragging + right-click form switching (v2.6.2)

    /// Point a grabbable surface's drag callbacks at the panel.
    private func wirePanelDrag(_ view: PanelDragButton) {
        view.onDragBegan = { [weak self] start in self?.panelDragBegan(at: start) }
        view.onDragMoved = { [weak self] location in self?.panelDragMoved(to: location) }
        view.onDragEnded = { [weak self] in self?.panelDragEnded() }
    }
    private func wirePanelDrag(_ view: PanelContentView) {
        view.onDragBegan = { [weak self] start in self?.panelDragBegan(at: start) }
        view.onDragMoved = { [weak self] location in self?.panelDragMoved(to: location) }
        view.onDragEnded = { [weak self] in self?.panelDragEnded() }
    }

    private func panelDragBegan(at start: NSPoint) {
        guard let panel else { return }
        dragStartMouse = start
        dragStartAnchor = NSPoint(x: panel.frame.maxX, y: panel.frame.maxY)
    }

    /// Follow the mouse, clamped live into a visible screen so
    /// the pill/card can be dropped against any edge but never
    /// lost off-screen. The panel stays non-activating
    /// throughout — dragging never steals focus.
    private func panelDragMoved(to location: NSPoint) {
        guard let panel, let dragStartMouse, let dragStartAnchor else { return }
        let anchor = NSPoint(x: dragStartAnchor.x + location.x - dragStartMouse.x,
                             y: dragStartAnchor.y + location.y - dragStartMouse.y)
        let frame = anchoredPanelFrame(
            anchor: anchor, size: panel.frame.size,
            visibleFrames: NSScreen.screens.map(\.visibleFrame))
        panel.setFrameOrigin(frame.origin)
        panelAnchor = NSPoint(x: frame.maxX, y: frame.maxY)
    }

    /// Drop: the position sticks — across form switches,
    /// sessions and relaunches.
    private func panelDragEnded() {
        dragStartMouse = nil
        dragStartAnchor = nil
        persistPanelAnchor()
        // Dropped with the cursor outside the panel (clamped at
        // an edge): settle hover now, since no mouse-exit is
        // coming for a preview the mouse already left.
        if let panel, !panel.frame.contains(NSEvent.mouseLocation) {
            formState.mouseExited()
            applyPanelForm()
        }
    }

    private func persistPanelAnchor() {
        guard let panelAnchor else { return }
        UserDefaults.standard.set(Double(panelAnchor.x),
                                  forKey: panelAnchorXDefaultsKey)
        UserDefaults.standard.set(Double(panelAnchor.y),
                                  forKey: panelAnchorYDefaultsKey)
    }

    /// Display plugged/unplugged/resized: pull a visible panel
    /// back fully on screen.
    @objc private func screenParametersChanged() {
        if panel?.isVisible == true {
            setPanelExpanded(formState.isExpanded)
            persistPanelAnchor()
        }
    }

    /// Rebuild the right-click menu on open: Pill / Mini Timer
    /// with a checkmark on the form on screen, plus Hide. Pill
    /// is disabled during the Break nudge, which pins the card.
    private func rebuildPanelContextMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let checked = contextMenuCheckedForm(isExpanded: formState.isExpanded)
        for form in MiniTimerForm.allCases {
            let item = NSMenuItem(
                title: form == .pill ? "Pill" : "Mini Timer",
                action: #selector(contextFormClicked(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = form.rawValue
            item.state = form == checked ? .on : .off
            item.isEnabled = !(form == .pill && breakNudging)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let hide = NSMenuItem(title: breakNudging ? "I'm Back" : "Hide",
                              action: #selector(hidePanel),
                              keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
    }

    @objc private func contextFormClicked(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let form = MiniTimerForm(rawValue: raw) else { return }
        formState.contextMenuPicked(form)
        applyPanelForm()
    }

    private func setProgress(_ fraction: Double) {
        guard let fill = progressFill, let track = progressTrack else { return }
        let clamped = min(1, max(0, fraction))
        fill.frame = NSRect(x: 0, y: 0, width: track.frame.width * CGFloat(clamped), height: track.frame.height)
    }

    /// Show the panel in its current form (Settings default,
    /// toggled, or nudge-pinned) — Show never forces a form.
    private func showPanel() {
        makePanelIfNeeded()
        formState.panelShown()
        setPanelExpanded(formState.isExpanded)
        panel?.orderFrontRegardless()
        updateUI()
    }

    /// Hide — or, during the Break nudge, "I'm back": the break
    /// session ends and normal activity keeps the Mac awake.
    @objc private func hidePanel() {
        if breakNudging {
            deactivate()
        } else {
            formState.panelHidden()
            panel?.orderOut(nil)
        }
    }
    /// +15 min — or, during the Break nudge, +5 more minutes of break.
    @objc private func add15Clicked() {
        if breakNudging {
            breakNudging = false
            breakGraceDeadline = nil
            startedAt = Date()
            totalSeconds = 5 * 60
            deadline = Date().addingTimeInterval(TimeInterval(totalSeconds))
            formState.nudgeResolved()
            applyPanelForm()
            buildMenu()
            updateUI()
        } else {
            add15()
        }
    }
    /// Stop — during the Break nudge this is "Let it sleep".
    @objc private func stopClicked() { deactivate() }

    // MARK: UI updates
    private func format(_ seconds: Int) -> String { formatDuration(seconds) }

    /// Native menu bar glyph (SF Symbol, template-rendered so it adapts
    /// to light/dark menu bars) instead of an emoji. Falls back to the
    /// emoji title if the symbol is unavailable.
    private func menuBarImage(active: Bool) -> NSImage? {
        let name = active ? "cup.and.saucer.fill" : "moon.zzz.fill"
        let image = NSImage(systemSymbolName: name,
                            accessibilityDescription: active ? "StayAwake on" : "StayAwake off")
        image?.isTemplate = true
        return image
    }

    private var modeTitle: String {
        switch currentMode {
        case .some(.serious): return "📚 Serious"
        case .some(.idle): return "⬇️ Idle"
        case .some(.breakMode): return "☕ Break"
        case .none: return "☕ StayAwake"
        }
    }
    private var modeStatus: String {
        switch currentMode {
        case .some(.serious): return "Serious — studying / work, screen held awake"
        case .some(.idle):
            return idleKeepScreenAwake
                ? "Idle — downloads & jobs, monitor held awake"
                : "Idle — downloads & jobs, screen may sleep"
        case .some(.breakMode): return "Break — Mac held awake while you're away"
        case .none:
            return displaySleepAllowed(mode: nil, allowDisplaySleep: allowDisplaySleep,
                                       idleKeepScreenAwake: idleKeepScreenAwake)
                ? "ON — system awake, display may sleep"
                : "ON — holding screen awake"
        }
    }

    private func updateUI() {
        guard let button = statusItem?.button else { return }
        if pausedForLock && hasSession {
            // Frozen display while the screen is locked: the countdown
            // resumes from this exact point on unlock.
            button.alphaValue = 1.0
            button.image = activeMenuBarImage
            button.imagePosition = .imageLeading
            // Panel labels only repaint while the panel is on
            // screen (v2.5.1); the menu bar updates regardless.
            let panelVisible = panel?.isVisible == true
            if let deadline {
                let frozenAt = lockPausedAt ?? Date()
                let left = Int(deadline.timeIntervalSince(frozenAt))
                button.title = menuBarCountdownTitle(showCountdown: menuBarCountdown, hasImage: button.image != nil, countdownText: format(left))
                if panelVisible { timeLabel?.stringValue = format(left) }
            } else {
                button.title = menuBarCountdownTitle(showCountdown: menuBarCountdown, hasImage: button.image != nil, countdownText: "∞")
                let elapsed = startedAt.map { Int((lockPausedAt ?? Date()).timeIntervalSince($0)) } ?? 0
                if panelVisible { timeLabel?.stringValue = format(elapsed) }
            }
            if panelVisible {
                titleLabel?.stringValue = modeTitle
                statusLabel?.stringValue = "Paused — screen is locked"
                endLabel?.stringValue = "Resumes when you unlock"
            }
            pillText = "\(modeTitle) · paused"
            paintPill()
            button.toolTip = "StayAwake is paused (screen locked)"
            return
        }
        if !isActive {
            if let image = inactiveMenuBarImage {
                button.image = image
                button.title = ""
            } else {
                button.image = nil
                button.title = "💤"
            }
            button.alphaValue = dimIconWhenOff ? 0.45 : 1.0
            button.toolTip = "StayAwake is off"
            return
        }
        button.alphaValue = 1.0
        button.image = activeMenuBarImage
        button.imagePosition = .imageLeading
        // Panel labels/progress only repaint while the panel is on
        // screen (v2.5.1); the menu bar updates regardless.
        let panelVisible = panel?.isVisible == true
        if breakNudging, let grace = breakGraceDeadline {
            let left = max(0, Int(grace.timeIntervalSinceNow))
            button.title = menuBarCountdownTitle(showCountdown: menuBarCountdown, hasImage: button.image != nil, countdownText: "Break? " + format(left))
            pillText = "☕ Break over · \(format(left))"
            if panelVisible {
                titleLabel?.stringValue = "☕ Break over"
                timeLabel?.stringValue = format(left)
                statusLabel?.stringValue = "Back from your break?"
                endLabel?.stringValue = "Lets the Mac sleep if there's no response"
                setProgress(1)
            }
            button.toolTip = "Break over — I'm back, +5 min, or let it sleep"
        } else if let deadline {
            let left = Int(deadline.timeIntervalSinceNow)
            button.title = menuBarCountdownTitle(showCountdown: menuBarCountdown, hasImage: button.image != nil, countdownText: format(left))
            pillText = "\(modeTitle) · \(format(left))"
            if panelVisible {
                titleLabel?.stringValue = modeTitle
                timeLabel?.stringValue = format(left)
                statusLabel?.stringValue = modeStatus
                endLabel?.stringValue = "Ends " + endTimeFormatter.string(from: deadline)
                if totalSeconds > 0 {
                    let elapsed = totalSeconds - left
                    setProgress(Double(elapsed) / Double(totalSeconds))
                }
            }
            button.toolTip = currentMode.map { "StayAwake \($0.title) is on" } ?? "StayAwake is on"
        } else {
            button.title = menuBarCountdownTitle(showCountdown: menuBarCountdown, hasImage: button.image != nil, countdownText: "∞")
            let elapsed = startedAt.map { Int(Date().timeIntervalSince($0)) } ?? 0
            pillText = "\(modeTitle) · ∞ \(format(elapsed))"
            if panelVisible {
                titleLabel?.stringValue = modeTitle
                timeLabel?.stringValue = format(elapsed)
                statusLabel?.stringValue = currentMode == nil
                    ? "ON — runs until you stop it" : modeStatus
                endLabel?.stringValue = "No end time"
                setProgress(1)
            }
            button.toolTip = currentMode.map { "StayAwake \($0.title) is on" } ?? "StayAwake is on"
        }
        paintPill()
    }

    // MARK: Menu
    /// Variation B (v2.6): three mode tiles with one-tap duration
    /// pills as a custom menu-item view. Tapping a pill starts
    /// that mode for that long; tapping the tile itself starts
    /// the mode's Settings default. The running (or last) mode's
    /// tile is highlighted, and each mode's default pill is
    /// accented.
    private func makeModeTilesView() -> NSView {
        let width: CGFloat = 348
        let rowHeight: CGFloat = 64
        let gap: CGFloat = 6
        let modes = StayAwakeMode.allCases
        let height = CGFloat(modes.count) * rowHeight + CGFloat(modes.count - 1) * gap + 12
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let highlighted = currentMode ?? lastMode
        for (index, mode) in modes.enumerated() {
            let y = height - 6 - CGFloat(index + 1) * rowHeight - CGFloat(index) * gap
            let row = NSView(frame: NSRect(x: 6, y: y, width: width - 12, height: rowHeight))
            row.wantsLayer = true
            row.layer?.cornerRadius = 10
            let isHighlighted = mode == highlighted
            row.layer?.backgroundColor = NSColor.controlAccentColor
                .withAlphaComponent(isHighlighted ? 0.26 : 0.10).cgColor
            if isHighlighted {
                row.layer?.borderWidth = 1.5
                row.layer?.borderColor = NSColor.controlAccentColor.cgColor
            }
            container.addSubview(row)

            // Whole-tile tap starts the mode's default duration.
            let tileTap = NSButton(title: "", target: self, action: #selector(modePillClicked(_:)))
            tileTap.frame = NSRect(x: 0, y: 0, width: 142, height: rowHeight)
            tileTap.isBordered = false
            tileTap.tag = index * 100000 + defaultMinutes(for: mode)
            row.addSubview(tileTap)

            let icon = NSImageView(frame: NSRect(x: 12, y: rowHeight - 34, width: 22, height: 22))
            icon.image = NSImage(systemSymbolName: mode.symbolName,
                                 accessibilityDescription: mode.title)
            icon.contentTintColor = .labelColor
            row.addSubview(icon)

            let title = NSTextField(labelWithString: mode.title)
            title.frame = NSRect(x: 42, y: rowHeight - 32, width: 100, height: 20)
            title.font = .systemFont(ofSize: 14, weight: .semibold)
            title.textColor = .labelColor
            row.addSubview(title)

            let tagline = NSTextField(wrappingLabelWithString: mode.tagline)
            tagline.frame = NSRect(x: 12, y: 6, width: 128, height: 26)
            tagline.font = .systemFont(ofSize: 10)
            tagline.textColor = .secondaryLabelColor
            row.addSubview(tagline)

            // Duration pills, right-aligned in the tile.
            let pills = mode.durations
            let pillWidth: CGFloat = pills.count > 3 ? 44 : 54
            let pillGap: CGFloat = 4
            let pillsWidth = CGFloat(pills.count) * pillWidth + CGFloat(pills.count - 1) * pillGap
            var pillX = (width - 12) - 10 - pillsWidth
            for minutes in pills {
                let isDefault = minutes == defaultMinutes(for: mode)
                let pill = NSButton(title: StayAwakeMode.durationLabel(minutes),
                                    target: self, action: #selector(modePillClicked(_:)))
                pill.frame = NSRect(x: pillX, y: (rowHeight - 28) / 2, width: pillWidth, height: 28)
                pill.bezelStyle = .rounded
                pill.tag = index * 100000 + minutes
                if isDefault {
                    pill.bezelColor = .controlAccentColor
                    pill.attributedTitle = NSAttributedString(
                        string: StayAwakeMode.durationLabel(minutes),
                        attributes: [.foregroundColor: NSColor.white,
                                     .font: NSFont.systemFont(ofSize: 12, weight: .bold)])
                } else {
                    pill.attributedTitle = NSAttributedString(
                        string: StayAwakeMode.durationLabel(minutes),
                        attributes: [.foregroundColor: NSColor.labelColor,
                                     .font: NSFont.systemFont(ofSize: 12)])
                }
                row.addSubview(pill)
                pillX += pillWidth + pillGap
            }
        }
        return container
    }

    @objc private func modePillClicked(_ sender: NSButton) {
        let modes = StayAwakeMode.allCases
        let index = sender.tag / 100000
        guard modes.indices.contains(index) else { return }
        let minutes = sender.tag % 100000
        mainMenu?.cancelTracking()
        activate(mode: modes[index], minutes: minutes)
    }

    private func buildMenu() {
        hasBattery = batteryInfo().0 != nil
        let menu = NSMenu()
        let headerTitle: String
        if breakNudging {
            headerTitle = "Break over — waiting for you"
        } else if isActive, let mode = currentMode {
            headerTitle = "StayAwake is ON — \(mode.title)"
        } else {
            headerTitle = isActive ? "StayAwake is ON" : "StayAwake is OFF"
        }
        let header = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let versionItem = NSMenuItem(title: "Version \(currentVersion)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        menu.addItem(.separator())

        // One-tap mode tiles with duration pills (Variation B).
        let tiles = NSMenuItem()
        tiles.view = makeModeTilesView()
        menu.addItem(tiles)

        // Custom minutes per mode, plus the legacy no-mode presets.
        let customItem = NSMenuItem(title: "Custom minutes", action: nil, keyEquivalent: "")
        let customMenu = NSMenu()
        for mode in StayAwakeMode.allCases {
            let item = NSMenuItem(title: "\(mode.title)…",
                                  action: #selector(customModeClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            customMenu.addItem(item)
        }
        customMenu.addItem(.separator())
        let legacy = NSMenuItem(title: "No mode…",
                                action: #selector(customClicked), keyEquivalent: "")
        legacy.target = self
        customMenu.addItem(legacy)
        customItem.submenu = customMenu
        menu.addItem(customItem)

        let moreItem = NSMenuItem(title: "More durations (no mode)", action: nil, keyEquivalent: "")
        let moreMenu = NSMenu()
        let presets: [(String, Int)] = [
            ("Activate for 15 minutes", 15), ("Activate for 30 minutes", 30),
            ("Activate for 1 hour", 60), ("Activate for 2 hours", 120),
            ("Activate for 4 hours", 240), ("Activate for 8 hours", 480),
            ("Activate indefinitely", 0),
        ]
        for (title, mins) in presets {
            let item = NSMenuItem(title: title, action: #selector(presetClicked(_:)), keyEquivalent: "")
            item.representedObject = mins
            item.target = self
            moreMenu.addItem(item)
        }
        moreItem.submenu = moreMenu
        menu.addItem(moreItem)
        menu.addItem(.separator())

        let show = NSMenuItem(title: "Show mini timer",
                              action: #selector(showPanelClicked), keyEquivalent: "")
        show.target = self
        show.isEnabled = isActive
        menu.addItem(show)

        let add = NSMenuItem(title: "Add 15 minutes", action: #selector(add15Clicked), keyEquivalent: "")
        add.target = self
        add.isEnabled = isActive && !isIndefinite && !breakNudging
        menu.addItem(add)

        let stop = NSMenuItem(title: breakNudging ? "Let it sleep" : "Deactivate",
                              action: #selector(stopClicked), keyEquivalent: "")
        stop.target = self
        stop.isEnabled = isActive
        menu.addItem(stop)
        menu.addItem(.separator())

        // Idle's monitor rule is the display toggle that matters
        // on a desktop; the legacy global toggle lives in
        // Settings → Advanced for no-mode sessions.
        let idleScreen = NSMenuItem(title: "Idle: keep monitor awake",
                                    action: #selector(toggleIdleKeepScreen), keyEquivalent: "")
        idleScreen.target = self
        idleScreen.state = idleKeepScreenAwake ? .on : .off
        menu.addItem(idleScreen)

        // Battery options only exist on a Mac with a battery —
        // hidden entirely on a desktop.
        if batteryControlsVisible(hasBattery: hasBattery) {
            let batt = NSMenuItem(title: "Deactivate when switching to battery",
                                  action: #selector(toggleOffOnBattery), keyEquivalent: "")
            batt.target = self
            batt.state = offOnBattery ? .on : .off
            menu.addItem(batt)

            let guardItem = NSMenuItem(title: "Stop at \(lowBatteryThreshold)% battery",
                                       action: #selector(toggleLowBatteryGuard), keyEquivalent: "")
            guardItem.target = self
            guardItem.state = lowBatteryGuard ? .on : .off
            menu.addItem(guardItem)
        }

        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu()
        for theme in themes {
            let item = NSMenuItem(title: theme.name, action: #selector(themeClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.name
            item.state = theme.name == themeName ? .on : .off
            themeMenu.addItem(item)
        }
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)

        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at login",
                               action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        if #available(macOS 13.0, *) {
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        } else {
            // SMAppService needs macOS 13; older systems add the app via
            // System Settings → General → Login Items instead.
            login.isEnabled = false
        }
        menu.addItem(login)

        let settings = NSMenuItem(title: "Settings…",
                                  action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let updates = NSMenuItem(title: "Check for Updates…",
                                 action: #selector(updateCheckClicked), keyEquivalent: "")
        updates.target = self
        menu.addItem(updates)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit StayAwake", action: #selector(quitClicked), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        // The menu is no longer attached to the status item full-time:
        // statusItemClicked attaches it on demand so left-click can
        // toggle instead when that setting is on.
        mainMenu = menu
        refreshSettingsControls()
        refreshAppMenuState()
    }

    @objc private func presetClicked(_ sender: NSMenuItem) {
        activate(minutes: (sender.representedObject as? Int) ?? 60)
    }

    @objc private func customClicked() {
        let alert = NSAlert()
        alert.messageText = "Custom duration"
        alert.informativeText = "Keep this Mac awake for how many minutes?"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.stringValue = "45"
        alert.accessoryView = field
        alert.addButton(withTitle: "Activate")
        alert.addButton(withTitle: "Cancel")
        if runModalAlert(alert) == .alertFirstButtonReturn, let mins = parseCustomMinutes(field.stringValue) {
            activate(minutes: mins)
        }
    }

    @objc private func customModeClicked(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = StayAwakeMode(rawValue: raw) else { return }
        let alert = NSAlert()
        alert.messageText = "\(mode.title) — custom duration"
        alert.informativeText = "Keep this Mac awake in \(mode.title) mode for how many minutes?"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.stringValue = String(defaultMinutes(for: mode) > 0 ? defaultMinutes(for: mode) : 60)
        alert.accessoryView = field
        alert.addButton(withTitle: "Activate")
        alert.addButton(withTitle: "Cancel")
        if runModalAlert(alert) == .alertFirstButtonReturn, let mins = parseCustomMinutes(field.stringValue) {
            activate(mode: mode, minutes: mins)
        }
    }

    @objc private func toggleIdleKeepScreen() {
        idleKeepScreenAwake.toggle()
        if isActive && currentMode == .idle {
            // Apply the new monitor rule to the running session.
            releaseAssertions()
            if !createAssertions() { sleepAssertionFailed() }
        }
        buildMenu()
        updateUI()
    }

    @objc private func showPanelClicked() { showPanel() }

    @objc private func toggleDisplaySleep() {
        allowDisplaySleep.toggle()
        if isActive {
            // Re-create assertions under the new setting, keeping the session.
            releaseAssertions()
            if !createAssertions() { sleepAssertionFailed() }
        }
        buildMenu()
    }

    @objc private func toggleOffOnBattery() { offOnBattery.toggle(); buildMenu() }
    @objc private func toggleLowBatteryGuard() { lowBatteryGuard.toggle(); buildMenu() }

    @objc private func themeClicked(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              themes.contains(where: { $0.name == name }) else { return }
        themeName = name
        applyTheme()
        buildMenu()
    }

    @objc private func toggleLaunchAtLogin() {
        if #available(macOS 13.0, *) {
            do {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                } else {
                    try SMAppService.mainApp.register()
                }
            } catch {
                // Registration fails when the app isn't running from a
                // stable location (e.g. not yet in /Applications). The
                // menu is rebuilt below, so its checkmark always reflects
                // the service's real status.
            }
        }
        buildMenu()
    }
    @objc private func quitClicked() { deactivate(); NSApp.terminate(nil) }

    // MARK: Application menu bar (v2.6, Variation A)
    /// A real NSApp.mainMenu — StayAwake · Edit · Modes · View ·
    /// Window · Help — visible whenever a Settings/About window
    /// makes StayAwake the active app. No File menu (no
    /// documents), no searchable Help (no help book), nothing
    /// invented: every item drives a real StayAwake feature or is
    /// a standard macOS item (Services, Hide, Edit, Window).
    private func buildAppMenu() {
        func item(_ title: String, _ action: Selector?, key: String = "",
                  modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
            menuItem.target = self
            menuItem.keyEquivalentModifierMask = modifiers
            return menuItem
        }
        // Responder-chain items (Edit, Minimize, Zoom) keep a nil
        // target so AppKit routes them to the key window / text
        // field and validates them automatically.
        func responderItem(_ title: String, _ action: Selector, key: String = "",
                           modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
            menuItem.keyEquivalentModifierMask = modifiers
            return menuItem
        }

        var menus: [String: NSMenu] = [:]
        for title in appMenuTitles {
            let menu = NSMenu(title: title)
            menu.delegate = self
            menus[title] = menu
        }

        // — StayAwake —
        let appMenu = menus["StayAwake"]!
        appMenu.addItem(item("About StayAwake", #selector(showAbout)))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Check for Updates…", #selector(updateCheckClicked)))
        appMenu.addItem(item("Settings…", #selector(showSettings), key: ","))
        appMenu.addItem(.separator())
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        servicesItem.submenu = servicesMenu
        appMenu.addItem(servicesItem)
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(.separator())
        let hide = item("Hide StayAwake", NSSelectorFromString("hide:"), key: "h")
        hide.target = NSApp
        appMenu.addItem(hide)
        let hideOthers = item("Hide Others", NSSelectorFromString("hideOtherApplications:"),
                              key: "h", modifiers: [.command, .option])
        hideOthers.target = NSApp
        appMenu.addItem(hideOthers)
        let showAll = item("Show All", NSSelectorFromString("unhideAllApplications:"))
        showAll.target = NSApp
        appMenu.addItem(showAll)
        appMenu.addItem(.separator())
        appMenu.addItem(item("Quit StayAwake", #selector(quitClicked), key: "q"))

        // — Edit — standard responder-chain items, for the
        // Settings fields and the custom-minutes alert.
        let editMenu = menus["Edit"]!
        editMenu.addItem(responderItem("Undo", NSSelectorFromString("undo:"), key: "z"))
        editMenu.addItem(responderItem("Redo", NSSelectorFromString("redo:"), key: "z",
                                       modifiers: [.command, .shift]))
        editMenu.addItem(.separator())
        editMenu.addItem(responderItem("Cut", NSSelectorFromString("cut:"), key: "x"))
        editMenu.addItem(responderItem("Copy", NSSelectorFromString("copy:"), key: "c"))
        editMenu.addItem(responderItem("Paste", NSSelectorFromString("paste:"), key: "v"))
        editMenu.addItem(responderItem("Delete", NSSelectorFromString("delete:")))
        editMenu.addItem(responderItem("Select All", NSSelectorFromString("selectAll:"), key: "a"))

        // — Modes — the same starts the tiles offer, with the
        // running mode (and its duration) checkmarked.
        let modesMenu = menus["Modes"]!
        modeStartItems = [:]
        modeDurationItems = []
        for mode in StayAwakeMode.allCases {
            let startItem = NSMenuItem(title: "Start \(mode.title)", action: nil, keyEquivalent: "")
            let durations = NSMenu(title: "Start \(mode.title)")
            durations.delegate = self
            for minutes in mode.durations {
                let durationItem = item(modeDurationTitle(minutes),
                                        #selector(startModeFromAppMenu(_:)))
                durationItem.representedObject = "\(mode.rawValue):\(minutes)"
                durations.addItem(durationItem)
                modeDurationItems.append((mode, minutes, durationItem))
            }
            startItem.submenu = durations
            modesMenu.addItem(startItem)
            modeStartItems[mode] = startItem
        }
        modesMenu.addItem(.separator())
        let add15Item = item("Add 15 Minutes", #selector(add15Clicked))
        modesMenu.addItem(add15Item)
        appAdd15Item = add15Item
        let stopItem = item("Stop Session", #selector(stopClicked))
        modesMenu.addItem(stopItem)
        appStopItem = stopItem
        modesMenu.addItem(.separator())
        let idleToggle = item("Idle: Keep Monitor Awake", #selector(toggleIdleKeepScreen))
        modesMenu.addItem(idleToggle)
        appIdleToggleItem = idleToggle

        // — View —
        let viewMenu = menus["View"]!
        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu(title: "Theme")
        themeMenu.delegate = self
        appThemeItems = []
        for theme in themes {
            let themeChoice = item(theme.name, #selector(themeClicked(_:)))
            themeChoice.representedObject = theme.name
            themeMenu.addItem(themeChoice)
            appThemeItems.append(themeChoice)
        }
        themeItem.submenu = themeMenu
        viewMenu.addItem(themeItem)
        viewMenu.addItem(.separator())
        let showHide = item("Show Mini Timer", #selector(togglePanelFromAppMenu))
        viewMenu.addItem(showHide)
        appShowHideTimerItem = showHide

        // — Window — Mini Timer is ours; the Settings/About
        // windows list themselves via NSApp.windowsMenu (with the
        // key-window checkmark), so no duplicate Settings item.
        let windowMenu = menus["Window"]!
        let windowTimer = item("Mini Timer", #selector(showPanelClicked))
        windowMenu.addItem(windowTimer)
        appWindowTimerItem = windowTimer
        windowMenu.addItem(.separator())
        windowMenu.addItem(responderItem("Minimize", NSSelectorFromString("performMiniaturize:"), key: "m"))
        windowMenu.addItem(responderItem("Zoom", NSSelectorFromString("performZoom:")))
        windowMenu.addItem(.separator())
        let bringAll = item("Bring All to Front", NSSelectorFromString("arrangeInFront:"))
        bringAll.target = NSApp
        windowMenu.addItem(bringAll)
        NSApp.windowsMenu = windowMenu

        // — Help — real links only; no search field (no help book).
        let helpMenu = menus["Help"]!
        helpMenu.addItem(item("StayAwake Help", #selector(openHelp)))
        helpMenu.addItem(item("Keyboard Shortcut", #selector(openKeyboardShortcutSettings)))
        helpMenu.addItem(item("Report an Issue…", #selector(reportIssue)))
        NSApp.helpMenu = helpMenu

        let root = NSMenu()
        for title in appMenuTitles {
            let topItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            topItem.submenu = menus[title]
            root.addItem(topItem)
        }
        NSApp.mainMenu = root
        refreshAppMenuState()
    }

    /// Sync checkmarks/enablement/titles with the live session.
    /// Called when any app menu is about to open (menuNeedsUpdate)
    /// and after every status-menu rebuild, so the two menus can
    /// never disagree.
    private func refreshAppMenuState() {
        let state = modesMenuState(
            hasSession: hasSession, isActive: isActive,
            isIndefinite: isIndefinite, breakNudging: breakNudging,
            currentMode: currentMode, idleKeepScreenAwake: idleKeepScreenAwake)
        for (mode, startItem) in modeStartItems {
            startItem.state = state.checkedMode == mode ? .on : .off
        }
        for entry in modeDurationItems {
            entry.item.state = state.checkedMode == entry.mode
                && currentSessionMinutes == entry.minutes ? .on : .off
        }
        appAdd15Item?.isEnabled = state.add15Enabled
        appStopItem?.isEnabled = state.stopEnabled
        appStopItem?.title = breakNudging ? "Let It Sleep" : "Stop Session"
        appIdleToggleItem?.state = state.idleKeepMonitorAwake ? .on : .off
        for themeItem in appThemeItems {
            themeItem.state = (themeItem.representedObject as? String) == themeName ? .on : .off
        }
        let timerVisible = panel?.isVisible == true
        appShowHideTimerItem?.title = timerVisible ? "Hide Mini Timer" : "Show Mini Timer"
        appShowHideTimerItem?.isEnabled = hasSession
        appWindowTimerItem?.state = timerVisible ? .on : .off
        appWindowTimerItem?.isEnabled = hasSession
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === panelContextMenu {
            rebuildPanelContextMenu(menu)
        } else {
            refreshAppMenuState()
        }
    }

    /// Menu validation for our own items (both menus share the
    /// actions, so they validate identically). Everything else
    /// is always enabled; responder-chain items validate through
    /// the responder chain as usual.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let state = modesMenuState(
            hasSession: hasSession, isActive: isActive,
            isIndefinite: isIndefinite, breakNudging: breakNudging,
            currentMode: currentMode, idleKeepScreenAwake: idleKeepScreenAwake)
        switch menuItem.action {
        case #selector(stopClicked)?:
            return state.stopEnabled
        case #selector(add15Clicked)?:
            return state.add15Enabled
        case #selector(showPanelClicked)?, #selector(togglePanelFromAppMenu)?:
            return hasSession
        case #selector(contextFormClicked(_:))?:
            // Pill is unavailable while the Break nudge pins the card.
            return !((menuItem.representedObject as? String)
                        == MiniTimerForm.pill.rawValue && breakNudging)
        default:
            return true
        }
    }

    // MARK: Activation policy switching
    /// .regular (owns the menu bar, Dock icon) while a real
    /// window is open or a modal alert is up; .accessory
    /// (menu-bar-only) otherwise. Dropping back deactivates so
    /// the previous app regains the menu bar. The pill/card and
    /// the update panel never count — they are non-activating.
    private func updateActivationPolicy(activate: Bool = false) {
        let regular = isRegularActivation(
            realWindowCount: (settingsOpen ? 1 : 0) + (aboutOpen ? 1 : 0),
            modalCount: modalDepth)
        let wasRegular = NSApp.activationPolicy() == .regular
        let policy: NSApplication.ActivationPolicy = regular ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
        if regular && activate {
            NSApp.activate(ignoringOtherApps: true)
        }
        if wasRegular && !regular {
            NSApp.deactivate()
        }
    }

    /// Every modal alert goes through here so it comes to the
    /// front as a regular app and the policy restores correctly
    /// afterwards (staying regular if Settings is open behind it).
    private func runModalAlert(_ alert: NSAlert) -> NSApplication.ModalResponse {
        modalDepth += 1
        updateActivationPolicy(activate: true)
        defer {
            modalDepth -= 1
            updateActivationPolicy()
        }
        return alert.runModal()
    }

    @objc private func showAbout() {
        aboutOpen = true
        updateActivationPolicy(activate: true)
        let credits = NSAttributedString(
            string: "Developed by StarterDev",
            attributes: [.font: NSFont.systemFont(ofSize: 11)])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    /// The standard About panel has no delegate hook; its close
    /// is caught by title so the policy can drop back.
    @objc private func windowWillCloseNotification(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window.title.hasPrefix("About StayAwake") else { return }
        aboutOpen = false
        DispatchQueue.main.async { [weak self] in self?.updateActivationPolicy() }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window === settingsWindow else { return }
        settingsOpen = false
        stopRecording()
        // The window is still visible during willClose; drop the
        // policy on the next run-loop turn once it has closed.
        DispatchQueue.main.async { [weak self] in self?.updateActivationPolicy() }
    }

    @objc private func startModeFromAppMenu(_ sender: NSMenuItem) {
        guard let encoded = sender.representedObject as? String else { return }
        let parts = encoded.split(separator: ":")
        guard parts.count == 2,
              let mode = StayAwakeMode(rawValue: String(parts[0])),
              let minutes = Int(parts[1]) else { return }
        activate(mode: mode, minutes: minutes)
    }

    @objc private func togglePanelFromAppMenu() {
        if panel?.isVisible == true {
            hidePanel()
        } else {
            showPanel()
        }
        refreshAppMenuState()
    }

    @objc private func openHelp() {
        if let url = URL(string: "https://github.com/femisowems/stayawake#readme") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openKeyboardShortcutSettings() {
        openSettings(selecting: .shortcuts)
    }

    @objc private func reportIssue() {
        if let url = URL(string: "https://github.com/femisowems/stayawake/issues/new") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Status item clicks
    /// Left-click toggles (with the default duration) when "Activate on
    /// left-click" is on; otherwise — and always on right-click or
    /// Control-click — the menu opens.
    @objc private func statusItemClicked() {
        guard let event = NSApp.currentEvent else { return }
        let wantsMenu = event.type == .rightMouseDown
            || event.modifierFlags.contains(.control)
            || !activateOnLeftClick
        if wantsMenu {
            statusItem.menu = mainMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            toggleDefault()
        }
    }

    // MARK: Global hotkey (Carbon)
    private func registerHotkey() {
        unregisterHotkey()
        guard hotkeyKeyCode >= 0 else { return }
        if hotKeyHandlerRef == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData -> OSStatus in
                guard let userData else { return noErr }
                Unmanaged<AppDelegate>.fromOpaque(userData)
                    .takeUnretainedValue().hotkeyPressed()
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandlerRef)
            if handlerStatus != noErr {
                NSLog("StayAwake: hotkey event handler install failed (OSStatus \(handlerStatus))")
            }
        }
        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = 0x5341574B // 'SAWK'
        hotKeyID.id = 1
        let status = RegisterEventHotKey(UInt32(hotkeyKeyCode), UInt32(hotkeyModifiers), hotKeyID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        // Registration results are checked since v2.5 (the same
        // fix ClipKeep shipped in its v2.16.0): a shortcut another
        // app already owns fails here, and the user hears about it
        // once instead of the hotkey silently doing nothing.
        if status == noErr {
            hotkeyFailureReported = false
        } else {
            hotKeyRef = nil
            NSLog("StayAwake: hotkey registration failed (OSStatus \(status))")
            if !hotkeyFailureReported {
                hotkeyFailureReported = true
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    let alert = NSAlert()
                    alert.messageText = "Your StayAwake shortcut couldn't be registered"
                    alert.informativeText = "The shortcut \(self.shortcutDisplayString() ?? "") may already be used by another app. StayAwake still works from its menu — you can pick a different shortcut in Settings → Shortcuts."
                    alert.addButton(withTitle: "OK")
                    self.runModalAlert(alert)
                }
            }
        }
    }

    private func unregisterHotkey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    func hotkeyPressed() { toggleDefault() }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> Int {
        var m = 0
        if flags.contains(.control) { m |= 4096 } // controlKey
        if flags.contains(.option) { m |= 2048 }  // optionKey
        if flags.contains(.shift) { m |= 512 }    // shiftKey
        if flags.contains(.command) { m |= 256 }  // cmdKey
        return m
    }

    private let keyNames: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 49: "Space", 50: "`",
        51: "⌫", 53: "Esc",
    ]

    private func shortcutDisplayString() -> String? {
        guard hotkeyKeyCode >= 0 else { return nil }
        var s = ""
        if hotkeyModifiers & 4096 != 0 { s += "⌃" }
        if hotkeyModifiers & 2048 != 0 { s += "⌥" }
        if hotkeyModifiers & 512 != 0 { s += "⇧" }
        if hotkeyModifiers & 256 != 0 { s += "⌘" }
        s += keyNames[hotkeyKeyCode] ?? "Key \(hotkeyKeyCode)"
        return s
    }

    // MARK: Pause while screen is locked
    @objc private func screenLocked() {
        guard pauseOnLock, hasSession, !pausedForLock else { return }
        pausedForLock = true
        lockPausedAt = Date()
        releaseAssertions()
        updateUI()
    }

    @objc private func screenUnlocked() {
        guard pausedForLock else { return }
        pausedForLock = false
        let lockedFor = lockPausedAt.map { Date().timeIntervalSince($0) } ?? 0
        lockPausedAt = nil
        if hasSession {
            // Freeze-frame the session across the locked interval.
            if let d = deadline { deadline = d.addingTimeInterval(lockedFor) }
            if let g = breakGraceDeadline { breakGraceDeadline = g.addingTimeInterval(lockedFor) }
            if let s = startedAt { startedAt = s.addingTimeInterval(lockedFor) }
            if !createAssertions() { sleepAssertionFailed() }
        }
        updateUI()
    }

    // MARK: Settings window (v2.7 sidebar, Variation A)
    @objc private func showSettings() {
        openSettings()
    }

    /// Opening Settings makes StayAwake a regular app (menu bar
    /// + Dock icon) until the window closes; see
    /// updateActivationPolicy.
    private func openSettings(selecting section: SettingsSection? = nil) {
        makeSettingsWindowIfNeeded()
        if let section {
            clearSettingsSearch()
            selectSettingsSection(section)
        }
        refreshSettingsControls()
        settingsOpen = true
        updateActivationPolicy(activate: true)
        if !settingsWindowWasShown {
            settingsWindowWasShown = true
            // Centre only when no saved frame exists; afterwards
            // the autosaved size/position wins.
            if UserDefaults.standard.string(
                forKey: "NSWindow Frame StayAwakeSettingsWindow") == nil {
                settingsWindow?.center()
            }
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindowIfNeeded() {
        guard settingsWindow == nil else { return }

        // — Small builders shared by every group —
        func label(_ text: String, size: CGFloat = 13,
                   weight: NSFont.Weight = .regular,
                   color: NSColor = .labelColor) -> NSTextField {
            let f = NSTextField(labelWithString: text)
            f.font = .systemFont(ofSize: size, weight: weight)
            f.textColor = color
            return f
        }
        func caption(_ text: String) -> NSTextField {
            let f = NSTextField(wrappingLabelWithString: text)
            f.font = .systemFont(ofSize: 11)
            f.textColor = .secondaryLabelColor
            f.autoresizingMask = [.width]
            return f
        }
        func checkbox(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(checkboxWithTitle: title, target: self, action: action)
            b.autoresizingMask = [.width]
            b.setAccessibilityLabel(title)
            return b
        }
        func popup(_ titles: [String], _ action: Selector,
                   accessibility: String) -> NSPopUpButton {
            let p = NSPopUpButton(frame: .zero, pullsDown: false)
            for title in titles { p.addItem(withTitle: title) }
            p.target = self
            p.action = action
            p.autoresizingMask = [.minXMargin]
            p.setAccessibilityLabel(accessibility)
            return p
        }
        /// A grouped card: heading at the top, rows below it.
        /// Registered for search; heights are fixed per group so
        /// stacking (section or search results) is exact.
        func group(_ section: SettingsSection, _ title: String,
                   _ itemIDs: [String], _ height: CGFloat) -> SettingsGroupView {
            let g = SettingsGroupView(frame: NSRect(x: 16, y: 0, width: 440, height: height))
            let heading = label(title, size: 13, weight: .semibold)
            heading.frame = NSRect(x: 16, y: 12, width: 408, height: 18)
            heading.autoresizingMask = [.width]
            g.addSubview(heading)
            self.settingsGroups.append(SettingsGroup(
                view: g, section: section, itemIDs: itemIDs, height: height))
            return g
        }
        func checkRow(_ g: NSView, _ box: NSButton, _ y: CGFloat) {
            box.frame = NSRect(x: 16, y: y, width: 408, height: 20)
            g.addSubview(box)
        }
        func captionRow(_ g: NSView, _ text: String, _ y: CGFloat,
                        _ height: CGFloat) -> NSTextField {
            let c = caption(text)
            c.frame = NSRect(x: 16, y: y, width: 408, height: height)
            g.addSubview(c)
            return c
        }
        func popupRow(_ g: NSView, _ title: String,
                      _ control: NSPopUpButton, _ y: CGFloat) {
            let l = label(title)
            l.frame = NSRect(x: 16, y: y + 4, width: 210, height: 18)
            g.addSubview(l)
            control.frame = NSRect(x: 234, y: y, width: 190, height: 26)
            g.addSubview(control)
        }

        // — General —
        let miniTimerGroup = group(.general, "Mini Timer",
            ["miniTimerForm", "showPanelOnStart", "idleKeepScreenAwake"], 176)
        let formPopup = popup(MiniTimerForm.allCases.map(\.title),
                              #selector(miniTimerFormPopupChanged),
                              accessibility: "Mini timer form")
        popupRow(miniTimerGroup, "Mini timer form:", formPopup, 40)
        miniTimerFormPopup = formPopup
        genShowPanelBox = checkbox("Show the mini timer when a session starts",
                                   #selector(genShowPanelToggled(_:)))
        checkRow(miniTimerGroup, genShowPanelBox!, 74)
        genIdleScreenBox = checkbox("Idle: keep the monitor awake",
                                    #selector(genIdleScreenToggled(_:)))
        checkRow(miniTimerGroup, genIdleScreenBox!, 102)
        _ = captionRow(miniTimerGroup,
            "Idle holds the monitor awake through long downloads and jobs. Turn this off to let the screen sleep while the Mac keeps working.",
            128, 36)

        let startupGroup = group(.general, "Startup",
            ["launchAtLogin", "activateAtLaunch", "activateOnLeftClick",
             "startModeAtLogin"], 238)
        genLaunchLoginBox = checkbox("Launch at login", #selector(toggleLaunchAtLogin))
        checkRow(startupGroup, genLaunchLoginBox!, 40)
        genActivateAtLaunchBox = checkbox("Activate at launch",
                                          #selector(genActivateAtLaunchToggled(_:)))
        checkRow(startupGroup, genActivateAtLaunchBox!, 68)
        genLeftClickBox = checkbox("Activate on left-click",
                                   #selector(genLeftClickToggled(_:)))
        checkRow(startupGroup, genLeftClickBox!, 96)
        _ = captionRow(startupGroup,
            "With left-click activation on, a right-click (or Control-click) opens the menu instead.",
            122, 28)
        let startMode = popup(["None"] + StayAwakeMode.allCases.map(\.title),
                              #selector(startModePopupChanged),
                              accessibility: "Start a mode at login")
        popupRow(startupGroup, "Start a mode at login:", startMode, 156)
        startModePopup = startMode
        _ = captionRow(startupGroup,
            "Starts that mode at its default duration when StayAwake launches. When a mode is chosen it supersedes Activate at launch.",
            188, 36)

        let resetGroup = group(.general, "Reset",
            ["resetPanelPosition", "restoreDefaults"], 184)
        let resetPosition = NSButton(title: "Reset Mini-Timer Position",
                                     target: self,
                                     action: #selector(resetPanelPositionClicked))
        resetPosition.bezelStyle = .rounded
        resetPosition.frame = NSRect(x: 16, y: 40, width: 240, height: 28)
        resetPosition.setAccessibilityLabel("Reset mini-timer position")
        resetGroup.addSubview(resetPosition)
        _ = captionRow(resetGroup,
            "Moves the pill/mini timer back to the top-right corner, wherever it was dragged.",
            72, 28)
        let restore = NSButton(title: "Restore Defaults…",
                               target: self,
                               action: #selector(restoreDefaultsClicked))
        restore.bezelStyle = .rounded
        restore.contentTintColor = .systemRed
        restore.frame = NSRect(x: 16, y: 108, width: 240, height: 28)
        restore.setAccessibilityLabel("Restore defaults")
        resetGroup.addSubview(restore)
        _ = captionRow(resetGroup,
            "Resets every preference — theme, hotkey, form, durations — to the factory defaults. Asks first.",
            140, 32)

        // — Appearance —
        let themeGroup = group(.appearance, "Theme", ["theme"], 124)
        swatchButtons = []
        for (i, theme) in themes.enumerated() {
            let b = NSButton(title: theme.name, target: self,
                             action: #selector(swatchClicked(_:)))
            b.setButtonType(.pushOnPushOff)
            b.bezelStyle = .rounded
            b.bezelColor = theme.background
            b.attributedTitle = NSAttributedString(
                string: theme.name,
                attributes: [.foregroundColor: theme.primaryText,
                             .font: NSFont.systemFont(ofSize: 12)])
            b.tag = i
            b.setAccessibilityLabel("\(theme.name) theme")
            swatchButtons.append(b)
            themeGroup.addSubview(b)
        }

        let sizeGroup = group(.appearance, "Mini Timer Size",
                              ["miniTimerSize"], 112)
        let sizeControl = NSSegmentedControl(
            labels: MiniTimerSize.allCases.map(\.title),
            trackingMode: .selectOne, target: self,
            action: #selector(miniTimerSizeChanged))
        sizeControl.frame = NSRect(x: 16, y: 40, width: 300, height: 28)
        sizeControl.setAccessibilityLabel("Mini timer size")
        sizeGroup.addSubview(sizeControl)
        miniTimerSizeControl = sizeControl
        _ = captionRow(sizeGroup,
            "Scales the pill and the full mini timer. Medium is the original size; the preview shows the change.",
            74, 28)

        let menuBarGroup = group(.appearance, "Menu Bar",
                                 ["menuBarCountdown", "dimIconWhenOff"], 108)
        menuBarCountdownBox = checkbox("Show countdown in menu bar",
                                       #selector(menuBarCountdownToggled(_:)))
        checkRow(menuBarGroup, menuBarCountdownBox!, 40)
        appDimIconBox = checkbox("Dim the menu bar icon while StayAwake is off",
                                 #selector(appDimIconToggled(_:)))
        checkRow(menuBarGroup, appDimIconBox!, 68)

        // — Shortcuts —
        let shortcutGroup = group(.shortcuts, "Global Shortcut",
                                  ["hotkey"], 140)
        let scLabel = label("Activate/deactivate StayAwake:")
        scLabel.frame = NSRect(x: 16, y: 40, width: 300, height: 18)
        shortcutGroup.addSubview(scLabel)
        let rec = NSButton(title: "Record Shortcut", target: self,
                           action: #selector(recordShortcutClicked))
        rec.frame = NSRect(x: 16, y: 66, width: 200, height: 30)
        rec.bezelStyle = .rounded
        rec.setAccessibilityLabel("Record global shortcut")
        shortcutGroup.addSubview(rec)
        shortcutButton = rec
        let clear = NSButton(title: "Clear", target: self,
                             action: #selector(clearShortcutClicked))
        clear.frame = NSRect(x: 224, y: 66, width: 80, height: 30)
        clear.bezelStyle = .rounded
        clear.setAccessibilityLabel("Clear global shortcut")
        shortcutGroup.addSubview(clear)
        _ = captionRow(shortcutGroup,
            "Recommended: ⌃⌥⌘S — already set as the default. Click Record, then type the new shortcut (Esc cancels).",
            104, 28)

        let automationGroup = group(.shortcuts, "Automation",
                                    ["urlScheme"], 124)
        _ = captionRow(automationGroup,
            "StayAwake also answers to URLs, so Apple Shortcuts, scripts, Raycast, and Alfred can drive it: stayawake://activate?mode=serious&minutes=240, stayawake://activate?mode=idle, stayawake://activate?minutes=30, stayawake://deactivate, stayawake://toggle.",
            40, 72)

        // — Advanced —
        let durationsGroup = group(.advanced, "Durations",
            ["defaultDuration", "seriousDefault", "idleDefault", "breakDefault"], 226)
        let durPopup = popup(durationChoices.map { $0.0 },
                             #selector(durationPopupChanged),
                             accessibility: "Default duration")
        popupRow(durationsGroup, "Default duration:", durPopup, 40)
        advDurationPopup = durPopup
        modeDefaultPopups = []
        for (index, mode) in StayAwakeMode.allCases.enumerated() {
            let modePopup = popup(mode.durations.map { modeDurationTitle($0) },
                                  #selector(modeDefaultPopupChanged(_:)),
                                  accessibility: "\(mode.title) default duration")
            modePopup.tag = index
            popupRow(durationsGroup, "\(mode.title) default:",
                     modePopup, CGFloat(74 + index * 34))
            modeDefaultPopups.append(modePopup)
        }
        _ = captionRow(durationsGroup,
            "The default duration is what the hotkey, left-click activation, and Activate at launch use. Mode defaults are what a tile tap starts.",
            180, 36)

        let breakGroup = group(.advanced, "Break",
                               ["breakGrace", "nudgeRepeat"], 148)
        let gracePopup = popup(breakGraceChoices.map {
                                   $0 == 1 ? "1 minute" : "\($0) minutes" },
                               #selector(breakGracePopupChanged),
                               accessibility: "Break grace period")
        popupRow(breakGroup, "Grace period:", gracePopup, 40)
        breakGracePopup = gracePopup
        nudgeRepeatBox = checkbox("Repeat the nudge chime every 30 seconds",
                                  #selector(nudgeRepeatToggled(_:)))
        checkRow(breakGroup, nudgeRepeatBox!, 74)
        _ = captionRow(breakGroup,
            "When a break ends, StayAwake nudges and holds the Mac for the grace period; no response lets it sleep.",
            102, 36)

        let behaviourGroup = group(.advanced, "Session Behaviour",
            ["allowDisplaySleep", "pauseOnLock", "chimeOnEnd",
             "sessionEndNotifications"], 196)
        advDisplaySleepBox = checkbox(
            "Allow display to sleep while awake (no-mode sessions)",
            #selector(advDisplaySleepToggled(_:)))
        checkRow(behaviourGroup, advDisplaySleepBox!, 40)
        advPauseLockBox = checkbox("Pause while the screen is locked",
                                   #selector(advPauseLockToggled(_:)))
        checkRow(behaviourGroup, advPauseLockBox!, 68)
        advChimeBox = checkbox("Play a sound when a session ends",
                               #selector(advChimeToggled(_:)))
        checkRow(behaviourGroup, advChimeBox!, 96)
        notifyBox = checkbox("Notify when a session ends",
                             #selector(notifyToggled(_:)))
        checkRow(behaviourGroup, notifyBox!, 124)
        notifyCaptionLabel = captionRow(behaviourGroup,
            "Posts a macOS notification when a timed session expires and when the Break nudge fires. Independent of the chime.",
            150, 36)

        let batteryGroup = group(.advanced, "Battery",
            ["offOnBattery", "lowBatteryGuard", "lowBatteryThreshold"], 196)
        advOffBatteryBox = checkbox("Deactivate when switching to battery",
                                    #selector(advOffBatteryToggled(_:)))
        checkRow(batteryGroup, advOffBatteryBox!, 40)
        advLowBatteryBox = checkbox("Stop at low battery",
                                    #selector(advLowBatteryToggled(_:)))
        checkRow(batteryGroup, advLowBatteryBox!, 68)
        let thresholdLabel = label("Low-battery threshold:")
        thresholdLabel.frame = NSRect(x: 16, y: 100, width: 190, height: 18)
        batteryGroup.addSubview(thresholdLabel)
        let slider = NSSlider(value: 20, minValue: 10, maxValue: 50,
                              target: self,
                              action: #selector(lowBatteryThresholdChanged))
        slider.frame = NSRect(x: 212, y: 96, width: 150, height: 24)
        slider.numberOfTickMarks = 5
        slider.allowsTickMarkValuesOnly = false
        slider.setAccessibilityLabel("Low-battery threshold percent")
        batteryGroup.addSubview(slider)
        lowBatterySlider = slider
        let thresholdValue = label("20%", weight: .semibold)
        thresholdValue.frame = NSRect(x: 370, y: 100, width: 54, height: 18)
        thresholdValue.alignment = .right
        thresholdValue.autoresizingMask = [.minXMargin]
        batteryGroup.addSubview(thresholdValue)
        lowBatteryValueLabel = thresholdValue
        batteryCaptionLabel = captionRow(batteryGroup,
            "The session ends automatically at the threshold while discharging, so an unattended laptop never drains itself flat.",
            130, 36)

        // — Updates —
        let updatesGroup = group(.updates, "Updates",
                                 ["autoUpdateChecks", "updates"], 212)
        autoUpdateBox = checkbox("Check for updates automatically",
                                 #selector(autoUpdateToggled(_:)))
        checkRow(updatesGroup, autoUpdateBox!, 40)
        let updStatus = NSTextField(wrappingLabelWithString: updateStatusText)
        updStatus.frame = NSRect(x: 16, y: 68, width: 408, height: 36)
        updStatus.font = .systemFont(ofSize: 12)
        updStatus.autoresizingMask = [.width]
        updatesGroup.addSubview(updStatus)
        updatesStatusLabel = updStatus
        let updButton = NSButton(title: "Check for Updates…", target: self,
                                 action: #selector(updateCheckClicked))
        updButton.frame = NSRect(x: 16, y: 110, width: 180, height: 30)
        updButton.bezelStyle = .rounded
        updButton.setAccessibilityLabel("Check for updates now")
        updatesGroup.addSubview(updButton)
        _ = captionRow(updatesGroup,
            "StayAwake checks a small public version feed — the only network request it ever makes, and it sends nothing about you or your Mac. Downloads are verified against the feed's SHA-256 checksum before they install. Manual checks work even with automatic checks off.",
            148, 52)

        let aboutGroup = group(.updates, "About", ["updates"], 140)
        let aboutVersion = label("StayAwake \(currentVersion)",
                                 size: 13, weight: .bold)
        aboutVersion.frame = NSRect(x: 16, y: 40, width: 408, height: 20)
        aboutVersion.autoresizingMask = [.width]
        aboutGroup.addSubview(aboutVersion)
        let credit = label("Developed by StarterDev", weight: .semibold)
        credit.frame = NSRect(x: 16, y: 64, width: 408, height: 18)
        credit.autoresizingMask = [.width]
        aboutGroup.addSubview(credit)
        _ = captionRow(aboutGroup,
            "Private by design — no data collected, no settings synced, no analytics.",
            88, 28)

        // — Section documents (scroll content per section) —
        for section in SettingsSection.allCases {
            settingsSectionDocuments[section] = FlippedView(
                frame: NSRect(x: 0, y: 0, width: 472, height: 400))
        }
        for entry in settingsGroups {
            settingsSectionDocuments[entry.section]?.addSubview(entry.view)
        }
        let searchDocument = FlippedView(frame: NSRect(x: 0, y: 0, width: 472, height: 400))
        let noResults = label("No settings match your search.",
                              color: .secondaryLabelColor)
        noResults.frame = NSRect(x: 16, y: 16, width: 440, height: 20)
        noResults.autoresizingMask = [.width]
        noResults.isHidden = true
        searchDocument.addSubview(noResults)
        settingsSearchDocument = searchDocument
        settingsNoResultsLabel = noResults

        // — Window chrome: sidebar | content | preview —
        let root = SettingsRootView(frame: NSRect(x: 0, y: 0, width: 1020, height: 640))
        root.onLayout = { [weak self] in self?.layoutSettingsWindow() }

        let sidebar = NSVisualEffectView(frame: .zero)
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .active
        root.addSubview(sidebar)
        settingsSidebarView = sidebar

        let search = NSSearchField(frame: .zero)
        search.placeholderString = "Search settings"
        search.delegate = self
        search.setAccessibilityLabel("Search settings")
        sidebar.addSubview(search)
        settingsSearchField = search

        let table = NSTableView(frame: .zero)
        table.style = .sourceList
        table.headerView = nil
        table.rowHeight = 34
        table.selectionHighlightStyle = .sourceList
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section"))
        column.width = 180
        table.addTableColumn(column)
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Settings sections")
        let tableScroll = NSScrollView(frame: .zero)
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = false
        tableScroll.drawsBackground = false
        sidebar.addSubview(tableScroll)
        settingsSidebarTable = table

        let footerVersion = label("StayAwake \(currentVersion)", size: 11,
                                  color: .secondaryLabelColor)
        footerVersion.tag = 1
        sidebar.addSubview(footerVersion)
        let footerCredit = label("Developed by StarterDev", size: 11,
                                 weight: .semibold, color: .secondaryLabelColor)
        footerCredit.tag = 2
        sidebar.addSubview(footerCredit)

        let content = FlippedView(frame: .zero)
        root.addSubview(content)
        settingsContentView = content
        let heading = label(SettingsSection.general.title, size: 20, weight: .bold)
        heading.setAccessibilityRole(.staticText)
        content.addSubview(heading)
        settingsContentHeading = heading
        let scroll = NSScrollView(frame: .zero)
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        content.addSubview(scroll)
        settingsScrollView = scroll

        let preview = FlippedView(frame: .zero)
        preview.setAccessibilityLabel("Mini timer preview")
        root.addSubview(preview)
        settingsPreviewView = preview
        let previewHeading = label("Preview", size: 13, weight: .semibold)
        previewHeading.frame = NSRect(x: 16, y: 16, width: 272, height: 18)
        preview.addSubview(previewHeading)

        // Pill preview (both forms always shown; the starting
        // form gets the accent ring in stylePreview).
        let pillBG = NSView(frame: .zero)
        pillBG.wantsLayer = true
        pillBG.layer?.masksToBounds = true
        preview.addSubview(pillBG)
        previewPillBG = pillBG
        let pillLabel = NSTextField(labelWithString: "● ☕ StayAwake · 24:59")
        pillLabel.alignment = .center
        pillBG.addSubview(pillLabel)
        previewPillLabel = pillLabel

        // Full-card preview (the pre-2.7 Appearance preview,
        // now persistent beside every section).
        let bg = NSView(frame: .zero)
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 14
        bg.layer?.masksToBounds = true
        let pTitle = NSTextField(labelWithString: "☕ StayAwake")
        bg.addSubview(pTitle)
        let pTime = NSTextField(labelWithString: "24:59")
        bg.addSubview(pTime)
        let pStatus = NSTextField(labelWithString: "ON — holding screen awake")
        bg.addSubview(pStatus)
        let pTrack = NSView(frame: .zero)
        pTrack.wantsLayer = true
        let pFill = NSView(frame: .zero)
        pFill.wantsLayer = true
        pTrack.addSubview(pFill)
        bg.addSubview(pTrack)
        var pills: [(NSView, NSTextField)] = []
        for title in ["Hide", "+15 min", "Stop"] {
            let pill = NSView(frame: .zero)
            pill.wantsLayer = true
            let lab = NSTextField(labelWithString: title)
            lab.alignment = .center
            pill.addSubview(lab)
            bg.addSubview(pill)
            pills.append((pill, lab))
        }
        preview.addSubview(bg)
        previewBG = bg
        previewTitle = pTitle
        previewTime = pTime
        previewStatus = pStatus
        previewTrack = pTrack
        previewFill = pFill
        previewPills = pills

        let formCaption = caption("")
        preview.addSubview(formCaption)
        previewFormCaption = formCaption
        let previewNote = caption(
            "Drag the pill or mini timer anywhere; right-click either form to switch between Pill and Mini Timer.")
        preview.addSubview(previewNote)
        previewNote.tag = 3

        for _ in 0..<2 {
            let divider = NSBox(frame: .zero)
            divider.boxType = .separator
            root.addSubview(divider)
            settingsDividerViews.append(divider)
        }

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 640),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "StayAwake Settings"
        w.minSize = NSSize(width: 920, height: 560)
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = root
        _ = w.setFrameAutosaveName("StayAwakeSettingsWindow")
        settingsWindow = w

        selectSettingsSection(.general)
        layoutSettingsWindow()
    }

    /// Frame the three columns and stack the visible document's
    /// groups. Runs on window resize and whenever search or the
    /// selected section changes which groups are showing.
    private func layoutSettingsWindow() {
        guard let window = settingsWindow,
              let root = window.contentView,
              let sidebar = settingsSidebarView,
              let content = settingsContentView,
              let preview = settingsPreviewView,
              let scroll = settingsScrollView else { return }
        let width = root.bounds.width
        let height = root.bounds.height
        let sidebarWidth: CGFloat = 212
        let previewWidth: CGFloat = 304
        let contentWidth = max(360, width - sidebarWidth - previewWidth)

        sidebar.frame = NSRect(x: 0, y: 0, width: sidebarWidth, height: height)
        settingsSearchField?.frame = NSRect(
            x: 12, y: height - 48, width: sidebarWidth - 24, height: 28)
        if let tableScroll = settingsSidebarTable?.enclosingScrollView {
            tableScroll.frame = NSRect(
                x: 8, y: 64, width: sidebarWidth - 16, height: height - 124)
        }
        for subview in sidebar.subviews where subview.tag == 1 || subview.tag == 2 {
            subview.frame = NSRect(
                x: 16, y: subview.tag == 1 ? 36 : 16,
                width: sidebarWidth - 32, height: 16)
        }

        content.frame = NSRect(x: sidebarWidth, y: 0,
                               width: contentWidth, height: height)
        settingsContentHeading?.frame = NSRect(
            x: 16, y: 16, width: contentWidth - 32, height: 26)
        scroll.frame = NSRect(x: 0, y: 52, width: contentWidth,
                              height: height - 52)

        // Stack whichever groups currently live in each document.
        var documents = Array(settingsSectionDocuments.values)
        if let searchDocument = settingsSearchDocument {
            documents.append(searchDocument)
        }
        for document in documents {
            document.setFrameSize(NSSize(width: contentWidth,
                                         height: document.frame.height))
            var y: CGFloat = 8
            for entry in settingsGroups where entry.view.superview === document {
                entry.view.frame = NSRect(x: 16, y: y,
                                          width: contentWidth - 32,
                                          height: entry.height)
                y += entry.height + 14
            }
            if document === settingsSearchDocument,
               settingsNoResultsLabel?.isHidden == false {
                y = max(y, 52)
            }
            document.setFrameSize(NSSize(width: contentWidth,
                                         height: max(y + 8, scroll.frame.height)))
        }
        // Theme swatches reflow with the group width.
        if let themeGroup = settingsGroups.first(where: { $0.itemIDs == ["theme"] })?.view {
            let groupWidth = themeGroup.frame.width
            let swatchWidth = (groupWidth - 32 - 16) / 3
            for (i, button) in swatchButtons.enumerated() {
                button.frame = NSRect(
                    x: 16 + CGFloat(i % 3) * (swatchWidth + 8),
                    y: i < 3 ? 40 : 80, width: swatchWidth, height: 32)
            }
        }

        preview.frame = NSRect(x: width - previewWidth, y: 0,
                               width: previewWidth, height: height)
        layoutSettingsPreview(previewWidth: previewWidth)

        if settingsDividerViews.count == 2 {
            settingsDividerViews[0].frame = NSRect(
                x: sidebarWidth, y: 0, width: 1, height: height)
            settingsDividerViews[1].frame = NSRect(
                x: width - previewWidth, y: 0, width: 1, height: height)
        }
    }

    /// Preview pane geometry: pill above card, both scaled by
    /// the mini timer size setting (Medium = original size,
    /// fitted to the pane).
    private func layoutSettingsPreview(previewWidth: CGFloat) {
        let scale = miniTimerSize.scale
        let paneInner = previewWidth - 32
        let pillWidth = min(paneInner, 232 * scale)
        let pillHeight = 44 * scale
        previewPillBG?.frame = NSRect(
            x: 16 + (paneInner - pillWidth) / 2, y: 48,
            width: pillWidth, height: pillHeight)
        previewPillBG?.layer?.cornerRadius = pillHeight / 2
        previewPillLabel?.frame = NSRect(
            x: 0, y: (pillHeight - 20 * scale) / 2,
            width: pillWidth, height: 20 * scale)
        previewPillLabel?.font = .monospacedDigitSystemFont(
            ofSize: 14 * scale, weight: .semibold)

        let cardWidth = min(paneInner, 272 * scale)
        let cardHeight = 150 * (cardWidth / 272)
        let cardY = 48 + pillHeight + 20
        let k = cardWidth / 272
        previewBG?.frame = NSRect(x: 16 + (paneInner - cardWidth) / 2,
                                  y: cardY, width: cardWidth, height: cardHeight)
        previewBG?.layer?.cornerRadius = 14 * k
        previewTitle?.frame = NSRect(x: 16 * k, y: 14 * k, width: 220 * k, height: 18 * k)
        previewTitle?.font = .systemFont(ofSize: 13 * k, weight: .semibold)
        previewTime?.frame = NSRect(x: 16 * k, y: 38 * k, width: 220 * k, height: 32 * k)
        previewTime?.font = .monospacedDigitSystemFont(ofSize: 24 * k, weight: .bold)
        previewStatus?.frame = NSRect(x: 16 * k, y: 76 * k, width: 240 * k, height: 14 * k)
        previewStatus?.font = .systemFont(ofSize: 11 * k)
        previewTrack?.frame = NSRect(x: 16 * k, y: 98 * k, width: 240 * k, height: 8 * k)
        previewTrack?.layer?.cornerRadius = 4 * k
        previewFill?.frame = NSRect(x: 0, y: 0, width: 140 * k, height: 8 * k)
        previewFill?.layer?.cornerRadius = 4 * k
        for (index, pill) in previewPills.enumerated() {
            let pillW = 72 * k
            let x = (16 + CGFloat(index) * 84) * k
            pill.0.frame = NSRect(x: x, y: 118 * k, width: pillW, height: 22 * k)
            pill.0.layer?.cornerRadius = 6 * k
            pill.1.frame = NSRect(x: 0, y: 3 * k, width: pillW, height: 16 * k)
            pill.1.font = .systemFont(ofSize: 11 * k)
        }
        let captionY = cardY + cardHeight + 16
        previewFormCaption?.frame = NSRect(x: 16, y: captionY,
                                           width: paneInner, height: 32)
        if let note = settingsPreviewView?.subviews.first(where: { $0.tag == 3 }) {
            note.frame = NSRect(x: 16, y: captionY + 40,
                                width: paneInner, height: 44)
        }
    }

    /// Show one section's groups in the content pane.
    private func selectSettingsSection(_ section: SettingsSection) {
        settingsSelectedSection = section
        settingsContentHeading?.stringValue = section.title
        if let document = settingsSectionDocuments[section] {
            settingsScrollView?.documentView = document
        }
        if let table = settingsSidebarTable,
           let index = SettingsSection.allCases.firstIndex(of: section),
           table.selectedRow != index {
            settingsSuppressSidebarSelection = true
            table.selectRowIndexes(IndexSet(integer: index),
                                   byExtendingSelection: false)
            settingsSuppressSidebarSelection = false
        }
        layoutSettingsWindow()
        settingsScrollView?.contentView.scroll(to: .zero)
        if let scroll = settingsScrollView {
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    /// Search: matching groups from every section stack in the
    /// content pane (the live controls move, never duplicate);
    /// clearing restores each group to its section.
    private func applySettingsSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearSettingsSearch()
            return
        }
        let matchedIDs = Set(settingsSearchResults(query: trimmed).map(\.id))
        guard let searchDocument = settingsSearchDocument else { return }
        var anyMatch = false
        for entry in settingsGroups {
            let matches = entry.itemIDs.contains { matchedIDs.contains($0) }
            (entry.view as? SettingsGroupView)?.highlighted = matches
            if matches {
                searchDocument.addSubview(entry.view)
                anyMatch = true
            }
        }
        settingsNoResultsLabel?.isHidden = anyMatch
        settingsNoResultsLabel?.stringValue =
            "No settings match “\(trimmed)”."
        settingsContentHeading?.stringValue = "Search Results"
        settingsScrollView?.documentView = searchDocument
        layoutSettingsWindow()
        settingsScrollView?.contentView.scroll(to: .zero)
        if let scroll = settingsScrollView {
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    private func clearSettingsSearch() {
        if settingsSearchField?.stringValue.isEmpty == false {
            settingsSearchField?.stringValue = ""
        }
        for entry in settingsGroups {
            (entry.view as? SettingsGroupView)?.highlighted = false
            if let document = settingsSectionDocuments[entry.section] {
                document.addSubview(entry.view)
            }
        }
        settingsNoResultsLabel?.isHidden = true
        selectSettingsSection(settingsSelectedSection)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard obj.object as? NSSearchField === settingsSearchField else { return }
        applySettingsSearch(query: settingsSearchField?.stringValue ?? "")
    }

    // MARK: Sidebar table
    func numberOfRows(in tableView: NSTableView) -> Int {
        SettingsSection.allCases.count
    }

    func tableView(_ tableView: NSTableView,
                   viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let section = SettingsSection.allCases[row]
        let identifier = NSUserInterfaceItemIdentifier("SettingsSectionCell")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: identifier,
                                           owner: nil) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 180, height: 34))
            cell.identifier = identifier
            let imageView = NSImageView(frame: NSRect(x: 6, y: 7, width: 20, height: 20))
            cell.addSubview(imageView)
            cell.imageView = imageView
            let textField = NSTextField(labelWithString: "")
            textField.frame = NSRect(x: 34, y: 8, width: 140, height: 18)
            textField.font = .systemFont(ofSize: 13)
            textField.autoresizingMask = [.width]
            cell.addSubview(textField)
            cell.textField = textField
        }
        cell.imageView?.image = NSImage(systemSymbolName: section.symbolName,
                                        accessibilityDescription: section.title)
        cell.textField?.stringValue = section.title
        cell.setAccessibilityLabel(section.title)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !settingsSuppressSidebarSelection,
              let table = settingsSidebarTable,
              SettingsSection.allCases.indices.contains(table.selectedRow)
        else { return }
        // Picking a section leaves search behind.
        if settingsSearchField?.stringValue.isEmpty == false {
            settingsSearchField?.stringValue = ""
            for entry in settingsGroups {
                (entry.view as? SettingsGroupView)?.highlighted = false
                if let document = settingsSectionDocuments[entry.section] {
                    document.addSubview(entry.view)
                }
            }
            settingsNoResultsLabel?.isHidden = true
        }
        selectSettingsSection(SettingsSection.allCases[table.selectedRow])
    }

    private func stylePreview() {
        let theme = currentTheme
        previewBG?.layer?.backgroundColor = theme.background.cgColor
        previewTitle?.textColor = theme.primaryText
        previewTime?.textColor = theme.primaryText
        previewStatus?.textColor = theme.secondaryText
        previewTrack?.layer?.backgroundColor = theme.track.cgColor
        previewFill?.layer?.backgroundColor = theme.accent.cgColor
        for (pill, lab) in previewPills {
            pill.layer?.backgroundColor = theme.buttonBackground.cgColor
            lab.textColor = theme.buttonText
        }
        previewPillBG?.layer?.backgroundColor = theme.background.cgColor
        previewPillLabel?.textColor = theme.primaryText
        // Accent ring on whichever form sessions start in.
        let ring = NSColor.controlAccentColor.cgColor
        let plain = NSColor.separatorColor.cgColor
        previewPillBG?.layer?.borderWidth = miniTimerForm == .pill ? 2 : 1
        previewPillBG?.layer?.borderColor = miniTimerForm == .pill ? ring : plain
        previewBG?.layer?.borderWidth = miniTimerForm == .full ? 2 : 1
        previewBG?.layer?.borderColor = miniTimerForm == .full ? ring : plain
        previewFormCaption?.stringValue =
            "Sessions start as the \(miniTimerForm.title.lowercased()) — \(theme.name) theme, \(miniTimerSize.title.lowercased()) size."
        layoutSettingsPreview(previewWidth: 304)
    }

    /// Sync every control in the settings window with the live values.
    /// Called when the window opens and after any change (menu toggles
    /// included, via buildMenu), so the two never disagree.
    private func refreshSettingsControls() {
        guard settingsWindow != nil else { return }
        if #available(macOS 13.0, *) {
            genLaunchLoginBox?.state = SMAppService.mainApp.status == .enabled ? .on : .off
            genLaunchLoginBox?.isEnabled = true
        } else {
            genLaunchLoginBox?.isEnabled = false
        }
        genActivateAtLaunchBox?.state = activateAtLaunch ? .on : .off
        genLeftClickBox?.state = activateOnLeftClick ? .on : .off
        genShowPanelBox?.state = showPanelOnStart ? .on : .off
        genIdleScreenBox?.state = idleKeepScreenAwake ? .on : .off
        miniTimerFormPopup?.selectItem(
            at: MiniTimerForm.allCases.firstIndex(of: miniTimerForm) ?? 0)
        startModePopup?.selectItem(
            at: startModeAtLogin.flatMap {
                StayAwakeMode.allCases.firstIndex(of: $0).map { $0 + 1 }
            } ?? 0)
        menuBarCountdownBox?.state = menuBarCountdown ? .on : .off
        miniTimerSizeControl?.selectedSegment =
            MiniTimerSize.allCases.firstIndex(of: miniTimerSize) ?? 1
        breakGracePopup?.selectItem(
            at: breakGraceChoices.firstIndex(of: breakGraceMinutes) ?? 1)
        nudgeRepeatBox?.state = nudgeRepeatChime ? .on : .off
        for (index, modePopup) in modeDefaultPopups.enumerated() {
            let mode = StayAwakeMode.allCases[index]
            let idx = mode.durations.firstIndex(of: defaultMinutes(for: mode)) ?? 0
            modePopup.selectItem(at: idx)
        }
        if let popup = advDurationPopup {
            let idx = durationChoices.firstIndex(where: { $0.1 == defaultMinutes }) ?? 0
            popup.selectItem(at: idx)
        }
        advDisplaySleepBox?.state = allowDisplaySleep ? .on : .off
        advPauseLockBox?.state = pauseOnLock ? .on : .off
        advOffBatteryBox?.state = offOnBattery ? .on : .off
        advLowBatteryBox?.state = lowBatteryGuard ? .on : .off
        lowBatterySlider?.doubleValue = Double(lowBatteryThreshold)
        lowBatteryValueLabel?.stringValue = "\(lowBatteryThreshold)%"
        // Desktop-first: with no battery the battery controls sit
        // disabled/dormant and the caption says why.
        let batteryLive = batteryControlsVisible(hasBattery: hasBattery)
        advOffBatteryBox?.isEnabled = batteryLive
        advLowBatteryBox?.isEnabled = batteryLive
        lowBatterySlider?.isEnabled = batteryLive
        lowBatteryValueLabel?.textColor = batteryLive
            ? .labelColor : .secondaryLabelColor
        batteryCaptionLabel?.stringValue = batteryLive
            ? "The session ends automatically at the threshold while discharging, so an unattended laptop never drains itself flat."
            : "No battery detected — the battery options above are dormant on this desktop. They go live on a Mac with a battery."
        advChimeBox?.state = chimeOnEnd ? .on : .off
        notifyBox?.state = sessionEndNotifications ? .on : .off
        if !sessionEndNotifications,
           notifyCaptionLabel?.stringValue.hasPrefix("Notifications are on") == true {
            notifyCaptionLabel?.stringValue =
                "Posts a macOS notification when a timed session expires and when the Break nudge fires. Independent of the chime."
        }
        autoUpdateBox?.state = autoUpdateChecks ? .on : .off
        updatesStatusLabel?.stringValue = updateStatusText
        appDimIconBox?.state = dimIconWhenOff ? .on : .off
        for (i, b) in swatchButtons.enumerated() {
            b.state = themes[i].name == themeName ? .on : .off
            b.setAccessibilityValue(themes[i].name == themeName ? "Selected" : "")
        }
        stylePreview()
        if recordingMonitor == nil { refreshShortcutButtonTitle() }
    }

    private func refreshShortcutButtonTitle() {
        shortcutButton?.title = shortcutDisplayString() ?? "Record Shortcut"
    }

    // MARK: Settings control handlers
    @objc private func genActivateAtLaunchToggled(_ sender: NSButton) {
        activateAtLaunch = sender.state == .on
    }
    @objc private func genLeftClickToggled(_ sender: NSButton) {
        activateOnLeftClick = sender.state == .on
    }
    @objc private func genShowPanelToggled(_ sender: NSButton) {
        showPanelOnStart = sender.state == .on
    }
    @objc private func miniTimerFormPopupChanged() {
        guard let popup = miniTimerFormPopup else { return }
        let idx = popup.indexOfSelectedItem
        guard MiniTimerForm.allCases.indices.contains(idx) else { return }
        // didSet persists, updates the form state, and applies
        // live to a visible panel.
        miniTimerForm = MiniTimerForm.allCases[idx]
        stylePreview()
    }
    @objc private func genIdleScreenToggled(_ sender: NSButton) {
        idleKeepScreenAwake = sender.state == .on
        if isActive && currentMode == .idle {
            releaseAssertions()
            if !createAssertions() { sleepAssertionFailed() }
        }
        buildMenu()
        updateUI()
    }
    @objc private func modeDefaultPopupChanged(_ sender: NSPopUpButton) {
        let modes = StayAwakeMode.allCases
        guard modes.indices.contains(sender.tag) else { return }
        let mode = modes[sender.tag]
        let idx = sender.indexOfSelectedItem
        guard mode.durations.indices.contains(idx) else { return }
        switch mode {
        case .serious: seriousDefaultMinutes = mode.durations[idx]
        case .idle: idleDefaultMinutes = mode.durations[idx]
        case .breakMode: breakDefaultMinutes = mode.durations[idx]
        }
        buildMenu() // re-accent the default pills
    }
    @objc private func appDimIconToggled(_ sender: NSButton) {
        dimIconWhenOff = sender.state == .on
        updateUI()
    }
    @objc private func advDisplaySleepToggled(_ sender: NSButton) {
        allowDisplaySleep = sender.state == .on
        if isActive {
            releaseAssertions()
            if !createAssertions() { sleepAssertionFailed() }
        }
        buildMenu()
    }
    @objc private func advPauseLockToggled(_ sender: NSButton) {
        pauseOnLock = sender.state == .on
    }
    @objc private func advOffBatteryToggled(_ sender: NSButton) {
        offOnBattery = sender.state == .on
        buildMenu()
    }
    @objc private func advLowBatteryToggled(_ sender: NSButton) {
        lowBatteryGuard = sender.state == .on
        buildMenu()
    }
    @objc private func advChimeToggled(_ sender: NSButton) {
        chimeOnEnd = sender.state == .on
    }
    @objc private func durationPopupChanged() {
        guard let popup = advDurationPopup else { return }
        let idx = popup.indexOfSelectedItem
        if durationChoices.indices.contains(idx) {
            defaultMinutes = durationChoices[idx].1
        }
    }
    @objc private func swatchClicked(_ sender: NSButton) {
        guard themes.indices.contains(sender.tag) else { return }
        themeName = themes[sender.tag].name
        applyTheme()
        refreshSettingsControls()
        buildMenu()
    }

    // MARK: Quick-win + reset handlers (v2.7)
    @objc private func startModePopupChanged() {
        guard let popup = startModePopup else { return }
        let idx = popup.indexOfSelectedItem
        guard idx >= 0 else { return }
        startModeAtLogin = idx == 0 ? nil
            : StayAwakeMode.allCases[idx - 1]
    }
    @objc private func menuBarCountdownToggled(_ sender: NSButton) {
        menuBarCountdown = sender.state == .on
        updateUI()
    }
    @objc private func miniTimerSizeChanged() {
        guard let control = miniTimerSizeControl,
              MiniTimerSize.allCases.indices.contains(control.selectedSegment)
        else { return }
        // didSet persists, rescales a visible panel in place,
        // and restyles the Settings preview.
        miniTimerSize = MiniTimerSize.allCases[control.selectedSegment]
    }
    @objc private func breakGracePopupChanged() {
        guard let popup = breakGracePopup,
              breakGraceChoices.indices.contains(popup.indexOfSelectedItem)
        else { return }
        breakGraceMinutes = breakGraceChoices[popup.indexOfSelectedItem]
    }
    @objc private func nudgeRepeatToggled(_ sender: NSButton) {
        nudgeRepeatChime = sender.state == .on
    }
    @objc private func lowBatteryThresholdChanged() {
        guard let slider = lowBatterySlider else { return }
        let resolved = resolvedLowBatteryThreshold(
            stored: Int(slider.doubleValue.rounded()))
        guard resolved != lowBatteryThreshold else {
            lowBatteryValueLabel?.stringValue = "\(lowBatteryThreshold)%"
            return
        }
        lowBatteryThreshold = resolved
        lowBatteryValueLabel?.stringValue = "\(lowBatteryThreshold)%"
        buildMenu() // menu guard item title carries the threshold
    }
    @objc private func autoUpdateToggled(_ sender: NSButton) {
        autoUpdateChecks = sender.state == .on
    }
    @objc private func notifyToggled(_ sender: NSButton) {
        let enabling = sender.state == .on
        sessionEndNotifications = enabling
        guard enabling else {
            notifyCaptionLabel?.stringValue =
                "Posts a macOS notification when a timed session expires and when the Break nudge fires. Independent of the chime."
            return
        }
        // Authorization is requested only when first enabled;
        // denial turns the toggle back off with an explanation
        // instead of silently never notifying.
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.notifyCaptionLabel?.stringValue =
                            "Notifications are on — you'll get one when a timed session expires and when the Break nudge fires."
                    } else {
                        self.sessionEndNotifications = false
                        self.notifyBox?.state = .off
                        self.notifyCaptionLabel?.stringValue =
                            "Notifications are off for StayAwake in System Settings → Notifications, so this stays off. Allow them there, then turn this on again."
                    }
                }
            }
    }

    /// Reset mini-timer position (v2.7 proposal, approved):
    /// clear the saved drag anchor and move a visible panel
    /// back to the default top-right spot at once.
    @objc private func resetPanelPositionClicked() {
        UserDefaults.standard.removeObject(forKey: panelAnchorXDefaultsKey)
        UserDefaults.standard.removeObject(forKey: panelAnchorYDefaultsKey)
        panelAnchor = nil
        if panel != nil, let screen = NSScreen.main {
            panelAnchor = defaultPanelAnchor(visibleFrame: screen.visibleFrame)
            setPanelExpanded(formState.isExpanded)
        }
    }

    /// Restore defaults (v2.7 proposal, approved): confirmation
    /// first, then every preference returns to the factory
    /// values a fresh install starts with.
    @objc private func restoreDefaultsClicked() {
        let alert = NSAlert()
        alert.messageText = "Restore StayAwake defaults?"
        alert.informativeText = "Every preference — theme, hotkey, mini timer form and size, durations, toggles — returns to the factory defaults, launch at login turns off, and the mini timer moves back to the top-right corner. A running session keeps running."
        alert.addButton(withTitle: "Restore Defaults")
        alert.addButton(withTitle: "Cancel")
        guard runModalAlert(alert) == .alertFirstButtonReturn else { return }
        applyFactoryDefaults()
    }

    private func applyFactoryDefaults() {
        let d = settingsFactoryDefaults
        stopRecording()
        allowDisplaySleep = d.allowDisplaySleep
        offOnBattery = d.offOnBattery
        lowBatteryGuard = d.lowBatteryGuard
        activateAtLaunch = d.activateAtLaunch
        activateOnLeftClick = d.activateOnLeftClick
        showPanelOnStart = d.showPanelOnStart
        defaultMinutes = d.defaultMinutes
        dimIconWhenOff = d.dimIconWhenOff
        pauseOnLock = d.pauseOnLock
        chimeOnEnd = d.chimeOnEnd
        hotkeyKeyCode = d.hotkeyKeyCode
        hotkeyModifiers = d.hotkeyModifiers
        idleKeepScreenAwake = d.idleKeepScreenAwake
        seriousDefaultMinutes = d.seriousDefaultMinutes
        idleDefaultMinutes = d.idleDefaultMinutes
        breakDefaultMinutes = d.breakDefaultMinutes
        startModeAtLogin = d.startModeAtLogin
        menuBarCountdown = d.menuBarCountdown
        breakGraceMinutes = d.breakGraceMinutes
        nudgeRepeatChime = d.nudgeRepeatChime
        lowBatteryThreshold = d.lowBatteryThreshold
        autoUpdateChecks = d.autoUpdateChecks
        sessionEndNotifications = d.sessionEndNotifications
        themeName = d.themeName
        miniTimerForm = d.miniTimerForm
        miniTimerSize = d.miniTimerSize
        lastMode = d.lastMode
        if #available(macOS 13.0, *),
           SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
        }
        UserDefaults.standard.removeObject(forKey: "updateSnoozedUntil")
        UserDefaults.standard.removeObject(forKey: "dismissedUpdateVersion")
        registerHotkey()
        resetPanelPositionClicked()
        if isActive {
            releaseAssertions()
            if !createAssertions() { sleepAssertionFailed() }
        }
        applyTheme()
        buildMenu()
        updateUI()
        refreshSettingsControls()
    }

    // MARK: Shortcut recording
    @objc private func recordShortcutClicked() {
        if recordingMonitor != nil {
            stopRecording()
            refreshShortcutButtonTitle()
            return
        }
        shortcutButton?.title = "Type shortcut… (Esc to cancel)"
        recordingMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Esc cancels
                self.stopRecording()
                self.refreshShortcutButtonTitle()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if flags.isEmpty { return nil } // a modifier is required; keep listening
            self.hotkeyKeyCode = Int(event.keyCode)
            self.hotkeyModifiers = Self.carbonModifiers(from: flags)
            self.registerHotkey()
            self.stopRecording()
            self.refreshShortcutButtonTitle()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = recordingMonitor {
            NSEvent.removeMonitor(monitor)
            recordingMonitor = nil
        }
    }

    @objc private func clearShortcutClicked() {
        stopRecording()
        hotkeyKeyCode = -1
        registerHotkey()
        refreshShortcutButtonTitle()
    }
}

// MARK: - Main
let delegate = AppDelegate()
let app = NSApplication.shared
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu bar app, no Dock icon
app.run()
