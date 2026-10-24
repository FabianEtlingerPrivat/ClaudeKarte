import AppKit
import Carbon
import Intents
import KarteCore

/// Beobachtungen für „Nicht stören" (v3, H). Die Regeln stehen rein in KarteCore
/// (`QuietMode`, `PresentationDetector`, `FinishedSuppression`); hier nur das Abfragen von macOS.
@MainActor
enum QuietWatcher {
    // MARK: - macOS-Fokus (nur mit --focus-status)

    /// Fragt einmal nach dem Recht „Fokus-Status". Apple gibt den Status nur Apps mit der Berechtigung
    /// „Communication Notifications"; eine ad hoc signierte App bekommt ihn darum womöglich nie (dann `false`).
    static func requestFocusAuthorization() {
        // @Sendable: die Antwort kommt nicht auf dem Main Thread (sonst prüft Swift 6 die Isolation und bricht ab).
        INFocusStatusCenter.default.requestAuthorization { @Sendable _ in }
    }

    static var isFocusActive: Bool {
        INFocusStatusCenter.default.focusStatus.isFocused ?? false
    }

    // MARK: - Fenster

    /// Fenster auf dem Bildschirm, vorderstes zuerst (Lage ohne besonderes Recht, Namen nur mit „Bildschirmaufnahme").
    static func onScreenWindows() -> [[String: Any]] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
    }

    /// Präsentation im Vollbild in der App vorn (Keynote, PowerPoint, Canva).
    static func isPresenting() -> Bool {
        let front = NSWorkspace.shared.frontmostApplication
        guard let id = front?.bundleIdentifier, PresentationDetector.presentationApps.contains(id) else { return false }
        let windows: [PresentationDetector.Window] = onScreenWindows().compactMap { info in
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict as CFDictionary) else { return nil }
            return PresentationDetector.Window(ownerPID: pid, layer: layer, bounds: bounds)
        }
        // Fensterlage hat den Ursprung oben links am Hauptbildschirm, NSScreen unten links.
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let screens = NSScreen.screens.map { s in
            CGRect(x: s.frame.minX, y: mainHeight - s.frame.maxY, width: s.frame.width, height: s.frame.height)
        }
        return PresentationDetector.isPresenting(frontBundleID: id, frontPID: front?.processIdentifier, windows: windows, screens: screens)
    }

    /// Titel des vordersten normalen Fensters der App `pid` (`nil` ohne Recht „Bildschirmaufnahme").
    static func frontWindowTitle(pid: Int32) -> String? {
        for info in onScreenWindows() {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 else { continue }
            let name = info[kCGWindowName as String] as? String
            return (name?.isEmpty ?? true) ? nil : name
        }
        return nil
    }

    /// TTY des gewählten Tabs im vorderen Terminal-Fenster – nur wenn das Recht „Automation → Terminal"
    /// schon erteilt ist (es wird nie dafür nachgefragt).
    static func frontTerminalTTY() -> String? {
        let target = NSAppleEventDescriptor(bundleIdentifier: JumpTarget.terminalBundleID)
        let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), false)
        guard status == 0 else { return nil }
        var error: NSDictionary?
        let result = NSAppleScript(source: "tell application \"Terminal\" to get tty of selected tab of front window")?
            .executeAndReturnError(&error)
        guard error == nil, let tty = result?.stringValue else { return nil }
        return JumpPlanner.devicePath(tty)
    }
}
