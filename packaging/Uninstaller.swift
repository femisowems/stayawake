// StayAwake Uninstaller — confirmation first, never deletes on launch.
// Quits StayAwake, removes the app, and (unless "Keep my settings" is
// checked) its preferences and caches. Reports the outcome honestly.
// Developed by StarterDev. Ad-hoc signed, not notarized, like the app.
import AppKit

final class UninstallerDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var keepSettings: NSButton!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let deep = NSColor(calibratedRed: 0.016, green: 0.129, blue: 0.165, alpha: 1)
        let accent = NSColor(calibratedRed: 0.078, green: 0.722, blue: 0.651, alpha: 1)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 470, height: 350),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "StayAwake Uninstaller"
        window.center()
        window.isReleasedWhenClosed = false
        let content = NSView(frame: window.contentRect(forFrameRect: window.frame))
        content.wantsLayer = true
        content.layer?.backgroundColor = deep.cgColor
        window.contentView = content

        func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight,
                   color: NSColor, height: CGFloat = 24) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.frame = NSRect(x: 36, y: y, width: 398, height: height)
            field.font = .systemFont(ofSize: size, weight: weight)
            field.textColor = color
            field.alignment = .center
            content.addSubview(field)
            return field
        }

        label("☕", y: 292, size: 34, weight: .regular, color: .white, height: 42)
        label("Uninstall StayAwake?", y: 258, size: 21, weight: .bold, color: .white, height: 30)
        label("This quits StayAwake and removes StayAwake.app from Applications. "
              + "Nothing happens until you confirm below.",
              y: 196, size: 13, weight: .regular,
              color: NSColor(calibratedWhite: 1, alpha: 0.78), height: 56)

        keepSettings = NSButton(checkboxWithTitle: "Keep my settings and preferences",
                                target: nil, action: nil)
        keepSettings.frame = NSRect(x: 110, y: 158, width: 280, height: 24)
        keepSettings.contentTintColor = accent
        if let cell = keepSettings.cell as? NSButtonCell {
            cell.attributedTitle = NSAttributedString(
                string: "Keep my settings and preferences",
                attributes: [.foregroundColor: NSColor.white,
                             .font: NSFont.systemFont(ofSize: 13)])
        }
        content.addSubview(keepSettings)

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.frame = NSRect(x: 96, y: 96, width: 130, height: 36)
        cancel.bezelStyle = .rounded
        cancel.keyEquivalent = "\u{1b}"
        content.addSubview(cancel)

        let uninstall = NSButton(title: "Uninstall", target: self, action: #selector(uninstall))
        uninstall.frame = NSRect(x: 244, y: 96, width: 130, height: 36)
        uninstall.bezelStyle = .rounded
        uninstall.contentTintColor = accent
        content.addSubview(uninstall)

        label("Developed by StarterDev", y: 52, size: 12, weight: .semibold,
              color: accent, height: 20)
        label("Ad-hoc signed, not notarized — same as StayAwake itself.",
              y: 28, size: 11, weight: .regular,
              color: NSColor(calibratedWhite: 1, alpha: 0.55), height: 18)

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc func cancel() { NSApp.terminate(nil) }

    @objc func uninstall() {
        let fm = FileManager.default
        var removed: [String] = []
        var failures: [String] = []

        // Quit StayAwake first so nothing is holding files open.
        for app in NSRunningApplication.runningApplications(
            withBundleIdentifier: "io.starterdev.stayawake") {
            app.terminate()
        }
        Thread.sleep(forTimeInterval: 0.8)

        // Best effort: drop the login item if one was registered.
        let script = "tell application \"System Events\" to delete login item \"StayAwake\""
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)

        let home = fm.homeDirectoryForCurrentUser
        var targets: [(String, URL)] = [
            ("StayAwake.app", URL(fileURLWithPath: "/Applications/StayAwake.app")),
            ("StayAwake.app", home.appendingPathComponent("Applications/StayAwake.app")),
        ]
        if keepSettings.state != .on {
            targets += [
                ("preferences", home.appendingPathComponent(
                    "Library/Preferences/io.starterdev.stayawake.plist")),
                ("caches", home.appendingPathComponent(
                    "Library/Caches/io.starterdev.stayawake")),
                ("saved state", home.appendingPathComponent(
                    "Library/Saved Application State/io.starterdev.stayawake.savedState")),
            ]
        }
        for (name, url) in targets where fm.fileExists(atPath: url.path) {
            do {
                try fm.removeItem(at: url)
                if !removed.contains(name) { removed.append(name) }
            } catch {
                failures.append("\(url.path): \(error.localizedDescription)")
            }
        }

        let alert = NSAlert()
        if failures.isEmpty && !removed.isEmpty {
            alert.messageText = "StayAwake uninstalled"
            alert.informativeText = "Removed: \(removed.joined(separator: ", "))."
                + (keepSettings.state == .on
                   ? " Your settings were kept, so reinstalling picks up where you left off."
                   : " Settings and caches were removed too.")
        } else if removed.isEmpty && failures.isEmpty {
            alert.messageText = "Nothing to uninstall"
            alert.informativeText = "StayAwake.app wasn't found in Applications"
                + (keepSettings.state == .on ? "." : ", and no settings files were found either.")
        } else {
            alert.messageText = "Partly uninstalled"
            alert.informativeText = "Removed: \(removed.isEmpty ? "nothing" : removed.joined(separator: ", "))."
                + "\n\nCouldn't remove:\n" + failures.joined(separator: "\n")
                + "\n\nYou can drag StayAwake.app from Applications to the Trash yourself."
        }
        alert.addButton(withTitle: "Done")
        alert.runModal()
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = UninstallerDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
