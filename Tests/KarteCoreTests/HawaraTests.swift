import Foundation
import JavaScriptCore
import Testing
@testable import KarteCore

private typealias P = HawaraSprite.Pixel

/// Löcher beider Augen (links und gespiegelt rechts), verschoben um `dy`.
private func holes(_ eyes: HawaraSprite.Eyes, dy: Int = 0) -> Set<P> {
    Set(eyes.holes.flatMap { [P($0.x, $0.y + dy), P(15 - $0.x, $0.y + dy)] })
}

@Suite("Hawara: Bilder")
struct HawaraFrameTests {
    /// Körper 96 + Arme 8 + Beine 8 = 112 Pixel, minus Augenlöcher (und Beine beim Trippeln).
    @Test(arguments: [
        (HawaraSprite.State.idle, 0, 108), (.idle, 23, 110),
        (.working, 0, 106), (.working, 2, 106),
        (.waiting, 0, 108), (.waiting, 23, 110),
        (.done, 0, 106), (.done, 1, 106),
        (.error, 0, 102), (.reaching, 0, 108),
    ])
    func pixelCount(state: HawaraSprite.State, t: Int, count: Int) {
        #expect(HawaraSprite.frame(state, t: t).figure.count == count)
    }

    @Test func gridSizeAndRows() {
        for state in HawaraSprite.State.allCases {
            for t in 0..<48 {
                let f = HawaraSprite.frame(state, t: t)
                #expect(f.columns == (state == .waiting ? 21 : 16))
                #expect(f.figure.allSatisfy { HawaraSprite.rows.contains($0.y) && (0..<16).contains($0.x) }, "\(state) \(t)")
                if let c = f.card {
                    #expect(c.x + c.width <= f.columns && HawaraSprite.rows.contains(c.y) && HawaraSprite.rows.contains(c.y + c.height - 1))
                }
            }
        }
        #expect(HawaraSprite.rowCount == HawaraSprite.rows.count)
    }

    @Test func idleBlinksEvery24thFrame() {
        for t in 0..<72 {
            let f = HawaraSprite.frame(.idle, t: t)
            let blink = t % 24 == 23
            #expect(f.eyes == (blink ? .closed : .open), "t=\(t)")
            #expect(f.figure.isDisjoint(with: holes(f.eyes)))
            #expect(f.figure.isSuperset(of: blink ? [P(4, 2), P(11, 2)] : []), "beim Blinzeln bleibt nur die untere Zeile offen")
            #expect(f.card == nil && f.dy == 0 && !f.isAccent)
        }
        #expect(holes(.open) == [P(4, 2), P(4, 3), P(11, 2), P(11, 3)], "Augen in Spalte 4 und 11")
    }

    @Test("Im Schlaf schwebt nur das Z")
    func sleepingSprite() {
        let low = HawaraSprite.frame(.sleeping, t: 0)
        let high = HawaraSprite.frame(.sleeping, t: 12)
        let z: Set<P> = [P(13, 0), P(14, 0), P(15, 0), P(14, 1), P(13, 2), P(14, 2), P(15, 2)]
        let raisedZ = Set(z.map { P($0.x, $0.y - 1) })
        let body = low.figure.subtracting(z)
        #expect(low.figure.isSuperset(of: z))
        #expect(high.figure.isSuperset(of: raisedZ))
        #expect(high.figure.subtracting(raisedZ) == body)
        #expect(body.map(\.y).min() == 2)
        #expect(body.isDisjoint(with: holes(.closed, dy: 1)))
        #expect(body.isSuperset(of: [P(4, 3), P(11, 3), P(4, 5), P(11, 5), P(3, 9), P(12, 9)]))
        for frame in [low, high] {
            #expect(frame.eyes == .closed && frame.dy == 0)
            #expect(frame.card == nil && frame.mark.isEmpty && frame.isAccent == false)
        }
        #expect(HawaraSprite.nextChange(.sleeping, after: 0) == 12)
        #expect(HawaraSprite.nextChange(.sleeping, after: 12) == 24)
        #expect(HawaraSprite.frame(.sleeping, t: 24) == low)
    }

