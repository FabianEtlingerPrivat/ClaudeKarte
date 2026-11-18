import Foundation
import Observation

public enum SessionPhase: String, Sendable, Equatable, Codable {
    case idle, working, waiting, done
}

public struct SessionInfo: Sendable, Equatable, Identifiable {
    public let id: String
    public var cwd: String?
    public var projectName: String
    public var phase: SessionPhase
    public var currentTool: String?
    /// Was das Werkzeug gerade tut, z. B. „liest CLAUDE.md" (v3).
    public var currentActivity: String?
    /// Git-Branch des Projekts (v3), ohne Repo `nil`.
    public var branch: String?
    /// Aufgabenliste der Sitzung (v3).
    public var tasks = TaskProgress()
    public var waitingMessage: String?
    public var lastSummary: String?
    public var startedAt: Date
    public var lastActivity: Date
    public var modLastSeen: Date?
    /// Wann die Sitzung zuletzt fertig wurde (Stop), für die 30 min im Menü.
    public var doneAt: Date?
    /// „wartet" kommt nur von der Leerlauf-Meldung (`idle_prompt`, ca. 60 s nach dem letzten Zug):
    /// der Zustand davor. Für das Menü zählt die Sitzung dann weiter als „fertig" bzw. „bereit".
    public var idlePromptFrom: SessionPhase?

    /// Kurzer Statustext für Menü und Übersicht.
    public var statusText: String {
        switch phase {
        case .idle: "bereit"
        case .working: (currentActivity ?? currentTool).map { "arbeitet · \($0)" } ?? "arbeitet"
        case .waiting: "wartet auf dich"
        case .done: "fertig"
        }
    }

    /// Zweite Zeile der Übersicht: worauf gewartet wird bzw. die letzte Antwort.
    public var detailText: String? {
        switch phase {
        case .waiting: waitingMessage ?? lastSummary
        default: lastSummary
        }
    }
}

public enum RelativeTime {
    /// „gerade eben", „vor 3 min", „vor 2 h".
    public static func text(from date: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 45 { return "gerade eben" }
        if s < 3600 { return "vor \(max(1, (s + 30) / 60)) min" }
        if s < 86400 { return "vor \(s / 3600) h" }
        return "vor \(s / 86400) d"
    }
}

public struct PermissionCard: Sendable, Equatable {
    /// Ab hier wird der Hauptinhalt in einem Rollfeld gezeigt (und Erlauben verlangt Gedrückthalten).
    public static let visibleLines = 8
    public static let visibleChars = 500
    /// Vorsichtige Schätzung, wie viele Zeichen in eine Zeile der Karte passen (Monospace).
    public static let columnsPerLine = 45

    public var toolName: String
    /// Kurzer Titel, z. B. „Befehl ausführen".
    public var title: String
    /// Hauptinhalt: Befehl, Dateipfad o. Ä. (gesäubert, lange Leerraum-Folgen sichtbar gemacht).
    public var summary: String
    /// Zeichen des Hauptinhalts, die nicht einmal im Rollfeld gezeigt werden.
    public var hiddenCharacters: Int
    /// Hauptinhalt passt nicht auf die Karte und wird gerollt.
    public var isLong: Bool
    /// Beschreibung, die Claude selbst mitgeschickt hat.
    public var detail: String?
    /// Ausschnitt des Inhalts (Datei-Inhalt, Änderung, Werkzeug-Parameter).
    public var preview: String?
    /// Größe des vollständigen Inhalts, z. B. „12 Zeilen, 340 Zeichen".
    public var previewInfo: String?
    /// Parameter, die die Entscheidung tragen, sind nur gekürzt sichtbar.
    public var previewIsDecisive: Bool
    public var previewHiddenCharacters: Int
    /// Ausschnitt passt (umbrochen) nicht auf die Karte und wird gerollt.
    public var previewIsLong: Bool
    /// Grund, falls der Befehl oder das Ziel gefährlich ist.
    public var danger: String?
    /// „Immer erlauben (Projekt)" mit der Regel, die Claude Code vorschlägt (nur bei harmlosen, kurzen Befehlen).
    public var alwaysAllow: AlwaysAllowOffer?

