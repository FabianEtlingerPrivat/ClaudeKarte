import Foundation
import Testing
@testable import KarteCore

@Suite("Review-Befunde: Server, Token, Mod-Anmeldung", .serialized)
struct ReviewServerTests {
    static let token = String(repeating: "ab", count: 32)

    // S5: Challenge-Response für den Mod.
    @Test func sharedVectorMatchesMod() {
        // Derselbe Wert steht im Mod-Test (register.test.ts, SHARED_VECTOR).
        let auth = ModAuth(token: Self.token)
        #expect(auth.sign(text: "hallo", nonce: "n1", session: "s1")
                == "5a9869b2bac991e55560f44d9d215d1c61f8cd3f87c03b9e8be4c9bf205fc60b")
    }

    @Test func modRequestVerification() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let auth = ModAuth(token: Self.token, now: { now })
        let nonce = "00112233445566778899aabbccddeeff"
        let ts = "1700000000"
        let a = ModAuth.requestMAC(token: Self.token, nonce: nonce, timestamp: ts, session: "s1")
        var q = ["n": nonce, "ts": ts, "session": "s1", "a": a]
        #expect(auth.verifyRequest(query: q))
        #expect(!auth.verifyRequest(query: q), "derselbe Zufallswert gilt nur einmal")
        q["n"] = "ffeeddccbbaa99887766554433221100"
        #expect(!auth.verifyRequest(query: q), "Signatur passt nicht zum neuen Zufallswert")
        let other = "ffeeddccbbaa99887766554433221100"
        let old = ModAuth.requestMAC(token: Self.token, nonce: other, timestamp: "1699999000", session: "s1")
        #expect(!auth.verifyRequest(query: ["n": other, "ts": "1699999000", "session": "s1", "a": old]), "zu alt")
        let wrongKey = ModAuth.requestMAC(token: "x", nonce: other, timestamp: ts, session: "s1")
        #expect(!auth.verifyRequest(query: ["n": other, "ts": ts, "session": "s1", "a": wrongKey]))
        let otherSession = ModAuth.requestMAC(token: Self.token, nonce: other, timestamp: ts, session: "s2")
        #expect(!auth.verifyRequest(query: ["n": other, "ts": ts, "session": "s1", "a": otherSession]))
        #expect(!auth.verifyRequest(query: ["n": "kurz", "ts": ts, "session": "s1", "a": a]))
    }

    @Test func guardAcceptsModAuthOnlyOnModPath() {
        let auth = ModAuth(token: Self.token)
        let g = RequestGuard(token: Self.token, port: 1, modAuth: auth)
        let nonce = "00112233445566778899aabbccddeeff"
        let ts = String(Int(Date().timeIntervalSince1970))
        let a = ModAuth.requestMAC(token: Self.token, nonce: nonce, timestamp: ts, session: "s1")
        let q = ["n": nonce, "ts": ts, "session": "s1", "a": a]
        #expect(g.check(HTTPRequest(method: "GET", path: "/hook/permission", query: q, headers: ["host": "127.0.0.1:1"])) == .rejected(.unauthorized))
        #expect(g.check(HTTPRequest(method: "GET", path: "/mod/next", query: q, headers: ["host": "127.0.0.1:1"])) == .allowed)
    }

    @Test @MainActor func routerSignsModResponses() async throws {
        let store = KarteStore()
        let modAuth = ModAuth(token: Self.token)
        let router = HookRouter(store: store, modAuth: modAuth)
        let server = HookServer(config: HookServerConfig(port: 0, token: Self.token), handler: router, modAuth: modAuth)
        try server.start()
        defer { server.stop() }
        let port = server.boundPort
        let nonce = "00112233445566778899aabbccddeeff"
        let ts = String(Int(Date().timeIntervalSince1970))
        let a = ModAuth.requestMAC(token: Self.token, nonce: nonce, timestamp: ts, session: "s9")
        async let poll = getAsync(port: port, path: "/mod/next?n=\(nonce)&ts=\(ts)&session=s9&wait=10&a=\(a)")
        #expect(await waitFor { store.isModConnected(sessionID: "s9") })
        #expect(store.sendReply(sessionID: "s9", text: "Weiter"))
        let r = await poll
        #expect(statusCode(r) == 200)
        let body = try JSONDecoder().decode(JSONValue.self, from: Data(bodyOf(r).utf8))
        #expect(body["text"]?.stringValue == "Weiter")
        #expect(body["sig"]?.stringValue == server.modAuth.sign(text: "Weiter", nonce: nonce, session: "s9"))
        // Wiederholte Anfrage mit demselben Zufallswert wird abgewiesen.
        let replay = await getAsync(port: port, path: "/mod/next?n=\(nonce)&ts=\(ts)&session=s9&wait=0&a=\(a)")
        #expect(statusCode(replay) == 401)
    }

    // S10: Anmeldung schon nach dem Kopf, eigene Grenze für unangemeldete Verbindungen.
    @Test func unauthenticatedBodyIsNotBuffered() throws {
        let h = RecordingHandler()
        let s = HookServer(config: HookServerConfig(port: 0, token: "tok"), handler: h)
        try s.start()
        defer { s.stop() }
        let start = Date()
        // Kündigt 2 MB an, schickt aber nur den Kopf: ohne Token sofort 401, ohne auf den Body zu warten.
        let r = rawHTTP(port: s.boundPort, "POST /hook/status HTTP/1.1\r\nHost: 127.0.0.1:\(s.boundPort)\r\nContent-Length: 2000000\r\n\r\n")
        #expect(statusCode(r) == 401)
        #expect(Date().timeIntervalSince(start) < 2)
        let o = rawHTTP(port: s.boundPort, "POST /hook/status?t=tok HTTP/1.1\r\nHost: 127.0.0.1:\(s.boundPort)\r\nOrigin: https://evil.example\r\nContent-Length: 2000000\r\n\r\n")
        #expect(statusCode(o) == 403)
    }

    @Test func headerTimeoutIsShort() throws {
        let h = RecordingHandler()
        let s = HookServer(config: HookServerConfig(port: 0, token: "tok", headerTimeout: 0.3), handler: h)
        try s.start()
        defer { s.stop() }
        let start = Date()
        let r = rawHTTP(port: s.boundPort, "POST /hook/status?t=tok HTTP/1.1\r\nHost: 127.0.0.1")
        #expect(statusCode(r) == 408)
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test func unauthenticatedConnectionsCannotStarveClaudeCode() throws {
        let h = RecordingHandler()
        let s = HookServer(config: HookServerConfig(port: 0, token: "tok", maxConnections: 64, maxUnauthenticated: 3), handler: h)
        try s.start()
        defer { s.stop() }
        let port = s.boundPort
        // Zehn Verbindungen ohne vollständigen Kopf: höchstens drei bleiben offen, der Rest wird
        // abgewiesen bzw. später verdrängt.
        let idle = (0..<10).map { _ in openHTTP(port: port, "POST /hook/status") }
        defer { idle.forEach { close($0) } }
        usleep(400_000)
        // Gehaltene, angemeldete Anfragen kommen trotzdem durch, auch mehr als drei gleichzeitig.
        let hold = "POST /hold?t=tok HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nContent-Length: 2\r\n\r\n{}"
        let held = (0..<6).map { _ -> Int32 in
            let fd = openHTTP(port: port, hold)
            usleep(30_000)
            return fd
        }
        defer { held.forEach { close($0) } }
        #expect(waitUntil { h.snapshot.held == 6 }, "alle angemeldeten Anfragen kommen an")
        // Die älteren Leerlauf-Verbindungen wurden mit 503 verdrängt.
        var evicted = 0
        for fd in idle {
            var tv = timeval(tv_sec: 0, tv_usec: 300_000)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            var buf = [UInt8](repeating: 0, count: 256)
            let n = recv(fd, &buf, buf.count, 0)
            if n > 0, String(decoding: buf[0..<n], as: UTF8.self).hasPrefix("HTTP/1.1 503") { evicted += 1 }
        }
        #expect(evicted >= 7, "höchstens drei unangemeldete Verbindungen bleiben offen (verdrängt: \(evicted))")
    }

    // H1, H2, H3
    @Test func duplicateSecFetchSiteIsRejected() {
        var p = HTTPRequestParser()
        #expect(throws: HTTPParseError.badRequest) {
            _ = try p.feed(Data("GET / HTTP/1.1\r\nSec-Fetch-Site: cross-site\r\nSec-Fetch-Site: none\r\n\r\n".utf8))
        }
    }

    @Test func fullwidthHexIsNotAToken() {
        #expect(!TokenStore.isValidToken(String(repeating: "\u{FF41}", count: 64)))
        #expect(TokenStore.isValidToken(String(repeating: "a", count: 64)))
    }

    @Test func replacedTokenIsReported() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TokenStore(directory: dir)
        #expect(try store.loadOrCreateReporting().replaced == false, "erstes Anlegen ist kein Ersatz")
        #expect(try store.loadOrCreateReporting().replaced == false)
        try Data().write(to: store.fileURL)
        chmod(store.fileURL.path, 0o600)
        #expect(try store.loadOrCreateReporting().replaced == true, "leere Datei (z. B. nach Absturz) wird gemeldet")
    }
}
