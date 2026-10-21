import Foundation
import Testing
@testable import KarteCore

@Suite("HTTP-Parser")
struct HTTPParserTests {
    @Test func parsesCompleteRequestWithQuery() throws {
        var p = HTTPRequestParser()
        let raw = "POST /hook/permission?t=abc&x=1%202 HTTP/1.1\r\nHost: 127.0.0.1:1\r\nContent-Length: 2\r\n\r\n{}"
        let req = try #require(try p.feed(Data(raw.utf8)))
        #expect(req.method == "POST")
        #expect(req.path == "/hook/permission")
        #expect(req.query["t"] == "abc")
        #expect(req.query["x"] == "1 2")
        #expect(req.headers["host"] == "127.0.0.1:1")
        #expect(req.body == Data("{}".utf8))
    }

    @Test func parsesInPieces() throws {
        var p = HTTPRequestParser()
        let raw = Array("POST /a HTTP/1.1\r\nHost: h\r\nContent-Length: 5\r\n\r\nhello".utf8)
        var result: HTTPRequest?
        for b in raw {
            #expect(result == nil)
            result = try p.feed(Data([b]))
        }
        #expect(result?.body == Data("hello".utf8))
    }

    @Test func rejectsTooLargeBody() {
        var p = HTTPRequestParser(limits: HTTPLimits(maxBodyBytes: 10))
        #expect(throws: HTTPParseError.bodyTooLarge) {
            _ = try p.feed(Data("POST /a HTTP/1.1\r\nContent-Length: 11\r\n\r\n".utf8))
        }
    }

    @Test func rejectsTooLargeHeader() {
        var p = HTTPRequestParser(limits: HTTPLimits(maxHeaderBytes: 64))
        #expect(throws: HTTPParseError.headerTooLarge) {
            _ = try p.feed(Data(("GET /a HTTP/1.1\r\nX: " + String(repeating: "a", count: 100)).utf8))
        }
    }

    @Test func rejectsTooManyHeaders() {
        var p = HTTPRequestParser(limits: HTTPLimits(maxHeaderCount: 3))
        let raw = "GET / HTTP/1.1\r\nA: 1\r\nB: 2\r\nC: 3\r\nD: 4\r\n\r\n"
        #expect(throws: HTTPParseError.headerTooLarge) { _ = try p.feed(Data(raw.utf8)) }
    }

    @Test func postNeedsContentLength() {
        var p = HTTPRequestParser()
        #expect(throws: HTTPParseError.lengthRequired) { _ = try p.feed(Data("POST /a HTTP/1.1\r\nHost: h\r\n\r\n".utf8)) }
    }

    @Test func rejectsChunkedAndOtherMethods() {
        var p1 = HTTPRequestParser()
        #expect(throws: HTTPParseError.notImplemented) {
            _ = try p1.feed(Data("POST /a HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8))
        }
        var p2 = HTTPRequestParser()
        #expect(throws: HTTPParseError.notImplemented) { _ = try p2.feed(Data("DELETE /a HTTP/1.1\r\n\r\n".utf8)) }
    }

    @Test func rejectsMalformed() {
        let bad = [
            "GARBAGE\r\n\r\n",
            "GET /a HTTP/2\r\n\r\n",
            "GET a HTTP/1.1\r\n\r\n",
            "GET /a HTTP/1.1\r\nNoColonHere\r\n\r\n",
            "GET /a HTTP/1.1\r\nContent-Length: -1\r\n\r\n",
            "GET /a HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n",
            "POST /a HTTP/1.1\r\nContent-Length: 1\r\n\r\nxy",
        ]
        for raw in bad {
            var p = HTTPRequestParser()
            #expect(throws: HTTPParseError.self, "\(raw)") { _ = try p.feed(Data(raw.utf8)) }
        }
    }

    @Test func responseSerialization() {
        let data = HTTPResponse.json(Data("{}".utf8)).serialized()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(text.contains("Content-Length: 2\r\n"))
        #expect(text.contains("Connection: close\r\n"))
        #expect(text.hasSuffix("\r\n\r\n{}"))
    }
}

@Suite("Header- und Token-Prüfung")
struct RequestGuardTests {
    let guardian = RequestGuard(token: "secret", port: 53210)

    func request(host: String? = "127.0.0.1:53210", token: String? = "secret", extra: [String: String] = [:]) -> HTTPRequest {
        var headers = extra
        if let host { headers["host"] = host }
        var query: [String: String] = [:]
        if let token { query["t"] = token }
        return HTTPRequest(method: "POST", path: "/hook/status", query: query, headers: headers)
    }

