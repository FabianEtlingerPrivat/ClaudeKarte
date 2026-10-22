import Foundation
import Testing
@testable import KarteCore

let safeCard = PermissionCard.make(toolName: "Bash", toolInput: .object(["command": .string("ls -la")]))
let dangerCard = PermissionCard.make(toolName: "Bash", toolInput: .object(["command": .string("rm -rf build")]))
let longCard = PermissionCard.make(toolName: "Bash", toolInput: .object(["command": .string((1...30).map { "echo \($0)" }.joined(separator: "\n"))]))

func questionCard(_ json: String = askJSON) -> QuestionCard {
    let input = try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    return QuestionCard(questions: Question.parseList(from: input)!, originalInput: input, toolUseID: nil)
}

let singleJSON = """
{"questions":[{"question":"Welche Farbe?","header":"Farbe","options":[{"label":"Rot"},{"label":"Grün"},{"label":"Blau"}],"multiSelect":false}]}
"""
let multiJSON = """
{"questions":[{"question":"Welche Extras?","options":[{"label":"A"},{"label":"B"},{"label":"C"}],"multiSelect":true}]}
"""

/// Reine Zustandsmaschine: alle Zeiten sind vorgegeben.
@Suite("CardKeyboard")
struct CardKeyboardTests {
    let shown = Date(timeIntervalSince1970: 1000)
    /// Nach der Sperre.
    var later: Date { shown.addingTimeInterval(1) }

    func press(_ k: inout CardKeyboard, _ key: CardKeyboard.Key, _ card: PendingKind, repeat r: Bool = false, at t: Date? = nil) -> CardKeyboard.Command {
        k.keyDown(key, isRepeat: r, card: card, shownAt: shown, now: t ?? later)
    }

    // MARK: Freigabe

    @Test func permissionDefaultIsDeny() {
        var k = CardKeyboard()
        #expect(k.choice == .deny, "Vorauswahl ist Ablehnen")
        #expect(press(&k, .enter, .permission(safeCard)) == .deny, "Enter ohne Auswahl lehnt ab")
    }

    @Test func permissionUpDownWithoutWrap() {
        var k = CardKeyboard()
        let card = PendingKind.permission(safeCard)
        #expect(press(&k, .up, card) == .moved)
        #expect(k.choice == .allow)
        #expect(press(&k, .up, card) == .ignored, "oben kein Umlauf")
        #expect(press(&k, .enter, card) == .allow, "↑ Enter erlaubt bei harmlosem Befehl")
        var d = CardKeyboard()
        #expect(press(&d, .down, card) == .moved && d.choice == .stop)
        #expect(press(&d, .enter, card) == .stop)
        #expect(press(&d, .down, card) == .moved && d.choice == .terminal)
        #expect(press(&d, .down, card) == .ignored, "unten kein Umlauf zu Erlauben")
        #expect(d.choice == .terminal)
        #expect(press(&d, .enter, card) == .terminal)
    }

    @Test func manyDownsNeverReachAllow() {
        var k = CardKeyboard()
        for _ in 0..<20 { _ = press(&k, .down, .permission(safeCard), repeat: true) }
        #expect(k.choice == .terminal)
        #expect(press(&k, .enter, .permission(safeCard)) == .terminal)
    }

    @Test func escapeStopsPermission() {
        var k = CardKeyboard()
        _ = press(&k, .up, .permission(safeCard))
        #expect(press(&k, .escape, .permission(safeCard)) == .stop, "Esc = ablehnen und anhalten, auch wenn Erlauben markiert ist")
    }

    @Test func otherKeysDoNothingOnPermission() {
        var k = CardKeyboard()
        _ = press(&k, .up, .permission(safeCard))
        for key: CardKeyboard.Key in [.space, .digit(1), .digit(2), .other] {
            #expect(press(&k, key, .permission(safeCard)) == .ignored)
        }
        #expect(k.choice == .allow)
    }

