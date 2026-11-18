import Foundation
import Testing
@testable import KarteCore

/// Die Vorlage aus dem Repo (dieselbe Datei, die anrichten.py beim ersten Lauf übernimmt).
func templateBrigade() throws -> Brigade {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("kueche/brigade.json")
    return try #require(Brigade.parse(try Data(contentsOf: url)))
}

@Suite("Küche: Brigade")
struct BrigadeTests {
    @Test func templateHasThreeFixedPresetsAndStartsBalanced() throws {
        let brigade = try templateBrigade()
        #expect(brigade.presets.map(\.name) == ["Ausgewogen", "Sparsam", "Volle Power"])
        #expect(brigade.presets.allSatisfy { $0.fixed })
        #expect(brigade.activePreset == "Ausgewogen")
        #expect(brigade.menuTitle == "Küche · Ausgewogen")
        let start = Brigade.Role.allCases.map { brigade.roles[$0].map { "\($0.model)/\($0.effort)" } ?? "-" }
        #expect(start == ["fable/high", "opus/high", "sonnet/medium", "sonnet/medium", "haiku/low", "sonnet/high", "gpt-6.2-sol/high"])
        #expect(brigade.warnings.isEmpty)
        for preset in brigade.presets {
            #expect(Brigade(roles: preset.roles, presets: brigade.presets).warnings.isEmpty, "\(preset.name)")
            #expect(preset.roles[.sous]?.effort != "max", "settings.json nimmt max nicht")
            #expect(preset.roles[.codex] == Brigade.Cast(model: "gpt-6.2-sol", effort: "high"))
        }
    }

