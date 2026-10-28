import Foundation

/// Verteilt geprüfte Anfragen an den `KarteStore`.
///
/// Wege (alle mit `?t=<Token>`):
/// - `POST /hook/permission` – `PermissionRequest`, wartet auf Klick
/// - `POST /hook/ask`        – `PreToolUse` für `AskUserQuestion`, wartet auf Auswahl
/// - `POST /hook/status`     – alle übrigen Ereignisse, sofort leere Antwort
/// - `GET  /mod/next?session=<id>&wait=<s>` – Nachrichten für den Mod
/// - `POST /statusline`      – JSON der Statuszeile (v3: Nutzungslimits), sofort leere Antwort
/// - `GET  /test/state`, `POST /test/act` – nur wenn die Test-Schnittstelle eingeschaltet ist
public final class HookRouter: HookRequestHandler, @unchecked Sendable {
    private let store: KarteStore
    public let testAPIEnabled: Bool
    /// Signiert Nachrichten an den Mod (dieselbe Instanz wie im Server).
    public let modAuth: ModAuth?
    /// Bedienzustand der Karten; die Test-Aktion `key` läuft hier durch wie die echte Tastatur.
    private let interaction: CardInteraction?
    /// Sitzungen aus diesen Ordnern (OpenBot-Agenten) bekommen weder Karte noch Status.
    private let ignored: IgnoredProjects

    public init(store: KarteStore, testAPIEnabled: Bool = false, modAuth: ModAuth? = nil, interaction: CardInteraction? = nil,
                ignored: IgnoredProjects = .none) {
        self.store = store
        self.testAPIEnabled = testAPIEnabled
        self.modAuth = modAuth
        self.interaction = interaction
        self.ignored = ignored
    }

    public func handle(_ request: HTTPRequest, sink: ResponseSink) {
        switch (request.method, request.path) {
        case ("POST", "/hook/permission"), ("POST", "/hook/ask"), ("POST", "/hook/status"):
            handleHook(request, sink: sink)
        case ("GET", "/mod/next"):
            handleModPoll(request, sink: sink)
        case ("POST", "/statusline"):
            // Fail-open: die Statuszeile wartet nie auf die App; kaputte Daten werden still verworfen.
            sink.send(.ok)
            guard let root = try? JSONDecoder().decode(JSONValue.self, from: request.body), case .object = root else { return }
            onMain { $0.receiveStatusLine(root) }
        case ("GET", "/test/state") where testAPIEnabled:
            onMain { store in sink.send(.json(TestAPI.state(store))) }
        case ("POST", "/test/act") where testAPIEnabled:
            let interaction = self.interaction
            onMain { store in sink.send(TestAPI.act(store, body: request.body, interaction: interaction)) }
        case (_, "/hook/permission"), (_, "/hook/ask"), (_, "/hook/status"), (_, "/mod/next"), (_, "/statusline"):
            sink.send(HTTPResponse(status: 405))
        default:
            sink.send(.notFound)
        }
    }

    private func handleHook(_ request: HTTPRequest, sink: ResponseSink) {
        let input: HookInput
        do {
            input = try HookInput.parse(request.body)
        } catch {
            // Nicht-2xx: Claude Code wertet das als nicht-blockierenden Fehler und macht normal weiter.
            sink.send(HTTPResponse(status: 422))
            return
        }
        if ignored.contains(cwd: input.cwd) {
            // Leere Antwort: Claude Code entscheidet wie ohne Hook (bei OpenBot dessen eigene Freigabe).
            sink.send(.ok)
            return
        }
        switch request.path {
        case "/hook/permission":
            guard input.event == .permissionRequest else { sink.send(HTTPResponse(status: 422)); return }
            onMain { $0.receivePermission(input, sink: sink) }
        case "/hook/ask":
            guard input.event == .preToolUse else { sink.send(HTTPResponse(status: 422)); return }
            onMain { $0.receiveQuestion(input, sink: sink) }
        default:
            guard input.event != .permissionRequest else { sink.send(HTTPResponse(status: 422)); return }
            // Erst antworten, dann den Zustand aktualisieren: Claude Code soll nie auf die Anzeige warten.
            sink.send(.ok)
            onMain { $0.receiveStatus(input) }
        }
    }

    private func handleModPoll(_ request: HTTPRequest, sink: ResponseSink) {
        guard let session = request.query["session"], !session.isEmpty, session.count <= HookInput.maxIdentifierLength,
              session.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            sink.send(HTTPResponse(status: 400))
            return
        }
        let seconds = Int(request.query["wait"] ?? "") ?? 25
        let wait = Duration.seconds(max(0, min(seconds, 25)))
        var target = sink
        if let nonce = request.query["n"], let modAuth {
            // Challenge-Response: die Antwort trägt eine Signatur, die nur mit dem Token entsteht.
            target = ResponseSink.mapping(sink) { response in
                guard response.status == 200,
                      let body = try? JSONDecoder().decode(JSONValue.self, from: response.body),
                      let text = body["text"]?.stringValue else { return response }
                let sig = modAuth.sign(text: text, nonce: nonce, session: session)
                return .json(HookReply.encode(["text": .string(text), "sig": .string(sig)]))
            }
        }
        let finalSink = target
        onMain { $0.pollMessage(sessionID: session, wait: wait, sink: finalSink) }
    }

    /// Reihenfolge bleibt erhalten (FIFO über die Main-Queue).
    private func onMain(_ work: @escaping @MainActor (KarteStore) -> Void) {
        let store = self.store
        DispatchQueue.main.async {
            MainActor.assumeIsolated { work(store) }
        }
    }
}

