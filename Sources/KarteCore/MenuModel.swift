import Foundation

/// Inhalt des Menüleisten-Menüs (rein und testbar; die App baut daraus das `NSMenu`).
///
/// Je Sitzung: Projekt (mit Branch), Status mit Werkzeug und Ziel und „N offen", darunter die Aufgabenliste
/// („▰▰▰▱▱▱▱▱▱▱ 3 von 7 · aktuelle Aufgabe") und ihre offenen Karten.
/// Alle Texte sind einzeilig, gekürzt und gesäubert (`TextTools.display`).
public struct MenuModel: Sendable, Equatable {
    public struct CodexRun: Sendable, Equatable {
        public let logURL: URL
        public let date: Date
        public let succeeded: Bool

        public var title: String {
            let time = date.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: Locale(identifier: "de_AT")))
            return "Letzter Codex-Lauf: \(time) · \(succeeded ? "ok" : "Fehler")"
        }

        /// Fertige Logs tragen UTC-Zeit, Kennung und Ergebnis im Namen. So bleibt auch ein großes Log ungeöffnet.
        public static func latest(claudeDirectory: URL) -> CodexRun? {
            let directory = claudeDirectory.appendingPathComponent("sous-chef/codex-laeufe", isDirectory: true)
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
            ) else { return nil }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            for file in files.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
                guard let name = file.lastPathComponent.wholeMatch(of: /codex-([0-9]{8}-[0-9]{6})-[0-9]{6}-[a-f0-9]{32}-(ok|fehler)\.log/),
                      let values = try? file.resourceValues(forKeys: keys),
                      values.isRegularFile == true, values.isSymbolicLink == false,
                      let date = formatter.date(from: String(name.1)) else { continue }
                return CodexRun(logURL: file, date: date, succeeded: name.2 == "ok")
            }
            return nil
        }
    }

    public struct Card: Sendable, Equatable {
        public var id: UUID
        public var title: String
        public var isSelected: Bool
    }

    public struct Session: Sendable, Equatable {
        public var id: String
        public var project: String
        public var status: String
        public var pendingCount: Int
        public var cards: [Card]
        /// Weitere offene Karten, die nicht einzeln aufgeführt werden.
        public var hiddenCards: Int
        /// Git-Branch (v3), ohne Repo `nil`.
        public var branch: String? = nil
        /// Aufgabenliste (v3), z. B. „▰▰▰▱▱▱▱▱▱▱ 3 von 7 · Tests schreiben"; ohne Aufgaben `nil`.
        public var tasks: String? = nil

        /// Kopfzeile, z. B. „claude-karte · main – wartet auf dich · 2 offen".
        public var title: String {
            project + (branch.map { " · \($0)" } ?? "") + " – \(status)" + (pendingCount > 0 ? " · \(pendingCount) offen" : "")
        }
    }

    public static let maxSessions = 8
    public static let maxCardsPerSession = 5
    /// So lange bleibt eine fertige Sitzung (ohne offene Karte) im Menü stehen.
    public static let doneVisibleFor: TimeInterval = 30 * 60
    /// So lange wartet der Hawara nach dem letzten Hook, bevor er einschläft.
    public static let sleepDelay: TimeInterval = 5 * 60
    static let titleChars = 60

    public var pendingCount: Int
    /// Etwas wartet auf den Nutzer (offene Karte oder Sitzung im Zustand „wartet").
    public var isWaiting: Bool
    public var sessions: [Session]
    /// Sichtbare Sitzungen ohne offene Karte, die wegen der Höchstzahl nicht mehr aufgeführt werden.
    public var hiddenSessions: Int
    public var hawaraState: HawaraSprite.State

    public var headerTitle: String {
        let title = "\(KarteInfo.name) \(KarteInfo.version)"
        return hawaraState == .sleeping ? title + " · schläft" : title
    }

    public static func sleepDeadline(after lastActivity: Date) -> Date {
        lastActivity.addingTimeInterval(sleepDelay)
    }

    /// Zahl neben dem Menüleisten-Symbol (nur wenn etwas offen ist).
    public var badge: String? {
        pendingCount > 0 ? (pendingCount > 99 ? "99+" : "\(pendingCount)") : nil
    }

    /// Ob eine Sitzung ohne offene Karte im Menü steht: „arbeitet" und „wartet" immer,
    /// „fertig" nur `doneVisibleFor` lang nach dem Stop, „bereit" nie. Wartet sie nur wegen der
    /// Leerlauf-Meldung (`idle_prompt`), gilt der Zustand davor.
    public static func isListed(_ info: SessionInfo, now: Date) -> Bool {
        let phase = info.phase == .waiting ? (info.idlePromptFrom ?? .waiting) : info.phase
        switch phase {
        case .working, .waiting: return true
        case .done: return now.timeIntervalSince(info.doneAt ?? info.lastActivity) < doneVisibleFor
        case .idle: return false
        }
    }

    public static func make(sessions: [SessionInfo], queue: [PendingItem], selectedID: UUID?, now: Date = Date(),
                            serverError: Bool = false, lastStop: Date? = nil, sleepAt: Date? = nil) -> MenuModel {
        let sleepDue = sleepAt.map { now >= $0 } ?? false
        // Eine Leerlauf-Meldung nach „fertig“ oder „bereit“ weckt den Hawara, hält ihn aber nur bis zur Ruhefrist wach.
        func isIdleAfterDeadline(_ info: SessionInfo) -> Bool {
            sleepDue && info.phase == .waiting && (info.idlePromptFrom == .idle || info.idlePromptFrom == .done)
        }
        let waiting = !queue.isEmpty || sessions.contains { $0.phase == .waiting && !isIdleAfterDeadline($0) }
        let hawaraState = HawaraSprite.state(waiting: waiting, serverError: serverError,
                                            working: sessions.contains { $0.phase == .working }, lastStop: lastStop,
                                            now: now, sleepDue: sleepDue)
        // Sitzungen mit offenen Karten zuerst (in der Reihenfolge ihrer ältesten Karte), dann nach letzter Aktivität.
        // Sitzungen ohne offene Karte nur, wenn sie arbeiten, warten oder seit höchstens 30 min fertig sind.
        var order: [String] = []
        for item in queue where !order.contains(item.sessionID) { order.append(item.sessionID) }
        let known = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        let rest = sessions.filter { isListed($0, now: now) }.sorted { $0.lastActivity > $1.lastActivity }
            .map(\.id).filter { !order.contains($0) }
        var result: [Session] = []
        var hidden = 0
        for sid in order + rest {
            let items = queue.filter { $0.sessionID == sid }
            if items.isEmpty && result.count >= maxSessions {
                hidden += 1
                continue
            }
            let info = known[sid]
            let project = info?.projectName ?? items.first?.projectName ?? "Claude"
            let status = info.map { session in
                if items.isEmpty && isIdleAfterDeadline(session) {
                    return session.idlePromptFrom == .done ? "fertig" : "bereit"
                }
                return session.statusText
            } ?? "wartet auf dich"
            result.append(Session(
                id: sid,
                project: text(project, 40),
                status: text(status, 70),
                pendingCount: items.count,
                cards: items.prefix(maxCardsPerSession).map { Card(id: $0.id, title: cardTitle($0), isSelected: $0.id == selectedID) },
                hiddenCards: max(0, items.count - maxCardsPerSession),
                branch: info?.branch.map { text($0, 30) },
                tasks: info.flatMap { taskLine($0.tasks) }))
        }
        return MenuModel(pendingCount: queue.count, isWaiting: waiting, sessions: result, hiddenSessions: hidden,
                         hawaraState: hawaraState)
    }

    @MainActor
    public static func make(store: KarteStore, now: Date = Date(), serverError: Bool = false) -> MenuModel {
        make(sessions: Array(store.sessions.values), queue: store.queue, selectedID: store.current?.id, now: now,
             serverError: serverError, lastStop: store.lastStopAt, sleepAt: sleepDeadline(after: store.lastHookActivityAt))
    }

    /// Einzeiliger Titel einer offenen Karte, z. B. „Befehl ausführen: git status" oder „Frage: Welche Farbe?".
    public static func cardTitle(_ item: PendingItem) -> String {
        let agent = item.agentType.map { "\($0): " } ?? ""
        switch item.kind {
        case .permission(let card):
            return text(agent + card.title + ": " + card.summary, titleChars)
        case .plan(let card):
            return text(agent + "Plan: " + card.title, titleChars)
        case .question(let card):
            let more = card.questions.count > 1 ? " (+\(card.questions.count - 1))" : ""
            return text(agent + "Frage: " + (card.questions.first?.question ?? ""), titleChars) + more
        }
    }

    /// „▰▰▰▱▱▱▱▱▱▱ 3 von 7 · Tests schreiben".
    public static func taskLine(_ tasks: TaskProgress) -> String? {
        guard let bar = tasks.bar, let count = tasks.countText else { return nil }
        return bar + " " + count + (tasks.current.map { " · " + text($0, 50) } ?? "")
    }

    /// Eine Zeile: gesäubert (Steuer-, Richtungs- und unsichtbare Zeichen sichtbar ersetzt) und gekürzt.
    static func text(_ s: String, _ maxChars: Int) -> String {
        let flat = TextTools.sanitize(s, showRuns: true).replacingOccurrences(of: "\n", with: " ⏎ ")
        return TextTools.display(flat, maxChars: maxChars, maxLines: 1)
    }
}

extension HawaraSprite {
    /// Zustand des Menüleisten-Symbols aus dem Store (wie `updateStatusIcon` der App).
    @MainActor
    public static func state(store: KarteStore, serverError: Bool, now: Date) -> State {
        MenuModel.make(store: store, now: now, serverError: serverError).hawaraState
    }
}