    @Test func acceptsValidRequest() {
        #expect(guardian.check(request()) == .allowed)
        #expect(guardian.check(request(host: "localhost:53210")) == .allowed)
        #expect(guardian.check(request(host: "LOCALHOST:53210")) == .allowed)
    }

    @Test func rejectsWrongOrMissingToken() {
        #expect(guardian.check(request(token: nil)) == .rejected(.unauthorized))
        #expect(guardian.check(request(token: "secreT")) == .rejected(.unauthorized))
        #expect(guardian.check(request(token: "secret2")) == .rejected(.unauthorized))
        #expect(guardian.check(request(token: "")) == .rejected(.unauthorized))
    }

    @Test func rejectsForeignHost() {
        for host in ["evil.example:53210", "127.0.0.1", "127.0.0.1:1", "localhost.evil:53210", "0.0.0.0:53210", ""] {
            #expect(guardian.check(request(host: host)) == .rejected(.forbidden), "\(host)")
        }
        #expect(guardian.check(request(host: nil)) == .rejected(.forbidden))
    }

    @Test func rejectsBrowserRequests() {
        #expect(guardian.check(request(extra: ["origin": "https://evil.example"])) == .rejected(.forbidden))
        #expect(guardian.check(request(extra: ["origin": "null"])) == .rejected(.forbidden))
        #expect(guardian.check(request(extra: ["sec-fetch-site": "cross-site"])) == .rejected(.forbidden))
    }

    @Test func headerCheckComesBeforeToken() {
        // Auch mit richtigem Token: Browser-Anfragen werden abgelehnt.
        #expect(guardian.check(request(token: "secret", extra: ["origin": "http://127.0.0.1:53210"])) == .rejected(.forbidden))
    }

    @Test func constantTimeCompare() {
        #expect(RequestGuard.constantTimeEquals("abc", "abc"))
        #expect(!RequestGuard.constantTimeEquals("abc", "abd"))
        #expect(!RequestGuard.constantTimeEquals("abc", "abcd"))
        #expect(!RequestGuard.constantTimeEquals("", "a"))
        #expect(RequestGuard.constantTimeEquals("", ""))
    }
}

@Suite("Token-Datei")
struct TokenStoreTests {
    func mode(_ path: String) -> mode_t {
        var st = stat()
        lstat(path, &st)
        return st.st_mode & 0o777
    }

    @Test func createsTokenWithStrictPermissions() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TokenStore(directory: dir)
        let token = try store.loadOrCreate()
        #expect(token.count == 64)
        #expect(TokenStore.isValidToken(token))
        #expect(mode(dir.path) == 0o700)
        #expect(mode(store.fileURL.path) == 0o600)
        #expect(try store.loadOrCreate() == token, "Token bleibt stabil")
    }

    @Test func tokensAreRandom() {
        #expect(TokenStore.generateToken() != TokenStore.generateToken())
    }

    @Test func fixesDirectoryPermissions() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        mkdir(dir.path, 0o755)
        chmod(dir.path, 0o755)
        _ = try TokenStore(directory: dir).loadOrCreate()
        #expect(mode(dir.path) == 0o700)
    }

    @Test func regeneratesLeakedToken() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TokenStore(directory: dir)
        let first = try store.loadOrCreate()
        chmod(store.fileURL.path, 0o644)
        let second = try store.loadOrCreate()
        #expect(first != second, "für andere lesbares Token wird ersetzt")
        #expect(mode(store.fileURL.path) == 0o600)
    }

    @Test func replacesInvalidContent() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TokenStore(directory: dir)
        _ = try store.loadOrCreate()
        try Data("kurz".utf8).write(to: store.fileURL)
        chmod(store.fileURL.path, 0o600)
        #expect(TokenStore.isValidToken(try store.loadOrCreate()))
    }

    @Test func refusesSymlinks() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TokenStore(directory: dir)
        _ = try store.loadOrCreate()
        try FileManager.default.removeItem(at: store.fileURL)
        symlink("/etc/hosts", store.fileURL.path)
        #expect(throws: TokenStoreError.self) { _ = try store.loadOrCreate() }

        let linkDir = tempDirectory()
        symlink(dir.path, linkDir.path)
        defer { unlink(linkDir.path) }
        #expect(throws: TokenStoreError.symlink(linkDir.path)) { _ = try TokenStore(directory: linkDir).loadOrCreate() }
    }

    @Test func rotateChangesToken() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TokenStore(directory: dir)
        let a = try store.loadOrCreate()
        let b = try store.rotate()
        #expect(a != b)
        #expect(try store.loadOrCreate() == b)
    }

    @Test func defaultDirectoryHonorsEnvironment() {
        #expect(TokenStore.defaultDirectory(environment: ["CLAUDEKARTE_HOME": "/x/y"]).path == "/x/y")
        #expect(TokenStore.defaultDirectory(environment: [:]).lastPathComponent == ".claudekarte")
    }
}