    public init(toolName: String, title: String, summary: String, hiddenCharacters: Int = 0, isLong: Bool = false,
                detail: String? = nil, preview: String? = nil, previewInfo: String? = nil, previewIsDecisive: Bool = false,
                previewHiddenCharacters: Int = 0, previewIsLong: Bool = false, danger: String? = nil,
                alwaysAllow: AlwaysAllowOffer? = nil) {
        self.toolName = toolName
        self.title = title
        self.summary = summary
        self.hiddenCharacters = hiddenCharacters
        self.isLong = isLong
        self.detail = detail
        self.preview = preview
        self.previewInfo = previewInfo
        self.previewIsDecisive = previewIsDecisive
        self.previewHiddenCharacters = previewHiddenCharacters
        self.previewIsLong = previewIsLong
        self.danger = danger
        self.alwaysAllow = alwaysAllow
    }

    /// Erlauben nur per Gedrückthalten: bei Gefahr oder wenn nicht alles auf einen Blick sichtbar ist.
    public var requiresHold: Bool {
        danger != nil || isLong || hiddenCharacters > 0 || (previewIsDecisive && (previewHiddenCharacters > 0 || previewIsLong))
    }

    public static func make(toolName: String, toolInput: JSONValue?, cwd: String? = nil,
                            permissionSuggestions: JSONValue? = nil) -> PermissionCard {
        let input = toolInput
        func s(_ key: String) -> String? { input?[key]?.stringValue }
        let title: String
        var summary: String
        var detail: String?
        var content: String?
        var decisive = false
        switch toolName {
        case "Bash":
            title = "Befehl ausführen"
            summary = s("command") ?? ""
            detail = s("description")
        case "Write":
            title = "Datei schreiben"
            summary = s("file_path") ?? ""
            content = s("content")
        case "Edit":
            title = "Datei ändern"
            summary = s("file_path") ?? ""
            content = s("new_string")
        case "MultiEdit":
            title = "Datei ändern"
            summary = s("file_path") ?? ""
            content = input?["edits"]?.arrayValue?.compactMap { $0["new_string"]?.stringValue }.joined(separator: "\n…\n")
        case "NotebookEdit":
            title = "Notebook ändern"
            summary = s("notebook_path") ?? ""
            content = s("new_source")
        case "WebFetch":
            title = "Webseite abrufen"
            summary = s("url") ?? ""
        case "WebSearch":
            title = "Im Web suchen"
            summary = s("query") ?? ""
        case "ExitPlanMode":
            title = "Plan umsetzen"
            summary = s("plan") ?? "Plan-Modus verlassen"
        default:
            title = toolName.hasPrefix("mcp__") ? "Werkzeug benutzen" : "\(toolName) benutzen"
            summary = toolName
            if let obj = input?.objectValue, !obj.isEmpty {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                if let data = try? encoder.encode(input), let text = String(data: data, encoding: .utf8) {
                    content = text
                    decisive = true
                }
            }
        }
        if summary.isEmpty { summary = toolName }
        let main = TextTools.clip(summary, maxChars: 4000, maxLines: 200, showRuns: true)
        // Nach umbrochenen Bildschirmzeilen messen, nicht nur nach Zeilenumbrüchen.
        let isLong = TextTools.wrappedLineCount(main.text, columns: columnsPerLine) > visibleLines
            || main.text.count > visibleChars
        var preview: String?
        var previewInfo: String?
        var previewHidden = 0
        var previewLong = false
        if let content, !content.isEmpty {
            let p = TextTools.clip(content, maxChars: 600, maxLines: 8, showRuns: true)
            preview = p.text
            previewHidden = p.hiddenCharacters
            previewLong = TextTools.wrappedLineCount(p.text, columns: columnsPerLine) > visibleLines
            let lines = content.split(separator: "\n", omittingEmptySubsequences: false).count
            previewInfo = "\(lines) Zeile\(lines == 1 ? "" : "n"), \(content.count) Zeichen"
        }
        var card = PermissionCard(
            toolName: toolName,
            title: title,
            summary: main.text,
            hiddenCharacters: main.hiddenCharacters,
            isLong: isLong,
            detail: detail.map { TextTools.display($0, maxChars: 200, maxLines: 3) },
            preview: preview,
            previewInfo: previewInfo,
            previewIsDecisive: decisive,
            previewHiddenCharacters: previewHidden,
            previewIsLong: previewLong,
            danger: DangerDetector.assess(toolName: toolName, toolInput: input, cwd: cwd)
        )
        card.alwaysAllow = AlwaysAllowOffer.make(suggestions: permissionSuggestions, card: card)
        return card
    }
}

