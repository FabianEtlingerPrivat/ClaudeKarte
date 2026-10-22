import Foundation
import Testing
@testable import KarteCore

/// v2: Frage abbrechen und Freigabe „Stoppen“. Beides sind immer Ablehnungen.
@Suite("Abbrechen und Stoppen", .serialized)
@MainActor
struct CancelStopTests {
    @Test func askCancelMatchesDocShapeExactly() throws {
        let expected = #"{"continue":false,"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Der Nutzer hat die Frage abgebrochen."},"stopReason":"Frage in ClaudeKarte abgebrochen."}"#
        #expect(String(decoding: HookReply.askCancel(), as: UTF8.self) == expected)
    }

    @Test func denyAndStopMatchesDocShape() throws {
        let json = try JSONDecoder().decode(JSONValue.self, from: HookReply.permissionDenyAndStop(message: "Halt"))
        let decision = try #require(json["hookSpecificOutput"]?["decision"])
        #expect(json["hookSpecificOutput"]?["hookEventName"]?.stringValue == "PermissionRequest")
        #expect(decision["behavior"]?.stringValue == "deny")
        #expect(decision["message"]?.stringValue == "Halt")
        #expect(decision["interrupt"]?.boolValue == true)
        #expect(decision["updatedInput"] == nil && decision["updatedPermissions"] == nil)
    }

    @Test func cancelQuestionDeniesAndStops() throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: askJSON), sink: c.sink)
        let id = try #require(store.current?.id)
        #expect(store.cancelQuestion(id))
        let body = try #require(c.bodyJSON)
        #expect(body["continue"]?.boolValue == false)
        #expect(body["hookSpecificOutput"]?["permissionDecision"]?.stringValue == "deny")
        #expect(body["hookSpecificOutput"]?["updatedInput"] == nil, "keine Antworten")
        #expect(!String(decoding: c.responses[0].body, as: UTF8.self).contains("allow"))
        #expect(store.queue.isEmpty)
        #expect(store.recentResolutions.last?.resolution == .cancelled)
        #expect(store.sessions["s1"]?.phase == .idle, "Claude hält an, ein Stop-Hook kommt nicht mehr")
        #expect(store.cancelQuestion(id) == false, "zweites Abbrechen ändert nichts")
        #expect(c.responses.count == 1)
    }

    @Test func denyAndStopSendsInterrupt() throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        let id = try #require(store.current?.id)
        #expect(store.denyAndStop(id))
        let decision = try #require(c.bodyJSON?["hookSpecificOutput"]?["decision"])
        #expect(decision["behavior"]?.stringValue == "deny")
        #expect(decision["interrupt"]?.boolValue == true)
        #expect(decision["message"]?.stringValue == store.config.stopMessage)
        #expect(store.recentResolutions.last?.resolution == .stopped)
        #expect(store.sessions["s1"]?.phase == .idle)
    }

    @Test func actionsOnlyFitTheirKind() throws {
        let store = KarteStore()
        let p = CapturedSink(), q = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: p.sink)
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: askJSON), sink: q.sink)
        let perm = store.queue[0].id, question = store.queue[1].id
        #expect(store.cancelQuestion(perm) == false, "Abbrechen gibt es nur bei Fragen")
        #expect(store.denyAndStop(question) == false, "Stoppen gibt es nur bei Freigaben")
        #expect(store.cancelQuestion(UUID()) == false && store.denyAndStop(UUID()) == false)
        #expect(p.responses.isEmpty && q.responses.isEmpty)
        #expect(store.queue.count == 2)
    }

    @Test func pendingCountPerSession() {
        let store = KarteStore()
        store.receivePermission(hook(.permissionRequest, session: "a", tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        store.receivePermission(hook(.permissionRequest, session: "b", tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        store.receiveQuestion(hook(.preToolUse, session: "a", tool: "AskUserQuestion", input: askJSON), sink: CapturedSink().sink)
        #expect(store.pendingCount(sessionID: "a") == 2)
        #expect(store.pendingCount(sessionID: "b") == 1)
        #expect(store.pendingCount(sessionID: "x") == 0)
    }

    /// Kein Weg aus Abbrechen oder Stoppen führt zu einem `allow`, auch wenn der Kanal schon weg ist.
    @Test func neverAllowWhenClientIsGone() async throws {
        let store = KarteStore()
        let c = CapturedSink()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: c.sink)
        let id = try #require(store.current?.id)
        c.sink.clientClosed()
        await settle()
        #expect(store.denyAndStop(id) == false)
        #expect(c.responses.isEmpty)
    }
}

@Suite("Test-API: Abbrechen und Stoppen", .serialized)
@MainActor
final class CancelStopRouterTests {
    var retained: [HookRouter] = []

    func start(testAPI: Bool = true) throws -> (KarteStore, HookServer, UInt16) {
        let store = KarteStore()
        let router = HookRouter(store: store, testAPIEnabled: testAPI)
        let server = HookServer(config: HookServerConfig(port: 0, token: "tok"), handler: router)
        try server.start()
        retained.append(router)
        return (store, server, server.boundPort)
    }

    static let askBody = """
    {"session_id":"q","hook_event_name":"PreToolUse","cwd":"/p/demo","tool_name":"AskUserQuestion","tool_input":\(askJSON)}
    """

    @Test func cancelViaTestAPI() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        async let response = postAsync(port: port, path: "/hook/ask", body: Self.askBody)
        #expect(await waitFor { store.queue.count == 1 })
        let id = try #require(store.current?.id)
        #expect(statusCode(await postAsync(port: port, path: "/test/act", body: "{\"action\":\"stop\",\"id\":\"\(id)\"}")) == 409,
                "Stoppen passt nicht zu einer Frage")
        #expect(statusCode(await postAsync(port: port, path: "/test/act", body: "{\"action\":\"cancel\",\"id\":\"\(id)\"}")) == 200)
        let r = await response
        #expect(bodyOf(r) == String(decoding: HookReply.askCancel(), as: UTF8.self))
        let state = bodyOf(await getAsync(port: port, path: "/test/state?t=tok"))
        #expect(state.contains("\"resolution\":\"cancelled\""))
    }

    @Test func stopViaTestAPI() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        async let response = postAsync(port: port, path: "/hook/permission", body: RouterTests.permissionBody)
        #expect(await waitFor { store.queue.count == 1 })
        let id = try #require(store.current?.id)
        #expect(statusCode(await postAsync(port: port, path: "/test/act", body: "{\"action\":\"cancel\",\"id\":\"\(id)\"}")) == 409)
        #expect(statusCode(await postAsync(port: port, path: "/test/act", body: "{\"action\":\"stop\",\"id\":\"\(id)\"}")) == 200)
        let r = bodyOf(await response)
        #expect(r.contains("\"behavior\":\"deny\"") && r.contains("\"interrupt\":true") && !r.contains("allow"))
    }

    @Test func newActionsAreOffWithoutTestAPI() async throws {
        let (_, server, port) = try start(testAPI: false)
        defer { server.stop() }
        for action in ["cancel", "stop", "select", "key"] {
            let body = "{\"action\":\"\(action)\",\"id\":\"\(UUID().uuidString)\",\"key\":\"enter\"}"
            #expect(statusCode(await postAsync(port: port, path: "/test/act", body: body)) == 404)
        }
    }
}