    @Test func workingAlternatesArmsAndLegsEveryTwoTicks() {
        let a = HawaraSprite.frame(.working, t: 0), a2 = HawaraSprite.frame(.working, t: 1)
        let b = HawaraSprite.frame(.working, t: 2), b2 = HawaraSprite.frame(.working, t: 3)
        #expect(a == a2 && b == b2 && a != b)
        #expect(HawaraSprite.frame(.working, t: 4) == a)
        // t 0–1: linker Arm unten (Zeile 5–6), rechter oben (3–4); Beine 1/2/1/2.
        #expect(a.figure.isSuperset(of: [P(0, 5), P(1, 6), P(14, 3), P(15, 4)]) && !a.figure.contains(P(0, 4)) && !a.figure.contains(P(15, 5)))
        #expect([3, 5, 10, 12].map { a.figure.contains(P($0, 9)) } == [false, true, false, true])
        // t 2–3: umgekehrt.
        #expect(b.figure.isSuperset(of: [P(0, 3), P(1, 4), P(14, 5), P(15, 6)]) && !b.figure.contains(P(0, 5)))
        #expect([3, 5, 10, 12].map { b.figure.contains(P($0, 9)) } == [true, false, true, false])
        #expect(a.eyes == .down && holes(.down) == [P(4, 3), P(4, 4), P(11, 3), P(11, 4)])
        #expect(a.figure.isDisjoint(with: holes(.down)) && a.figure.contains(P(4, 2)))
    }

    @Test func waitingWavesTheCardWithTheRightArm() {
        let waves = [-1, 1, 3, 1]
        for t in 0..<48 {
            let f = HawaraSprite.frame(.waiting, t: t)
            let y = waves[(t / 2) % 4]
            #expect(f.isAccent)
            #expect(f.card == HawaraSprite.Rect(x: 16, y: y, width: 5, height: 6), "t=\(t)")
            #expect(f.mark == [P(18, y + 1), P(18, y + 2), P(18, y + 4)], "„!“ mitten auf der Karte")
            // Rechter Arm hält die Karte (zwei Zeilen ab Kartenoberkante + 2), linker hängt normal.
            #expect(f.figure.isSuperset(of: [P(14, y + 2), P(15, y + 3), P(0, 4), P(1, 5)]))
            #expect(f.figure.filter { $0.x >= 14 }.count == 4)
            #expect(f.eyes == (t % 24 == 23 ? .closed : .open))
        }
    }

    @Test func doneHopsWithArmsUpAndHappyEyes() {
        for t in 0..<16 {
            let f = HawaraSprite.frame(.done, t: t)
            let up = (1...3).contains(t % 8)
            #expect(f.dy == (up ? -1 : 0), "t=\(t)")
            #expect(f.eyes == .happy && f.figure.isDisjoint(with: holes(.happy, dy: f.dy)))
            #expect(holes(.happy).contains(P(11, 2)) && holes(.happy).contains(P(10, 3)) && holes(.happy).contains(P(12, 3)), "^ ^")
            // Körper oben an Zeile 0 bzw. −1 beim Hüpfen; Arme Zeile 3 bzw. 2 (nach dem Hüpf-Versatz 1).
            #expect(f.figure.contains(P(2, f.dy)) && !f.figure.contains(P(2, f.dy - 1)))
            let arm = (up ? 2 : 3) + f.dy
            #expect(f.figure.isSuperset(of: [P(0, arm), P(1, arm + 1), P(14, arm), P(15, arm + 1)]))
            #expect(f.figure.contains(P(3, 9 + f.dy)) && !f.figure.contains(P(3, 10 + f.dy)))
        }
    }