@Suite("Hook-JSON")
struct HookModelTests {
    @Test func parsesPermissionRequestFromDocs() throws {
        let json = """
        {"session_id":"abc123","transcript_path":"/t.jsonl","cwd":"/Users/x","permission_mode":"default",
         "hook_event_name":"PermissionRequest","tool_name":"Bash",
         "tool_input":{"command":"rm -rf node_modules","description":"Remove node_modules directory"},
         "permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"rm -rf node_modules"}],
         "behavior":"allow","destination":"localSettings"}]}
        """
        let input = try HookInput.parse(Data(json.utf8))
        #expect(input.event == .permissionRequest)
        #expect(input.sessionID == "abc123")
        #expect(input.toolName == "Bash")
        #expect(input.toolInput?["command"]?.stringValue == "rm -rf node_modules")
        #expect(input.cwd == "/Users/x")
    }

    @Test func parsesStopAndNotification() throws {
        let stop = try HookInput.parse(Data("""
        {"session_id":"s","hook_event_name":"Stop","stop_hook_active":true,"last_assistant_message":"Fertig.","background_tasks":[]}
        """.utf8))
        #expect(stop.event == .stop)
        #expect(stop.lastAssistantMessage == "Fertig.")
        let note = try HookInput.parse(Data("""
        {"session_id":"s","hook_event_name":"Notification","message":"Claude needs your permission","title":"Permission needed","notification_type":"permission_prompt"}
        """.utf8))
        #expect(note.notificationType == "permission_prompt")
        #expect(note.title == "Permission needed")
    }

