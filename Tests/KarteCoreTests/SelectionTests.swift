import Foundation
import Testing
@testable import KarteCore

/// Verstellbare Uhr für Tests.
final class TestClock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ s: TimeInterval) { now = now.addingTimeInterval(s) }
}

/// v2: Blättern zwischen offenen Karten und Nachrücken.
@Suite("Blättern und Nachrücken", .serialized)
@MainActor
struct SelectionTests {
    /// Drei Karten aus drei Sitzungen: a (Bash), b (Write), c (Frage).
    func threeCards(clock: TestClock = TestClock()) -> (KarteStore, [CapturedSink]) {
        let store = KarteStore(now: { clock.now })
        let sinks = [CapturedSink(), CapturedSink(), CapturedSink()]
        store.receivePermission(hook(.permissionRequest, session: "a", tool: "Bash", input: bashLS, cwd: "/p/eins"), sink: sinks[0].sink)
        store.receivePermission(hook(.permissionRequest, session: "b", tool: "Write", input: "{\"file_path\":\"/tmp/x\",\"content\":\"y\"}", cwd: "/p/zwei"), sink: sinks[1].sink)
        store.receiveQuestion(hook(.preToolUse, session: "c", tool: "AskUserQuestion", input: askJSON, cwd: "/p/drei"), sink: sinks[2].sink)
        return (store, sinks)
    }

    @Test func oldestIsCurrentAndArrivalsDoNotJump() {
        let (store, _) = threeCards()
        #expect(store.current?.sessionID == "a")
        #expect(store.selectedID == store.queue[0].id)
        #expect(store.currentIndex == 0)
        store.receivePermission(hook(.permissionRequest, session: "d", tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        #expect(store.current?.sessionID == "a", "eine neue Karte schiebt sich nie nach vorn")
    }

    @Test func nextAndPreviousWithoutWrapping() {
        let (store, sinks) = threeCards()
        #expect(store.selectPrevious() == false, "am Anfang kein Umlauf nach hinten")
        #expect(store.selectNext())
        #expect(store.current?.sessionID == "b" && store.current?.projectName == "zwei")
        #expect(store.selectNext())
        #expect(store.current?.sessionID == "c" && store.currentIndex == 2)
        #expect(store.selectNext() == false, "am Ende kein Umlauf nach vorn")
        #expect(store.current?.sessionID == "c")
        #expect(store.selectPrevious())
        #expect(store.current?.sessionID == "b")
        #expect(sinks.allSatisfy { $0.responses.isEmpty }, "Blättern entscheidet nichts")
        #expect(store.queue.count == 3)
    }

    @Test func selectByID() throws {
        let (store, sinks) = threeCards()
        let third = store.queue[2].id
        #expect(store.select(third))
        #expect(store.current?.id == third)
        #expect(store.select(UUID()) == false)
        #expect(store.current?.id == third)
        #expect(sinks.allSatisfy { $0.responses.isEmpty })
    }

    @Test func nextCardMovesUpWhenSelectedIsResolved() throws {
        let (store, sinks) = threeCards()
        store.selectNext()
        let b = try #require(store.current)
        #expect(store.deny(b.id))
        #expect(store.current?.sessionID == "c", "die nächste rückt an dieselbe Stelle nach")
        #expect(store.currentIndex == 1)
        #expect(sinks[0].responses.isEmpty && sinks[2].responses.isEmpty, "andere Karten bleiben offen")
        // Die letzte wird erledigt: dann die davor.
        #expect(store.passThrough(store.current!.id))
        #expect(store.current?.sessionID == "a")
        #expect(store.deny(store.current!.id))
        #expect(store.current == nil && store.selectedID == nil && store.currentIndex == nil)
    }

    @Test func resolvingAnotherCardKeepsSelection() throws {
        let (store, _) = threeCards()
        store.selectNext()
        store.selectNext()
        let selected = try #require(store.current?.id)
        #expect(store.deny(store.queue[0].id))
        #expect(store.current?.id == selected)
        #expect(store.currentIndex == 1)
    }

    @Test func selectionMovesOnHangupAndSessionEnd() async throws {
        let (store, sinks) = threeCards()
        store.selectNext()
        sinks[1].sink.clientClosed()
        await settle()
        #expect(store.current?.sessionID == "c", "Auswahl verschwindet beim Auflegen, die nächste rückt nach")
        store.receiveStatus(hook(.sessionEnd, session: "c"))
        #expect(store.current?.sessionID == "a")
        #expect(sinks[0].responses.isEmpty)
    }

    @Test func shownAtChangesOnlyWithTheFrontCard() {
        let clock = TestClock()
        let (store, _) = threeCards(clock: clock)
        let first = store.currentShownAt
        #expect(first == clock.now)
        clock.advance(3)
        store.receivePermission(hook(.permissionRequest, session: "d", tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        #expect(store.currentShownAt == first, "neue Karte hinten: keine neue Sperre")
        store.selectNext()
        #expect(store.currentShownAt == clock.now, "Blättern = Kartenwechsel")
        clock.advance(2)
        store.select(store.current!.id)
        #expect(store.currentShownAt != clock.now, "gleiche Karte erneut wählen ist kein Wechsel")
        store.deny(store.current!.id)
        #expect(store.currentShownAt == clock.now, "Nachrücken = Kartenwechsel")
    }

    /// Blättern über alle Wege führt nie zu einer Entscheidung, schon gar nicht zu allow.
    @Test func browsingNeverDecides() {
        let (store, sinks) = threeCards()
        for _ in 0..<10 {
            store.selectNext(); store.selectPrevious(); store.selectNext()
            for item in store.queue { store.select(item.id) }
        }
        #expect(store.queue.count == 3)
        #expect(sinks.allSatisfy { $0.responses.isEmpty })
        #expect(store.recentResolutions.isEmpty)
    }
}

@Suite("Test-API: Auswahl", .serialized)
@MainActor
final class SelectionRouterTests {
    var retained: [HookRouter] = []

    @Test func selectViaTestAPIAndStateShowsSelection() async throws {
        let store = KarteStore()
        let router = HookRouter(store: store, testAPIEnabled: true)
        let server = HookServer(config: HookServerConfig(port: 0, token: "tok"), handler: router)
        try server.start()
        retained.append(router)
        defer { server.stop() }
        let port = server.boundPort
        let second = RouterTests.permissionBody.replacingOccurrences(of: "\"e2e\"", with: "\"e2e-2\"")
        async let r1 = postAsync(port: port, path: "/hook/permission", body: RouterTests.permissionBody)
        async let r2 = postAsync(port: port, path: "/hook/permission", body: second)
        #expect(await waitFor { store.queue.count == 2 })
        let two = try #require(store.queue.first { $0.sessionID == "e2e-2" }?.id)
        #expect(statusCode(await postAsync(port: port, path: "/test/act", body: "{\"action\":\"select\",\"id\":\"\(two)\"}")) == 200)
        #expect(statusCode(await postAsync(port: port, path: "/test/act", body: "{\"action\":\"select\",\"id\":\"\(UUID())\"}")) == 409)
        let state = try JSONDecoder().decode(JSONValue.self, from: Data(bodyOf(await getAsync(port: port, path: "/test/state?t=tok")).utf8))
        #expect(state["selected"]?.stringValue == two.uuidString)
        #expect(state["pending"]?.arrayValue?.filter { $0["selected"]?.boolValue == true }.count == 1)
        for item in store.queue { store.deny(item.id) }
        _ = await (r1, r2)
    }
}
