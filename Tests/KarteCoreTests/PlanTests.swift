import Foundation
import Testing
@testable import KarteCore

let samplePlan = """
# Plan: Fokus-Fehler beheben

Kurz: Die Karte gibt den Fokus **sofort** ab.

## Schritte
1. `FocusPolicy` in KarteCore
2. App anbinden
   mit globalem Monitor
   - Unterpunkt
- [ ] Handtest
- [x] Tests

| Fall | Erwartung |
| --- | :---: |
| a | landet im Terminal |
| b \\| c | ebenso | zu viel |

```swift
let x = 1
    eingerückt
```

> Hinweis: nichts
> Zweite Zeile

---
Ende
"""

/// v3 (C): Plan-Karte.
@Suite("Plan-Karte: Markdown")
struct PlanMarkdownTests {
    @Test func parsesAllBlockKinds() {
        let blocks = PlanMarkdown.blocks(samplePlan)
        #expect(blocks == [
            .heading(level: 1, text: "Plan: Fokus-Fehler beheben"),
            .paragraph("Kurz: Die Karte gibt den Fokus **sofort** ab."),
            .heading(level: 2, text: "Schritte"),
            .listItem(depth: 0, marker: "1.", text: "`FocusPolicy` in KarteCore"),
            .listItem(depth: 0, marker: "2.", text: "App anbinden mit globalem Monitor"),
            .listItem(depth: 1, marker: "•", text: "Unterpunkt"),
            .listItem(depth: 0, marker: "☐", text: "Handtest"),
            .listItem(depth: 0, marker: "☑", text: "Tests"),
            .table(header: ["Fall", "Erwartung"], rows: [["a", "landet im Terminal"], ["b | c", "ebenso"]]),
            .code(language: "swift", text: "let x = 1\n    eingerückt"),
            .quote("Hinweis: nichts Zweite Zeile"),
            .rule,
            .paragraph("Ende"),
        ])
    }

    @Test func unclosedFenceRunsToTheEnd() {
        #expect(PlanMarkdown.blocks("Text\n```\na\nb") == [.paragraph("Text"), .code(language: nil, text: "a\nb")])
    }

    @Test func notEverythingIsMarkup() {
        #expect(PlanMarkdown.blocks("#hashtag\n2026. war gut\n-nicht\n| kein | Tisch |") == [
            .paragraph("#hashtag 2026. war gut -nicht | kein | Tisch |"),
        ])
        #expect(PlanMarkdown.blocks("## Titel ##") == [.heading(level: 2, text: "Titel")])
        #expect(PlanMarkdown.blocks("* * *") == [.rule])
    }

    @Test func deepListsAreCapped() {
        #expect(PlanMarkdown.blocks("            - tief") == [.listItem(depth: 3, marker: "•", text: "tief")])
    }

    @Test func titleIsFirstHeadingOrLine() {
        #expect(PlanMarkdown.title(samplePlan) == "Plan: Fokus-Fehler beheben")
        #expect(PlanMarkdown.title("\n\nErst das, dann jenes") == "Erst das, dann jenes")
        #expect(PlanMarkdown.title("```\ncode\n```") == "Plan")
    }

    @Test func cardSanitizesAndClips() {
        let card = PlanCard.make(plan: "# Titel\u{202E}\n" + String(repeating: "x", count: PlanCard.maxChars + 50))
        #expect(card.title == "Titel\u{FFFD}")
        #expect(card.hiddenCharacters == 50 + "# Titel\u{FFFD}\n".count)
        #expect(card.plan.count == PlanCard.maxChars)
    }

    @Test func feedbackMessageKeepsClaudeInPlanMode() {
        let m = PlanCard.feedbackMessage("  Bitte ohne Tests  ")
        #expect(m.hasSuffix("\n\nBitte ohne Tests"))
        #expect(m.contains("Bleib im Plan-Modus"))
        #expect(PlanCard.feedbackMessage(String(repeating: "y", count: 9000)).hasSuffix(String(repeating: "y", count: PlanCard.maxFeedback)))
    }

    @Test func panelGrowsForPlans() {
        #expect(NotchGeometry.panelHeight(screenHeight: 982, plan: false) == 720)
        #expect(NotchGeometry.panelHeight(screenHeight: 982, plan: true) == 982 * 0.7 + 120)
        #expect(NotchGeometry.panelHeight(screenHeight: 700, plan: true) == 700, "nie höher als der Bildschirm")
        #expect(NotchGeometry.planScrollHeight(screenHeight: 982) == 982 * 0.7 - 170)
        #expect(NotchGeometry.planScrollHeight(screenHeight: 300) == 200)
    }
}

