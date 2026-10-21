import Foundation
import Testing
@testable import KarteCore

/// HTTP-Aufruf abseits des Main Actors (der Router arbeitet auf dem Main Actor).
func postAsync(port: UInt16, path: String, token: String? = "tok", body: String) async -> String {
    await Task.detached { post(port: port, path: path, token: token, body: body) }.value
}

func getAsync(port: UInt16, path: String) async -> String {
    await Task.detached {
        rawHTTP(port: port, "GET \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n", timeout: 30)
    }.value
}

@MainActor
func waitFor(_ timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let end = clock.now + timeout
    while clock.now < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@Suite("Router über echten Server", .serialized)
@MainActor
final class RouterTests {
    func start(testAPI: Bool = true, config: StoreConfig = StoreConfig()) throws -> (KarteStore, HookServer, UInt16) {
        let store = KarteStore(config: config)
        let router = HookRouter(store: store, testAPIEnabled: testAPI)
        let server = HookServer(config: HookServerConfig(port: 0, token: "tok"), handler: router)
        try server.start()
        // Router wird vom Server nur schwach gehalten.
        retained.append(router)
        return (store, server, server.boundPort)
    }

    var retained: [HookRouter] = []

    static let permissionBody = """
    {"session_id":"e2e","hook_event_name":"PermissionRequest","cwd":"/p/demo","tool_name":"Bash","tool_input":{"command":"touch x"}}
    """

    @Test func permissionAllowedViaTestAPI() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        async let response = postAsync(port: port, path: "/hook/permission", body: Self.permissionBody)
        #expect(await waitFor { store.queue.count == 1 })
        let state = await getAsync(port: port, path: "/test/state?t=tok")
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(bodyOf(state).utf8))
        let id = try #require(json["pending"]?.arrayValue?.first?["id"]?.stringValue)
        #expect(json["pending"]?.arrayValue?.first?["summary"]?.stringValue == "touch x")
        let act = await postAsync(port: port, path: "/test/act", body: "{\"action\":\"allow\",\"id\":\"\(id)\"}")
        #expect(statusCode(act) == 200)
        let r = await response
        #expect(statusCode(r) == 200)
        #expect(bodyOf(r).contains("\"behavior\":\"allow\""))
    }

    @Test func statusEventsAnswerImmediately() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        let r = await postAsync(port: port, path: "/hook/status", body: "{\"session_id\":\"a\",\"hook_event_name\":\"SessionStart\",\"source\":\"startup\"}")
        #expect(statusCode(r) == 200)
        #expect(bodyOf(r).isEmpty)
        #expect(await waitFor { store.sessions["a"] != nil })
    }

    @Test func invalidBodiesAreNon2xx() async throws {
        let (_, server, port) = try start()
        defer { server.stop() }
        #expect(statusCode(await postAsync(port: port, path: "/hook/status", body: "kaputt")) == 422)
        #expect(statusCode(await postAsync(port: port, path: "/hook/permission", body: "{\"session_id\":\"a\",\"hook_event_name\":\"Stop\"}")) == 422)
        #expect(statusCode(await postAsync(port: port, path: "/hook/status", body: Self.permissionBody)) == 422)
        #expect(statusCode(await postAsync(port: port, path: "/nirgends", body: "{}")) == 404)
        #expect(statusCode(await getAsync(port: port, path: "/hook/status?t=tok")) == 405)
    }

    @Test func testAPIIsOffByDefault() async throws {
        let (_, server, port) = try start(testAPI: false)
        defer { server.stop() }
        #expect(statusCode(await getAsync(port: port, path: "/test/state?t=tok")) == 404)
        #expect(statusCode(await postAsync(port: port, path: "/test/act", body: "{\"action\":\"allow\",\"id\":\"x\"}")) == 404)
    }

    @Test func testAPINeedsToken() async throws {
        let (_, server, port) = try start()
        defer { server.stop() }
        #expect(statusCode(await getAsync(port: port, path: "/test/state")) == 401)
    }

    @Test func modPollRoundTrip() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        async let poll = getAsync(port: port, path: "/mod/next?t=tok&session=s9&wait=10")
        #expect(await waitFor { store.isModConnected(sessionID: "s9") })
        #expect(store.sendReply(sessionID: "s9", text: "Bitte weiter"))
        let r = await poll
        #expect(statusCode(r) == 200)
        #expect(bodyOf(r) == "{\"text\":\"Bitte weiter\"}")
        #expect(statusCode(await getAsync(port: port, path: "/mod/next?t=tok")) == 400)
        let empty = await getAsync(port: port, path: "/mod/next?t=tok&session=s9&wait=0")
        #expect(statusCode(empty) == 204)
    }

    @Test func hangupDuringPermissionWithdrawsCard() async throws {
        let (store, server, port) = try start()
        defer { server.stop() }
        let body = Self.permissionBody
        let fd = await Task.detached {
            openHTTP(port: port, "POST /hook/permission?t=tok HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nContent-Length: \(Data(body.utf8).count)\r\n\r\n\(body)")
        }.value
        #expect(await waitFor { store.queue.count == 1 })
        close(fd)
        #expect(await waitFor { store.queue.isEmpty }, "Karte verschwindet, wenn Claude Code auflegt")
        #expect(store.recentResolutions.last?.resolution == .passedThrough(.clientGone))
    }

    @Test func holdTimeoutAnswersEmpty() async throws {
        let (_, server, port) = try start(config: StoreConfig(holdTimeout: .milliseconds(200)))
        defer { server.stop() }
        let r = await postAsync(port: port, path: "/hook/permission", body: Self.permissionBody)
        #expect(statusCode(r) == 200)
        #expect(bodyOf(r).isEmpty, "nach Timeout keine Entscheidung")
    }
}