    @Test func dangerNeedsHoldingEnter() {
        let card = PendingKind.permission(dangerCard)
        #expect(dangerCard.requiresHold)
        var k = CardKeyboard()
        _ = press(&k, .up, card)
        #expect(press(&k, .enter, card) == .holdStarted, "kein sofortiges Erlauben")
        #expect(k.isHolding)
        #expect(press(&k, .enter, card, repeat: true, at: later.addingTimeInterval(0.5)) == .ignored, "Wiederholungen beim Halten zählen nicht")
        #expect(k.tick(shownAt: shown, now: later.addingTimeInterval(1.0)) == .ignored, "1,0 s reicht nicht")
        #expect(k.keyUp(.enter, shownAt: shown, now: later.addingTimeInterval(1.1)) == .holdCancelled, "zu früh losgelassen")
        #expect(!k.isHolding)
        // Neuer Versuch: lange genug gehalten, erlaubt wird erst beim Loslassen.
        #expect(press(&k, .enter, card, at: later.addingTimeInterval(2)) == .holdStarted)
        #expect(k.tick(shownAt: shown, now: later.addingTimeInterval(3.25)) == .holdReady, "Zeitgeber zeigt nur an")
        #expect(k.holdReady && k.isHolding)
        #expect(k.keyUp(.enter, shownAt: shown, now: later.addingTimeInterval(3.3)) == .allow)
        #expect(k.keyUp(.enter, shownAt: shown, now: later.addingTimeInterval(3.4)) == .ignored, "nur einmal")
    }

    /// Review-Befund 1: Kommt das Loslassen nie an (Fokuswechsel), wird nie erlaubt.
    @Test func missingKeyUpNeverAllows() {
        var k = CardKeyboard()
        _ = press(&k, .up, .permission(dangerCard))
        #expect(press(&k, .enter, .permission(dangerCard)) == .holdStarted)
        for s in [1.3, 5.0, 60.0] {
            #expect(k.tick(shownAt: shown, now: later.addingTimeInterval(s)) != .allow)
        }
        let wasHolding = k.cancelHold()
        #expect(wasHolding, "Fokus verloren: Halten abgebrochen")
        #expect(k.keyUp(.enter, shownAt: shown, now: later.addingTimeInterval(61)) == .ignored)
    }

    @Test func appearedResetsChoiceAndHold() {
        var k = CardKeyboard()
        _ = press(&k, .up, .permission(dangerCard))
        _ = press(&k, .enter, .permission(dangerCard))
        k.appeared()
        #expect(k.choice == .deny, "nach dem Zurückkommen gilt wieder die Vorauswahl")
        #expect(!k.isHolding)
        #expect(press(&k, .enter, .permission(safeCard)) == .deny)
    }

    @Test func holdReleasedLateAllowsOnce() {
        var k = CardKeyboard()
        _ = press(&k, .up, .permission(longCard))
        #expect(longCard.requiresHold, "langer Befehl")
        #expect(press(&k, .enter, .permission(longCard)) == .holdStarted)
        #expect(k.keyUp(.enter, shownAt: shown, now: later.addingTimeInterval(1.3)) == .allow, "Loslassen nach 1,3 s")
        #expect(k.tick(shownAt: shown, now: later.addingTimeInterval(2)) == .ignored)
    }

    @Test func measuredOverflowAlsoNeedsHold() {
        var k = CardKeyboard()
        k.measuredOverflow = true
        _ = press(&k, .up, .permission(safeCard))
        #expect(press(&k, .enter, .permission(safeCard)) == .holdStarted, "gemessen zu hoch (mustHold): nur Halten")
    }

    @Test func otherKeyCancelsHold() {
        var k = CardKeyboard()
        _ = press(&k, .up, .permission(dangerCard))
        _ = press(&k, .enter, .permission(dangerCard))
        #expect(press(&k, .down, .permission(dangerCard)) == .holdCancelled)
        #expect(k.choice == .allow, "die abbrechende Taste wirkt nicht zusätzlich")
        #expect(k.tick(shownAt: shown, now: later.addingTimeInterval(5)) == .ignored)
    }

    @Test func holdFromBeforeTheCardAppearedDoesNotCount() {
        var k = CardKeyboard()
        _ = press(&k, .up, .permission(dangerCard))
        _ = press(&k, .enter, .permission(dangerCard))
        // Die Karte kommt neu nach vorn (z. B. nach Blättern mit der Maus): das alte Halten zählt nicht.
        let newShown = later.addingTimeInterval(0.5)
        #expect(k.tick(shownAt: newShown, now: later.addingTimeInterval(2)) == .holdCancelled)
        _ = press(&k, .enter, .permission(dangerCard), at: later)
        #expect(k.keyUp(.enter, shownAt: newShown, now: later.addingTimeInterval(2)) == .holdCancelled)
    }