    @Test func errorHasCrossedEyesHangingArmsAndNoMotion() {
        let f = HawaraSprite.frame(.error, t: 0)
        #expect(holes(.cross) == [P(3, 1), P(5, 1), P(4, 2), P(3, 3), P(5, 3), P(12, 1), P(10, 1), P(11, 2), P(12, 3), P(10, 3)])
        #expect(f.figure.isDisjoint(with: holes(.cross)) && f.figure.contains(P(4, 1)) && f.figure.contains(P(4, 3)))
        #expect(f.figure.isSuperset(of: [P(0, 6), P(1, 7), P(14, 6), P(15, 7)]) && !f.figure.contains(P(0, 5)))
        for t in 0..<48 { #expect(HawaraSprite.frame(.error, t: t) == f) }
        #expect(HawaraSprite.nextChange(.error, after: 0) == nil)
    }

    @Test func reachingHasArmsAboveTheBody() {
        let f = HawaraSprite.frame(.reaching, t: 0)
        #expect(f.figure.isSuperset(of: [P(0, -1), P(1, 0), P(14, -1), P(15, 0)]))
        #expect(f.eyes == .up && f.figure.isDisjoint(with: holes(.up)))
    }

    @Test func nextChangeOnlyWhenTheImageChanges() {
        #expect(HawaraSprite.nextChange(.idle, after: 0) == 23)
        #expect(HawaraSprite.nextChange(.idle, after: 23) == 24)
        #expect(HawaraSprite.nextChange(.working, after: 0) == 2)
        #expect(HawaraSprite.nextChange(.working, after: 2) == 4)
        #expect(HawaraSprite.nextChange(.waiting, after: 0) == 2)
        #expect(HawaraSprite.nextChange(.waiting, after: 22) == 23, "Blinzeln")
        #expect(HawaraSprite.nextChange(.done, after: 0) == 1)
        #expect(HawaraSprite.nextChange(.done, after: 1) == 4)
        #expect(HawaraSprite.nextChange(.reaching, after: 0) == nil)
    }
}

@Suite("Hawara: gleich wie die Vorlage")
struct HawaraTemplateTests {
    /// Führt `renderVals` aus `design/hawara/Hawara.dc.html` in JavaScriptCore aus (px = 1)
    /// und vergleicht jedes Bild jedes Zustands Pixel für Pixel.
    @Test func everyFrameMatchesRenderVals() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("design/hawara/Hawara.dc.html")
        let html = try String(contentsOf: url, encoding: .utf8)
        let start = try #require(html.range(of: "data-dc-script"))
        let open = try #require(html.range(of: ">", range: start.upperBound..<html.endIndex))
        let close = try #require(html.range(of: "</script>", range: open.upperBound..<html.endIndex))
        let script = String(html[open.upperBound..<close.lowerBound])
        let js = try #require(JSContext())
        var jsError: String?
        js.exceptionHandler = { _, e in jsError = e?.toString() }
        js.evaluateScript("class DCLogic { constructor(p) { this.props = p; this.state = null; } setState() {} }")
        js.evaluateScript(script + "\nglobalThis.Component = Component;")
        #expect(jsError == nil)
        for state in HawaraSprite.State.allCases {
            for t in 0..<48 {
                let v = try #require(js.evaluateScript("new Component({zustand: '\(state.rawValue)', px: 1, bild: \(t)}).renderVals()"))
                #expect(jsError == nil)
                let f = HawaraSprite.frame(state, t: t)
                #expect(v.forProperty("w").toInt32() == Int32(f.columns))
                #expect(v.forProperty("h").toInt32() == Int32(HawaraSprite.rowCount))
                #expect(Set(pixels(v.forProperty("d").toString())) == f.figure, "\(state) t=\(t)")
                let card = rects(v.forProperty("karteD").toString())
                #expect(card == (f.card.map { [$0] } ?? []), "\(state) t=\(t)")
                #expect(Set(pixels(v.forProperty("zeichenD").toString())) == Set(f.mark), "\(state) t=\(t)")
                #expect(v.forProperty("farbe").toString() == (f.isAccent ? "#D97757" : "#141413"))
            }
        }
    }

