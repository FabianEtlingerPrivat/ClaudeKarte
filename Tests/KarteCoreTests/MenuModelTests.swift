import Foundation
import Testing
@testable import KarteCore

struct CodexRunMenuTests {
    @Test func picksNewestCompletedLog() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let logs = home.appendingPathComponent("sous-chef/codex-laeufe")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let id = "1234567890abcdef1234567890abcdef"
        let ok = logs.appendingPathComponent("codex-20261118-100000-100000-\(id)-ok.log")
        let fehler = logs.appendingPathComponent("codex-20261118-100000-200000-\(id)-fehler.log")
        let unfertig = logs.appendingPathComponent(".codex-zwischenstand.tmp")
        let link = logs.appendingPathComponent("codex-20261118-110000-000000-\(id)-ok.log")
        try Data().write(to: unfertig)
        #expect(MenuModel.CodexRun.latest(claudeDirectory: home) == nil)
        try Data().write(to: fehler)
        try Data().write(to: ok)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: ok)

        let neu = try #require(MenuModel.CodexRun.latest(claudeDirectory: home))
        #expect(neu.logURL.lastPathComponent == fehler.lastPathComponent)
        #expect(neu.date == ISO8601DateFormatter().date(from: "2026-11-18T10:00:00Z"))
        #expect(neu.title.hasPrefix("Letzter Codex-Lauf: "))
        #expect(neu.title.hasSuffix(" · Fehler"))
        try FileManager.default.removeItem(at: fehler)
        let vorher = try #require(MenuModel.CodexRun.latest(claudeDirectory: home))
        #expect(vorher.logURL.lastPathComponent == ok.lastPathComponent)
        #expect(vorher.title.hasSuffix(" · ok"))
    }
}

@Suite("MenuModel", .serialized)
@MainActor
struct MenuModelTests {
    @Test func emptyStoreHasNoBadge() {
        let model = MenuModel.make(store: KarteStore())
        #expect(model.pendingCount == 0 && model.badge == nil && !model.isWaiting && model.sessions.isEmpty)
    }

    @Test("Die Kopfzeile zeigt Schlaf, bis ein Hook eintrifft")
    func headerShowsSleepUntilHookArrives() {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = KarteStore(now: { clock })
        let title = "\(KarteInfo.name) \(KarteInfo.version)"
        #expect(MenuModel.make(store: store, now: clock).headerTitle == title)
        clock.addTimeInterval(MenuModel.sleepDelay)
        #expect(MenuModel.make(store: store, now: clock).headerTitle == "\(title) · schläft")
        #expect(MenuModel.make(store: store, now: clock, serverError: true).headerTitle == title)
        store.receiveStatus(hook(.sessionStart))
        #expect(MenuModel.make(store: store, now: clock).headerTitle == title)
    }

    @Test("Leerlauf-Meldung zählt als Hook und erlaubt nach ihrer Ruhefrist den Schlaf")
    func idlePromptResetsDeadlineWithoutBlockingSleep() {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = KarteStore(now: { clock })
        store.receiveStatus(hook(.stop))
        clock.addTimeInterval(60)
        var idlePrompt = hook(.notification)
        idlePrompt.notificationType = "idle_prompt"
        store.receiveStatus(idlePrompt)

        clock.addTimeInterval(MenuModel.sleepDelay - 1)
        #expect(MenuModel.make(store: store, now: clock).hawaraState == .waiting)
        clock.addTimeInterval(1)
        let sleeping = MenuModel.make(store: store, now: clock)
        #expect(sleeping.hawaraState == .sleeping)
        #expect(sleeping.sessions.map(\.status) == ["fertig"])

        store.receiveStatus(hook(.notification))
        clock.addTimeInterval(MenuModel.sleepDelay)
        #expect(MenuModel.make(store: store, now: clock).hawaraState == .waiting)
    }

    @Test func countsPerSessionWithStatusAndCards() throws {
        let store = KarteStore()
        store.receiveStatus(hook(.preToolUse, session: "w", tool: "Bash", input: bashLS, cwd: "/p/arbeit"))
        store.receivePermission(hook(.permissionRequest, session: "a", tool: "Bash", input: "{\"command\":\"git status\"}", cwd: "/p/eins"), sink: CapturedSink().sink)
        store.receiveQuestion(hook(.preToolUse, session: "a", tool: "AskUserQuestion", input: askJSON, cwd: "/p/eins"), sink: CapturedSink().sink)
        store.receivePermission(hook(.permissionRequest, session: "b", tool: "Write", input: "{\"file_path\":\"/p/zwei/x.txt\",\"content\":\"y\"}", cwd: "/p/zwei"), sink: CapturedSink().sink)
        store.selectNext()
        let model = MenuModel.make(store: store)
        #expect(model.pendingCount == 3)
        #expect(model.badge == "3")
        #expect(model.isWaiting)
        #expect(model.sessions.map(\.id) == ["a", "b", "w"], "Sitzungen mit offenen Karten zuerst")
        let a = model.sessions[0]
        #expect(a.title == "eins – wartet auf dich · 2 offen")
        #expect(a.cards.map(\.title) == ["Befehl ausführen: git status", "Frage: Welche Farbe? (+1)"])
        #expect(a.cards.map(\.isSelected) == [false, true], "die vorn gezeigte Karte ist markiert")
        #expect(model.sessions[1].title == "zwei – wartet auf dich · 1 offen")
        #expect(model.sessions[1].cards.first?.title == "Datei schreiben: /p/zwei/x.txt")
        #expect(model.sessions[2].title == "arbeit – arbeitet · führt `ls -la` aus", "Status mit Werkzeug und Ziel (v3), ohne „0 offen\"")
        #expect(model.sessions[2].cards.isEmpty)
    }