public struct QuestionCard: Sendable, Equatable {
    public var questions: [Question]
    public var originalInput: JSONValue
    public var toolUseID: String?
}

public enum PendingKind: Sendable, Equatable {
    case permission(PermissionCard)
    case question(QuestionCard)
    /// `ExitPlanMode` mit Plan (v3): Umsetzen = `allow`, Überarbeiten = `deny` mit Feedback.
    case plan(PlanCard)
}

extension PendingKind {
    /// Eine Freigabe im Sinn des Hooks (`PermissionRequest`): Freigabe oder Plan.
    public var isPermissionLike: Bool {
        switch self {
        case .permission, .plan: true
        case .question: false
        }
    }
}

public struct PendingItem: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let sessionID: String
    public var projectName: String
    public var agentType: String?
    public let createdAt: Date
    public var kind: PendingKind
    /// Zum Wiedererkennen, wenn das Werkzeug anderswo entschieden wurde.
    var toolName: String
    var toolInput: JSONValue?
    var toolUseID: String?
    /// Git-Branch der Sitzung beim Erscheinen der Karte (v3).
    public var branch: String? = nil
}

public struct FinishedCard: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let sessionID: String
    public var projectName: String
    public var summary: String
    public let createdAt: Date
    public var branch: String? = nil
    /// „Aufgaben: 7 von 7 erledigt" (v3), ohne Aufgabenliste `nil`.
    public var tasksLine: String? = nil
}

/// Wie ein offener Eintrag erledigt wurde.
public enum Resolution: Sendable, Equatable {
    case allowed
    /// Erlaubt und Claude Codes Regel dauerhaft ins Projekt übernommen (`updatedPermissions`).
    case allowedAlways
    case denied
    case answered([String: String])
    /// Frage abgebrochen: abgelehnt und Claude angehalten.
    case cancelled
    /// Freigabe abgelehnt und Claude angehalten.
    case stopped
    /// Plan mit Feedback zurück (Claude bleibt im Plan-Modus).
    case revised
    /// Keine Entscheidung der App: Claude Code macht normal weiter.
    case passedThrough(PassReason)

    public enum PassReason: String, Sendable, Equatable {
        case userChoseTerminal, timeout, clientGone, decidedElsewhere, sessionMovedOn, replaced, shutdown
    }
}

public struct StoreConfig: Sendable {
    /// Wie lange eine Freigabe/Frage höchstens offen bleibt (unter dem Hook-Timeout von 590 s).
    public var holdTimeout: Duration
    /// Längste Wartezeit eines Mod-Abrufs.
    public var maxPollWait: Duration
    /// Wie lange ein Mod als verbunden gilt.
    public var modFreshness: TimeInterval
    public var denyMessage: String
    public var stopMessage: String

    public init(holdTimeout: Duration = .seconds(580), maxPollWait: Duration = .seconds(25), modFreshness: TimeInterval = 60,
                denyMessage: String = "Abgelehnt in ClaudeKarte.",
                stopMessage: String = "Abgelehnt in ClaudeKarte. Der Nutzer hat Claude angehalten.") {
        self.holdTimeout = holdTimeout
        self.maxPollWait = maxPollWait
        self.modFreshness = modFreshness
        self.denyMessage = denyMessage
        self.stopMessage = stopMessage
    }
}

/// Zustand der App: Sitzungen, Warteschlange offener Freigaben und Fragen,
/// „Fertig"-Karte und Nachrichten für den Mod. Läuft auf dem Main Actor.
@MainActor
@Observable
public final class KarteStore {
    public private(set) var sessions: [String: SessionInfo] = [:]
    public private(set) var queue: [PendingItem] = []
    public private(set) var finished: FinishedCard?
    /// Zeit des letzten Stop (für das Hüpfen des Hawara in der Menüleiste).
    public private(set) var lastStopAt: Date?
    /// Eingang des letzten Hooks oder, vor dem ersten Hook, Start des Stores.
    public private(set) var lastHookActivityAt: Date
    /// Die vorn gezeigte Karte (Blättern). Ist immer gesetzt, solange etwas offen ist.
    public private(set) var selectedID: UUID?
    /// Seit wann die aktuelle Karte vorn steht (0,5-s-Sperre für Klicks und Tasten).
    public private(set) var currentShownAt = Date.distantPast
    /// Die letzten Erledigungen (nur im Speicher, für Tests und die Test-Schnittstelle).
    public private(set) var recentResolutions: [(id: UUID, resolution: Resolution)] = []
    /// Nutzungslimits aus der Statuszeile (v3), nur im Speicher.
    public private(set) var usage: UsageLimits?
    /// Tageszähler (v3): Sitzungen, Freigaben, Fragen, Arbeitszeit. Nur Zahlen, keine Inhalte.
    @ObservationIgnored public private(set) var stats = StatsBook()
    /// Steigt bei jeder Änderung der Zähler (die App speichert dann `stats.json`).
    @ObservationIgnored public private(set) var statsRevision = 0
    @ObservationIgnored public var statsTimeZone = TimeZone.current
    /// Sitzungen, die nicht zählen (Demos der App).
    @ObservationIgnored public var excludedFromStats: (String) -> Bool = { _ in false }
    /// Seit wann eine Sitzung arbeitet (für die Arbeitszeit).
    @ObservationIgnored private var workingSince: [String: Date] = [:]