    /// `M x (y+1) h w v h h -w z` je Rechteck (px = 1).
    private func rects(_ d: String) -> [HawaraSprite.Rect] {
        let re = try! NSRegularExpression(pattern: #"M(-?\d+) (-?\d+)h(\d+)v(\d+)h-\d+z"#)
        return re.matches(in: d, range: NSRange(d.startIndex..., in: d)).map { m in
            let n = (1...4).map { Int((d as NSString).substring(with: m.range(at: $0)))! }
            return HawaraSprite.Rect(x: n[0], y: n[1] - 1, width: n[2], height: n[3])
        }
    }

    private func pixels(_ d: String) -> [P] {
        rects(d).flatMap { r in (0..<r.height).flatMap { dy in (0..<r.width).map { P(r.x + $0, r.y + dy) } } }
    }
}

@Suite("Hawara: Zustandswahl", .serialized)
@MainActor
struct HawaraStateTests {
    @Test func precedence() {
        let now = Date()
        let stop = now.addingTimeInterval(-1)
        func s(_ w: Bool, _ e: Bool, _ a: Bool, _ f: Date?) -> HawaraSprite.State {
            HawaraSprite.state(waiting: w, serverError: e, working: a, lastStop: f, now: now)
        }
        #expect(s(true, true, true, stop) == .waiting, "Frage hat immer Vorrang")
        #expect(s(false, true, true, stop) == .error)
        #expect(s(false, false, true, stop) == .working)
        #expect(s(false, false, false, stop) == .done)
        #expect(s(false, false, false, nil) == .idle)
        #expect(s(false, false, false, now.addingTimeInterval(-3)) == .idle, "nach 3 s wieder Ruhe")
        #expect(s(false, false, false, now.addingTimeInterval(-2.9)) == .done)
    }

    @Test func fromStoreAfterStopHopsThreeSecondsThenRests() {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = KarteStore(now: { clock })
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .idle)
        store.receiveStatus(hook(.userPromptSubmit))
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .working)
        #expect(HawaraSprite.state(store: store, serverError: true, now: clock) == .error, "Fehler vor Arbeitet")
        store.receiveStatus(hook(.stop, last: "Fertig."))
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .done)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock.addingTimeInterval(2.5)) == .done)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock.addingTimeInterval(3)) == .idle)
        // Ein neuer Stop hüpft wieder; eine Frage hat Vorrang.
        clock.addTimeInterval(10)
        store.receiveStatus(hook(.stop, last: "Noch einmal."))
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .done)
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        #expect(HawaraSprite.state(store: store, serverError: true, now: clock) == .waiting)
        store.shutdown()
    }

    @Test func notificationWaitsAndOtherSessionWorkingBeatsDone() {
        let store = KarteStore()
        store.receiveStatus(hook(.preToolUse, session: "a", tool: "Bash", input: bashLS))
        store.receiveStatus(hook(.stop, session: "b", last: "Fertig."))
        #expect(HawaraSprite.state(store: store, serverError: false, now: Date()) == .working)
        store.receiveStatus(hook(.notification, session: "b", message: "Claude is waiting for your input"))
        #expect(HawaraSprite.state(store: store, serverError: false, now: Date()) == .waiting)
    }

    @Test("Schlaf nach fünf Minuten ohne Sitzung, mit bereiter oder fertiger Sitzung",
          arguments: [nil, HookEvent.sessionStart, .stop])
    func sleepsAfterFiveMinutes(event: HookEvent?) {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = KarteStore(now: { clock })
        if let event { store.receiveStatus(hook(event)) }
        clock.addTimeInterval(299)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .idle)
        clock.addTimeInterval(1)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .sleeping)
    }

    @Test("Auch ein Hook ohne verbleibende Sitzung weckt und startet die Ruhefrist neu")
    func hookWakesHawaraAndResetsDeadline() {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = KarteStore(now: { clock })
        clock.addTimeInterval(MenuModel.sleepDelay)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .sleeping)
        store.receiveStatus(hook(.sessionEnd))
        #expect(store.sessions.isEmpty)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .idle)

        clock.addTimeInterval(MenuModel.sleepDelay)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .sleeping)
        store.receiveStatus(hook(.userPromptSubmit))
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .working)
    }

    @Test("Fehler, Arbeit, Freigabe und Erinnerung haben auch nach fünf Minuten Vorrang")
    func sleepDoesNotHideHigherPriorityStates() {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = KarteStore(now: { clock })
        store.receiveStatus(hook(.userPromptSubmit, session: "arbeit"))
        clock.addTimeInterval(MenuModel.sleepDelay)
        #expect(HawaraSprite.state(store: store, serverError: false, now: clock) == .working)
        #expect(HawaraSprite.state(store: store, serverError: true, now: clock) == .error)

        store.receivePermission(hook(.permissionRequest, session: "frage", tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        defer { store.shutdown() }
        let since = clock
        clock.addTimeInterval(MenuModel.sleepDelay)
        #expect(Reminder.isOverdue(since: since, now: clock))
        #expect(HawaraSprite.state(store: store, serverError: true, now: clock) == .waiting)
    }
}