    @Test func repeatsNeverConfirm() {
        let perm = PendingKind.permission(safeCard), q = PendingKind.question(questionCard(singleJSON))
        var k = CardKeyboard()
        _ = press(&k, .up, perm)
        for key: CardKeyboard.Key in [.enter, .escape, .left, .right] {
            #expect(press(&k, key, perm, repeat: true) == .ignored, "\(key)")
        }
        var m = CardKeyboard()
        for key: CardKeyboard.Key in [.enter, .escape, .digit(1), .digit(2), .space] {
            #expect(press(&m, key, q, repeat: true) == .ignored, "\(key)")
        }
        var multi = CardKeyboard()
        #expect(press(&multi, .space, .question(questionCard(multiJSON)), repeat: true) == .ignored)
        #expect(multi.selections.isEmpty)
    }

    @Test func lockAfterCardChange() {
        let perm = PendingKind.permission(safeCard), q = PendingKind.question(questionCard(singleJSON))
        let early = shown.addingTimeInterval(0.3)
        var k = CardKeyboard()
        #expect(press(&k, .up, perm, at: early) == .moved, "Auswahl bewegen geht sofort")
        #expect(press(&k, .enter, perm, at: early) == .locked)
        #expect(press(&k, .escape, perm, at: early) == .locked)
        #expect(press(&k, .enter, perm, at: shown.addingTimeInterval(0.51)) == .allow)
        var m = CardKeyboard()
        for key: CardKeyboard.Key in [.enter, .escape, .digit(1)] {
            #expect(press(&m, key, q, at: early) == .locked, "\(key)")
        }
        var multi = CardKeyboard()
        #expect(press(&multi, .space, .question(questionCard(multiJSON)), at: early) == .locked)
        #expect(press(&m, .right, q, at: early) == .next, "Blättern ist nicht gesperrt")
    }

    // MARK: Frage

    @Test func arrowsAndEnterPickOption() {
        let q = PendingKind.question(questionCard(singleJSON))
        var k = CardKeyboard()
        #expect(k.cursor == 0)
        #expect(press(&k, .down, q) == .moved)
        #expect(press(&k, .down, q) == .moved)
        #expect(press(&k, .enter, q) == .answer(["Welche Farbe?": "Blau"]), "↓ ↓ Enter = dritte Option")
    }

    @Test func digitsPickDirectly() {
        let q = PendingKind.question(questionCard(singleJSON))
        var k = CardKeyboard()
        #expect(press(&k, .digit(2), q) == .answer(["Welche Farbe?": "Grün"]))
        var none = CardKeyboard()
        #expect(press(&none, .digit(4), q) == .ignored, "keine vierte Option")
        #expect(press(&none, .digit(9), q) == .ignored)
    }

    @Test func multiSelectWithDigitsAndSpace() {
        let q = PendingKind.question(questionCard(multiJSON))
        var k = CardKeyboard()
        #expect(press(&k, .enter, q) == .ignored, "ohne Auswahl wird nichts gesendet")
        #expect(press(&k, .digit(1), q) == .toggled)
        #expect(press(&k, .digit(3), q) == .toggled)
        #expect(press(&k, .digit(3), q) == .toggled)
        #expect(k.selections[0] == ["A"])
        #expect(k.cursor == 2, "Ziffern markieren auch")
        #expect(press(&k, .up, q) == .moved)
        #expect(press(&k, .space, q) == .toggled, "Leertaste schaltet die markierte Option um")
        #expect(k.selections[0] == ["A", "B"])
        #expect(press(&k, .enter, q) == .answer(["Welche Extras?": "A, B"]))
    }

    @Test func spaceIsIgnoredForSingleChoice() {
        var k = CardKeyboard()
        #expect(press(&k, .space, .question(questionCard(singleJSON))) == .ignored)
    }

    @Test func escapeCancelsQuestion() {
        var k = CardKeyboard()
        _ = press(&k, .down, .question(questionCard(singleJSON)))
        #expect(press(&k, .escape, .question(questionCard(singleJSON))) == .cancel)
    }