    public let config: StoreConfig
    private let now: () -> Date
    /// Liest den Git-Branch eines Ordners (in Tests ersetzbar).
    private let gitBranch: (String) -> String?

    @ObservationIgnored private var lastCurrentID: UUID?
    @ObservationIgnored private var sinks: [UUID: ResponseSink] = [:]
    @ObservationIgnored private var timeouts: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var outbox: [String: [String]] = [:]
    @ObservationIgnored private var pollers: [String: [(id: UUID, sink: ResponseSink, task: Task<Void, Never>)]] = [:]

    public init(config: StoreConfig = StoreConfig(), now: @escaping () -> Date = Date.init,
                gitBranch: @escaping (String) -> String? = GitBranch.current(cwd:)) {
        self.config = config
        self.now = now
        self.gitBranch = gitBranch
        self.lastHookActivityAt = now()
    }

    /// Die gewählte Karte, sonst die älteste.
    public var current: PendingItem? { selectedID.flatMap { item($0) } ?? queue.first }

    /// Stelle der aktuellen Karte in der Warteschlange (für „‹ 1 von 3 ›").
    public var currentIndex: Int? {
        guard let id = current?.id else { return nil }
        return queue.firstIndex { $0.id == id }
    }

    // MARK: - Blättern (entscheidet nie etwas)

    /// Holt eine offene Karte nach vorn. `false`, wenn es sie nicht (mehr) gibt.
    @discardableResult
    public func select(_ id: UUID) -> Bool {
        guard item(id) != nil else { return false }
        selectedID = id
        noteCurrent()
        return true
    }

    /// Nächste Karte (ohne Umlauf: am Ende bleibt es bei der letzten).
    @discardableResult
    public func selectNext() -> Bool {
        guard let i = currentIndex, i + 1 < queue.count else { return false }
        return select(queue[i + 1].id)
    }

    /// Vorige Karte (ohne Umlauf).
    @discardableResult
    public func selectPrevious() -> Bool {
        guard let i = currentIndex, i > 0 else { return false }
        return select(queue[i - 1].id)
    }

    public var sortedSessions: [SessionInfo] {
        sessions.values.sorted { $0.lastActivity > $1.lastActivity }
    }

    public func isModConnected(sessionID: String) -> Bool {
        guard let seen = sessions[sessionID]?.modLastSeen else { return false }
        return now().timeIntervalSince(seen) < config.modFreshness
    }

    // MARK: - Hook-Eingang

