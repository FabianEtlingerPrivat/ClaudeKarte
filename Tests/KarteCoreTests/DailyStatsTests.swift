import Foundation
import Testing
@testable import KarteCore

/// Zeile aus einem Protokoll von Claude Code (gekürzt; Texte werden nie gelesen).
func logLine(_ id: String, _ stamp: String, model: String = "claude-opus-5-5", input: Int = 1000, output: Int = 500,
             write: Int = 0, read: Int = 0, request: String = "req_1") -> String {
    #"{"type":"assistant","timestamp":"\#(stamp)","requestId":"\#(request)","message":{"id":"\#(id)","model":"\#(model)","content":[{"type":"text","text":"geheim"}],"usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_creation_input_tokens":\#(write),"cache_read_input_tokens":\#(read)}}}"#
}

/// v3 (J): Tagesstatistik.
@Suite("Tagesstatistik")
struct DailyStatsTests {
    let utc = TimeZone(identifier: "UTC")!

    @Test func dayKeysAndPruning() {
        let now = Date(timeIntervalSince1970: 1_792_850_520) // 24.10.2026
        #expect(StatsBook.dayKey(now, timeZone: utc) == "2026-10-24")
        var book = StatsBook()
        book.update(at: now, timeZone: utc) { $0.allowed += 2 }
        book.update(at: now.addingTimeInterval(-70 * 86400), timeZone: utc) { $0.sessions += 1 }
        #expect(book.days.count == 2)
        book.prune(now: now, timeZone: utc)
        #expect(Array(book.days.keys) == ["2026-10-24"])
        #expect(book.day(now, timeZone: utc).allowed == 2)
    }

    @Test func fileRoundTripWithStrictPermissions() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = StatsFile.url(directory: dir)
        #expect(StatsFile.load(url) == StatsBook(), "ohne Datei leer")
        let book = StatsBook(days: ["2026-10-24": DayCounters(sessions: 3, allowed: 12, denied: 2, questions: 4, workSeconds: 8100)])
        try StatsFile.save(book, to: url)
        #expect(StatsFile.load(url) == book)
        var st = stat()
        #expect(lstat(url.path, &st) == 0 && Int(st.st_mode) & 0o777 == 0o600)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("\"allowed\":12") && !text.contains("git"), "nur Zahlen")
        try "kaputt".write(to: url, atomically: true, encoding: .utf8)
        #expect(StatsFile.load(url) == StatsBook(), "kaputte Datei: neu beginnen")
    }

    @Test func parsesUsageLinesOnly() throws {
        let line = Data(logLine("msg_1", "2026-10-24T12:00:00.000Z", write: 2000, read: 10000).utf8)
        let r = try #require(UsageLog.parseLine(line))
        #expect(r.tokens == 13_500 && r.model == "claude-opus-5-5" && r.key == "msg_1|req_1")
        #expect(UsageLog.parseLine(Data(#"{"type":"user","message":{"content":"hi"}}"#.utf8)) == nil)
        #expect(UsageLog.parseLine(Data("kein json".utf8)) == nil)
        let data = Data(([logLine("a", "2026-10-24T12:00:00Z"), #"{"type":"summary","summary":"x"}"#, "",
                          logLine("b", "2026-10-24T13:00:00Z")]).joined(separator: "\n").utf8)
        #expect(UsageLog.records(in: data).count == 2)
    }

    @Test func costsFromPriceList() throws {
        let opus = try #require(UsageLog.parseLine(Data(logLine("a", "2026-10-24T12:00:00Z", input: 1_000_000, output: 1_000_000,
                                                                write: 1_000_000, read: 1_000_000).utf8)))
        let opusCost: Double = 4 + 20 + 5 + 0.2
        #expect(abs((UsageLog.cost(of: opus) ?? 0) - opusCost) < 1e-9, "Opus 5.5: 4/20 $, Schreiben 1,25×, Lesen 0,20 $")
        var sonnet = opus
        sonnet.model = "claude-sonnet-4-6"
        let sonnetCost: Double = 3 + 15 + 3.75 + 0.3
        #expect(abs((UsageLog.cost(of: sonnet) ?? 0) - sonnetCost) < 1e-9)
        var opus5 = opus
        opus5.model = "claude-opus-5"
        let opus5Cost: Double = 5 + 25 + 6.25 + 0.5
        #expect(abs((UsageLog.cost(of: opus5) ?? 0) - opus5Cost) < 1e-9, "längste passende Vorsilbe")
        var unknown = opus
        unknown.model = "<synthetic>"
        #expect(UsageLog.cost(of: unknown) == nil)
        unknown.costUSD = 1.5
        #expect(UsageLog.cost(of: unknown) == 1.5, "costUSD aus dem Protokoll gewinnt")
    }

    @Test func summarizesPerDayWithoutDuplicates() throws {
        let lines = [logLine("a", "2026-10-24T12:00:00Z"), logLine("a", "2026-10-24T12:00:00Z"),
                     logLine("b", "2026-10-23T23:30:00Z", model: "?"), logLine("c", "2026-09-01T10:00:00Z")]
        let records = lines.compactMap { UsageLog.parseLine(Data($0.utf8)) }
        let since = Date(timeIntervalSince1970: 1_790_000_000) // 21.09.2026
        let days = UsageLog.summarize(records, since: since, timeZone: utc)
        #expect(days.keys.sorted() == ["2026-10-23", "2026-10-24"])
        #expect(days["2026-10-24"]?.tokens == 1500, "doppelte Nachricht zählt einmal")
        #expect(days["2026-10-23"]?.costIncomplete == true)
        let line = StatsText.dayLine("2026-10-24", try #require(days["2026-10-24"]), timeZone: utc)
        #expect(line == "Sa 24.10.  2 k Tokens · ~0,01 $")
    }

    @Test func scansProjectFolderWithCache() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let project = dir.appendingPathComponent("projects/-Users-x-karte")
        try FileManager.default.createDirectory(at: project.appendingPathComponent("s1/subagents"), withIntermediateDirectories: true)
        try logLine("a", "2026-10-24T12:00:00Z").write(to: project.appendingPathComponent("s1.jsonl"), atomically: true, encoding: .utf8)
        try logLine("b", "2026-10-24T12:00:00Z").write(to: project.appendingPathComponent("s1/subagents/agent-1.jsonl"), atomically: true, encoding: .utf8)
        try "egal".write(to: project.appendingPathComponent("notiz.txt"), atomically: true, encoding: .utf8)
        var cache = UsageLog.ScanCache()
        let since = Date().addingTimeInterval(-3600)
        #expect(UsageLog.scan(projects: dir.appendingPathComponent("projects"), since: since, cache: &cache).count == 2)
        #expect(cache.files.count == 2)
        #expect(UsageLog.scan(projects: dir.appendingPathComponent("projects"), since: since, cache: &cache).count == 2, "aus dem Zwischenspeicher")
        #expect(UsageLog.scan(projects: dir.appendingPathComponent("projects"), since: Date().addingTimeInterval(3600), cache: &cache).isEmpty,
                "nur kürzlich geänderte Dateien")
        #expect(UsageLog.scan(projects: dir.appendingPathComponent("fehlt"), since: since, cache: &cache).isEmpty)
    }

    @Test func texts() {
        #expect(StatsText.duration(8100) == "2 h 15 min")
        #expect(StatsText.duration(59) == "1 min")
        #expect(StatsText.tokens(1_234_567) == "1,2 Mio.")
        #expect(StatsText.tokens(850_400) == "850 k")
        #expect(StatsText.tokens(120) == "120")
        #expect(StatsText.dollars(3.4) == "3,40 $")
        #expect(StatsText.today(DayCounters(sessions: 1, allowed: 12, denied: 2, questions: 1, workSeconds: 720))
                == ["1 Sitzung · Arbeitszeit 12 min", "Freigaben: 12 erlaubt, 2 abgelehnt · 1 Frage"])
    }
}