    @Test func customRowOpensTextField() {
        let card = questionCard(singleJSON)
        let q = PendingKind.question(card)
        var k = CardKeyboard()
        for _ in 0..<5 { _ = press(&k, .down, q) }
        #expect(k.cursor == 3, "letzte Zeile: Eigene Antwort")
        #expect(press(&k, .enter, q) == .textFieldOpened)
        #expect(k.isCustomActive(page: 0))
        #expect(press(&k, .digit(1), q) == .passToTextField, "im Textfeld sind Ziffern Text")
        #expect(press(&k, .up, q) == .passToTextField)
        #expect(press(&k, .space, q) == .passToTextField)
        #expect(press(&k, .enter, q) == .ignored, "leerer Text wird nicht gesendet")
        k.customText[0] = "  Türkis  "
        #expect(press(&k, .enter, q, repeat: true) == .ignored)
        #expect(press(&k, .escape, q) == .textFieldClosed, "Esc verlässt das Feld, bricht nicht ab")
        #expect(!k.isCustomActive(page: 0))
        #expect(press(&k, .enter, q) == .textFieldOpened)
        #expect(k.customText[0] == "  Türkis  ", "getippter Text bleibt erhalten")
        #expect(press(&k, .enter, q) == .answer(["Welche Farbe?": "Türkis"]))
    }

    @Test func multipleQuestionsLockAfterPageChange() {
        let card = questionCard()
        let q = PendingKind.question(card)
        var k = CardKeyboard()
        #expect(press(&k, .digit(1), q) == .nextQuestion)
        #expect(k.page == 1 && k.cursor == 0)
        #expect(press(&k, .digit(1), q, at: later.addingTimeInterval(0.2)) == .locked, "Sperre auch nach Fragenwechsel")
        #expect(press(&k, .digit(2), q, at: later.addingTimeInterval(0.6)) == .toggled)
        #expect(press(&k, .enter, q, at: later.addingTimeInterval(0.7)) == .answer(["Welche Farbe?": "Rot", "Welche Extras?": "B"]))
    }

    @Test func keyNames() {
        #expect(CardKeyboard.Key(name: "down") == .down)
        #expect(CardKeyboard.Key(name: "Enter") == .enter)
        #expect(CardKeyboard.Key(name: "esc") == .escape)
        #expect(CardKeyboard.Key(name: "2") == .digit(2))
        #expect(CardKeyboard.Key(name: "0") == nil)
        #expect(CardKeyboard.Key(name: "12") == nil)
        #expect(CardKeyboard.Key(name: "a") == nil)
    }

    /// Kein Tastenweg führt bei einer Freigabe ohne bewusstes ↑ zu „Erlauben".
    @Test func noKeySequenceWithoutUpAllows() {
        let keys: [CardKeyboard.Key] = [.down, .left, .right, .enter, .space, .escape, .digit(1), .digit(2), .other]
        for a in keys { for b in keys { for c in keys {
            var k = CardKeyboard()
            var commands: [CardKeyboard.Command] = []
            for key in [a, b, c] {
                commands.append(press(&k, key, .permission(safeCard)))
                commands.append(k.keyUp(key, shownAt: shown, now: later))
                if commands.contains(where: \.isDecision) { break }
            }
            #expect(!commands.contains(.allow), "\([a, b, c])")
        } } }
    }
}

@Suite("CardInteraction (Tastatur auf dem Store)", .serialized)
@MainActor
struct CardInteractionTests {
    @Test func keysActOnTheFrontCardAndStateStaysPerCard() async throws {
        let clock = TestClock()
        let store = KarteStore(now: { clock.now })
        let ix = CardInteraction(store: store, now: { clock.now })
        let a = CapturedSink(), b = CapturedSink()
        store.receiveQuestion(hook(.preToolUse, session: "a", tool: "AskUserQuestion", input: singleJSON), sink: a.sink)
        store.receivePermission(hook(.permissionRequest, session: "b", tool: "Bash", input: bashLS), sink: b.sink)
        clock.advance(1)
        #expect(ix.keyDown(.down, isRepeat: false) == .moved)
        #expect(ix.keyDown(.right, isRepeat: false) == .next)
        #expect(store.current?.sessionID == "b")
        #expect(ix.keyDown(.enter, isRepeat: false) == .locked, "Sperre nach dem Blättern")
        clock.advance(0.6)
        #expect(ix.keyDown(.left, isRepeat: false) == .previous)
        let first = try #require(store.current?.id)
        #expect(ix[first].cursor == 1, "Auswahl der ersten Karte blieb beim Blättern erhalten")
        clock.advance(0.6)
        #expect(ix.keyDown(.enter, isRepeat: false) == .answer(["Welche Farbe?": "Grün"]))
        #expect(a.bodyJSON?["hookSpecificOutput"]?["updatedInput"]?["answers"]?["Welche Farbe?"]?.stringValue == "Grün")
        // Die Freigabe rückt nach: Enter = Vorauswahl Ablehnen (nach der Sperre).
        #expect(store.current?.sessionID == "b")
        #expect(ix.keyDown(.enter, isRepeat: false) == .locked)
        clock.advance(0.6)
        #expect(ix.keyDown(.enter, isRepeat: false) == .deny)
        #expect(b.bodyJSON?["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "deny")
        #expect(ix.keyDown(.enter, isRepeat: false) == .ignored, "keine Karte mehr")
    }

