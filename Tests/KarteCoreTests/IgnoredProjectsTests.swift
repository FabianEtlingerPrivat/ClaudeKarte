import Foundation
import Testing
@testable import KarteCore

@Suite("Ignorierte Projekte (OpenBot)", .serialized)
@MainActor
final class IgnoredProjectsTests {
    var retained: [HookRouter] = []

    func start(ignored: IgnoredProjects) throws -> (KarteStore, HookServer, UInt16) {
        let store = KarteStore(config: StoreConfig())
        let router = HookRouter(store: store, ignored: ignored)
        let server = HookServer(config: HookServerConfig(port: 0, token: "tok"), handler: router)
        try server.start()
        retained.append(router)
        return (store, server, server.boundPort)
    }

    static func permission(cwd: String) -> String {
        """
        {"session_id":"s-\(cwd.count)","hook_event_name":"PermissionRequest","cwd":"\(cwd)","tool_name":"Bash","tool_input":{"command":"touch x"}}
        """
    }

    @Test func pathMatchingUsesWholeComponents() {
        let ignored = IgnoredProjects(prefixes: ["/Users/f/OpenBot"])
        #expect(ignored.contains(cwd: "/Users/f/OpenBot"))
        #expect(ignored.contains(cwd: "/Users/f/OpenBot/"))
        #expect(ignored.contains(cwd: "/Users/f/OpenBot/Agents/agent-1"))
        #expect(!ignored.contains(cwd: "/Users/f/OpenBotNotizen"))
        #expect(!ignored.contains(cwd: "/Users/f/Projekte/OpenBot"))
        #expect(!ignored.contains(cwd: nil))
        #expect(!IgnoredProjects.none.contains(cwd: "/Users/f/OpenBot"))
    }

    @Test func standardIsOpenBotInHome() {
        let ignored = IgnoredProjects.standard(home: URL(fileURLWithPath: "/Users/f"))
        #expect(ignored.contains(cwd: "/Users/f/OpenBot/Agents/a"))
        #expect(!ignored.contains(cwd: "/Users/f/Projekte/claude-karte"))
    }

    @Test func ignoredSessionGetsNoCardAndAnEmptyAnswer() async throws {
        let (store, server, port) = try start(ignored: .init(prefixes: ["/Users/f/OpenBot"]))
        defer { server.stop() }
        let reply = await postAsync(port: port, path: "/hook/permission",
                                    body: Self.permission(cwd: "/Users/f/OpenBot/Agents/a"))
        #expect(statusCode(reply) == 200)
        #expect(bodyOf(reply).isEmpty)
        let status = await postAsync(port: port, path: "/hook/status",
                                     body: #"{"session_id":"ob","hook_event_name":"UserPromptSubmit","cwd":"/Users/f/OpenBot/Agents/a","prompt":"hi"}"#)
        #expect(statusCode(status) == 200)
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.queue.isEmpty)
        #expect(store.sessions.isEmpty)
    }

    @Test("OpenBot weckt den Hawara nicht, ein Hook aus einem sichtbaren Projekt schon")
    func onlyVisibleProjectWakesHawara() async {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = KarteStore(now: { clock })
        let router = HookRouter(store: store, ignored: .init(prefixes: ["/Users/f/OpenBot"]))
        clock.addTimeInterval(MenuModel.sleepDelay)
        defer { store.shutdown() }

        let ignored = CapturedSink()
        let permission = Data(Self.permission(cwd: "/Users/f/OpenBot/Agents/a").utf8)
        router.handle(HTTPRequest(method: "POST", path: "/hook/permission", body: permission), sink: ignored.sink)
        #expect(ignored.responses.first?.status == 200)
        #expect(MenuModel.make(store: store, now: clock).hawaraState == .sleeping)

        let visible = CapturedSink()
        let prompt = Data(#"{"session_id":"s","hook_event_name":"UserPromptSubmit","cwd":"/Users/f/Projekte/demo","prompt":"hallo"}"#.utf8)
        router.handle(HTTPRequest(method: "POST", path: "/hook/status", body: prompt), sink: visible.sink)
        #expect(visible.responses.first?.status == 200)
        let wakeAt = clock
        #expect(await waitFor { MenuModel.make(store: store, now: wakeAt).hawaraState == .working })
    }

    @Test func otherProjectsStillGetCards() async throws {
        let (store, server, port) = try start(ignored: .init(prefixes: ["/Users/f/OpenBot"]))
        defer { server.stop() }
        async let reply = postAsync(port: port, path: "/hook/permission", body: Self.permission(cwd: "/Users/f/Projekte/demo"))
        #expect(await waitFor { store.queue.count == 1 })
        _ = store.queue.first.map { store.allow($0.id) }
        #expect(statusCode(await reply) == 200)
    }
}