@Suite("Tagesstatistik im Store", .serialized)
@MainActor
struct DailyStatsStoreTests {
    final class Clock: @unchecked Sendable {
        var now = Date(timeIntervalSince1970: 1_792_850_520)
    }

    @Test func countsDecisionsQuestionsSessionsAndWork() throws {
        let clock = Clock()
        let store = KarteStore(now: { clock.now }, gitBranch: { _ in nil })
        store.statsTimeZone = TimeZone(identifier: "UTC")!
        var start = hook(.sessionStart)
        start.source = "startup"
        store.receiveStatus(start)
        start.source = "clear"
        store.receiveStatus(start)
        store.receiveStatus(hook(.userPromptSubmit))
        clock.now += 600
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        store.allow(try #require(store.current?.id))
        clock.now += 300
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        store.denyAndStop(try #require(store.current?.id))
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        store.passThrough(try #require(store.current?.id))
        store.receiveQuestion(hook(.preToolUse, tool: "AskUserQuestion", input: askJSON), sink: CapturedSink().sink)
        let day = store.stats.day(clock.now, timeZone: TimeZone(identifier: "UTC")!)
        #expect(day.sessions == 1, "/clear zählt nicht als neue Sitzung")
        #expect(day.allowed == 1 && day.denied == 1, "„Im Terminal“ zählt nicht")
        #expect(day.questions == 1)
        #expect(day.workSeconds == 900, "10 min bis zur ersten Freigabe, 5 min nach dem Erlauben")
        #expect(store.statsRevision > 0)
    }

    @Test func workIsCappedAndEndsWithSession() {
        let clock = Clock()
        let store = KarteStore(now: { clock.now }, gitBranch: { _ in nil })
        store.receiveStatus(hook(.userPromptSubmit))
        clock.now += 5 * 3600
        store.receiveStatus(hook(.sessionEnd))
        #expect(store.stats.day(clock.now).workSeconds == KarteStore.maxWorkInterval)
    }

    @Test func demoSessionsDoNotCount() throws {
        let store = KarteStore(gitBranch: { _ in nil })
        store.excludedFromStats = { $0.hasPrefix("demo-") }
        store.receiveStatus(hook(.sessionStart, session: "demo-x"))
        store.receivePermission(hook(.permissionRequest, session: "demo-x", tool: "Bash", input: bashLS), sink: CapturedSink().sink)
        store.deny(try #require(store.current?.id))
        #expect(store.stats.days.isEmpty && store.statsRevision == 0)
    }

    @Test func loadKeepsOnlyRecentDays() {
        let store = KarteStore(gitBranch: { _ in nil })
        store.loadStats(StatsBook(days: ["2001-01-01": DayCounters(sessions: 9), StatsBook.dayKey(Date()): DayCounters(sessions: 2)]))
        #expect(store.stats.days.count == 1)
        #expect(store.stats.day(Date()).sessions == 2)
    }
}
