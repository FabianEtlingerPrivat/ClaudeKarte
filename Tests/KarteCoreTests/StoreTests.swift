import Foundation
import Testing
@testable import KarteCore

/// Kanal, der die gesendete Antwort festhält.
final class CapturedSink: @unchecked Sendable {
    private let lock = NSLock()
    private var _responses: [HTTPResponse] = []
    lazy var sink: ResponseSink = .capturing { [weak self] r in
        guard let self else { return }
        self.lock.lock(); self._responses.append(r); self.lock.unlock()
    }
    var responses: [HTTPResponse] { lock.lock(); defer { lock.unlock() }; return _responses }
    var bodyJSON: JSONValue? {
        guard let r = responses.first, !r.body.isEmpty else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: r.body)
    }
}

func hook(_ event: HookEvent, session: String = "s1", tool: String? = nil, input: String? = nil,
          cwd: String? = "/Users/x/projekt", toolUseID: String? = nil, agentID: String? = nil,
          message: String? = nil, last: String? = nil) -> HookInput {
    var h = HookInput(sessionID: session, event: event, cwd: cwd)
    h.toolName = tool
    h.toolInput = input.flatMap { try? JSONDecoder().decode(JSONValue.self, from: Data($0.utf8)) }
    h.toolUseID = toolUseID
    h.agentID = agentID
    h.agentType = agentID != nil ? "Explore" : nil
    h.message = message
    h.lastAssistantMessage = last
    return h
}

let bashLS = "{\"command\":\"ls -la\",\"description\":\"Liste\"}"
let askJSON = """
{"questions":[{"question":"Welche Farbe?","header":"Farbe","options":[{"label":"Rot"},{"label":"Grün"},{"label":"Blau"}],"multiSelect":false},
 {"question":"Welche Extras?","header":"Extras","options":[{"label":"A"},{"label":"B"}],"multiSelect":true}]}
"""

/// Lässt laufende Main-Actor-Tasks fertig werden.
@MainActor
func settle(_ ms: Int = 30) async {
    try? await Task.sleep(for: .milliseconds(ms))
}

