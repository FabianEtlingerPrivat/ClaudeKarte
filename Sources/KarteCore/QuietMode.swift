import CoreGraphics
import Foundation

/// „Nicht stören" (v3, H): Fragen, Freigaben und Fertig-Karten klappen nicht auf. Der Hawara wird
/// trotzdem orange mit Zahl; ein Klick im Menü zeigt die Karte. Eine Freigabe wird nie still
/// verschluckt: Fail-open bleibt (nach 580 s fragt Claude Code selbst).
public struct QuietMode: Sendable, Equatable {
    /// Von Hand eingeschaltet bis zu diesem Zeitpunkt; `nil` = aus.
    public var manualUntil: Date?

    public init(manualUntil: Date? = nil) {
        self.manualUntil = manualUntil
    }

    /// Warum gerade Ruhe ist.
    public enum Reason: Sendable, Equatable {
        case manual(until: Date)
        case focus
        case presentation
    }

    /// Ruhe ist an: von Hand (bis `manualUntil`), während eines macOS-Fokus oder einer Präsentation im Vollbild.
    public func reason(now: Date, focusActive: Bool, presenting: Bool) -> Reason? {
        if let until = manualUntil, now < until { return .manual(until: until) }
        if presenting { return .presentation }
        if focusActive { return .focus }
        return nil
    }

    public func isActive(now: Date, focusActive: Bool, presenting: Bool) -> Bool {
        reason(now: now, focusActive: focusActive, presenting: presenting) != nil
    }

    /// „1 Stunde".
    public static func oneHour(from now: Date) -> Date { now.addingTimeInterval(3600) }

    /// „Bis morgen 7:00": der nächste 7-Uhr-Zeitpunkt nach `now` (vor 7 Uhr also noch heute).
    public static func nextMorning(after now: Date, timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: now) ?? now
        if today > now { return today }
        return calendar.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86400)
    }

    /// Text im Menü, z. B. „Nicht stören: an bis 15:30", „… (macOS-Fokus)", „… (Präsentation)".
    public static func menuTitle(_ reason: Reason?, timeZone: TimeZone = .current) -> String {
        switch reason {
        case nil: "Nicht stören: aus"
        case .manual(let until)?: "Nicht stören: an bis \(UsageLimits.clock(until, timeZone: timeZone))"
        case .focus?: "Nicht stören: an (macOS-Fokus)"
        case .presentation?: "Nicht stören: an (Präsentation)"
        }
    }
}

/// Erkennt eine Präsentation im Vollbild (Keynote, PowerPoint, Canva): Die App vorn ist eine
/// Präsentations-App, und eines ihrer Fenster bedeckt einen ganzen Bildschirm. Fensterlage gibt es
/// ohne besonderes Recht (nur Namen bräuchten „Bildschirmaufnahme").
public enum PresentationDetector {
    public struct Window: Sendable, Equatable {
        public var ownerPID: Int32
        /// Ebene; normale App-Fenster haben 0, Präsentationen manchmal mehr.
        public var layer: Int
        public var bounds: CGRect

        public init(ownerPID: Int32, layer: Int, bounds: CGRect) {
            self.ownerPID = ownerPID
            self.layer = layer
            self.bounds = bounds
        }
    }

    public static let presentationApps: Set<String> = [
        "com.apple.iWork.Keynote", "com.microsoft.Powerpoint", "com.canva.CanvaDesktop",
    ]

    public static func isPresenting(frontBundleID: String?, frontPID: Int32?, windows: [Window], screens: [CGRect]) -> Bool {
        guard let id = frontBundleID, presentationApps.contains(id), let pid = frontPID else { return false }
        return windows.contains { w in
            w.ownerPID == pid && w.layer >= 0 && screens.contains { covers(w.bounds, $0) }
        }
    }

    /// Das Fenster bedeckt den Bildschirm (mit 2 pt Spielraum).
    static func covers(_ window: CGRect, _ screen: CGRect) -> Bool {
        abs(window.minX - screen.minX) <= 2 && abs(window.minY - screen.minY) <= 2
            && window.width >= screen.width - 4 && window.height >= screen.height - 4
    }
}

/// „Fenster der Sitzung ist schon vorn" (v3, H): dann kommt für diese Sitzung keine Fertig-Karte.
/// Im Zweifel wird die Karte gezeigt (lieber einmal zu viel als eine verpasste Antwort).
public enum FinishedSuppression {
    /// - Parameters:
    ///   - host: wo die Sitzung läuft (`JumpPlanner`).
    ///   - frontBundleID: die App vorn.
    ///   - frontTTY: TTY des gewählten Tabs im vorderen Terminal-Fenster (nur mit Recht „Automation", sonst `nil`).
    ///   - frontWindowTitle: Titel des vorderen Fensters (nur mit Recht „Bildschirmaufnahme", sonst `nil`).
    public static func suppress(host: JumpTarget, frontBundleID: String?, frontTTY: String?, frontWindowTitle: String?) -> Bool {
        guard let front = frontBundleID, front == host.bundleID else { return false }
        switch host {
        case .terminalTab(let tty):
            return frontTTY == tty
        case .vscode(let folder):
            let name = URL(fileURLWithPath: folder).lastPathComponent
            guard let title = frontWindowTitle, !name.isEmpty else { return false }
            return title.contains(name)
        case .app, .none:
            return false
        }
    }
}

/// Erinnerung ohne Ton (v3, I): Wartet eine Frage oder Freigabe 2 min, leuchtet die Karte 1 s lang
/// orange auf, und der Hawara winkt doppelt so schnell. Das wiederholt sich alle 2 min.
public enum Reminder {
    public static let interval: TimeInterval = 120
    public static let pulseDuration: TimeInterval = 1

    /// Wartet schon lange genug für die Erinnerung.
    public static func isOverdue(since start: Date, now: Date) -> Bool {
        now.timeIntervalSince(start) >= interval
    }

    /// Gerade leuchtet die Karte (die ersten 1 s jedes 2-min-Abschnitts ab 2 min).
    public static func isPulsing(since start: Date, now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= interval else { return false }
        return elapsed.truncatingRemainder(dividingBy: interval) < pulseDuration
    }

    /// Nächster Zeitpunkt, an dem sich etwas ändert (Leuchten an oder aus).
    public static func nextChange(since start: Date, now: Date) -> Date {
        let elapsed = max(0, now.timeIntervalSince(start))
        if elapsed < interval { return start.addingTimeInterval(interval) }
        let cycle = (elapsed / interval).rounded(.down)
        let pulseEnd = start.addingTimeInterval(cycle * interval + pulseDuration)
        return pulseEnd > now ? pulseEnd : start.addingTimeInterval((cycle + 1) * interval)
    }

    /// Takt des Hawara: doppelt so schnell, solange eine Karte überfällig ist.
    public static func hawaraTick(overdue: Bool) -> TimeInterval {
        overdue ? HawaraSprite.tick / 2 : HawaraSprite.tick
    }
}