    @Test func loadsBrigadeAndPresetsWithSixRoles() throws {
        let brigade = try templateBrigade()
        let legacy = try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "rollen": alteBesetzung(brigade.roles),
            "presets": brigade.presets.map { ["name": $0.name, "fest": $0.fixed, "rollen": alteBesetzung($0.roles)] }
        ])
        #expect(Brigade.parse(legacy) == brigade)
    }

    private func alteBesetzung(_ casts: [Brigade.Role: Brigade.Cast]) -> [String: [String: String]] {
        Dictionary(uniqueKeysWithValues: casts.filter { $0.key != .codex }.map { role, cast in
            (role.rawValue, ["modell": cast.model, "aufwand": cast.effort])
        })
    }

    @Test func rejectsInvalidCodexCastAndUnknownRoles() throws {
        var casts = alteBesetzung(try templateBrigade().roles)
        casts["codex"] = ["modell": "gpt-6.2-sol", "aufwand": "extrem"]
        let badEffort = try JSONSerialization.data(withJSONObject: ["version": 1, "rollen": casts, "presets": []])
        #expect(Brigade.parse(badEffort) == nil)
        casts["fremd"] = casts.removeValue(forKey: "codex")
        let unknownRole = try JSONSerialization.data(withJSONObject: ["version": 1, "rollen": casts, "presets": []])
        #expect(Brigade.parse(unknownRole) == nil)
    }

    @Test func readsConfiguredCodexModel() {
        #expect(Brigade.configuredCodexModel(in: """
        # model = "kommentar"
          model = 'anbieter/modell-id' # Kommentar
        [projekte]
        model = "andere-id"
        """) == "anbieter/modell-id")
        #expect(Brigade.configuredCodexModel(in: #"model = "gpt-6.2-sol""#) == "gpt-6.2-sol")
        #expect(Brigade.configuredCodexModel(in: "[projekte]\nmodel = \"andere-id\"") == nil)
        #expect(Brigade.configuredCodexModel(in: #"model = "--ungueltig""#) == nil)
        #expect(Brigade.isCodexModelID("id mit Leerzeichen") == false)
    }

    @Test(arguments: [
        #"{"version": 2, "rollen": {}, "presets": []}"#,
        #"{"version": 1, "rollen": {"berater": {"modell": "fable", "aufwand": "high"}}, "presets": []}"#,
        #"[1, 2]"#,
        "kein json",
    ])
    func rejectsBrokenFiles(_ text: String) {
        #expect(Brigade.parse(Data(text.utf8)) == nil)
    }

    @Test func changedRoleIsCustom() throws {
        var brigade = try templateBrigade()
        brigade.roles[.koch] = .init(model: "opus", effort: "medium")
        #expect(brigade.activePreset == nil)
        #expect(brigade.menuTitle == "Küche · Eigenes")
        brigade.roles = try #require(brigade.presets.first { $0.name == "Sparsam" }?.roles)
        #expect(brigade.menuTitle == "Küche · Sparsam")
    }

    @Test func weakerAdvisorIsWarned() throws {
        var brigade = try templateBrigade()
        brigade.roles[.berater] = .init(model: "sonnet", effort: "high")
        brigade.roles[.sous] = .init(model: "claude-opus-5-5", effort: "high")
        #expect(brigade.warnings == ["Berater Sonnet 5.5 ist schwächer als der Sous Chef (claude-opus-5-5) und wird nicht genutzt"])
        brigade.roles[.berater] = .init(model: "off", effort: "high")
        #expect(brigade.warnings.isEmpty, "ausgeschalteter Berater ist kein Problem")
        #expect(Brigade.rank("claude-fable-5-2") == 4 && Brigade.rank("haiku") == 1 && Brigade.rank("gpt") == nil)
    }

    @Test func labels() throws {
        let brigade = try templateBrigade()
        #expect(brigade.roleTitle(.sous) == "Sous Chef: Sonnet 5.5 · mittel")
        #expect(brigade.roleTitle(.berater) == "Berater: Fable 5.2", "Berater ohne Aufwand")
        #expect(brigade.roleTitle(.pruefer) == "Prüfer: Sonnet 5.5 · hoch")
        #expect(Brigade.modelLabel("off") == "aus" && Brigade.modelLabel("claude-x-1") == "claude-x-1")
        #expect(Brigade.effortLabel("xhigh") == "sehr hoch")
    }

    @Test func presetNamesAreChecked() throws {
        var brigade = try templateBrigade()
        brigade.presets.append(.init(name: "Meins", fixed: false, roles: brigade.roles))
        #expect(brigade.nameProblem("  Schnell ") == nil)
        #expect(brigade.nameProblem("meins") == nil, "eigenes Preset überschreiben geht")
        #expect(brigade.nameProblem("sparsam") == "„Sparsam“ ist ein festes Preset.")
        #expect(brigade.nameProblem("eigenes") == "„Eigenes“ ist reserviert.")
        #expect(brigade.nameProblem("   ") == "Der Name darf nicht leer sein.")
        #expect(brigade.nameProblem(String(repeating: "x", count: 41)) == "Höchstens 40 Zeichen.")
        #expect(brigade.nameProblem("-x") == "Der Name darf nicht mit „-“ beginnen.")
        #expect(brigade.nameProblem("a\u{202E}b") == "Der Name enthält Steuerzeichen.")
        brigade.presets.append(.init(name: "Zwei", fixed: false, roles: brigade.roles))
        #expect(brigade.nameProblem("ZWEI", renaming: "Meins") == "„Zwei“ gibt es schon.")
        #expect(brigade.nameProblem("MEINS", renaming: "Meins") == nil, "nur Groß-/Kleinschreibung ändern")
        #expect(brigade.customPreset(named: " meins ") == "Meins", "Speichern fragt vor dem Überschreiben")
        #expect(brigade.customPreset(named: "Sparsam") == nil && brigade.customPreset(named: "Neu") == nil)
        #expect(brigade.nameProblem(String(repeating: "a\u{0308}", count: 21)) == "Höchstens 40 Zeichen.", "zählt wie Python")
    }

    @Test func commandArguments() {
        let dir = "/Users/x/.claude"
        #expect(KuecheCommand.preset("Volle Power").arguments(claudeDirectory: dir)
            == ["--claude-dir", dir, "preset", "Volle Power", "--apply", "--yes"])
        #expect(KuecheCommand.role(.sous, model: "haiku", effort: nil).arguments(claudeDirectory: dir)
            == ["--claude-dir", dir, "rolle", "sous", "--modell", "haiku", "--apply", "--yes"])
        #expect(KuecheCommand.role(.pruefer, model: nil, effort: "xhigh").arguments(claudeDirectory: dir)
            == ["--claude-dir", dir, "rolle", "pruefer", "--aufwand", "xhigh", "--apply", "--yes"])
        #expect(KuecheCommand.save(" Mein Preset ").arguments(claudeDirectory: dir)
            == ["--claude-dir", dir, "speichern", "Mein Preset", "--apply", "--yes"])
        #expect(KuecheCommand.rename("A", to: "B ").arguments(claudeDirectory: dir)
            == ["--claude-dir", dir, "umbenennen", "A", "B", "--apply", "--yes"])
        #expect(KuecheCommand.delete("A").arguments(claudeDirectory: dir)
            == ["--claude-dir", dir, "loeschen", "A", "--apply", "--yes"])
        #expect(Brigade.fileURL(claudeDirectory: URL(fileURLWithPath: dir)).path == dir + "/sous-chef/brigade.json")
    }
}

@Suite("Küche: Menü")
struct KuecheMenuTests {
    @Test func presetsWithCheckmark() throws {
        let menu = KuecheMenu.make(brigade: try templateBrigade(), busy: false)
        #expect(menu.title == "Küche · Ausgewogen")
        #expect(menu.presets.map(\.title) == ["Ausgewogen", "Sparsam", "Volle Power"])
        #expect(menu.presets.map(\.isOn) == [true, false, false])
        #expect(menu.presets[1].command == .preset("Sparsam"))
        #expect(menu.customPresets.isEmpty)
        #expect(menu.isBusy == false)
    }

    @Test func customShowsEigenesAndOwnPresets() throws {
        var brigade = try templateBrigade()
        brigade.roles[.commis] = .init(model: "sonnet", effort: "low")
        brigade.presets.append(.init(name: "Lesen mit Sonnet", fixed: false, roles: brigade.roles))
        brigade.roles[.commis] = .init(model: "opus", effort: "low")
        let menu = KuecheMenu.make(brigade: brigade, busy: false)
        #expect(menu.title == "Küche · Eigenes")
        let last = try #require(menu.presets.last)
        #expect(last.title == "Eigenes" && last.isOn && last.isEnabled == false && last.command == nil)
        #expect(menu.presets.filter(\.isOn).count == 1)
        #expect(menu.customPresets == ["Lesen mit Sonnet"])
    }

    @Test func roleMenus() throws {
        let menu = KuecheMenu.make(brigade: try templateBrigade(), busy: false)
        #expect(menu.roles.map(\.role) == Brigade.Role.allCases)
        let berater = menu.roles[0]
        #expect(berater.models.map(\.title) == ["Fable 5.2", "Opus 5.5", "Sonnet 5.5", "Haiku 5.5", "aus"])
        #expect(berater.efforts.isEmpty && berater.effortNote == "Aufwand legt Claude Code fest")
        #expect(berater.models.last?.command == .role(.berater, model: "off", effort: nil))
        let sous = menu.roles[2]
        #expect(sous.title == "Sous Chef: Sonnet 5.5 · mittel")
        #expect(sous.efforts.map(\.title) == ["niedrig", "mittel", "hoch", "sehr hoch"], "kein max beim Sous Chef")
        #expect(sous.models.first { $0.isOn }?.title == "Sonnet 5.5")
        #expect(sous.models.first { $0.isOn }?.command == nil, "aktueller Wert ruft nichts auf")
        #expect(sous.efforts[2].command == .role(.sous, model: nil, effort: "high"))
        let commis = menu.roles[4]
        #expect(commis.efforts.count == 5 && commis.effortNote == nil)
        #expect(commis.models.map(\.title).contains("aus") == false)
    }

    @Test func unknownCurrentModelIsListed() throws {
        var brigade = try templateBrigade()
        brigade.roles[.koch] = .init(model: "claude-opus-5-5[1m]", effort: "high")
        let koch = KuecheMenu.make(brigade: brigade, busy: false).roles[3]
        #expect(koch.models.last?.title == "claude-opus-5-5[1m]")
        #expect(koch.models.last?.isOn == true)
    }

    @Test func codexModelsFromCacheListOnlyVisibleOnes() throws {
        let json = Data("""
        {"models": [{"slug": "gpt-9-neu", "visibility": "list"}, {"slug": "gpt-reserve", "visibility": "hide"},
                    {"slug": "kaputt id", "visibility": "list"}, {"slug": "gpt-6.2-sol", "visibility": "list"}]}
        """.utf8)
        #expect(Brigade.codexModels(inCache: json) == ["gpt-9-neu", "gpt-6.2-sol"])
        #expect(Brigade.codexModels(inCache: Data("kein json".utf8)).isEmpty)
        let menu = KuecheMenu.make(brigade: try templateBrigade(), busy: false, availableCodexModels: ["gpt-9-neu", "gpt-6.2-sol"])
        let codex = try #require(menu.roles.first { $0.role == .codex })
        #expect(codex.models.map(\.title) == Brigade.codexModels + ["gpt-9-neu"])
    }

    @Test func codexHasOwnChoicesAndFreeEntry() throws {
        var brigade = try templateBrigade()
        brigade.roles[.codex] = .init(model: "anbieter/aktuell", effort: "ultra")
        let menu = KuecheMenu.make(brigade: brigade, busy: false, configuredCodexModel: "anbieter/konfiguriert")
        let codex = try #require(menu.roles.first { $0.role == .codex })
        #expect(codex.title == "Codex: anbieter/aktuell · äußerst hoch")
        #expect(codex.models.map(\.title) == Brigade.codexModels + ["anbieter/konfiguriert", "anbieter/aktuell"])
        #expect(codex.models[Brigade.codexModels.count].command == .role(.codex, model: "anbieter/konfiguriert", effort: nil))
        #expect(codex.models.last?.isOn == true)
        #expect(codex.efforts.map(\.title) == ["niedrig", "mittel", "hoch", "sehr hoch", "maximal", "äußerst hoch"])
        #expect(codex.efforts[2].command == .role(.codex, model: nil, effort: "high"))
        #expect(codex.efforts[5].isOn)
        #expect(menu.roles.filter(\.canEnterModel).map(\.role) == [.codex])

        let busy = KuecheMenu.make(brigade: brigade, busy: true, configuredCodexModel: "gpt-6.2-sol")
        #expect(busy.roles.last?.models.map(\.title) == Brigade.codexModels + ["anbieter/aktuell"])
        #expect(busy.roles.last?.canEnterModel == false)
    }

    @Test func busyDisablesEverything() throws {
        let menu = KuecheMenu.make(brigade: try templateBrigade(), busy: true)
        #expect(menu.title == "Küche · Ausgewogen (richtet an …)")
        #expect(menu.presets.allSatisfy { $0.isEnabled == false })
        #expect(menu.roles.flatMap { $0.models + $0.efforts }.allSatisfy { $0.isEnabled == false })
    }
}

@Suite("Küche: Diese Woche")
struct WeekShareTests {
    let utc = TimeZone(identifier: "UTC")!

    func record(_ model: String?, _ stamp: String, input: Int = 0, output: Int = 0, key: String? = nil) throws -> TokenUsageRecord {
        TokenUsageRecord(date: try #require(UsageLog.parseDate(stamp)), model: model, input: input, output: output,
                         cacheWrite: 0, cacheRead: 0, costUSD: nil, key: key)
    }

    @Test func fable52Price() throws {
        let r = TokenUsageRecord(date: Date(), model: "claude-fable-5-2", input: 1_000_000, output: 1_000_000,
                                 cacheWrite: 1_000_000, cacheRead: 1_000_000, costUSD: nil, key: nil)
        let expected = 8.0 + 40 + 8 * 1.25 + 0.2
        #expect(abs((UsageLog.cost(of: r) ?? 0) - expected) < 1e-9, "Fable 5.2: 8/40 $, Lesen 0,20 $")
        var older = r
        older.model = "claude-fable-5-1"
        #expect(abs((UsageLog.cost(of: older) ?? 0) - (10 + 50 + 12.5 + 0.25)) < 1e-9, "Fable 5.1 unverändert")
    }

    @Test(arguments: [
        ("claude-fable-5-2", "Fable"), ("claude-mythos-5-1", "Fable"), ("claude-opus-5-5", "Opus"),
        ("claude-sonnet-5-5", "Sonnet"), ("claude-haiku-5-5", "Haiku"), ("<synthetic>", "Andere"),
    ])
    func families(_ model: String, _ family: String) {
        #expect(UsageLog.family(model) == family)
    }

    @Test func sharesSinceWeekStartWithoutDuplicates() throws {
        let since = try #require(UsageLog.parseDate("2026-11-09T00:00:00Z"))
        let records = [
            try record("claude-opus-5-5", "2026-11-10T10:00:00Z", output: 300_000, key: "a"),   // 6 $
            try record("claude-opus-5-5", "2026-11-10T10:00:00Z", output: 300_000, key: "a"),   // doppelt
            try record("claude-sonnet-5-5", "2026-11-11T10:00:00Z", output: 300_000, key: "b"), // 3 $
            try record("claude-haiku-5-5", "2026-11-11T11:00:00Z", output: 2_000_000, key: "c"), // 1 $
            try record("claude-fable-5-2", "2026-11-08T23:00:00Z", output: 1_000_000, key: "d"), // letzte Woche
        ]
        let shares = UsageLog.modelShares(records, since: since)
        #expect(shares.map(\.family) == ["Opus", "Sonnet", "Haiku"])
        #expect(abs(shares[0].cost - 6) < 1e-9)
        #expect(StatsText.weekLine(shares) == "Diese Woche: Opus 60 % · Sonnet 30 % · Haiku 10 %")
    }

    @Test func weekLineEdgeCases() {
        #expect(StatsText.weekLine([]) == "Diese Woche: noch keine Einträge")
        #expect(StatsText.weekLine([("Andere", 0, 300), ("Opus", 0, 100)]) == "Diese Woche: Andere 75 % · Opus 25 %", "ohne Preise nach Tokens")
        #expect(StatsText.weekLine([("Opus", 999, 1), ("Haiku", 0.001, 1)]) == "Diese Woche: Opus 100 %", "unter 0,5 % fällt weg")
        #expect(StatsText.weekLine([("Sonnet", 3, 100), ("Andere", 0, 400)]) == "Diese Woche: Sonnet 100 % · Andere ohne Preis")
    }

    @Test func weekStartsOnMonday() throws {
        let thursday = try #require(UsageLog.parseDate("2026-11-12T15:30:00Z"))
        #expect(StatsText.weekStart(thursday, timeZone: utc) == UsageLog.parseDate("2026-11-09T00:00:00Z"))
        let monday = try #require(UsageLog.parseDate("2026-11-09T00:00:00Z"))
        #expect(StatsText.weekStart(monday, timeZone: utc) == monday)
        let sunday = try #require(UsageLog.parseDate("2026-11-15T23:59:00Z"))
        #expect(StatsText.weekStart(sunday, timeZone: utc) == monday)
    }
}

@Suite("Menü: nur laufende Sitzungen", .serialized)
@MainActor
struct SessionFilterTests {
    func info(_ id: String, _ phase: SessionPhase, minutesAgo: Double, now: Date) -> SessionInfo {
        let t = now.addingTimeInterval(-minutesAgo * 60)
        return SessionInfo(id: id, cwd: "/p/\(id)", projectName: id, phase: phase, startedAt: t, lastActivity: t)
    }

    @Test func idleIsHiddenDoneOnlyFor30Minutes() {
        let now = Date()
        let sessions = [
            info("bereit", .idle, minutesAgo: 1, now: now),
            info("arbeitet", .working, minutesAgo: 300, now: now),
            info("wartet", .waiting, minutesAgo: 600, now: now),
            info("fertig-frisch", .done, minutesAgo: 29.9, now: now),
            info("fertig-alt", .done, minutesAgo: 30, now: now),
        ]
        let model = MenuModel.make(sessions: sessions, queue: [], selectedID: nil, now: now)
        #expect(model.sessions.map(\.id) == ["fertig-frisch", "arbeitet", "wartet"])
        #expect(model.hiddenSessions == 0, "ausgeblendete Sitzungen zählen nicht als „weitere“")
        #expect(model.isWaiting, "„wartet“ färbt den Hawara weiter orange")
    }

    @Test func sessionsWithCardsAlwaysShow() {
        let now = Date()
        let item = PendingItem(id: UUID(), sessionID: "bereit", projectName: "bereit", agentType: nil, createdAt: now,
                               kind: .permission(safeCard), toolName: "Bash", toolInput: nil, toolUseID: nil)
        let model = MenuModel.make(sessions: [info("bereit", .idle, minutesAgo: 90, now: now)], queue: [item], selectedID: nil, now: now)
        #expect(model.sessions.map(\.id) == ["bereit"])
    }

    @Test func moreLineCountsOnlyVisibleSessions() {
        let now = Date()
        var sessions = (0..<10).map { info("w\($0)", .working, minutesAgo: Double($0), now: now) }
        sessions += (0..<20).map { info("i\($0)", .idle, minutesAgo: 0, now: now) }
        sessions += (0..<5).map { info("d\($0)", .done, minutesAgo: 45, now: now) }
        let model = MenuModel.make(sessions: sessions, queue: [], selectedID: nil, now: now)
        #expect(model.sessions.count == MenuModel.maxSessions)
        #expect(model.hiddenSessions == 2)
    }

    func idleNotification(_ session: String) -> HookInput {
        var h = hook(.notification, session: session, cwd: "/p/\(session)", message: "Claude is waiting for your input")
        h.notificationType = "idle_prompt"
        return h
    }

    /// Claude Code meldet ca. 60 s nach dem letzten Zug „waiting for your input“ (idle_prompt).
    /// Das färbt den Hawara wie bisher orange, hält eine fertige Sitzung aber nicht ewig im Menü.
    @Test func idlePromptAfterStopStillExpires() {
        var clock = Date()
        let store = KarteStore(now: { clock })
        store.receiveStatus(hook(.userPromptSubmit, session: "a", cwd: "/p/a"))
        store.receiveStatus(hook(.stop, session: "a", cwd: "/p/a", last: "Fertig."))
        clock = clock.addingTimeInterval(60)
        store.receiveStatus(idleNotification("a"))
        #expect(store.sessions["a"]?.phase == .waiting, "Store wie bisher")
        #expect(MenuModel.make(store: store, now: clock).isWaiting, "Hawara wie bisher orange")
        clock = clock.addingTimeInterval(20 * 60)
        store.receiveStatus(idleNotification("a"))
        #expect(MenuModel.make(store: store, now: clock).sessions.map(\.id) == ["a"])
        clock = clock.addingTimeInterval(10 * 60)
        #expect(MenuModel.make(store: store, now: clock).sessions.isEmpty, "30 min nach dem Stop weg")
        store.receiveStatus(hook(.userPromptSubmit, session: "a", cwd: "/p/a"))
        #expect(MenuModel.make(store: store, now: clock).sessions.map(\.id) == ["a"], "neuer Zug: wieder da")
    }

    @Test func idlePromptOnFreshSessionStaysHidden() {
        let store = KarteStore()
        store.receiveStatus(hook(.sessionStart, session: "neu", cwd: "/p/neu"))
        store.receiveStatus(idleNotification("neu"))
        #expect(MenuModel.make(store: store).sessions.isEmpty)
        store.receiveStatus(idleNotification("unbekannt"))
        #expect(MenuModel.make(store: store).sessions.isEmpty, "unbekannte Sitzung mit Leerlauf-Meldung gilt als bereit")
    }

    @Test func realWaitingNotificationStaysListed() {
        let store = KarteStore()
        store.receiveStatus(hook(.stop, session: "a", cwd: "/p/a"))
        var h = hook(.notification, session: "a", cwd: "/p/a", message: "Claude needs your permission to use Bash")
        h.notificationType = "permission_prompt"
        store.receiveStatus(h)
        let far = Date().addingTimeInterval(3 * 3600)
        #expect(MenuModel.make(store: store, now: far).sessions.map(\.status) == ["wartet auf dich"], "echtes Warten bleibt")
    }

    @Test func storeSessionDisappearsAfterStopPlus30Minutes() {
        var clock = Date()
        let store = KarteStore(now: { clock })
        store.receiveStatus(hook(.sessionStart, session: "a", cwd: "/p/a"))
        #expect(MenuModel.make(store: store, now: clock).sessions.isEmpty, "frisch gestartet = bereit")
        store.receiveStatus(hook(.userPromptSubmit, session: "a", cwd: "/p/a"))
        #expect(MenuModel.make(store: store, now: clock).sessions.map(\.status) == ["arbeitet"])
        store.receiveStatus(hook(.stop, session: "a", cwd: "/p/a", last: "Fertig."))
        clock = clock.addingTimeInterval(29 * 60)
        #expect(MenuModel.make(store: store, now: clock).sessions.map(\.status) == ["fertig"])
        clock = clock.addingTimeInterval(2 * 60)
        #expect(MenuModel.make(store: store, now: clock).sessions.isEmpty)
    }
}
