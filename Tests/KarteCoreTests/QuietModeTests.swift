import CoreGraphics
import Foundation
import Testing
@testable import KarteCore

/// v3 (H, I): Nicht stören, Präsentation, Fertig-Karte unterdrücken, Erinnerung.
@Suite("Nicht stören und Erinnerung")
struct QuietModeTests {
    let utc = TimeZone(identifier: "UTC")!
    /// 24.10.2026, 14:02 UTC.
    let now = Date(timeIntervalSince1970: 1_792_850_520)

    @Test func manualOneHourAndTomorrowMorning() {
        var q = QuietMode()
        #expect(!q.isActive(now: now, focusActive: false, presenting: false))
        q.manualUntil = QuietMode.oneHour(from: now)
        #expect(q.reason(now: now, focusActive: false, presenting: false) == .manual(until: now.addingTimeInterval(3600)))
        #expect(QuietMode.menuTitle(q.reason(now: now, focusActive: false, presenting: false), timeZone: utc) == "Nicht stören: an bis 15:02")
        #expect(!q.isActive(now: now.addingTimeInterval(3601), focusActive: false, presenting: false), "läuft von selbst aus")
        let morning = QuietMode.nextMorning(after: now, timeZone: utc)
        #expect(morning == Date(timeIntervalSince1970: 1_792_911_600), "25.10. 07:00")
        let early = Date(timeIntervalSince1970: 1_792_822_000) // 24.10. 06:06
        #expect(QuietMode.nextMorning(after: early, timeZone: utc) == Date(timeIntervalSince1970: 1_792_825_200), "vor 7 Uhr: heute 7 Uhr")
    }

    @Test func automaticReasons() {
        let q = QuietMode()
        #expect(q.reason(now: now, focusActive: true, presenting: false) == .focus)
        #expect(q.reason(now: now, focusActive: true, presenting: true) == .presentation)
        #expect(QuietMode.menuTitle(.focus) == "Nicht stören: an (macOS-Fokus)")
        #expect(QuietMode.menuTitle(.presentation) == "Nicht stören: an (Präsentation)")
        #expect(QuietMode.menuTitle(nil) == "Nicht stören: aus")
    }

    @Test func presentationNeedsAppAndFullScreenWindow() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let full = PresentationDetector.Window(ownerPID: 42, layer: 0, bounds: screen)
        let small = PresentationDetector.Window(ownerPID: 42, layer: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        #expect(PresentationDetector.isPresenting(frontBundleID: "com.apple.iWork.Keynote", frontPID: 42, windows: [small, full], screens: [screen]))
        #expect(!PresentationDetector.isPresenting(frontBundleID: "com.apple.iWork.Keynote", frontPID: 42, windows: [small], screens: [screen]),
                "Keynote im Fenster bearbeiten ist keine Präsentation")
        #expect(!PresentationDetector.isPresenting(frontBundleID: "com.apple.Safari", frontPID: 42, windows: [full], screens: [screen]),
                "nur Präsentations-Apps")
        #expect(!PresentationDetector.isPresenting(frontBundleID: "com.microsoft.Powerpoint", frontPID: 7, windows: [full], screens: [screen]),
                "Fenster einer anderen App zählt nicht")
        let second = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let onSecond = PresentationDetector.Window(ownerPID: 42, layer: 0, bounds: second)
        #expect(PresentationDetector.isPresenting(frontBundleID: "com.microsoft.Powerpoint", frontPID: 42, windows: [onSecond], screens: [screen, second]),
                "auch auf dem Beamer")
    }

    @Test func finishedSuppressedOnlyWhenSure() {
        let tab = JumpTarget.terminalTab(tty: "/dev/ttys003")
        #expect(FinishedSuppression.suppress(host: tab, frontBundleID: "com.apple.Terminal", frontTTY: "/dev/ttys003", frontWindowTitle: nil))
        #expect(!FinishedSuppression.suppress(host: tab, frontBundleID: "com.apple.Terminal", frontTTY: "/dev/ttys004", frontWindowTitle: nil),
                "anderer Tab vorn")
        #expect(!FinishedSuppression.suppress(host: tab, frontBundleID: "com.apple.Terminal", frontTTY: nil, frontWindowTitle: nil),
                "ohne Recht unklar: Karte zeigen")
        #expect(!FinishedSuppression.suppress(host: tab, frontBundleID: "com.microsoft.VSCode", frontTTY: "/dev/ttys003", frontWindowTitle: nil))
        let code = JumpTarget.vscode(folder: "/p/claude-karte")
        #expect(FinishedSuppression.suppress(host: code, frontBundleID: "com.microsoft.VSCode", frontTTY: nil,
                                             frontWindowTitle: "AppController.swift — claude-karte"))
        #expect(!FinishedSuppression.suppress(host: code, frontBundleID: "com.microsoft.VSCode", frontTTY: nil, frontWindowTitle: "notizen"))
        #expect(!FinishedSuppression.suppress(host: code, frontBundleID: "com.microsoft.VSCode", frontTTY: nil, frontWindowTitle: nil))
        #expect(!FinishedSuppression.suppress(host: .none, frontBundleID: nil, frontTTY: nil, frontWindowTitle: nil))
    }

    @Test func reminderPulsesEveryTwoMinutes() {
        let start = now
        func at(_ s: TimeInterval) -> Date { start.addingTimeInterval(s) }
        #expect(!Reminder.isOverdue(since: start, now: at(119)))
        #expect(Reminder.isOverdue(since: start, now: at(120)))
        #expect(!Reminder.isPulsing(since: start, now: at(60)))
        #expect(Reminder.isPulsing(since: start, now: at(120.5)))
        #expect(!Reminder.isPulsing(since: start, now: at(121.5)))
        #expect(Reminder.isPulsing(since: start, now: at(240.2)))
        #expect(Reminder.nextChange(since: start, now: at(10)) == at(120))
        #expect(Reminder.nextChange(since: start, now: at(120.5)) == at(121))
        #expect(Reminder.nextChange(since: start, now: at(121.5)) == at(240))
        #expect(Reminder.hawaraTick(overdue: true) == HawaraSprite.tick / 2)
        #expect(Reminder.hawaraTick(overdue: false) == HawaraSprite.tick)
    }
}