@Suite("Zustand", .serialized)
@MainActor
struct StoreTests {
    @Test func permissionWaitsForClickThenAllows() async throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        #expect(c.responses.isEmpty, "keine Antwort ohne Klick")
        let item = try #require(store.current)
        guard case .permission(let card) = item.kind else { Issue.record("falscher Typ"); return }
        #expect(card.summary == "ls -la")
        #expect(card.title == "Befehl ausführen")
        #expect(card.danger == nil)
        #expect(store.sessions["s1"]?.phase == .waiting)
        #expect(store.sessions["s1"]?.projectName == "projekt")
        #expect(store.allow(item.id))
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "allow")
        #expect(store.queue.isEmpty)
        #expect(store.allow(item.id) == false, "zweiter Klick ändert nichts")
        #expect(c.responses.count == 1)
    }

    @Test func denySendsMessage() throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        let id = try #require(store.current?.id)
        #expect(store.deny(id))
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "deny")
        #expect(c.bodyJSON?["hookSpecificOutput"]?["decision"]?["message"]?.stringValue == "Abgelehnt in ClaudeKarte.")
    }

    @Test func timeoutPassesThroughNeverAllows() async throws {
        let store = KarteStore(config: StoreConfig(holdTimeout: .milliseconds(50)))
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.queue.isEmpty)
        #expect(c.responses.count == 1)
        #expect(c.responses.first?.status == 200)
        #expect(c.responses.first?.body.isEmpty == true, "Timeout = leere Antwort, keine Freigabe")
        #expect(store.recentResolutions.last?.resolution == .passedThrough(.timeout))
    }

    @Test func clientHangupRemovesCard() async throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        #expect(store.queue.count == 1)
        c.sink.clientClosed()
        await settle()
        #expect(store.queue.isEmpty)
        #expect(c.responses.isEmpty)
        #expect(store.recentResolutions.last?.resolution == .passedThrough(.clientGone))
    }

    @Test func queueKeepsOrderAcrossSessions() throws {
        let store = KarteStore()
        let a = CapturedSink(), b = CapturedSink(), q = CapturedSink()
        store.receivePermission(hook(.permissionRequest, session: "s1", tool: "Bash", input: bashLS), sink: a.sink)
        store.receivePermission(hook(.permissionRequest, session: "s2", tool: "Write", input: "{\"file_path\":\"/tmp/x\",\"content\":\"y\"}", cwd: "/p/zwei"), sink: b.sink)
        store.receiveQuestion(hook(.preToolUse, session: "s1", tool: "AskUserQuestion", input: askJSON), sink: q.sink)
        #expect(store.queue.map(\.sessionID) == ["s1", "s2", "s1"])
        #expect(store.sessions.count == 2)
        let first = try #require(store.current)
        store.deny(first.id)
        #expect(store.current?.sessionID == "s2")
        #expect(store.current?.projectName == "zwei")
        guard case .permission(let card) = store.current?.kind else { Issue.record(); return }
        #expect(card.title == "Datei schreiben")
        #expect(card.summary == "/tmp/x")
    }

    @Test func questionAnswerEchoesQuestions() throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: askJSON, toolUseID: "tu1"), sink: c.sink)
        let item = try #require(store.current)
        guard case .question(let card) = item.kind else { Issue.record(); return }
        #expect(card.questions.count == 2)
        #expect(card.questions[1].multiSelect)
        // Unvollständige Antworten werden nicht angenommen.
        #expect(store.answer(item.id, answers: ["Welche Farbe?": "Grün"]) == false)
        #expect(store.answer(item.id, answers: ["Welche Farbe?": "Grün", "Welche Extras?": "  "]) == false)
        #expect(store.answer(item.id, answers: ["Welche Farbe?": "Grün", "Falsche Frage": "x"]) == false)
        #expect(store.allow(item.id) == false, "Frage kann nicht pauschal erlaubt werden")
        #expect(c.responses.isEmpty)
        #expect(store.answer(item.id, answers: ["Welche Farbe?": "Grün", "Welche Extras?": "A, B"]))
        let hso = try #require(c.bodyJSON?["hookSpecificOutput"])
        #expect(hso["permissionDecision"]?.stringValue == "allow")
        #expect(hso["updatedInput"]?["answers"]?["Welche Farbe?"]?.stringValue == "Grün")
        #expect(hso["updatedInput"]?["answers"]?["Welche Extras?"]?.stringValue == "A, B")
        let original = try JSONDecoder().decode(JSONValue.self, from: Data(askJSON.utf8))
        #expect(hso["updatedInput"]?["questions"] == original["questions"])
    }

    @Test func invalidQuestionPassesThrough() {
        let store = KarteStore()
        let c = CapturedSink()
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: "{\"questions\":[]}"), sink: c.sink)
        #expect(store.queue.isEmpty)
        #expect(c.responses.first?.body.isEmpty == true)
        let d = CapturedSink()
        store.receiveQuestion(hook(.preToolUse, tool: "Bash", input: bashLS), sink: d.sink)
        #expect(store.queue.isEmpty)
        #expect(d.responses.count == 1)
    }

    @Test func permissionForAskUserQuestionIsNotDuplicated() {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "AskUserQuestion", input: askJSON), sink: c.sink)
        #expect(store.queue.isEmpty)
        #expect(c.responses.first?.body.isEmpty == true)
    }

    @Test func passThroughLeavesDecisionToClaude() throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        #expect(store.passThrough(try #require(store.current?.id)))
        #expect(c.responses.first?.body.isEmpty == true)
    }

    @Test func postToolUseMeansDecidedElsewhere() throws {
        let store = KarteStore()
        let c = CapturedSink(), q = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: askJSON, toolUseID: "tu9"), sink: q.sink)
        // Anderes Werkzeug: nichts passiert.
        store.receiveStatus(hook(.postToolUse, tool: "Bash", input: "{\"command\":\"pwd\"}"))
        #expect(store.queue.count == 2)
        store.receiveStatus(hook(.postToolUse, tool: "Bash", input: bashLS))
        #expect(store.queue.count == 1)
        #expect(c.responses.first?.body.isEmpty == true)
        store.receiveStatus(hook(.postToolUse, tool: "AskUserQuestion", input: askJSON, toolUseID: "tu9"))
        #expect(store.queue.isEmpty)
    }

    @Test func userPromptAndStopClearSession() throws {
        let store = KarteStore()
        let a = CapturedSink(), b = CapturedSink()
        store.receivePermission(hook(.permissionRequest, session: "s1", tool: "Bash", input: bashLS), sink: a.sink)
        store.receivePermission(hook(.permissionRequest, session: "s2", tool: "Bash", input: bashLS), sink: b.sink)
        store.receiveStatus(hook(.userPromptSubmit, session: "s1"))
        #expect(store.queue.map(\.sessionID) == ["s2"], "nur die eigene Sitzung")
        #expect(a.responses.first?.body.isEmpty == true)
        store.receiveStatus(hook(.stop, session: "s2", last: "Alles erledigt."))
        #expect(store.queue.isEmpty)
        #expect(store.finished?.summary == "Alles erledigt.")
    }

    @Test func sessionLifecycleAndStatus() {
        let store = KarteStore()
        store.receiveStatus(hook(.sessionStart))
        #expect(store.sessions["s1"]?.phase == .idle)
        store.receiveStatus(hook(.userPromptSubmit))
        #expect(store.sessions["s1"]?.phase == .working)
        store.receiveStatus(hook(.preToolUse, tool: "Bash", input: bashLS))
        #expect(store.sessions["s1"]?.currentTool == "Bash")
        store.receiveStatus(hook(.postToolUse, tool: "Bash", input: bashLS))
        #expect(store.sessions["s1"]?.currentTool == nil)
        store.receiveStatus(hook(.notification, message: "Claude is waiting for your input"))
        #expect(store.sessions["s1"]?.phase == .waiting)
        #expect(store.sessions["s1"]?.waitingMessage == "Claude is waiting for your input")
        store.receiveStatus(hook(.stop, last: String(repeating: "Wort ", count: 200)))
        #expect(store.sessions["s1"]?.phase == .done)
        #expect((store.finished?.summary.count ?? 0) <= 224, "gekürzt")
        store.receiveStatus(hook(.userPromptSubmit))
        #expect(store.finished == nil, "eigene Eingabe klappt die Karte ein")
        store.receiveStatus(hook(.stop, last: "Fertig."))
        store.receiveStatus(hook(.sessionEnd))
        #expect(store.sessions.isEmpty)
        #expect(store.finished?.summary == "Fertig.", "Fertig-Karte bleibt nach dem Sitzungsende stehen")
        #expect(store.isModConnected(sessionID: "s1") == false)
    }

    @Test func subagentToolsDoNotOverrideMainTool() {
        let store = KarteStore()
        store.receiveStatus(hook(.preToolUse, tool: "Bash", input: bashLS))
        store.receiveStatus(hook(.preToolUse, tool: "Grep", input: "{}", cwd: "/elsewhere", agentID: "a1"))
        #expect(store.sessions["s1"]?.currentTool == "Bash")
        #expect(store.sessions["s1"]?.projectName == "projekt")
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS, agentID: "a1"), sink: c.sink)
        #expect(store.current?.agentType == "Explore")
        #expect(store.current?.sessionID == "s1")
    }

    @Test func dangerousCommandIsMarked() throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: "{\"command\":\"rm -rf build\"}"), sink: c.sink)
        guard case .permission(let card) = store.current?.kind else { Issue.record(); return }
        #expect(card.danger == "rm -rf")
    }

    @Test func shutdownNeverAllows() {
        let store = KarteStore()
        let a = CapturedSink(), b = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: a.sink)
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: askJSON), sink: b.sink)
        store.shutdown()
        #expect(store.queue.isEmpty)
        #expect(a.responses.first?.body.isEmpty == true)
        #expect(b.responses.first?.body.isEmpty == true)
    }

    @Test func modMessagesAreDelivered() async throws {
        var clock = Date(timeIntervalSince1970: 1000)
        let store = KarteStore(now: { clock })
        #expect(store.sendReply(sessionID: "s1", text: "Hallo") == false, "ohne Mod keine Nachricht")
        // Mod fragt an und wartet.
        let poll = CapturedSink()
        store.pollMessage(sessionID: "s1", wait: .seconds(5), sink: poll.sink)
        #expect(store.isModConnected(sessionID: "s1"))
        #expect(poll.responses.isEmpty)
        #expect(store.sendReply(sessionID: "s1", text: "  Weiter so  "))
        #expect(poll.bodyJSON?["text"]?.stringValue == "Weiter so")
        // Nachricht ohne wartenden Abruf landet im Postfach.
        #expect(store.sendReply(sessionID: "s1", text: "Zweite"))
        let poll2 = CapturedSink()
        store.pollMessage(sessionID: "s1", wait: .seconds(5), sink: poll2.sink)
        #expect(poll2.bodyJSON?["text"]?.stringValue == "Zweite")
        // Leeres Warten endet mit 204.
        let poll3 = CapturedSink()
        store.pollMessage(sessionID: "s1", wait: .milliseconds(50), sink: poll3.sink)
        try await Task.sleep(for: .milliseconds(200))
        #expect(poll3.responses.first?.status == 204)
        // Nach einer Minute ohne Abruf gilt der Mod als getrennt.
        clock = clock.addingTimeInterval(120)
        #expect(store.isModConnected(sessionID: "s1") == false)
        #expect(store.sendReply(sessionID: "s1", text: "zu spät") == false)
    }

    @Test func emptyRepliesAreRejected() {
        let store = KarteStore()
        let poll = CapturedSink()
        store.pollMessage(sessionID: "s1", wait: .seconds(1), sink: poll.sink)
        #expect(store.sendReply(sessionID: "s1", text: "   ") == false)
        #expect(poll.responses.isEmpty)
        store.shutdown()
    }

    @Test func newerPollReplacesOlder() {
        let store = KarteStore()
        let a = CapturedSink(), b = CapturedSink()
        store.pollMessage(sessionID: "s1", wait: .seconds(5), sink: a.sink)
        store.pollMessage(sessionID: "s1", wait: .seconds(5), sink: b.sink)
        #expect(a.responses.first?.status == 204)
        #expect(store.sendReply(sessionID: "s1", text: "x"))
        #expect(b.bodyJSON?["text"]?.stringValue == "x")
    }
}