/// Test-Schnittstelle für den automatischen Ende-zu-Ende-Test.
/// Nur aktiv, wenn die App mit `--test-api` gestartet wird. Sie löst dieselben
/// Aktionen aus wie die Knöpfe der Karte.
enum TestAPI {
    @MainActor
    static func state(_ store: KarteStore) -> Data {
        let items: [JSONValue] = store.queue.map { item in
            var o: [String: JSONValue] = ["id": .string(item.id.uuidString), "session_id": .string(item.sessionID),
                                          "selected": .bool(item.id == store.current?.id)]
            switch item.kind {
            case .permission(let card):
                o["kind"] = .string("permission")
                o["tool"] = .string(card.toolName)
                o["summary"] = .string(card.summary)
                o["danger"] = card.danger.map(JSONValue.string) ?? .null
                o["always_allow"] = card.alwaysAllow.map { .array($0.rules.map(JSONValue.string)) } ?? .null
            case .plan(let card):
                o["kind"] = .string("plan")
                o["title"] = .string(card.title)
                o["plan"] = .string(String(card.plan.prefix(2000)))
            case .question(let card):
                o["kind"] = .string("question")
                o["questions"] = .array(card.questions.map { q in
                    .object(["question": .string(q.question), "multiSelect": .bool(q.multiSelect),
                             "options": .array(q.options.map { .string($0.label) })])
                })
            }
            return .object(o)
        }
        let sessions: [JSONValue] = store.sortedSessions.map { s in
            .object(["id": .string(s.id), "phase": .string(s.phase.rawValue), "project": .string(s.projectName),
                     "mod": .bool(store.isModConnected(sessionID: s.id))])
        }
        let resolved: [JSONValue] = store.recentResolutions.suffix(10).map { entry in
            let text: String
            switch entry.resolution {
            case .allowed: text = "allowed"
            case .allowedAlways: text = "allowedAlways"
            case .denied: text = "denied"
            case .answered: text = "answered"
            case .cancelled: text = "cancelled"
            case .stopped: text = "stopped"
            case .revised: text = "revised"
            case .passedThrough(let reason): text = "passedThrough:\(reason.rawValue)"
            }
            return .object(["id": .string(entry.id.uuidString), "resolution": .string(text)])
        }
        var root: [String: JSONValue] = ["pending": .array(items), "sessions": .array(sessions), "resolved": .array(resolved),
                                         "selected": store.current.map { .string($0.id.uuidString) } ?? .null]
        if let f = store.finished {
            root["finished"] = .object(["session_id": .string(f.sessionID), "summary": .string(f.summary)])
        }
        if let u = store.usage {
            root["usage"] = .object(["five_hour": u.fiveHour.map { .number($0.percent) } ?? .null,
                                     "seven_day": u.sevenDay.map { .number($0.percent) } ?? .null])
        }
        return HookReply.encode(root)
    }

    @MainActor
    static func act(_ store: KarteStore, body: Data, interaction: CardInteraction? = nil) -> HTTPResponse {
        guard let v = try? JSONDecoder().decode(JSONValue.self, from: body), let action = v["action"]?.stringValue else {
            return HTTPResponse(status: 400)
        }
        if action == "key" {
            return key(v, store: store, interaction: interaction)
        }
        if action == "reply" {
            guard let sid = v["session_id"]?.stringValue, let text = v["text"]?.stringValue else { return HTTPResponse(status: 400) }
            return store.sendReply(sessionID: sid, text: text) ? .ok : HTTPResponse(status: 409)
        }
        guard let idText = v["id"]?.stringValue, let id = UUID(uuidString: idText) else { return HTTPResponse(status: 400) }
        let ok: Bool
        switch action {
        case "allow": ok = store.allow(id)
        case "allow-always": ok = store.allowAlways(id)
        case "plan-approve":
            guard case .plan? = store.queue.first(where: { $0.id == id })?.kind else { return HTTPResponse(status: 409) }
            ok = store.allow(id)
        case "plan-feedback":
            guard let text = v["text"]?.stringValue else { return HTTPResponse(status: 400) }
            ok = store.revisePlan(id, feedback: text)
        case "deny": ok = store.deny(id)
        case "terminal": ok = store.passThrough(id)
        case "select": ok = store.select(id)
        case "stop": ok = store.denyAndStop(id)
        case "cancel": ok = store.cancelQuestion(id)
        case "answer":
            let answers = (v["answers"]?.objectValue ?? [:]).compactMapValues(\.stringValue)
            ok = store.answer(id, answers: answers)
        default: return HTTPResponse(status: 400)
        }
        return ok ? .ok : HTTPResponse(status: 409)
    }

    /// `{"action":"key","key":"down"}`, optional `"repeat": true` und `"phase": "press" | "down" | "up"`.
    /// Halten: `phase: down`, warten, `phase: up` (erlaubt wird erst beim Loslassen).
    /// Wirkt auf die vorn gezeigte Karte wie die Tastatur, inklusive Sperre und Halten.
    @MainActor
    static func key(_ v: JSONValue, store: KarteStore, interaction: CardInteraction?) -> HTTPResponse {
        guard let interaction, let name = v["key"]?.stringValue, let key = CardKeyboard.Key(name: name) else {
            return HTTPResponse(status: 400)
        }
        let phase = v["phase"]?.stringValue ?? "press"
        guard ["press", "down", "up"].contains(phase) else { return HTTPResponse(status: 400) }
        guard store.current != nil else { return HTTPResponse(status: 409) }
        var commands: [CardKeyboard.Command] = []
        if phase != "up" { commands.append(interaction.keyDown(key, isRepeat: v["repeat"]?.boolValue ?? false)) }
        if phase != "down" { commands.append(interaction.keyUp(key)) }
        return .json(HookReply.encode(["commands": .array(commands.map { .string($0.name) })]))
    }
}