    /// Freigabe-Anfrage (`PermissionRequest`). Hält die Antwort bis zur Entscheidung.
    public func receivePermission(_ input: HookInput, sink: ResponseSink) {
        lastHookActivityAt = now()
        let tool = input.toolName ?? "?"
        touch(input, phase: .waiting)
        noteWork(input.sessionID)
        // Fragen laufen über den PreToolUse-Hook; hier nicht doppelt anzeigen.
        if tool == "AskUserQuestion" {
            sink.send(.json(HookReply.passThrough))
            return
        }
        if tool == "ExitPlanMode", let plan = input.toolInput?["plan"]?.stringValue,
           !plan.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            enqueue(input, kind: .plan(PlanCard.make(plan: plan)), sink: sink)
            return
        }
        let card = PermissionCard.make(toolName: tool, toolInput: input.toolInput, cwd: input.cwd,
                                       permissionSuggestions: input.permissionSuggestions)
        enqueue(input, kind: .permission(card), sink: sink)
    }

    /// `PreToolUse` mit `AskUserQuestion`. Hält die Antwort bis zur Auswahl.
    public func receiveQuestion(_ input: HookInput, sink: ResponseSink) {
        lastHookActivityAt = now()
        touch(input, phase: .waiting)
        guard input.toolName == "AskUserQuestion", let original = input.toolInput,
              let questions = Question.parseList(from: original) else {
            sink.send(.json(HookReply.passThrough))
            return
        }
        let card = QuestionCard(questions: questions, originalInput: original, toolUseID: input.toolUseID)
        enqueue(input, kind: .question(card), sink: sink)
        count(input.sessionID) { $0.questions += 1 }
        noteWork(input.sessionID)
    }

    /// Alle übrigen Ereignisse: Status aktualisieren, sofort antworten.
    public func receiveStatus(_ input: HookInput) {
        lastHookActivityAt = now()
        let sid = input.sessionID
        defer { noteWork(sid) }
        switch input.event {
        case .sessionStart:
            touch(input, phase: .idle)
            // /clear und /compact beginnen keine neue Sitzung im Sinn der Statistik.
            if input.source != "clear", input.source != "compact" { count(sid) { $0.sessions += 1 } }
        case .sessionEnd:
            // Die „Fertig"-Karte bleibt stehen (sie blendet sich selbst aus); antworten geht nicht mehr.
            passThroughAll(sessionID: sid, reason: .sessionMovedOn)
            sessions.removeValue(forKey: sid)
            outbox.removeValue(forKey: sid)
        case .userPromptSubmit:
            touch(input, phase: .working)
            sessions[sid]?.currentTool = nil
            sessions[sid]?.currentActivity = nil
            sessions[sid]?.waitingMessage = nil
            if finished?.sessionID == sid { finished = nil }
            passThroughAll(sessionID: sid, reason: .sessionMovedOn)
        case .preToolUse:
            touch(input, phase: hasPending(sessionID: sid) ? .waiting : .working)
            if input.agentID == nil {
                sessions[sid]?.currentTool = input.toolName
                sessions[sid]?.currentActivity = input.toolName.map { ToolActivity.describe(toolName: $0, toolInput: input.toolInput) }
            }
        case .postToolUse:
            resolveElsewhere(input)
            touch(input, phase: hasPending(sessionID: sid) ? .waiting : .working)
            if input.agentID == nil {
                sessions[sid]?.currentTool = nil
                sessions[sid]?.currentActivity = nil
                switch input.toolName {
                case "TodoWrite": sessions[sid]?.tasks.applyTodoWrite(input.toolInput)
                case "TaskCreate": sessions[sid]?.tasks.applyTaskCreate(input: input.toolInput, response: input.toolResponse)
                case "TaskUpdate": sessions[sid]?.tasks.applyTaskUpdate(input.toolInput)
                default: break
                }
            }
        case .taskCreated, .taskCompleted:
            touch(input, phase: sessions[sid]?.phase ?? .working)
            sessions[sid]?.tasks.applyHook(created: input.event == .taskCreated, id: input.taskID, subject: input.taskSubject)
        case .notification:
            let before = sessions[sid]
            touch(input, phase: .waiting)
            if input.notificationType == "idle_prompt" {
                sessions[sid]?.idlePromptFrom = before?.phase == .waiting ? before?.idlePromptFrom : (before?.phase ?? .idle)
            }
            sessions[sid]?.waitingMessage = input.message.map { TextTools.oneLine($0, maxChars: 120) }
        case .stop:
            passThroughAll(sessionID: sid, reason: .sessionMovedOn)
            touch(input, phase: .done)
            lastStopAt = now()
            sessions[sid]?.doneAt = lastStopAt
            sessions[sid]?.currentTool = nil
            sessions[sid]?.currentActivity = nil
            let text = TextTools.oneLine(input.lastAssistantMessage ?? "", maxChars: 220)
            sessions[sid]?.lastSummary = text
            let tasks = sessions[sid]?.tasks
            finished = FinishedCard(id: UUID(), sessionID: sid, projectName: sessions[sid]?.projectName ?? "Claude",
                                    summary: text.isEmpty ? "Fertig." : text, createdAt: now(),
                                    branch: sessions[sid]?.branch,
                                    tasksLine: tasks?.countText.map { "Aufgaben: \($0) erledigt" })
        case .permissionRequest:
            break
        }
    }

    /// Gespeicherte Tageszähler übernehmen (beim Start).
    public func loadStats(_ book: StatsBook) {
        stats = book
        stats.prune(now: now(), timeZone: statsTimeZone)
    }

    /// Eine Arbeitet-Phase zählt höchstens so lange (z. B. wenn der Rechner schlief).
    static let maxWorkInterval: TimeInterval = 2 * 3600

    private func count(_ sid: String, _ change: (inout DayCounters) -> Void) {
        guard !excludedFromStats(sid) else { return }
        stats.update(at: now(), timeZone: statsTimeZone, change)
        statsRevision += 1
    }

    /// Arbeitszeit mitschreiben: beginnt mit „arbeitet", endet mit jeder anderen Phase oder dem Sitzungsende.
    private func noteWork(_ sid: String) {
        let working = sessions[sid]?.phase == .working
        if working, workingSince[sid] == nil {
            workingSince[sid] = now()
        } else if !working, let start = workingSince.removeValue(forKey: sid) {
            let seconds = min(max(0, now().timeIntervalSince(start)), Self.maxWorkInterval)
            count(sid) { $0.workSeconds += seconds }
        }
    }

    /// JSON der Statuszeile (`POST /statusline`): nur die Limits werden behalten, alles andere verworfen.
    public func receiveStatusLine(_ root: JSONValue) {
        guard let limits = UsageLimits.parse(statusLine: root, now: now()) else { return }
        usage = limits
    }

    // MARK: - Entscheidungen (nur durch Klick bzw. Test-Schnittstelle)

    /// Erlauben bzw. bei der Plan-Karte „Umsetzen".
    @discardableResult
    public func allow(_ id: UUID) -> Bool {
        guard let item = item(id), item.kind.isPermissionLike else { return false }
        return resolve(id, .allowed, body: HookReply.permissionAllow())
    }

    /// „Überarbeiten": den Plan mit Feedback ablehnen; Claude bleibt im Plan-Modus und überarbeitet ihn.
    @discardableResult
    public func revisePlan(_ id: UUID, feedback: String) -> Bool {
        guard let item = item(id), case .plan = item.kind else { return false }
        let trimmed = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return resolve(id, .revised, body: HookReply.permissionDeny(message: PlanCard.feedbackMessage(trimmed)))
    }

    /// „Immer erlauben (Projekt)": nur mit einer Regel, die Claude Code selbst vorgeschlagen hat.
    @discardableResult
    public func allowAlways(_ id: UUID) -> Bool {
        guard let item = item(id), case .permission(let card) = item.kind, let offer = card.alwaysAllow else { return false }
        return resolve(id, .allowedAlways, body: HookReply.permissionAllowAlways(suggestion: offer.suggestion))
    }

    @discardableResult
    public func deny(_ id: UUID, message: String? = nil) -> Bool {
        guard let item = item(id), item.kind.isPermissionLike else { return false }
        return resolve(id, .denied, body: HookReply.permissionDeny(message: message ?? config.denyMessage))
    }

    /// „Stoppen": ablehnen und Claude anhalten.
    @discardableResult
    public func denyAndStop(_ id: UUID) -> Bool {
        guard let item = item(id), item.kind.isPermissionLike else { return false }
        return resolve(id, .stopped, body: HookReply.permissionDenyAndStop(message: config.stopMessage))
    }

    /// Frage abbrechen (wie Esc in Claude Code): ablehnen und Claude anhalten.
    @discardableResult
    public func cancelQuestion(_ id: UUID) -> Bool {
        guard let item = item(id), case .question = item.kind else { return false }
        return resolve(id, .cancelled, body: HookReply.askCancel())
    }

    /// Zahl der offenen Karten einer Sitzung.
    public func pendingCount(sessionID: String) -> Int {
        queue.reduce(0) { $0 + ($1.sessionID == sessionID ? 1 : 0) }
    }

    /// Antworten auf eine Frage. Schlüssel: Frage-Text; Wert: Antwort (Mehrfachauswahl mit „, " verbunden).
    @discardableResult
    public func answer(_ id: UUID, answers: [String: String]) -> Bool {
        guard let item = item(id), case .question(let card) = item.kind else { return false }
        let expected = Set(card.questions.map(\.question))
        let cleaned = answers.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard Set(cleaned.keys) == expected, cleaned.values.allSatisfy({ !$0.isEmpty && $0.count <= 2000 }) else { return false }
        return resolve(id, .answered(cleaned), body: HookReply.askAnswer(originalInput: card.originalInput, answers: cleaned))
    }

    /// „Im Terminal antworten": Karte schließen, Claude Code fragt selbst.
    @discardableResult
    public func passThrough(_ id: UUID) -> Bool {
        resolve(id, .passedThrough(.userChoseTerminal), body: HookReply.passThrough)
    }

    public func dismissFinished() {
        finished = nil
    }

    /// Alle offenen Anfragen ohne Entscheidung beantworten (z. B. beim Beenden der App).
    public func shutdown() {
        for item in queue { resolve(item.id, .passedThrough(.shutdown), body: HookReply.passThrough) }
        for (_, list) in pollers { for p in list { p.task.cancel(); p.sink.send(.noContent) } }
        pollers.removeAll()
    }

    // MARK: - Nachrichten für den Mod („Antworten schreiben")

    /// Legt eine Nachricht für die Sitzung bereit. `false`, wenn kein Mod verbunden ist.
    @discardableResult
    public func sendReply(sessionID: String, text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 20_000, isModConnected(sessionID: sessionID) else { return false }
        if var list = pollers[sessionID], !list.isEmpty {
            let p = list.removeFirst()
            pollers[sessionID] = list
            p.task.cancel()
            if p.sink.send(.json(Self.messageBody(trimmed))) {
                markReplied(sessionID)
                return true
            }
        }
        outbox[sessionID, default: []].append(trimmed)
        markReplied(sessionID)
        return true
    }

    /// Abruf des Mods. Antwortet sofort mit einer Nachricht oder wartet bis `wait`, dann 204.
    public func pollMessage(sessionID: String, wait: Duration, sink: ResponseSink) {
        if sessions[sessionID] == nil {
            sessions[sessionID] = SessionInfo(id: sessionID, cwd: nil, projectName: "Claude", phase: .idle,
                                              startedAt: now(), lastActivity: now())
        }
        sessions[sessionID]?.modLastSeen = now()
        if var list = outbox[sessionID], !list.isEmpty {
            let text = list.removeFirst()
            outbox[sessionID] = list.isEmpty ? nil : list
            sink.send(.json(Self.messageBody(text)))
            return
        }
        let pollID = UUID()
        let limit = min(wait, config.maxPollWait)
        let task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: limit)
            guard !Task.isCancelled else { return }
            self?.endPoll(sessionID: sessionID, pollID: pollID)
        }
        // Nur ein wartender Abruf je Sitzung; ein älterer wird beendet.
        if let old = pollers[sessionID] {
            for p in old { p.task.cancel(); p.sink.send(.noContent) }
        }
        pollers[sessionID] = [(pollID, sink, task)]
        sink.onClientClose { [weak self] in
            Task { @MainActor in self?.endPoll(sessionID: sessionID, pollID: pollID) }
        }
    }

    private func endPoll(sessionID: String, pollID: UUID) {
        guard var list = pollers[sessionID], let i = list.firstIndex(where: { $0.id == pollID }) else { return }
        let p = list.remove(at: i)
        pollers[sessionID] = list.isEmpty ? nil : list
        p.task.cancel()
        p.sink.send(.noContent)
        sessions[sessionID]?.modLastSeen = now()
    }

    private static func messageBody(_ text: String) -> Data {
        HookReply.encode(["text": .string(text)])
    }

    private func markReplied(_ sessionID: String) {
        if finished?.sessionID == sessionID { finished = nil }
        sessions[sessionID]?.phase = .working
        noteWork(sessionID)
    }

    // MARK: - Intern

    private func item(_ id: UUID) -> PendingItem? { queue.first { $0.id == id } }

    private func hasPending(sessionID: String) -> Bool { queue.contains { $0.sessionID == sessionID } }

    private func touch(_ input: HookInput, phase: SessionPhase) {
        let sid = input.sessionID
        let t = now()
        if var s = sessions[sid] {
            s.lastActivity = t
            s.phase = phase
            s.idlePromptFrom = nil
            if let cwd = input.cwd, input.agentID == nil {
                let moved = s.cwd != cwd
                s.cwd = cwd
                s.projectName = TextTools.projectName(cwd: cwd)
                // Branch neu lesen, wenn sich der Ordner ändert und an den Grenzen eines Zugs (git checkout dazwischen).
                if moved || [.sessionStart, .userPromptSubmit, .stop].contains(input.event) { s.branch = gitBranch(cwd) }
            }
            sessions[sid] = s
        } else {
            var s = SessionInfo(id: sid, cwd: input.cwd, projectName: TextTools.projectName(cwd: input.cwd),
                                phase: phase, startedAt: t, lastActivity: t)
            if let cwd = input.cwd, input.agentID == nil { s.branch = gitBranch(cwd) }
            sessions[sid] = s
        }
        if phase != .done, finished?.sessionID == sid, input.event != .notification { finished = nil }
    }

    private func enqueue(_ input: HookInput, kind: PendingKind, sink: ResponseSink) {
        let id = UUID()
        let item = PendingItem(id: id, sessionID: input.sessionID,
                               projectName: sessions[input.sessionID]?.projectName ?? TextTools.projectName(cwd: input.cwd),
                               agentType: input.agentID != nil ? TextTools.display(input.agentType ?? "Subagent", maxChars: 40, maxLines: 1) : nil,
                               createdAt: now(), kind: kind, toolName: input.toolName ?? "?",
                               toolInput: input.toolInput, toolUseID: input.toolUseID,
                               branch: sessions[input.sessionID]?.branch)
        queue.append(item)
        if selectedID == nil { selectedID = id }
        noteCurrent()
        sinks[id] = sink
        sink.onClientClose { [weak self] in
            Task { @MainActor in self?.clientGone(id) }
        }
        let timeout = config.holdTimeout
        timeouts[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.resolve(id, .passedThrough(.timeout), body: HookReply.passThrough)
        }
    }

    private func clientGone(_ id: UUID) {
        guard item(id) != nil else { return }
        finish(id, .passedThrough(.clientGone))
    }

    /// Ein `PostToolUse` zeigt, dass das Werkzeug lief: die Frage/Freigabe wurde anderswo entschieden.
    private func resolveElsewhere(_ input: HookInput) {
        let matches = queue.filter { item in
            guard item.sessionID == input.sessionID, item.toolName == input.toolName else { return false }
            if let a = item.toolUseID, let b = input.toolUseID { return a == b }
            return item.toolInput == input.toolInput
        }
        for item in matches { resolve(item.id, .passedThrough(.decidedElsewhere), body: HookReply.passThrough) }
    }

    private func passThroughAll(sessionID: String, reason: Resolution.PassReason) {
        for item in queue where item.sessionID == sessionID {
            resolve(item.id, .passedThrough(reason), body: HookReply.passThrough)
        }
    }

    @discardableResult
    private func resolve(_ id: UUID, _ resolution: Resolution, body: Data) -> Bool {
        guard let sink = sinks[id] else { return false }
        let sent = sink.send(.json(body))
        finish(id, sent ? resolution : .passedThrough(.clientGone))
        return sent
    }

    /// Merkt sich, wann eine andere Karte nach vorn gekommen ist.
    private func noteCurrent() {
        let id = current?.id
        guard id != lastCurrentID else { return }
        lastCurrentID = id
        currentShownAt = now()
    }

    private func finish(_ id: UUID, _ resolution: Resolution) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        let item = queue.remove(at: index)
        if selectedID == id {
            // Die nächste Karte rückt an dieselbe Stelle nach; war es die letzte, die davor.
            selectedID = index < queue.count ? queue[index].id : queue.last?.id
        }
        noteCurrent()
        sinks.removeValue(forKey: id)
        timeouts.removeValue(forKey: id)?.cancel()
        recentResolutions.append((id, resolution))
        if recentResolutions.count > 50 { recentResolutions.removeFirst(recentResolutions.count - 50) }
        // Statistik: nur Entscheidungen in ClaudeKarte (nicht „Im Terminal", Zeitüberschreitung usw.).
        switch resolution {
        case .allowed, .allowedAlways: count(item.sessionID) { $0.allowed += 1 }
        case .denied, .stopped, .revised: count(item.sessionID) { $0.denied += 1 }
        default: break
        }
        if !hasPending(sessionID: item.sessionID), sessions[item.sessionID]?.phase == .waiting {
            switch resolution {
            case .allowed, .allowedAlways, .answered, .revised: sessions[item.sessionID]?.phase = .working
            // Claude hält an; ein Stop-Hook kommt danach nicht mehr.
            case .cancelled, .stopped: sessions[item.sessionID]?.phase = .idle
            default: break
            }
        }
        noteWork(item.sessionID)
    }
}
