import Foundation
import Testing
@testable import KarteCore

/// Statuszeilen-JSON wie in der Statusline-Doku (`resets_at` in Unix-Sekunden; Felder außerhalb von `rate_limits` werden verworfen).
let statusLineJSON = """
{"session_id":"s1","model":{"id":"claude-opus","display_name":"Opus"},"workspace":{"current_dir":"/p/karte"},
 "rate_limits":{"five_hour":{"used_percentage":63.4,"resets_at":1792860000},
                "seven_day":{"used_percentage":41,"resets_at":1793084400}}}
"""

/// v3 (G): Nutzungslimits im Menü.
@Suite("Nutzungslimits")
struct UsageLimitsTests {
    let utc = TimeZone(identifier: "UTC")!
    /// Freitag, 24.10.2026, 14:02 UTC.
    let now = Date(timeIntervalSince1970: 1_792_850_520)

    func parse(_ json: String) -> UsageLimits? {
        UsageLimits.parse(statusLine: try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)), now: now)
    }

    @Test func readsBothWindows() throws {
        let u = try #require(parse(statusLineJSON))
        #expect(u.fiveHour?.percent == 63.4)
        #expect(u.fiveHour?.resetsAt == Date(timeIntervalSince1970: 1_792_860_000))
        #expect(u.sevenDay?.percent == 41)
        #expect(u.sevenDay?.resetsAt == Date(timeIntervalSince1970: 1_793_084_400), "Unix-Zeit in Sekunden")
        #expect(u.updatedAt == now)
    }

    @Test func linesWithBarsAndResetTimes() throws {
        let u = try #require(parse(statusLineJSON))
        let lines = u.lines(now: now, timeZone: utc)
        #expect(lines.map(\.text) == ["5 Std.: ▰▰▰▰▰▰▱▱▱▱ 63 % · neu um 16:40", "Woche: ▰▰▰▰▱▱▱▱▱▱ 41 % · neu Di 07:00"])
        #expect(lines.map(\.isHigh) == [false, false])
        #expect(lines.map(\.isStale) == [false, false])
    }

    @Test func highFromEightyPercent() throws {
        let u = try #require(parse(#"{"rate_limits":{"five_hour":{"used_percentage":80},"seven_day":{"used_percentage":79.4}}}"#))
        #expect(u.lines(now: now, timeZone: utc).map(\.isHigh) == [true, false])
        #expect(u.lines(now: now, timeZone: utc).first?.text == "5 Std.: ▰▰▰▰▰▰▰▰▱▱ 80 %", "ohne Zeit, wenn resets_at fehlt")
    }

    @Test func staleAfterThirtyMinutes() throws {
        let u = try #require(parse(#"{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":"2026-10-24T18:00:00.000Z"}}}"#))
        let later = now.addingTimeInterval(31 * 60)
        let line = try #require(u.lines(now: later, timeZone: utc).first)
        #expect(line.isStale)
        #expect(line.text == "5 Std.: ▰▱▱▱▱▱▱▱▱▱ 12 % · neu um 18:00 · Stand 14:02")
        #expect(u.lines(now: now.addingTimeInterval(29 * 60), timeZone: utc).first?.isStale == false)
    }

    @Test func passedResetIsShownAsReset() throws {
        let u = try #require(parse(#"{"rate_limits":{"five_hour":{"used_percentage":95,"resets_at":"2026-10-24T13:00:00Z"}}}"#))
        let line = try #require(u.lines(now: now, timeZone: utc).first)
        #expect(line.text == "5 Std.: neu seit 13:00")
        #expect(!line.isHigh && line.isStale, "der alte Wert gilt nicht mehr")
    }

    @Test func farResetShowsDate() {
        let date = now.addingTimeInterval(10 * 86400)
        #expect(UsageLimits.resetText(date, now: now, timeZone: utc) == "am 03.11. 14:02")
    }

    @Test func otherSpellingsAndJunk() throws {
        #expect(try #require(parse(#"{"rate_limits":{"five_hour":{"utilization":0.5}}}"#)).fiveHour?.percent == 50)
        #expect(try #require(parse(#"{"rate_limits":{"seven_day":{"percentage":12,"resets_at":1793084400000}}}"#)).sevenDay?.resetsAt
                == Date(timeIntervalSince1970: 1_793_084_400), "Millisekunden")
        #expect(parse(#"{"model":{"display_name":"Opus"}}"#) == nil, "ohne Abo keine Limits")
        #expect(parse(#"{"rate_limits":{"five_hour":{"used_percentage":"viel"}}}"#) == nil)
        #expect(parse(#"{"rate_limits":{"five_hour":{"used_percentage":-3}}}"#) == nil)
        #expect(try #require(parse(#"{"rate_limits":{"five_hour":{"used_percentage":130}}}"#)).fiveHour?.percent == 100)
    }

    @Test func bars() {
        #expect(UsageLimits.bar(0) == "▱▱▱▱▱▱▱▱▱▱")
        #expect(UsageLimits.bar(100) == "▰▰▰▰▰▰▰▰▰▰")
        #expect(UsageLimits.bar(44) == "▰▰▰▰▱▱▱▱▱▱")
    }
}

@Suite("Nutzungslimits im Store", .serialized)
@MainActor
struct UsageLimitsStoreTests {
    @Test func storeKeepsOnlyLimits() throws {
        let store = KarteStore()
        store.receiveStatusLine(try JSONDecoder().decode(JSONValue.self, from: Data(statusLineJSON.utf8)))
        #expect(store.usage?.fiveHour?.percent == 63.4)
        // Ohne Limits (z. B. API-Schlüssel) bleiben die alten Werte stehen.
        store.receiveStatusLine(.object(["model": .object([:])]))
        #expect(store.usage?.sevenDay?.percent == 41)
        let state = try JSONDecoder().decode(JSONValue.self, from: TestAPI.state(store))
        #expect(state["usage"]?["five_hour"] == .number(63.4))
    }

    @Test func routerAnswersAtOnceAndUpdates() async {
        let store = KarteStore()
        let router = HookRouter(store: store)
        let c = CapturedSink()
        router.handle(HTTPRequest(method: "POST", path: "/statusline", body: Data(statusLineJSON.utf8)), sink: c.sink)
        #expect(c.responses.first?.status == 200, "sofort, ohne auf die Anzeige zu warten")
        await settle(100)
        #expect(store.usage?.sevenDay?.percent == 41)
        let bad = CapturedSink()
        router.handle(HTTPRequest(method: "POST", path: "/statusline", body: Data("kein json".utf8)), sink: bad.sink)
        #expect(bad.responses.first?.status == 200, "fail-open")
        let wrong = CapturedSink()
        router.handle(HTTPRequest(method: "GET", path: "/statusline"), sink: wrong.sink)
        #expect(wrong.responses.first?.status == 405)
    }
}