    @Test func escapeCancelsQuestionOnStore() throws {
        let clock = TestClock()
        let store = KarteStore(now: { clock.now })
        let ix = CardInteraction(store: store, now: { clock.now })
        let c = CapturedSink()
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: singleJSON), sink: c.sink)
        clock.advance(1)
        var decided: [CardKeyboard.Command] = []
        ix.onDecision = { decided.append($0) }
        #expect(ix.keyDown(.escape, isRepeat: false) == .cancel)
        #expect(c.bodyJSON?["continue"]?.boolValue == false)
        #expect(store.recentResolutions.last?.resolution == .cancelled)
        #expect(decided == [.cancel])
    }

    @Test func releaseAfterRealHoldAllows() async throws {
        let store = KarteStore()
        let ix = CardInteraction(store: store)
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: "{\"command\":\"rm -rf build\"}"), sink: c.sink)
        try await Task.sleep(for: .milliseconds(550))
        #expect(ix.keyDown(.up, isRepeat: false) == .moved)
        #expect(ix.keyDown(.enter, isRepeat: false) == .holdStarted)
        try await Task.sleep(for: .milliseconds(600))
        #expect(c.responses.isEmpty, "nach 0,6 s noch nichts")
        #expect(ix.keyDown(.enter, isRepeat: true) == .ignored)
        try await Task.sleep(for: .milliseconds(800))
        #expect(c.responses.isEmpty, "der Zeitgeber allein erlaubt nie")
        #expect(ix[store.current!.id].holdReady, "Anzeige: Loslassen erlaubt jetzt")
        #expect(ix.keyUp(.enter) == .allow)
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "allow", "nach 1,2 s gehalten und losgelassen")
    }

    /// Review-Befund 1: Fokus geht während des Haltens verloren, das Loslassen landet woanders.
    @Test func focusLossDuringHoldNeverAllows() async throws {
        let store = KarteStore()
        let ix = CardInteraction(store: store)
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: "{\"command\":\"rm -rf build\"}"), sink: c.sink)
        try await Task.sleep(for: .milliseconds(550))
        ix.keyDown(.up, isRepeat: false)
        #expect(ix.keyDown(.enter, isRepeat: false) == .holdStarted)
        try await Task.sleep(for: .milliseconds(300))
        ix.cancelHold() // didResignKey bzw. releaseFocus
        try await Task.sleep(for: .milliseconds(1300))
        #expect(ix.keyUp(.enter) == .ignored)
        #expect(c.responses.isEmpty && store.queue.count == 1)
    }

    @Test func appearResetsChoiceForTheCard() throws {
        let clock = TestClock()
        let store = KarteStore(now: { clock.now })
        let ix = CardInteraction(store: store, now: { clock.now })
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        clock.advance(1)
        #expect(ix.keyDown(.up, isRepeat: false) == .moved)
        ix.appear(store.current!.id) // Kürzel erneut bzw. Karte wieder vorn
        #expect(ix.keyDown(.enter, isRepeat: false) == .deny, "unsichtbare alte Wahl „Erlauben“ gilt nicht mehr")
    }

    @Test func releasingEarlyNeverAllows() async throws {
        let store = KarteStore()
        let ix = CardInteraction(store: store)
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: "{\"command\":\"rm -rf build\"}"), sink: c.sink)
        try await Task.sleep(for: .milliseconds(550))
        ix.keyDown(.up, isRepeat: false)
        #expect(ix.keyDown(.enter, isRepeat: false) == .holdStarted)
        try await Task.sleep(for: .milliseconds(300))
        #expect(ix.keyUp(.enter) == .holdCancelled)
        try await Task.sleep(for: .milliseconds(1200))
        #expect(c.responses.isEmpty, "der Zeitgeber erlaubt nach dem Loslassen nicht mehr")
        #expect(store.queue.count == 1)
    }

    @Test func holdIsCancelledWhenAnotherCardComesForward() async throws {
        let store = KarteStore()
        let ix = CardInteraction(store: store)
        let danger = CapturedSink(), other = CapturedSink()
        store.receivePermission(hook(.permissionRequest, session: "a", tool: "Bash", input: "{\"command\":\"rm -rf build\"}"), sink: danger.sink)
        store.receivePermission(hook(.permissionRequest, session: "b", tool: "Bash", input: bashLS), sink: other.sink)
        try await Task.sleep(for: .milliseconds(550))
        ix.keyDown(.up, isRepeat: false)
        #expect(ix.keyDown(.enter, isRepeat: false) == .holdStarted)
        store.selectNext() // z. B. Blättern mit der Maus
        try await Task.sleep(for: .milliseconds(1400))
        #expect(danger.responses.isEmpty && other.responses.isEmpty)
        store.selectPrevious()
        #expect(ix.keyUp(.enter) == .holdCancelled, "altes Halten zählt nach dem Zurückblättern nicht")
        #expect(danger.responses.isEmpty)
    }

    @Test func pruneDropsResolvedCards() throws {
        let store = KarteStore()
        let ix = CardInteraction(store: store)
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        let id = try #require(store.current?.id)
        ix[id].measuredOverflow = true
        store.deny(id)
        ix.prune()
        #expect(ix[id].measuredOverflow == false)
    }
}