    @Test func rejectsInvalidInput() {
        let cases: [(String, HookInputError)] = [
            ("[]", .notJSONObject),
            ("nicht json", .notJSONObject),
            ("{\"hook_event_name\":\"Stop\"}", .missingField("session_id")),
            ("{\"session_id\":\"\",\"hook_event_name\":\"Stop\"}", .invalidField("session_id")),
            ("{\"session_id\":5,\"hook_event_name\":\"Stop\"}", .invalidField("session_id")),
            ("{\"session_id\":\"a\\nb\",\"hook_event_name\":\"Stop\"}", .invalidField("session_id")),
            ("{\"session_id\":\"s\"}", .missingField("hook_event_name")),
            ("{\"session_id\":\"s\",\"hook_event_name\":\"Bogus\"}", .unknownEvent("Bogus")),
            ("{\"session_id\":\"s\",\"hook_event_name\":\"PermissionRequest\"}", .missingField("tool_name")),
            ("{\"session_id\":\"s\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Bash\",\"tool_input\":\"x\"}", .invalidField("tool_input")),
            ("{\"session_id\":\"s\",\"hook_event_name\":\"Stop\",\"last_assistant_message\":7}", .invalidField("last_assistant_message")),
        ]
        for (json, expected) in cases {
            #expect(throws: expected, "\(json)") { _ = try HookInput.parse(Data(json.utf8)) }
        }
        let longID = String(repeating: "a", count: 300)
        #expect(throws: HookInputError.invalidField("session_id")) {
            _ = try HookInput.parse(Data("{\"session_id\":\"\(longID)\",\"hook_event_name\":\"Stop\"}".utf8))
        }
    }

    static let askInput = """
    {"questions":[{"question":"Which framework?","header":"Framework",
      "options":[{"label":"React","description":"Component library"},{"label":"Vue","description":"Progressive framework"}],
      "multiSelect":false}]}
    """

    @Test func parsesQuestions() throws {
        let ti = try JSONDecoder().decode(JSONValue.self, from: Data(Self.askInput.utf8))
        let qs = try #require(Question.parseList(from: ti))
        #expect(qs.count == 1)
        #expect(qs[0].question == "Which framework?")
        #expect(qs[0].header == "Framework")
        #expect(qs[0].options.map(\.label) == ["React", "Vue"])
        #expect(qs[0].multiSelect == false)
    }

    @Test func rejectsBadQuestions() throws {
        let bad = [
            "{}",
            "{\"questions\":[]}",
            "{\"questions\":[{\"question\":\"a\",\"options\":[]}]}",
            "{\"questions\":[{\"question\":\"\",\"options\":[{\"label\":\"x\"}]}]}",
            "{\"questions\":[{\"question\":\"a\",\"options\":[{\"label\":\"x\"}]},{\"question\":\"a\",\"options\":[{\"label\":\"y\"}]}]}",
        ]
        for json in bad {
            let v = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
            #expect(Question.parseList(from: v) == nil, "\(json)")
        }
    }

    @Test func askAnswerMatchesDocShape() throws {
        let ti = try JSONDecoder().decode(JSONValue.self, from: Data(Self.askInput.utf8))
        let data = HookReply.askAnswer(originalInput: ti, answers: ["Which framework?": "React"])
        let out = try JSONDecoder().decode(JSONValue.self, from: data)
        let hso = try #require(out["hookSpecificOutput"])
        #expect(hso["hookEventName"]?.stringValue == "PreToolUse")
        #expect(hso["permissionDecision"]?.stringValue == "allow")
        #expect(hso["updatedInput"]?["questions"] == ti["questions"], "Fragen unverändert zurück")
        #expect(hso["updatedInput"]?["answers"]?["Which framework?"]?.stringValue == "React")
    }

    @Test func permissionRepliesMatchDocShape() throws {
        let allow = try JSONDecoder().decode(JSONValue.self, from: HookReply.permissionAllow())
        #expect(allow["hookSpecificOutput"]?["hookEventName"]?.stringValue == "PermissionRequest")
        #expect(allow["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "allow")
        let deny = try JSONDecoder().decode(JSONValue.self, from: HookReply.permissionDeny(message: "Nein"))
        #expect(deny["hookSpecificOutput"]?["decision"]?["behavior"]?.stringValue == "deny")
        #expect(deny["hookSpecificOutput"]?["decision"]?["message"]?.stringValue == "Nein")
        #expect(HookReply.passThrough.isEmpty)
    }

    @Test func jsonValueRoundTrip() throws {
        let json = "{\"a\":[1,2.5,true,null,\"x\"],\"b\":{\"c\":-3}}"
        let v = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        let again = try JSONDecoder().decode(JSONValue.self, from: try JSONEncoder().encode(v))
        #expect(v == again)
        #expect(v["a"]?.arrayValue?.count == 5)
    }
}

@Suite("Server", .serialized)
struct HookServerTests {
    func startServer(_ handler: RecordingHandler, readTimeout: TimeInterval = 10, limits: HTTPLimits = .standard,
                     maxConnections: Int = 64) throws -> HookServer {
        let server = HookServer(config: HookServerConfig(port: 0, token: "tok", limits: limits, readTimeout: readTimeout,
                                                         maxConnections: maxConnections), handler: handler)
        try server.start()
        return server
    }

    @Test func answersAuthorizedRequest() throws {
        let h = RecordingHandler()
        let s = try startServer(h)
        defer { s.stop() }
        let r = post(port: s.boundPort, path: "/echo", token: "tok", body: "{\"a\":1}")
        #expect(statusCode(r) == 200)
        #expect(bodyOf(r) == "{\"echo\":7}")
    }

    @Test func rejectsWithoutDetails() throws {
        let h = RecordingHandler()
        let s = try startServer(h)
        defer { s.stop() }
        let noToken = post(port: s.boundPort, path: "/echo", token: nil, body: "{}")
        #expect(statusCode(noToken) == 401)
        #expect(bodyOf(noToken).isEmpty, "401 ohne Details")
        #expect(statusCode(post(port: s.boundPort, path: "/echo", token: "falsch", body: "{}")) == 401)
        #expect(statusCode(post(port: s.boundPort, path: "/echo", token: "tok", body: "{}", host: "evil.example")) == 403)
        #expect(statusCode(post(port: s.boundPort, path: "/echo", token: "tok", body: "{}", extraHeaders: ["Origin: https://evil.example"])) == 403)
        #expect(h.snapshot.requests == 0, "abgelehnte Anfragen erreichen den Handler nicht")
    }