@Suite("Plan-Karte: Store und Tastatur", .serialized)
@MainActor
struct PlanStoreTests {
    func receivePlan(_ store: KarteStore, _ plan: String = samplePlan) -> CapturedSink {
        let c = CapturedSink()
        let body = String(data: try! JSONEncoder().encode(["plan": plan]), encoding: .utf8)!
        store.receivePermission(hook(.permissionRequest, tool: "ExitPlanMode", input: body), sink: c.sink)
        return c
    }

    @Test func exitPlanModeBecomesPlanCard() throws {
        let store = KarteStore()
        _ = receivePlan(store)
        guard case .plan(let card) = try #require(store.current).kind else { Issue.record("keine Plan-Karte"); return }
        #expect(card.title == "Plan: Fokus-Fehler beheben")
        #expect(MenuModel.make(store: store).sessions[0].cards[0].title == "Plan: Plan: Fokus-Fehler beheben")
        // Ohne Plan-Text bleibt es die normale Freigabe.
        let other = KarteStore()
        other.receivePermission(hook(.permissionRequest, tool: "ExitPlanMode", input: "{}"), sink: CapturedSink().sink)
        guard case .permission? = other.current?.kind else { Issue.record("Freigabe erwartet"); return }
    }

    @Test func approveAllows() throws {
        let store = KarteStore()
        let c = receivePlan(store)
        #expect(store.allow(try #require(store.current?.id)))
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "allow")
    }

    @Test func reviseDeniesWithFeedback() throws {
        let store = KarteStore()
        let c = receivePlan(store)
        let id = try #require(store.current?.id)
        #expect(!store.revisePlan(id, feedback: "   "), "leeres Feedback schickt nichts")
        #expect(c.responses.isEmpty)
        #expect(store.revisePlan(id, feedback: "Bitte zuerst die Tests"))
        let decision = c.bodyJSON?["hookSpecificOutput"]?["decision"]
        #expect(decision?["behavior"]?.stringValue == "deny")
        #expect(decision?["message"]?.stringValue == PlanCard.feedbackMessage("Bitte zuerst die Tests"))
        #expect(decision?["interrupt"] == nil, "Claude hält nicht an, sondern überarbeitet")
        #expect(store.recentResolutions.last?.resolution == .revised)
        #expect(store.sessions["s1"]?.phase == .working)
    }

    @Test func reviseOnlyForPlans() throws {
        let store = KarteStore()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        #expect(!store.revisePlan(try #require(store.current?.id), feedback: "x"))
    }

    @Test func stopAndTerminalWorkOnPlans() throws {
        let store = KarteStore()
        let c = receivePlan(store)
        #expect(store.denyAndStop(try #require(store.current?.id)))
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["interrupt"]?.boolValue == true)
        let d = receivePlan(store)
        #expect(store.passThrough(try #require(store.current?.id)))
        #expect(d.responses.first?.body.isEmpty == true)
    }

    let shown = Date(timeIntervalSince1970: 1000)
    var later: Date { shown.addingTimeInterval(1) }

    @Test func keyboardDefaultsToReviseAndApprovesOnlyByHolding() {
        let plan = PendingKind.plan(PlanCard.make(plan: samplePlan))
        var k = CardKeyboard()
        #expect(k.choice == .deny, "Vorauswahl ist Überarbeiten")
        #expect(k.keyDown(.up, isRepeat: false, card: plan, shownAt: shown, now: later) == .moved)
        #expect(k.choice == .allow)
        #expect(k.keyDown(.enter, isRepeat: false, card: plan, shownAt: shown, now: later) == .holdStarted, "nie ein Tastendruck")
        #expect(k.keyUp(.enter, shownAt: shown, now: later.addingTimeInterval(0.4)) == .holdCancelled)
        #expect(k.keyDown(.enter, isRepeat: false, card: plan, shownAt: shown, now: later.addingTimeInterval(1)) == .holdStarted)
        #expect(k.keyUp(.enter, shownAt: shown, now: later.addingTimeInterval(2.3)) == .allow)
        for _ in 0..<10 { _ = k.keyDown(.down, isRepeat: true, card: plan, shownAt: shown, now: later) }
        #expect(k.choice == .terminal, "unten kein Umlauf zu Umsetzen")
        #expect(k.keyDown(.escape, isRepeat: false, card: plan, shownAt: shown, now: later) == .stop)
    }

    @Test func enterOnReviseOpensFeedbackField() {
        let plan = PendingKind.plan(PlanCard.make(plan: samplePlan))
        var k = CardKeyboard()
        #expect(k.keyDown(.enter, isRepeat: false, card: plan, shownAt: shown, now: later) == .textFieldOpened)
        #expect(k.isFeedbackActive)
        #expect(k.keyDown(.digit(1), isRepeat: false, card: plan, shownAt: shown, now: later) == .passToTextField)
        #expect(k.keyDown(.enter, isRepeat: false, card: plan, shownAt: shown, now: later) == .ignored, "leer: nichts")
        k.feedbackText = " Schritt 2 weglassen "
        #expect(k.keyDown(.enter, isRepeat: false, card: plan, shownAt: shown, now: later) == .revise("Schritt 2 weglassen"))
        #expect(k.keyDown(.escape, isRepeat: false, card: plan, shownAt: shown, now: later) == .textFieldClosed)
        #expect(!k.isFeedbackActive)
        #expect(k.keyDown(.enter, isRepeat: false, card: plan, shownAt: shown.addingTimeInterval(0.2), now: shown.addingTimeInterval(0.3)) == .locked,
                "Sperre nach dem Erscheinen gilt auch hier")
    }

    @Test func interactionRevises() throws {
        let store = KarteStore()
        let ix = CardInteraction(store: store)
        let c = receivePlan(store)
        let id = try #require(store.current?.id)
        #expect(ix.perform(.revise("Kürzer bitte"), on: id))
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["message"]?.stringValue == PlanCard.feedbackMessage("Kürzer bitte"))
    }

    @Test func testAPIPlanActions() throws {
        let store = KarteStore()
        let c = receivePlan(store)
        let state = try JSONDecoder().decode(JSONValue.self, from: TestAPI.state(store))
        let item = try #require(state["pending"]?.arrayValue?.first)
        #expect(item["kind"]?.stringValue == "plan")
        #expect(item["title"]?.stringValue == "Plan: Fokus-Fehler beheben")
        let id = try #require(store.current?.id)
        #expect(TestAPI.act(store, body: Data(#"{"action":"plan-feedback","id":"\#(id.uuidString)"}"#.utf8)).status == 400)
        #expect(TestAPI.act(store, body: Data(#"{"action":"plan-feedback","id":"\#(id.uuidString)","text":"Mehr Tests"}"#.utf8)).status == 200)
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "deny")
        let d = receivePlan(store)
        let next = try #require(store.current?.id)
        #expect(TestAPI.act(store, body: Data(#"{"action":"plan-approve","id":"\#(next.uuidString)"}"#.utf8)).status == 200)
        #expect(d.bodyJSON?["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "allow")
        // plan-approve wirkt nur auf Plan-Karten.
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        let bash = try #require(store.current?.id)
        #expect(TestAPI.act(store, body: Data(#"{"action":"plan-approve","id":"\#(bash.uuidString)"}"#.utf8)).status == 409)
    }
}
