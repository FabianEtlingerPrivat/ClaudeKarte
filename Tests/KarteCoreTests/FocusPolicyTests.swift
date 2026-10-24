import Foundation
import Testing
@testable import KarteCore

/// v3 (A): Die Karte gibt den Tastatur-Fokus sofort ab, damit Tippen in anderen Apps ankommt.
/// Die Fälle a–d entsprechen dem Handtest in HANDTEST.md (Abschnitt 13).
@Suite("FocusPolicy")
struct FocusPolicyTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    /// a) Karte erscheint, nichts angeklickt: Die Karte hat keinen Fokus, nichts wird abgegeben oder geholt.
    @Test func cardWithoutClickNeverHoldsFocus() {
        var p = FocusPolicy()
        #expect(p.handle(.cardsChanged(openCards: 1, displayChanged: true), now: t0) == .none)
        #expect(p.handle(.mouseDownOutside, now: at(1)) == .none)
        #expect(p.handle(.appActivated(isSelf: false), now: at(2)) == .none)
        #expect(p.handle(.tick, now: at(60)) == .none)
        #expect(!p.hasFocus && p.nextCheck == nil, "kein Zeitgeber ohne Fokus")
    }

    /// b) Klick in „Eigene Antwort", dann zurück ins Terminal: Der Klick dort gibt den Fokus sofort ab.
    @Test func clickIntoTextFieldThenBackToOtherApp() {
        var p = FocusPolicy()
        #expect(p.handle(.becameKey(.textField), now: t0) == .none)
        #expect(p.hasFocus && !p.isKeyboardFocus, "Textfeld-Fokus ist kein Kürzel-Fokus (kein Leuchtrand)")
        #expect(p.handle(.cardKey, now: at(1)) == .none)
        #expect(p.handle(.mouseDownOutside, now: at(2)) == .release)
        #expect(!p.hasFocus)
        #expect(p.handle(.mouseDownOutside, now: at(3)) == .none, "nur einmal abgeben")
    }

    /// c) ⌃⌥Leertaste, eine von zwei Karten beantwortet, dann zurück ins Terminal.
    @Test func hotKeyAnswerOneOfTwoThenClickOutside() {
        var p = FocusPolicy()
        #expect(p.handle(.hotKey(hasCard: true), now: t0) == .take)
        #expect(p.handle(.becameKey(.hotKey), now: t0) == .none)
        #expect(p.isKeyboardFocus)
        #expect(p.handle(.cardKey, now: at(1)) == .none)
        #expect(p.handle(.cardsChanged(openCards: 1, displayChanged: true), now: at(1)) == .none,
                "Fokus über das Kürzel bleibt, solange Karten offen sind")
        #expect(p.handle(.mouseDownOutside, now: at(2)) == .release, "aber ein Klick in eine andere App gibt ihn ab")
        #expect(!p.isKeyboardFocus)
    }

    /// d) Fertig-Karte mit Mod: Klick ins Antwortfeld, dann zurück (diesmal per App-Wechsel).
    @Test func replyFieldThenOtherAppActivates() {
        var p = FocusPolicy()
        _ = p.handle(.becameKey(.textField), now: t0)
        #expect(p.handle(.appActivated(isSelf: true), now: at(1)) == .none, "die eigene App zählt nicht")
        #expect(p.handle(.appActivated(isSelf: false), now: at(2)) == .release)
    }

    @Test func idleForTwentySecondsReleases() {
        var p = FocusPolicy()
        _ = p.handle(.hotKey(hasCard: true), now: t0)
        #expect(p.nextCheck == at(20))
        #expect(p.handle(.tick, now: at(19.9)) == .none)
        #expect(p.handle(.cardKey, now: at(15)) == .none)
        #expect(p.nextCheck == at(35), "jede Taste schiebt die Frist hinaus")
        #expect(p.handle(.tick, now: at(34)) == .none)
        #expect(p.handle(.tick, now: at(35)) == .release)
        #expect(p.nextCheck == nil)
    }

    @Test func idleAlsoAppliesToTextFieldFocus() {
        var p = FocusPolicy()
        _ = p.handle(.becameKey(.textField), now: t0)
        #expect(p.handle(.tick, now: at(FocusPolicy.idleTimeout)) == .release)
    }

    @Test func hotKeyTogglesAndBeepsWithoutCard() {
        var p = FocusPolicy()
        #expect(p.handle(.hotKey(hasCard: false), now: t0) == .beep)
        #expect(!p.hasFocus)
        #expect(p.handle(.hotKey(hasCard: true), now: t0) == .take)
        #expect(p.handle(.hotKey(hasCard: true), now: at(1)) == .release, "nochmals das Kürzel gibt ab")
    }

    /// Klick ins Textfeld bei Kürzel-Fokus: es bleibt beim Kürzel-Fokus (Leuchtrand, Kartentasten).
    @Test func textFieldClickKeepsHotKeyFocus() {
        var p = FocusPolicy()
        _ = p.handle(.hotKey(hasCard: true), now: t0)
        _ = p.handle(.becameKey(.textField), now: at(1))
        #expect(p.isKeyboardFocus)
        // Umgekehrt macht das Kürzel aus einem Textfeld-Fokus einen Kürzel-Fokus.
        var q = FocusPolicy()
        _ = q.handle(.becameKey(.textField), now: t0)
        #expect(q.handle(.hotKey(hasCard: true), now: at(1)) == .take)
        #expect(q.isKeyboardFocus)
    }

    @Test func lastCardDoneReleasesHotKeyFocus() {
        var p = FocusPolicy()
        _ = p.handle(.hotKey(hasCard: true), now: t0)
        #expect(p.handle(.cardsChanged(openCards: 0, displayChanged: true), now: at(1)) == .release)
    }

    @Test func textFieldFocusEndsWithTheDisplay() {
        var p = FocusPolicy()
        _ = p.handle(.becameKey(.textField), now: t0)
        #expect(p.handle(.cardsChanged(openCards: 2, displayChanged: false), now: at(1)) == .none, "gleiche Karte: weiter tippen")
        #expect(p.handle(.cardsChanged(openCards: 2, displayChanged: true), now: at(2)) == .release,
                "Fokus aus einem Klick ins Textfeld gilt nie für die nächste Karte")
    }

    @Test func resignedKeyForgetsFocus() {
        var p = FocusPolicy()
        _ = p.handle(.hotKey(hasCard: true), now: t0)
        #expect(p.handle(.resignedKey, now: at(1)) == .none)
        #expect(!p.hasFocus && p.nextCheck == nil)
        #expect(p.handle(.mouseDownOutside, now: at(2)) == .none, "nichts mehr abzugeben")
        #expect(p.handle(.hotKey(hasCard: true), now: at(3)) == .take)
    }

    @Test func textFieldTakesFocusOnlyWithHotKeyFocus() {
        #expect(FocusPolicy.autoFocusTextField(keyboardFocus: true))
        #expect(!FocusPolicy.autoFocusTextField(keyboardFocus: false), "nach einem Mausklick nie von selbst")
    }
}