@Suite("Gefahr-Erkennung")
struct DangerTests {
    @Test(arguments: [
        ("rm -rf /", "rm -rf"), ("rm -fr build", "rm -rf"), ("rm -r -f x", "rm -rf"), ("rm -Rf x", "rm -rf"),
        ("rm --recursive --force x", "rm -rf"), ("cd x && rm -rf y", "rm -rf"), ("/bin/rm -rf x", "rm -rf"),
        ("echo $(rm -rf x)", "rm -rf"), ("bash -c \"rm -rf x\"", "rm -rf"),
        ("sudo ls", "sudo"), ("ls; sudo reboot", "sudo"),
        ("git push --force", "git push --force"), ("git push -f origin main", "git push --force"),
        ("git push origin +main", "git push --force"), ("git push --force-with-lease", "git push --force"),
        ("git -C repo push --force", "git push --force"),
        ("git reset --hard HEAD~1", "git reset --hard"), ("git -c a=b reset --hard", "git reset --hard"),
    ])
    func dangerous(_ command: String, _ reason: String) {
        #expect(DangerDetector.assess(command: command) == reason)
    }

    @Test(arguments: [
        "ls -la", "rm file.txt", "rm -r dir", "rm -f file", "git push", "git push origin main", "git reset --soft HEAD~1",
        "echo 'sudo is a word'", "grep -rf pattern .", "npm run build", "git status", "echo pseudo",
    ])
    func harmless(_ command: String) {
        #expect(DangerDetector.assess(command: command) == nil)
    }