@Suite("Globales Kürzel: Beschreibung")
struct HotKeySpecTests {
    @Test func standardIsCtrlOptSpace() {
        #expect(HotKeySpec.standard.keyCode == 49)
        #expect(HotKeySpec.standard.carbonModifiers == 0x1000 | 0x0800)
        #expect(HotKeySpec.standard.display == "⌃⌥␣")
        #expect(HotKeySpec.parse("ctrl+opt+space") == .hotKey(.standard))
        #expect(HotKeySpec.parse(" Control + Option + Space \n") == .hotKey(.standard))
    }

    @Test func parsesOthersAndRejectsUnsafe() {
        guard case .hotKey(let k) = HotKeySpec.parse("ctrl+cmd+k") else { Issue.record(); return }
        #expect(k.keyCode == 40 && k.carbonModifiers == 0x1000 | 0x0100 && k.display == "⌃⌘K")
        #expect(HotKeySpec.parse("off") == .off)
        for bad in ["space", "opt+space", "opt+shift+k", "ctrl+ctrl+space", "ctrl+opt+f13", "ctrl+hyper+a", "", "ctrl+",
                    "ctrl+r", "ctrl+c", "cmd+k", "ctrl+space"] {
            #expect(HotKeySpec.parse(bad) == .invalid, "\(bad)")
        }
    }

    @Test func loadsFromDataDirectory() throws {
        let dir = tempDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(HotKeySpec.load(directory: dir) == (HotKeySpec.standard, false))
        try "ctrl+cmd+k".write(to: dir.appendingPathComponent("hotkey"), atomically: true, encoding: .utf8)
        #expect(HotKeySpec.load(directory: dir).spec?.display == "⌃⌘K")
        try "off".write(to: dir.appendingPathComponent("hotkey"), atomically: true, encoding: .utf8)
        #expect(HotKeySpec.load(directory: dir).spec == nil)
        try "quatsch".write(to: dir.appendingPathComponent("hotkey"), atomically: true, encoding: .utf8)
        #expect(HotKeySpec.load(directory: dir) == (HotKeySpec.standard, true))
        // Symlink, FIFO und zu große Datei: Standard, als ungültig gemeldet, kein Blockieren.
        let file = dir.appendingPathComponent("hotkey")
        let other = dir.appendingPathComponent("ziel")
        try "ctrl+cmd+k".write(to: other, atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: other)
        #expect(HotKeySpec.load(directory: dir) == (HotKeySpec.standard, true))
        try FileManager.default.removeItem(at: file)
        #expect(mkfifo(file.path, 0o600) == 0)
        #expect(HotKeySpec.load(directory: dir) == (HotKeySpec.standard, true))
        try FileManager.default.removeItem(at: file)
        try String(repeating: " ", count: 300).appending("ctrl+cmd+k").write(to: file, atomically: true, encoding: .utf8)
        #expect(HotKeySpec.load(directory: dir) == (HotKeySpec.standard, true))
    }
}

