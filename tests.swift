// StayAwake logic tests (v2.7.0).
//
// Built only by run-tests.sh, which CI runs before the app
// build: bash run-tests.sh (it strips the app entry from
// main.swift into a copy, then compiles it with this file).
// The checks cover the pure logic — duration formatting, the
// custom-minutes parser, battery percentage maths, the update
// feed's version compare and the Carbon modifier mapping —
// the parts a compile-only CI could not see break. Any
// failure exits 1 and fails the CI run.
import Foundation
import AppKit

var totalChecks = 0
var failedChecks = 0

func check(_ name: String, _ condition: Bool) {
    totalChecks += 1
    if condition {
        print("PASS: \(name)")
    } else {
        failedChecks += 1
        print("FAIL: \(name)")
    }
}

func checkEqual<T: Equatable>(_ name: String, _ actual: T, _ expected: T) {
    if actual != expected {
        print("  expected: \(expected)")
        print("  actual:   \(actual)")
    }
    check(name, actual == expected)
}

@main
struct StayAwakeTests {
    static func main() {
        // Duration formatting — the mini timer and the menu bar
        // countdown both render through formatDuration.
        checkEqual("format: zero", formatDuration(0), "0:00")
        checkEqual("format: seconds pad", formatDuration(5), "0:05")
        checkEqual("format: under a minute", formatDuration(59), "0:59")
        checkEqual("format: one minute", formatDuration(60), "1:00")
        checkEqual("format: minutes and seconds", formatDuration(599), "9:59")
        checkEqual("format: under an hour", formatDuration(3599), "59:59")
        checkEqual("format: one hour switches shape", formatDuration(3600), "1:00:00")
        checkEqual("format: hours minutes seconds", formatDuration(3661), "1:01:01")
        checkEqual("format: ten hours", formatDuration(36000), "10:00:00")
        checkEqual("format: negative clamps to zero", formatDuration(-30), "0:00")

        // Custom-minutes parsing — only a positive whole number
        // starts a session.
        checkEqual("minutes: plain", parseCustomMinutes("45"), 45)
        checkEqual("minutes: whitespace trimmed", parseCustomMinutes(" 30 "), 30)
        checkEqual("minutes: one", parseCustomMinutes("1"), 1)
        check("minutes: zero rejected", parseCustomMinutes("0") == nil)
        check("minutes: negative rejected", parseCustomMinutes("-5") == nil)
        check("minutes: text rejected", parseCustomMinutes("abc") == nil)
        check("minutes: empty rejected", parseCustomMinutes("") == nil)
        check("minutes: decimal rejected", parseCustomMinutes("12.5") == nil)

        // Battery percentage — the low-battery guard decides on
        // this number, so its edges matter.
        checkEqual("battery: half", batteryPercent(current: 50, max: 100), 50)
        checkEqual("battery: empty", batteryPercent(current: 0, max: 100), 0)
        checkEqual("battery: full", batteryPercent(current: 100, max: 100), 100)
        checkEqual("battery: third rounds down", batteryPercent(current: 1, max: 3), 33)
        checkEqual("battery: two thirds rounds up", batteryPercent(current: 2, max: 3), 67)
        checkEqual("battery: over-full clamps", batteryPercent(current: 150, max: 100), 100)
        check("battery: zero max unusable", batteryPercent(current: 10, max: 0) == nil)
        check("battery: negative current unusable", batteryPercent(current: -1, max: 100) == nil)

        // Update-feed version compare.
        check("version: minor bump is newer", isNewerVersion("2.5.0", than: "2.4"))
        check("version: older is not newer", !isNewerVersion("2.4", than: "2.5.0"))
        check("version: equal is not newer", !isNewerVersion("2.5.0", than: "2.5.0"))
        check("version: missing patch counts as zero", !isNewerVersion("2.5", than: "2.5.0"))
        check("version: two-digit minor compares numerically", isNewerVersion("2.10.0", than: "2.9.9"))
        check("version: major bump is newer", isNewerVersion("3.0", than: "2.99.9"))
        check("version: patch bump is newer", isNewerVersion("2.5.1", than: "2.5.0"))
        check("version: lower patch is not newer", !isNewerVersion("2.5.0", than: "2.5.1"))

        // Carbon modifier mapping — the recorded hotkey and the
        // default (⌃⌥⌘S = 6400) depend on these bit values.
        checkEqual("modifiers: command", AppDelegate.carbonModifiers(from: .command), 256)
        checkEqual("modifiers: shift", AppDelegate.carbonModifiers(from: .shift), 512)
        checkEqual("modifiers: default combo", AppDelegate.carbonModifiers(from: [.control, .option, .command]), 6400)
        checkEqual("modifiers: none", AppDelegate.carbonModifiers(from: []), 0)

        // Three modes (v2.6): durations, defaults, panel and
        // display-sleep behaviour per mode.
        checkEqual("mode: serious durations", StayAwakeMode.serious.durations, [120, 240, 480, 0])
        checkEqual("mode: idle durations", StayAwakeMode.idle.durations, [120, 240, 480, 0])
        checkEqual("mode: break durations", StayAwakeMode.breakMode.durations, [15, 30, 45])
        checkEqual("mode: serious default 4h", StayAwakeMode.serious.factoryDefaultMinutes, 240)
        checkEqual("mode: idle default 8h", StayAwakeMode.idle.factoryDefaultMinutes, 480)
        checkEqual("mode: break default 15m", StayAwakeMode.breakMode.factoryDefaultMinutes, 15)
        check("mode: defaults are offered durations",
              StayAwakeMode.allCases.allSatisfy { $0.durations.contains($0.factoryDefaultMinutes) })
        check("mode: serious shows panel", StayAwakeMode.serious.showsPanelOnStart)
        check("mode: idle is quiet", !StayAwakeMode.idle.showsPanelOnStart)
        check("mode: break shows panel", StayAwakeMode.breakMode.showsPanelOnStart)
        checkEqual("mode: pill label minutes", StayAwakeMode.durationLabel(45), "45m")
        checkEqual("mode: pill label hours", StayAwakeMode.durationLabel(240), "4h")
        checkEqual("mode: pill label indefinite", StayAwakeMode.durationLabel(0), "∞")
        checkEqual("mode: raw values", StayAwakeMode.allCases.map(\.rawValue),
                   ["serious", "idle", "break"])

        // Display sleep per mode, incl. the Idle monitor toggle.
        check("display: serious holds screen",
              !displaySleepAllowed(mode: .serious, allowDisplaySleep: true, idleKeepScreenAwake: false))
        check("display: break holds screen",
              !displaySleepAllowed(mode: .breakMode, allowDisplaySleep: true, idleKeepScreenAwake: false))
        check("display: idle keeps monitor by default",
              !displaySleepAllowed(mode: .idle, allowDisplaySleep: false, idleKeepScreenAwake: true))
        check("display: idle toggle lets screen sleep",
              displaySleepAllowed(mode: .idle, allowDisplaySleep: false, idleKeepScreenAwake: false))
        check("display: idle ignores legacy toggle",
              !displaySleepAllowed(mode: .idle, allowDisplaySleep: true, idleKeepScreenAwake: true))
        check("display: no-mode follows legacy toggle on",
              displaySleepAllowed(mode: nil, allowDisplaySleep: true, idleKeepScreenAwake: true))
        check("display: no-mode follows legacy toggle off",
              !displaySleepAllowed(mode: nil, allowDisplaySleep: false, idleKeepScreenAwake: false))

        // Desktop-first: battery controls hide with no battery.
        check("battery controls: hidden on desktop", !batteryControlsVisible(hasBattery: false))
        check("battery controls: shown on laptop", batteryControlsVisible(hasBattery: true))

        // Break nudge/grace phases.
        checkEqual("break: before deadline running", breakPhase(secondsPastDeadline: -60), .running)
        checkEqual("break: at deadline nudging", breakPhase(secondsPastDeadline: 0), .nudging)
        checkEqual("break: inside grace nudging",
                   breakPhase(secondsPastDeadline: breakGraceSeconds - 1), .nudging)
        checkEqual("break: grace expired", breakPhase(secondsPastDeadline: breakGraceSeconds), .expired)
        checkEqual("break: long past expired", breakPhase(secondsPastDeadline: 3600), .expired)

        // Resolved minutes: explicit wins, defaults fill gaps,
        // indefinite honoured except for Break.
        checkEqual("resolve: explicit wins",
                   resolvedMinutes(mode: .serious, requested: 90, modeDefault: 240), 90)
        checkEqual("resolve: missing uses default",
                   resolvedMinutes(mode: .idle, requested: nil, modeDefault: 480), 480)
        checkEqual("resolve: serious indefinite",
                   resolvedMinutes(mode: .serious, requested: 0, modeDefault: 240), 0)
        checkEqual("resolve: break indefinite falls back",
                   resolvedMinutes(mode: .breakMode, requested: 0, modeDefault: 15), 15)
        checkEqual("resolve: break missing uses default",
                   resolvedMinutes(mode: .breakMode, requested: nil, modeDefault: 30), 30)

        // URL parsing: mode form + legacy backward compatibility.
        let modeURL = parseStayAwakeURL(URL(string: "stayawake://activate?mode=serious&minutes=240")!)
        checkEqual("url: mode action", modeURL.action, "activate")
        checkEqual("url: mode parsed", modeURL.mode, .serious)
        checkEqual("url: mode minutes", modeURL.minutes, 240)
        let breakURL = parseStayAwakeURL(URL(string: "stayawake://activate?mode=break")!)
        checkEqual("url: break mode", breakURL.mode, .breakMode)
        check("url: break no minutes", breakURL.minutes == nil)
        let idleURL = parseStayAwakeURL(URL(string: "stayawake://toggle?mode=IDLE")!)
        checkEqual("url: mode case-insensitive", idleURL.mode, .idle)
        let legacyURL = parseStayAwakeURL(URL(string: "stayawake://activate?minutes=30")!)
        check("url: legacy has no mode", legacyURL.mode == nil)
        checkEqual("url: legacy minutes", legacyURL.minutes, 30)
        let badURL = parseStayAwakeURL(URL(string: "stayawake://activate?mode=party&minutes=10")!)
        check("url: unknown mode ignored", badURL.mode == nil)
        checkEqual("url: unknown mode keeps minutes", badURL.minutes, 10)
        let stopURL = parseStayAwakeURL(URL(string: "stayawake://deactivate")!)
        checkEqual("url: deactivate action", stopURL.action, "deactivate")

        // Application menu bar (v2.6, Variation A): structure,
        // activation state machine, Modes menu state.
        checkEqual("app menu: top-level menus", appMenuTitles,
                   ["StayAwake", "Edit", "Modes", "View", "Window", "Help"])
        check("app menu: no File menu", !appMenuTitles.contains("File"))
        checkEqual("themes: six in menu order", panelThemeNames,
                   ["Midnight Teal", "Graphite", "Daylight",
                    "Amber Dusk", "Frosted Glass", "High Contrast"])
        check("themes: names unique", Set(panelThemeNames).count == panelThemeNames.count)
        checkEqual("themes: Midnight Teal is the default", panelThemeNames.first, "Midnight Teal")

        // Activation: accessory unless a real window is open or a
        // modal alert is up. The pill/card never counts.
        check("activation: idle is accessory",
              !isRegularActivation(realWindowCount: 0, modalCount: 0))
        check("activation: Settings open is regular",
              isRegularActivation(realWindowCount: 1, modalCount: 0))
        check("activation: Settings + About is regular",
              isRegularActivation(realWindowCount: 2, modalCount: 0))
        check("activation: modal alert is regular",
              isRegularActivation(realWindowCount: 0, modalCount: 1))
        check("activation: alert over Settings stays regular",
              isRegularActivation(realWindowCount: 1, modalCount: 1))
        check("activation: last window closed drops back",
              !isRegularActivation(realWindowCount: 0, modalCount: 0))

        // Modes menu state derivation.
        let offState = modesMenuState(hasSession: false, isActive: false,
                                      isIndefinite: false, breakNudging: false,
                                      currentMode: nil, idleKeepScreenAwake: true)
        check("modes menu: off checks nothing", offState.checkedMode == nil)
        check("modes menu: off disables Add 15", !offState.add15Enabled)
        check("modes menu: off disables Stop", !offState.stopEnabled)
        check("modes menu: idle toggle reflects on", offState.idleKeepMonitorAwake)
        let seriousState = modesMenuState(hasSession: true, isActive: true,
                                          isIndefinite: false, breakNudging: false,
                                          currentMode: .serious, idleKeepScreenAwake: false)
        checkEqual("modes menu: serious checked", seriousState.checkedMode, .serious)
        check("modes menu: timed session enables Add 15", seriousState.add15Enabled)
        check("modes menu: running session enables Stop", seriousState.stopEnabled)
        check("modes menu: idle toggle reflects off", !seriousState.idleKeepMonitorAwake)
        let indefiniteState = modesMenuState(hasSession: true, isActive: true,
                                             isIndefinite: true, breakNudging: false,
                                             currentMode: .idle, idleKeepScreenAwake: true)
        checkEqual("modes menu: idle checked", indefiniteState.checkedMode, .idle)
        check("modes menu: indefinite disables Add 15", !indefiniteState.add15Enabled)
        check("modes menu: indefinite still stops", indefiniteState.stopEnabled)
        let nudgeState = modesMenuState(hasSession: true, isActive: true,
                                        isIndefinite: false, breakNudging: true,
                                        currentMode: .breakMode, idleKeepScreenAwake: true)
        checkEqual("modes menu: break checked while nudging", nudgeState.checkedMode, .breakMode)
        check("modes menu: nudge disables Add 15", !nudgeState.add15Enabled)
        check("modes menu: nudge can let it sleep", nudgeState.stopEnabled)
        let pausedState = modesMenuState(hasSession: true, isActive: false,
                                         isIndefinite: false, breakNudging: false,
                                         currentMode: .serious, idleKeepScreenAwake: true)
        check("modes menu: paused disables Add 15", !pausedState.add15Enabled)
        check("modes menu: paused still stops", pausedState.stopEnabled)
        let noModeState = modesMenuState(hasSession: true, isActive: true,
                                         isIndefinite: false, breakNudging: false,
                                         currentMode: nil, idleKeepScreenAwake: true)
        check("modes menu: no-mode session checks nothing", noModeState.checkedMode == nil)
        check("modes menu: no-mode session can stop", noModeState.stopEnabled)

        // Modes submenu duration titles match the tiles.
        checkEqual("duration title: indefinite", modeDurationTitle(0), "Indefinitely")
        checkEqual("duration title: minutes", modeDurationTitle(15), "15 minutes")
        checkEqual("duration title: one hour", modeDurationTitle(60), "1 hour")
        checkEqual("duration title: hours", modeDurationTitle(240), "4 hours")
        check("duration title: every mode duration titled",
              StayAwakeMode.allCases.allSatisfy { mode in
                  mode.durations.allSatisfy { !modeDurationTitle($0).isEmpty }
              })

        // Mini-timer form switching (v2.6.1): Settings default,
        // click-to-pin, hover preview, nudge override, hide/show.
        checkEqual("form: stored pill", resolvedMiniTimerForm(fromStored: "pill"), .pill)
        checkEqual("form: stored full", resolvedMiniTimerForm(fromStored: "full"), .full)
        checkEqual("form: missing stored value is pill",
                   resolvedMiniTimerForm(fromStored: nil), .pill)
        checkEqual("form: unknown stored value is pill",
                   resolvedMiniTimerForm(fromStored: "orb"), .pill)
        checkEqual("form: defaults key", miniTimerFormDefaultsKey, "miniTimerForm")
        checkEqual("form: titles", MiniTimerForm.allCases.map(\.title),
                   ["Pill", "Full timer"])
        checkEqual("form: raw values round-trip",
                   MiniTimerForm.allCases.map { resolvedMiniTimerForm(fromStored: $0.rawValue) },
                   MiniTimerForm.allCases)

        // Pill default: starts as pill, hover previews, exit
        // collapses, click pins, chevron collapses back.
        var pillForm = MiniTimerFormState()
        checkEqual("form: default is pill", pillForm.defaultForm, .pill)
        check("form: pill default starts collapsed", !pillForm.isExpanded)
        pillForm.sessionStarted()
        check("form: session starts as pill", !pillForm.isExpanded)
        pillForm.mouseEntered(hasSession: true)
        check("form: hover previews card", pillForm.isExpanded)
        pillForm.mouseExited()
        check("form: mouse-exit collapses preview", !pillForm.isExpanded)
        pillForm.mouseEntered(hasSession: false)
        check("form: no hover preview without session", !pillForm.isExpanded)
        pillForm.pillClicked()
        check("form: click switches to full timer", pillForm.isExpanded)
        check("form: click pins open", pillForm.pinnedExpanded)
        pillForm.mouseExited()
        check("form: pinned card survives mouse-exit", pillForm.isExpanded)
        pillForm.mouseEntered(hasSession: true)
        pillForm.collapseClicked()
        check("form: chevron collapses to pill", !pillForm.isExpanded)
        check("form: collapse unpins", !pillForm.pinnedExpanded)
        pillForm.mouseEntered(hasSession: true)
        check("form: hover suppressed right after collapse", !pillForm.isExpanded)
        pillForm.mouseExited()
        pillForm.mouseEntered(hasSession: true)
        check("form: hover preview returns after exit + enter", pillForm.isExpanded)
        pillForm.mouseExited()

        // Hide/Show retain whichever form was current.
        pillForm.pillClicked()
        pillForm.panelHidden()
        check("form: hide retains pinned card", pillForm.isExpanded)
        pillForm.panelShown()
        check("form: show restores pinned card", pillForm.isExpanded)
        pillForm.collapseClicked()
        pillForm.panelHidden()
        pillForm.panelShown()
        check("form: show restores pill", !pillForm.isExpanded)

        // Full-timer default: sessions start expanded; collapsing
        // holds for the session; next session starts full again.
        var fullForm = MiniTimerFormState(defaultForm: .full)
        check("form: full default starts expanded", fullForm.isExpanded)
        fullForm.sessionStarted()
        check("form: session starts as full timer", fullForm.isExpanded)
        fullForm.mouseExited()
        check("form: full default survives mouse-exit", fullForm.isExpanded)
        fullForm.collapseClicked()
        check("form: full default can collapse to pill", !fullForm.isExpanded)
        fullForm.sessionEnded()
        check("form: next session returns to full default", fullForm.isExpanded)

        // Settings change applies to the current form at once.
        var switched = MiniTimerFormState()
        switched.sessionStarted()
        switched.settingsDefaultChanged(to: .full)
        check("form: settings Full expands live", switched.isExpanded)
        checkEqual("form: settings default recorded", switched.defaultForm, .full)
        switched.settingsDefaultChanged(to: .pill)
        check("form: settings Pill collapses live", !switched.isExpanded)
        switched.mouseEntered(hasSession: true)
        check("form: settings collapse suppresses hover", !switched.isExpanded)
        switched.mouseExited()
        switched.mouseEntered(hasSession: true)
        check("form: hover works after settings collapse + exit",
              switched.isExpanded)
        switched.mouseExited()
        switched.sessionStarted()
        check("form: new session uses new pill default", !switched.isExpanded)

        // Break nudge pins the card over either form and hands
        // the previous form back when answered.
        var nudgePill = MiniTimerFormState()
        nudgePill.sessionStarted()
        nudgePill.nudgeStarted()
        check("form: nudge pins card over pill", nudgePill.isExpanded)
        nudgePill.mouseExited()
        check("form: nudge card survives mouse-exit", nudgePill.isExpanded)
        nudgePill.nudgeResolved()
        check("form: +5 returns to pill", !nudgePill.isExpanded)
        nudgePill.mouseEntered(hasSession: true)
        check("form: hover suppressed right after +5", !nudgePill.isExpanded)
        nudgePill.mouseExited()
        nudgePill.mouseEntered(hasSession: true)
        check("form: hover preview after +5 exit + enter", nudgePill.isExpanded)
        var nudgePinned = MiniTimerFormState()
        nudgePinned.sessionStarted()
        nudgePinned.pillClicked()
        nudgePinned.nudgeStarted()
        nudgePinned.nudgeResolved()
        check("form: +5 returns to pinned card", nudgePinned.isExpanded)
        var nudgeFull = MiniTimerFormState(defaultForm: .full)
        nudgeFull.sessionStarted()
        nudgeFull.collapseClicked()
        nudgeFull.nudgeStarted()
        check("form: nudge pins card over collapsed full default",
              nudgeFull.isExpanded)
        nudgeFull.nudgeResolved()
        check("form: +5 returns to collapsed pill", !nudgeFull.isExpanded)

        // Drag + right-click switching (v2.6.2): click-vs-drag
        // threshold, position clamping/anchoring, saved-position
        // parsing, context-menu checkmark + picks.
        check("drag: no movement is a click",
              !isDragMovement(from: NSPoint(x: 10, y: 10),
                              to: NSPoint(x: 10, y: 10)))
        check("drag: movement at threshold is a click",
              !isDragMovement(from: .zero,
                              to: NSPoint(x: panelDragThreshold, y: 0)))
        check("drag: movement past threshold drags",
              isDragMovement(from: .zero,
                             to: NSPoint(x: panelDragThreshold + 1, y: 0)))
        check("drag: diagonal movement counts",
              isDragMovement(from: .zero, to: NSPoint(x: 3, y: 3)))
        check("drag: small diagonal stays a click",
              !isDragMovement(from: .zero, to: NSPoint(x: 2, y: 2)))
        check("drag: custom threshold honoured",
              isDragMovement(from: .zero, to: NSPoint(x: 6, y: 0),
                             threshold: 5)
              && !isDragMovement(from: .zero, to: NSPoint(x: 5, y: 0),
                                 threshold: 5))

        // Saved anchor parsing: missing/non-finite means default.
        checkEqual("position: anchor defaults keys",
                   [panelAnchorXDefaultsKey, panelAnchorYDefaultsKey],
                   ["miniTimerAnchorX", "miniTimerAnchorY"])
        checkEqual("position: stored anchor restored",
                   resolvedPanelAnchor(storedX: 1200, storedY: 800),
                   NSPoint(x: 1200, y: 800))
        check("position: missing anchor is default",
              resolvedPanelAnchor(storedX: nil, storedY: 800) == nil
              && resolvedPanelAnchor(storedX: 1200, storedY: nil) == nil
              && resolvedPanelAnchor(storedX: nil, storedY: nil) == nil)
        check("position: non-finite anchor is default",
              resolvedPanelAnchor(storedX: .nan, storedY: 800) == nil
              && resolvedPanelAnchor(storedX: 1200, storedY: .infinity) == nil)

        // Clamping: inside stays, edges pull back, off-screen
        // (display gone) lands on the nearest visible screen.
        let mainScreen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let sideScreen = NSRect(x: 1440, y: 0, width: 1920, height: 1080)
        let pill = NSSize(width: 232, height: 44)
        let card = NSSize(width: 320, height: 188)
        checkEqual("clamp: on-screen frame unchanged",
                   clampedPanelFrame(NSRect(x: 100, y: 100,
                                            width: pill.width,
                                            height: pill.height),
                                     visibleFrames: [mainScreen]),
                   NSRect(x: 100, y: 100, width: 232, height: 44))
        checkEqual("clamp: past right edge pulls back",
                   clampedPanelFrame(NSRect(x: 1400, y: 800,
                                            width: card.width,
                                            height: card.height),
                                     visibleFrames: [mainScreen]).origin,
                   NSPoint(x: 1440 - 320, y: 900 - 188))
        checkEqual("clamp: past left/bottom pulls back",
                   clampedPanelFrame(NSRect(x: -500, y: -500,
                                            width: pill.width,
                                            height: pill.height),
                                     visibleFrames: [mainScreen]).origin,
                   NSPoint(x: 0, y: 0))
        checkEqual("clamp: frame on second display stays there",
                   clampedPanelFrame(NSRect(x: 3000, y: 900,
                                            width: pill.width,
                                            height: pill.height),
                                     visibleFrames: [mainScreen, sideScreen]).origin,
                   NSPoint(x: 3000, y: 900))
        checkEqual("clamp: second-display edge pulls back there",
                   clampedPanelFrame(NSRect(x: 3200, y: 1050,
                                            width: pill.width,
                                            height: pill.height),
                                     visibleFrames: [mainScreen, sideScreen]).origin,
                   NSPoint(x: 1440 + 1920 - 232, y: 1080 - 44))
        checkEqual("clamp: stranded frame lands on nearest screen",
                   clampedPanelFrame(NSRect(x: 5000, y: 400,
                                            width: pill.width,
                                            height: pill.height),
                                     visibleFrames: [mainScreen, sideScreen]).origin.x,
                   1440 + 1920 - 232)
        checkEqual("clamp: no screens leaves frame alone",
                   clampedPanelFrame(NSRect(x: 10, y: 10,
                                            width: pill.width,
                                            height: pill.height),
                                     visibleFrames: []),
                   NSRect(x: 10, y: 10, width: 232, height: 44))

        // Anchor preservation: pill and card share the top-right
        // corner, so switching forms never jumps corners — even
        // dragged to the left or bottom edge, where the card
        // grows right/up only as far as clamping requires.
        let anchor = NSPoint(x: 1200, y: 800)
        let pillFrame = anchoredPanelFrame(anchor: anchor, size: pill,
                                           visibleFrames: [mainScreen])
        let cardFrame = anchoredPanelFrame(anchor: anchor, size: card,
                                           visibleFrames: [mainScreen])
        checkEqual("anchor: pill top-right is the anchor",
                   NSPoint(x: pillFrame.maxX, y: pillFrame.maxY), anchor)
        checkEqual("anchor: card top-right is the anchor",
                   NSPoint(x: cardFrame.maxX, y: cardFrame.maxY), anchor)
        let leftCard = anchoredPanelFrame(
            anchor: NSPoint(x: 232, y: 800), size: card,
            visibleFrames: [mainScreen])
        checkEqual("anchor: card at left edge clamps on screen",
                   leftCard.origin.x, 0)
        checkEqual("anchor: left-edge card keeps its top",
                   leftCard.maxY, 800)
        let bottomPill = anchoredPanelFrame(
            anchor: NSPoint(x: 1200, y: 44), size: pill,
            visibleFrames: [mainScreen])
        checkEqual("anchor: pill at bottom edge stays put",
                   NSPoint(x: bottomPill.maxX, y: bottomPill.maxY),
                   NSPoint(x: 1200, y: 44))

        // Context menu: checkmark follows the form on screen;
        // picks pin/collapse like click/chevron; the nudge
        // refuses a Pill pick.
        checkEqual("menu: pill form checkmarked",
                   contextMenuCheckedForm(isExpanded: false), .pill)
        checkEqual("menu: card form checkmarked as Mini Timer",
                   contextMenuCheckedForm(isExpanded: true), .full)
        var menuForm = MiniTimerFormState()
        menuForm.sessionStarted()
        menuForm.contextMenuPicked(.full)
        check("menu: picking Mini Timer pins the card",
              menuForm.isExpanded && menuForm.pinnedExpanded)
        menuForm.mouseExited()
        check("menu: picked card survives mouse-exit",
              menuForm.isExpanded)
        menuForm.contextMenuPicked(.pill)
        check("menu: picking Pill collapses", !menuForm.isExpanded)
        menuForm.mouseEntered(hasSession: true)
        check("menu: picking Pill suppresses hover like chevron",
              !menuForm.isExpanded)
        var menuNudge = MiniTimerFormState()
        menuNudge.sessionStarted()
        menuNudge.nudgeStarted()
        menuNudge.contextMenuPicked(.pill)
        check("menu: nudge refuses Pill pick", menuNudge.isExpanded)
        menuNudge.nudgeResolved()
        check("menu: nudge answer returns to pill",
              !menuNudge.isExpanded)

        // Settings sidebar catalog (v2.7): every setting from
        // the old five tabs is still present, ids are unique,
        // and the seven quick wins are in the inventory.
        let catalogIDs = settingsCatalog.map(\.id)
        checkEqual("settings: catalog ids unique",
                   Set(catalogIDs).count, catalogIDs.count)
        let oldTabSettings = [
            "miniTimerForm", "launchAtLogin", "activateAtLaunch",
            "activateOnLeftClick", "showPanelOnStart",
            "idleKeepScreenAwake", "theme", "dimIconWhenOff",
            "hotkey", "urlScheme", "defaultDuration",
            "seriousDefault", "idleDefault", "breakDefault",
            "allowDisplaySleep", "pauseOnLock", "offOnBattery",
            "lowBatteryGuard", "chimeOnEnd", "updates",
        ]
        check("settings: old five-tab inventory complete",
              oldTabSettings.allSatisfy { catalogIDs.contains($0) })
        let quickWins = [
            "startModeAtLogin", "menuBarCountdown", "breakGrace",
            "nudgeRepeat", "lowBatteryThreshold", "autoUpdateChecks",
            "sessionEndNotifications", "miniTimerSize",
            "resetPanelPosition", "restoreDefaults",
        ]
        check("settings: quick wins + proposals in catalog",
              quickWins.allSatisfy { catalogIDs.contains($0) })
        checkEqual("settings: sections in sidebar order",
                   SettingsSection.allCases.map(\.title),
                   ["General", "Appearance", "Shortcuts", "Advanced", "Updates"])
        check("settings: every section has settings",
              SettingsSection.allCases.allSatisfy { section in
                  settingsCatalog.contains { $0.section == section }
              })

        // Search: "battery" surfaces the battery settings,
        // multi-word queries narrow, empty matches everything,
        // nonsense matches nothing.
        let batteryHits = settingsSearchResults(query: "battery").map(\.id)
        check("search: battery finds guard + threshold + unplug",
              batteryHits.contains("lowBatteryGuard")
                  && batteryHits.contains("lowBatteryThreshold")
                  && batteryHits.contains("offOnBattery"))
        checkEqual("search: battery only in Advanced",
                   settingsSectionsMatching(query: "battery"), [.advanced])
        checkEqual("search: empty query matches all",
                   settingsSearchResults(query: "").count, settingsCatalog.count)
        checkEqual("search: whitespace query matches all",
                   settingsSearchResults(query: "  ").count, settingsCatalog.count)
        check("search: multi-word narrows",
              settingsSearchResults(query: "break grace").map(\.id) == ["breakGrace"])
        check("search: case-insensitive",
              settingsSearchResults(query: "BATTERY").count == batteryHits.count)
        check("search: nonsense matches nothing",
              settingsSearchResults(query: "zzzzqq").isEmpty)
        check("search: section title matches",
              settingsSectionsMatching(query: "appearance") == [.appearance])

        // Restore defaults value set = fresh-install behaviour.
        let factory = settingsFactoryDefaults
        check("defaults: form pill, size medium, theme Midnight Teal",
              factory.miniTimerForm == .pill
                  && factory.miniTimerSize == .medium
                  && factory.themeName == "Midnight Teal")
        check("defaults: hotkey is ⌃⌥⌘S",
              factory.hotkeyKeyCode == 1 && factory.hotkeyModifiers == 6400)
        check("defaults: durations indefinite + mode factories",
              factory.defaultMinutes == 0
                  && factory.seriousDefaultMinutes == 240
                  && factory.idleDefaultMinutes == 480
                  && factory.breakDefaultMinutes == 15)
        check("defaults: quick wins preserve prior behaviour",
              factory.startModeAtLogin == nil
                  && factory.menuBarCountdown
                  && factory.breakGraceMinutes == 2
                  && !factory.nudgeRepeatChime
                  && factory.lowBatteryThreshold == 20
                  && factory.autoUpdateChecks
                  && !factory.sessionEndNotifications)
        check("defaults: toggles match fresh install",
              !factory.allowDisplaySleep && !factory.offOnBattery
                  && factory.lowBatteryGuard && !factory.activateAtLaunch
                  && !factory.activateOnLeftClick && factory.showPanelOnStart
                  && factory.dimIconWhenOff && !factory.pauseOnLock
                  && factory.chimeOnEnd && factory.idleKeepScreenAwake)

        // Reset position: cleared anchor resolves to nil and
        // the default anchor is the top-right inset corner.
        check("reset: cleared anchor resolves nil",
              resolvedPanelAnchor(storedX: nil, storedY: nil) == nil)
        checkEqual("reset: default anchor top-right inset",
                   defaultPanelAnchor(visibleFrame: NSRect(x: 0, y: 0, width: 1440, height: 900)),
                   NSPoint(x: 1424, y: 884))

        // Quick-win resolutions.
        checkEqual("size: stored small", resolvedMiniTimerSize(fromStored: "small"), .small)
        checkEqual("size: missing is medium", resolvedMiniTimerSize(fromStored: nil), .medium)
        checkEqual("size: junk is medium", resolvedMiniTimerSize(fromStored: "huge"), .medium)
        checkEqual("size: medium pill is original",
                   MiniTimerSize.medium.pillSize, NSSize(width: 232, height: 44))
        checkEqual("size: medium card is original",
                   MiniTimerSize.medium.cardSize, NSSize(width: 320, height: 188))
        check("size: small < medium < large",
              MiniTimerSize.small.cardSize.width < MiniTimerSize.medium.cardSize.width
                  && MiniTimerSize.medium.cardSize.width < MiniTimerSize.large.cardSize.width)
        checkEqual("login mode: stored idle",
                   resolvedStartModeAtLogin(fromStored: "idle"), .idle)
        check("login mode: empty is none",
              resolvedStartModeAtLogin(fromStored: "") == nil)
        check("login mode: junk is none",
              resolvedStartModeAtLogin(fromStored: "party") == nil)
        checkEqual("launch: mode supersedes plain activate",
                   launchSessionDecision(startMode: .serious, activateAtLaunch: true),
                   LaunchSessionDecision(mode: .serious, plainActivate: false))
        checkEqual("launch: no mode keeps plain activate",
                   launchSessionDecision(startMode: nil, activateAtLaunch: true),
                   LaunchSessionDecision(mode: nil, plainActivate: true))
        checkEqual("launch: nothing set starts nothing",
                   launchSessionDecision(startMode: nil, activateAtLaunch: false),
                   LaunchSessionDecision(mode: nil, plainActivate: false))
        checkEqual("countdown: on with glyph",
                   menuBarCountdownTitle(showCountdown: true, hasImage: true,
                                         countdownText: "24:59"), "24:59")
        checkEqual("countdown: off is glyph only",
                   menuBarCountdownTitle(showCountdown: false, hasImage: true,
                                         countdownText: "24:59"), "")
        checkEqual("countdown: off without glyph keeps coffee",
                   menuBarCountdownTitle(showCountdown: false, hasImage: false,
                                         countdownText: "24:59"), "☕")
        checkEqual("grace: stored 5", resolvedBreakGraceMinutes(stored: 5), 5)
        checkEqual("grace: missing is 2", resolvedBreakGraceMinutes(stored: nil), 2)
        checkEqual("grace: invalid is 2", resolvedBreakGraceMinutes(stored: 3), 2)
        check("nudge repeat: fires at 30s when on",
              shouldRepeatNudgeChime(enabled: true, secondsSinceLastChime: 30))
        check("nudge repeat: quiet before 30s",
              !shouldRepeatNudgeChime(enabled: true, secondsSinceLastChime: 29))
        check("nudge repeat: off never fires",
              !shouldRepeatNudgeChime(enabled: false, secondsSinceLastChime: 600))
        checkEqual("threshold: missing is 20",
                   resolvedLowBatteryThreshold(stored: nil), 20)
        checkEqual("threshold: clamps low",
                   resolvedLowBatteryThreshold(stored: 5), 10)
        checkEqual("threshold: clamps high",
                   resolvedLowBatteryThreshold(stored: 90), 50)
        checkEqual("threshold: stored kept",
                   resolvedLowBatteryThreshold(stored: 35), 35)

        print("—")
        if failedChecks == 0 {
            print("ALL \(totalChecks) CHECKS PASSED")
        } else {
            print("\(failedChecks) of \(totalChecks) CHECKS FAILED")
        }
        exit(failedChecks == 0 ? 0 : 1)
    }
}