    @Test func onlyBashIsChecked() {
        #expect(DangerDetector.assess(toolName: "Write", toolInput: .object(["command": .string("rm -rf /")])) == nil)
    }
}

@Suite("Anzeigetext")
struct TextToolsTests {
    @Test func truncatesLongText() {
        let t = TextTools.display(String(repeating: "a", count: 1000), maxChars: 100)
        #expect(t.count <= 102)
        #expect(t.hasSuffix("…"))
    }

    @Test func limitsLines() {
        let t = TextTools.display((1...30).map(String.init).joined(separator: "\n"), maxLines: 3)
        #expect(t == "1\n2\n3 …")
    }

    @Test func removesControlAndBidiCharacters() {
        let t = TextTools.display("a\u{1B}[31mb\u{202E}c")
        #expect(!t.contains("\u{1B}"))
        #expect(!t.contains("\u{202E}"))
    }

    @Test func projectName() {
        #expect(TextTools.projectName(cwd: "/Users/x/Projekte/claude-karte") == "claude-karte")
        #expect(TextTools.projectName(cwd: nil) == "Claude")
    }
}

@Suite("Status mehrerer Sitzungen")
@MainActor
struct MultiSessionTests {
    @Test func statusTextsPerPhase() {
        let store = KarteStore()
        store.receiveStatus(hook(.sessionStart, session: "a"))
        #expect(store.sessions["a"]?.statusText == "bereit")
        store.receiveStatus(hook(.preToolUse, session: "a", tool: "Bash", input: bashLS))
        #expect(store.sessions["a"]?.statusText == "arbeitet · führt `ls -la` aus", "v3: mit Ziel")
        store.receiveStatus(hook(.notification, session: "a", message: "Claude is waiting for your input"))
        #expect(store.sessions["a"]?.statusText == "wartet auf dich")
        #expect(store.sessions["a"]?.detailText == "Claude is waiting for your input")
        store.receiveStatus(hook(.stop, session: "a", last: "Erledigt."))
        #expect(store.sessions["a"]?.statusText == "fertig")
        #expect(store.sessions["a"]?.detailText == "Erledigt.")
    }