@Suite("Test-API: Tasten", .serialized)
@MainActor
final class KeyRouterTests {
    var retained: [AnyObject] = []

    func start(testAPI: Bool = true) throws -> (KarteStore, HookServer, UInt16) {
        let store = KarteStore()
        let ix = CardInteraction(store: store)
        let router = HookRouter(store: store, testAPIEnabled: testAPI, interaction: ix)
        let server = HookServer(config: HookServerConfig(port: 0, token: "tok"), handler: router)
        try server.start()
        retained += [router, ix]
        return (store, server, server.boundPort)
    }

    func key(_ port: UInt16, _ body: String) async -> (Int?, String) {
        let r = await postAsync(port: port, path: "/test/act", body: body)
        return (statusCode(r), bodyOf(r))
    }

    @Test func enterOnPermissionDeniesUpEnterAllows() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        async let first = postAsync(port: port, path: "/hook/permission", body: RouterTests.permissionBody)
        #expect(await waitFor { store.queue.count == 1 })
        let (lockedStatus, locked) = await key(port, #"{"action":"key","key":"enter"}"#)
        #expect(lockedStatus == 200 && locked.contains("locked"), "Sperre gilt auch für die Test-API")
        try await Task.sleep(for: .milliseconds(550))
        let (_, denied) = await key(port, #"{"action":"key","key":"enter"}"#)
        #expect(denied == #"{"commands":["deny","ignored"]}"#)
        #expect(bodyOf(await first).contains("\"behavior\":\"deny\""))

        async let second = postAsync(port: port, path: "/hook/permission", body: RouterTests.permissionBody)
        #expect(await waitFor { store.queue.count == 1 })
        try await Task.sleep(for: .milliseconds(550))
        #expect(await key(port, #"{"action":"key","key":"enter","repeat":true}"#).1.contains("ignored"))
        #expect(await key(port, #"{"action":"key","key":"up"}"#).1.contains("moved"))
        #expect(await key(port, #"{"action":"key","key":"enter"}"#).1.contains("allow"))
        #expect(bodyOf(await second).contains("\"behavior\":\"allow\""))
    }

    /// Review-Befund 1 über die Test-API: `phase: down` ohne `up` erlaubt nie; mit `up` nach 1,3 s schon.
    @Test func holdViaTestAPINeedsRelease() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        let body = RouterTests.permissionBody.replacingOccurrences(of: "touch x", with: "rm -rf /tmp/karte-x")
        async let r = postAsync(port: port, path: "/hook/permission", body: body)
        #expect(await waitFor { store.queue.count == 1 })
        try await Task.sleep(for: .milliseconds(550))
        #expect(await key(port, #"{"action":"key","key":"up"}"#).1.contains("moved"))
        #expect(await key(port, #"{"action":"key","key":"enter","phase":"down"}"#).1.contains("holdStarted"))
        try await Task.sleep(for: .milliseconds(1500))
        #expect(store.queue.count == 1, "ohne Loslassen keine Freigabe")
        #expect(await key(port, #"{"action":"key","key":"enter","phase":"up"}"#).1.contains("allow"))
        #expect(bodyOf(await r).contains("\"behavior\":\"allow\""))
    }

    @Test func badKeyRequests() async throws {
        let (_, server, port) = try start()
        defer { server.stop() }
        #expect(await key(port, #"{"action":"key","key":"enter"}"#).0 == 409, "keine Karte")
        #expect(await key(port, #"{"action":"key","key":"f13"}"#).0 == 400)
        #expect(await key(port, #"{"action":"key","key":"enter","phase":"x"}"#).0 == 400)
        #expect(await key(port, #"{"action":"key"}"#).0 == 400)
    }

    @Test func keyIsOffWithoutTestAPI() async throws {
        let (store, server, port) = try start(testAPI: false)
        defer { server.stop() }
        async let r = postAsync(port: port, path: "/hook/permission", body: RouterTests.permissionBody)
        #expect(await waitFor { store.queue.count == 1 })
        try await Task.sleep(for: .milliseconds(550))
        #expect(await key(port, #"{"action":"key","key":"up"}"#).0 == 404)
        #expect(await key(port, #"{"action":"key","key":"enter"}"#).0 == 404)
        #expect(store.queue.count == 1)
        store.deny(store.queue[0].id)
        _ = await r
    }
}