    @Test func listensOnlyOnLoopback() throws {
        let h = RecordingHandler()
        let s = try startServer(h)
        defer { s.stop() }
        // Über eine andere lokale Adresse ist der Port nicht erreichbar.
        let out = try runCommand("/usr/sbin/lsof", ["-nP", "-a", "-p", "\(getpid())", "-iTCP:\(s.boundPort)", "-sTCP:LISTEN"])
        #expect(out.contains("127.0.0.1:\(s.boundPort)"))
        #expect(!out.contains("*:\(s.boundPort)"))
    }

    @Test func enforcesBodyLimit() throws {
        let h = RecordingHandler()
        let s = try startServer(h, limits: HTTPLimits(maxBodyBytes: 100))
        defer { s.stop() }
        let r = post(port: s.boundPort, path: "/echo", token: "tok", body: String(repeating: "x", count: 101))
        #expect(statusCode(r) == 413)
        #expect(h.snapshot.requests == 0)
    }

    @Test func readTimeoutClosesSlowClients() throws {
        let h = RecordingHandler()
        let s = try startServer(h, readTimeout: 0.3)
        defer { s.stop() }
        let start = Date()
        let r = rawHTTP(port: s.boundPort, "POST /echo?t=tok HTTP/1.1\r\nHost: 127.0.0.1:\(s.boundPort)\r\nContent-Length: 10\r\n\r\nabc")
        #expect(statusCode(r) == 408)
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test func malformedRequestGets400() throws {
        let h = RecordingHandler()
        let s = try startServer(h)
        defer { s.stop() }
        #expect(statusCode(rawHTTP(port: s.boundPort, "HELLO\r\n\r\n")) == 400)
        #expect(statusCode(rawHTTP(port: s.boundPort, "PUT / HTTP/1.1\r\n\r\n")) == 501)
    }

    @Test func detectsClientHangup() throws {
        let h = RecordingHandler()
        let s = try startServer(h)
        defer { s.stop() }
        let fd = openHTTP(port: s.boundPort, "POST /hold?t=tok HTTP/1.1\r\nHost: 127.0.0.1:\(s.boundPort)\r\nContent-Length: 2\r\n\r\n{}")
        #expect(waitUntil { h.snapshot.held == 1 })
        #expect(h.snapshot.closed == 0)
        close(fd)
        #expect(waitUntil { h.snapshot.closed == 1 }, "Auflegen wird erkannt")
        // Nach dem Auflegen wird nichts mehr gesendet.
        h.lock.lock(); let sink = h.heldSinks[0]; h.lock.unlock()
        #expect(sink.send(.ok) == false)
    }

    @Test func heldRequestIsAnsweredLater() throws {
        let h = RecordingHandler()
        let s = try startServer(h)
        defer { s.stop() }
        let port = s.boundPort
        let result = LockedBox<String?>(nil)
        let t = Thread {
            result.value = post(port: port, path: "/hold", token: "tok", body: "{}")
        }
        t.start()
        #expect(waitUntil { h.snapshot.held == 1 })
        h.lock.lock(); let sink = h.heldSinks[0]; h.lock.unlock()
        #expect(sink.send(.json(HookReply.permissionAllow())))
        #expect(sink.send(.ok) == false, "nur eine Antwort")
        #expect(waitUntil { result.value != nil })
        #expect(statusCode(result.value ?? "") == 200)
        #expect(bodyOf(result.value ?? "").contains("\"allow\""))
    }

    @Test func limitsConcurrentConnections() throws {
        let h = RecordingHandler()
        let s = try startServer(h, maxConnections: 2)
        defer { s.stop() }
        let hold = "POST /hold?t=tok HTTP/1.1\r\nHost: 127.0.0.1:\(s.boundPort)\r\nContent-Length: 2\r\n\r\n{}"
        let a = openHTTP(port: s.boundPort, hold)
        let b = openHTTP(port: s.boundPort, hold)
        defer { close(a); close(b) }
        #expect(waitUntil { h.snapshot.held == 2 })
        #expect(statusCode(rawHTTP(port: s.boundPort, hold)) == 503)
    }

    @Test func portInUseFailsCleanly() throws {
        let h = RecordingHandler()
        let s = try startServer(h)
        defer { s.stop() }
        let second = HookServer(config: HookServerConfig(port: s.boundPort, token: "tok"), handler: h)
        #expect(throws: HookServerError.self) { try second.start() }
    }
}

func runCommand(_ path: String, _ args: [String]) throws -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = Pipe()
    try p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}