    @Test func sessionsAreIndependentAndSortedByActivity() {
        var t = Date(timeIntervalSince1970: 0)
        let store = KarteStore(now: { t })
        store.receiveStatus(hook(.sessionStart, session: "a", cwd: "/p/eins"))
        t += 10
        store.receiveStatus(hook(.sessionStart, session: "b", cwd: "/p/zwei"))
        t += 10
        store.receiveStatus(hook(.userPromptSubmit, session: "a", cwd: "/p/eins"))
        #expect(store.sortedSessions.map(\.id) == ["a", "b"])
        #expect(store.sessions["a"]?.phase == .working)
        #expect(store.sessions["b"]?.phase == .idle)
        store.receiveStatus(hook(.stop, session: "b", cwd: "/p/zwei", last: "B fertig"))
        #expect(store.finished?.sessionID == "b")
        #expect(store.finished?.projectName == "zwei")
        // Eine neue Eingabe in A lässt die Fertig-Karte von B stehen.
        store.receiveStatus(hook(.userPromptSubmit, session: "a", cwd: "/p/eins"))
        #expect(store.finished?.sessionID == "b")
        // Ein Stop von A ersetzt sie.
        store.receiveStatus(hook(.stop, session: "a", cwd: "/p/eins", last: "A fertig"))
        #expect(store.finished?.summary == "A fertig")
        #expect(store.sessions["b"]?.lastSummary == "B fertig", "letzte Antwort bleibt je Sitzung erhalten")
    }

    @Test func relativeTime() {
        let now = Date(timeIntervalSince1970: 100_000)
        #expect(RelativeTime.text(from: now, now: now) == "gerade eben")
        #expect(RelativeTime.text(from: now - 120, now: now) == "vor 2 min")
        #expect(RelativeTime.text(from: now - 7200, now: now) == "vor 2 h")
        #expect(RelativeTime.text(from: now - 200_000, now: now) == "vor 2 d")
    }
}