    @Test func titlesAreShortenedAndSanitized() throws {
        let store = KarteStore()
        let evil = "echo hi\u{202E}txt.exe\u{200B}" + String(repeating: "x", count: 200) + "\nrm -rf /"
        let body = String(data: try JSONEncoder().encode(["command": evil]), encoding: .utf8)!
        store.receivePermission(hook(.permissionRequest, session: "s", tool: "Bash", input: body, cwd: "/p/\u{202E}fdp.exe"), sink: CapturedSink().sink)
        store.receiveStatus(hook(.preToolUse, session: "t", tool: "Bash\u{202E}x", input: bashLS, cwd: "/p/drei"))
        let model = MenuModel.make(store: store)
        let card = try #require(model.sessions.first?.cards.first)
        #expect(!card.title.unicodeScalars.contains { $0.value == 0x202E || $0.value == 0x200B || $0 == "\n" })
        #expect(card.title.contains("\u{FFFD}"), "versteckte Zeichen werden sichtbar ersetzt")
        #expect(card.title.count <= 62 && card.title.hasSuffix("…"))
        for s in model.sessions {
            #expect(!s.title.unicodeScalars.contains { $0.value == 0x202E || $0 == "\n" }, "\(s.title)")
        }
    }

    @Test func multiLineCommandsStayOnOneLine() {
        let store = KarteStore()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: "{\"command\":\"cd x\\nmake\"}"), sink: CapturedSink().sink)
        #expect(MenuModel.make(store: store).sessions[0].cards[0].title == "Befehl ausführen: cd x ⏎ make")
    }

    @Test func subagentCardsNameTheAgent() {
        let store = KarteStore()
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS, agentID: "ag1"), sink: CapturedSink().sink)
        #expect(MenuModel.make(store: store).sessions[0].cards[0].title == "Explore: Befehl ausführen: ls -la")
    }

    @Test func limitsSessionsAndCards() {
        let store = KarteStore()
        for i in 0..<7 {
            store.receivePermission(hook(.permissionRequest, session: "viel", tool: "Bash", input: "{\"command\":\"echo \(i)\"}"), sink: CapturedSink().sink)
        }
        for i in 0..<12 { store.receiveStatus(hook(.preToolUse, session: "leer\(i)", tool: "Bash", input: bashLS)) }
        let model = MenuModel.make(store: store)
        #expect(model.sessions[0].cards.count == MenuModel.maxCardsPerSession)
        #expect(model.sessions[0].hiddenCards == 2)
        #expect(model.sessions.count == MenuModel.maxSessions)
        #expect(model.hiddenSessions == 5)
        #expect(model.badge == "7")
    }

    @Test func waitingWithoutCardsIsStillOrange() {
        let store = KarteStore()
        store.receiveStatus(hook(.notification, message: "Claude is waiting for your input"))
        let model = MenuModel.make(store: store)
        #expect(model.isWaiting && model.badge == nil)
    }

    @Test func badgeCapsAt99() {
        let items = (0..<120).map { _ in
            PendingItem(id: UUID(), sessionID: "s", projectName: "p", agentType: nil, createdAt: Date(),
                        kind: .permission(safeCard), toolName: "Bash", toolInput: nil, toolUseID: nil)
        }
        #expect(MenuModel.make(sessions: [], queue: items, selectedID: nil).badge == "99+")
    }

    /// Ein Klick im Menü ruft `select(id)` auf und entscheidet nichts.
    @Test func menuSelectionOnlySelects() throws {
        let store = KarteStore()
        let sinks = [CapturedSink(), CapturedSink()]
        store.receivePermission(hook(.permissionRequest, session: "a", tool: "Bash", input: bashLS), sink: sinks[0].sink)
        store.receivePermission(hook(.permissionRequest, session: "b", tool: "Bash", input: bashLS), sink: sinks[1].sink)
        let target = try #require(MenuModel.make(store: store).sessions.last?.cards.first?.id)
        #expect(store.select(target))
        #expect(MenuModel.make(store: store).sessions.last?.cards.first?.isSelected == true)
        #expect(sinks.allSatisfy { $0.responses.isEmpty })
    }
}
