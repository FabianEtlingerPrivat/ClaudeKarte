import Foundation

/// Bedienzustand einer offenen Karte (Auswahl, eigener Text, Tastatur-Auswahl) und die
/// Tastatur-Logik als reine Zustandsmaschine. Bedienung wie in Claude Code:
///
/// - Freigabe: ↑↓ wählt Erlauben / (Immer erlauben) / Ablehnen / Stoppen / Im Terminal, Enter bestätigt.
///   Vorauswahl ist Ablehnen. Muss gehalten werden (`mustHold`), erlaubt erst das Loslassen von
///   Enter nach mindestens 1,2 s Halten (gemessen mit den Zeitstempeln der Tastenereignisse).
///   Kommt kein Loslassen an (Fokuswechsel, Taste mit ⌘), wird nie erlaubt. „Immer erlauben"
///   (v3) gibt es nur, wenn die Karte es anbietet, und es verlangt immer Halten.
/// - Frage: ↑↓ wählt die Zeile, 1–4 wählt direkt, Leertaste schaltet bei Mehrfachauswahl um,
///   Enter sendet; die letzte Zeile „Eigene Antwort …" öffnet das Textfeld.
/// - Plan (v3): ↑↓ wählt Umsetzen / Überarbeiten / Stoppen / Im Terminal, Vorauswahl ist Überarbeiten.
///   Umsetzen per Tastatur nur mit 1,2 s Halten (Pläne sind lang). Enter auf Überarbeiten öffnet das
///   Feedback-Feld: Enter schickt, Esc verlässt das Feld.
/// - Esc bricht ab (Frage: abbrechen und anhalten, Freigabe und Plan: stoppen), ← → blättert.
///
/// Wiederholte Tasten (`isRepeat`) bestätigen nie. Bestätigende Tasten (Enter, Leertaste,
/// Ziffern, Esc) sind nach einem Kartenwechsel 0,5 s gesperrt, ebenso nach dem Wechsel
/// zur nächsten Frage derselben Karte.
public struct CardKeyboard: Sendable, Equatable {
    public enum Key: Sendable, Equatable, Hashable {
        case up, down, left, right, enter, space, escape
        case digit(Int)
        case other

        /// Name in der Test-Schnittstelle, z. B. `down`, `enter`, `2`.
        public init?(name: String) {
            switch name.lowercased() {
            case "up": self = .up
            case "down": self = .down
            case "left": self = .left
            case "right": self = .right
            case "enter", "return": self = .enter
            case "space": self = .space
            case "escape", "esc": self = .escape
            default:
                guard name.count == 1, let d = Int(name), (1...9).contains(d) else { return nil }
                self = .digit(d)
            }
        }
    }

    /// Wahl bei Freigaben, in der Reihenfolge von ↑↓ (`alwaysAllow` nur, wenn angeboten).
    public enum Choice: Int, Sendable, CaseIterable {
        case allow, alwaysAllow, deny, stop, terminal
    }

    /// Was nach einer Taste passieren soll.
    public enum Command: Sendable, Equatable {
        /// Nichts (unpassende Taste, Wiederholung).
        case ignored
        /// Bestätigende Taste kurz nach einem Kartenwechsel.
        case locked
        case moved, toggled, nextQuestion
        case textFieldOpened, textFieldClosed
        /// Die Taste gehört dem offenen Textfeld.
        case passToTextField
        case holdStarted, holdCancelled
        /// Lange genug gehalten: Loslassen erlaubt jetzt.
        case holdReady
        // Entscheidungen und Blättern (führt die App bzw. `CardInteraction` aus):
        case allow, alwaysAllow, deny, stop, terminal, cancel
        case answer([String: String])
        /// Plan mit diesem Feedback überarbeiten lassen.
        case revise(String)
        case previous, next

        /// Beantwortet die Karte.
        public var isDecision: Bool {
            switch self {
            case .allow, .alwaysAllow, .deny, .stop, .terminal, .cancel, .answer, .revise: true
            default: false
            }
        }

        /// Kurzer Name (Test-Schnittstelle, Protokoll).
        public var name: String {
            switch self {
            case .ignored: "ignored"
            case .locked: "locked"
            case .moved: "moved"
            case .toggled: "toggled"
            case .nextQuestion: "nextQuestion"
            case .textFieldOpened: "textFieldOpened"
            case .textFieldClosed: "textFieldClosed"
            case .passToTextField: "passToTextField"
            case .holdStarted: "holdStarted"
            case .holdCancelled: "holdCancelled"
            case .holdReady: "holdReady"
            case .allow: "allow"
            case .alwaysAllow: "alwaysAllow"
            case .deny: "deny"
            case .stop: "stop"
            case .terminal: "terminal"
            case .cancel: "cancel"
            case .answer: "answer"
            case .revise: "revise"
            case .previous: "previous"
            case .next: "next"
            }
        }
    }

    public static let holdDuration: TimeInterval = 1.2
    public static let lockDuration: TimeInterval = 0.5

    /// Freigabe: markierte Wahl. Vorauswahl ist Ablehnen.
    public private(set) var choice: Choice = .deny
    /// Frage: welche Frage der Karte gerade gezeigt wird.
    public private(set) var page = 0
    /// Frage: markierte Zeile; `options.count` ist die Zeile „Eigene Antwort …".
    public private(set) var cursor = 0
    public private(set) var selections: [Int: Set<String>] = [:]
    public var customText: [Int: String] = [:]
    public private(set) var customActive: [Int: Bool] = [:]
    public private(set) var answers: [String: String] = [:]
    /// Seit wann Enter auf „Erlauben" gehalten wird (Zeit des Tastenereignisses).
    public private(set) var holdStartedAt: Date?
    /// Was das Halten erlaubt: `.allow` oder `.alwaysAllow`.
    public private(set) var holdChoice: Choice = .allow
    /// Lange genug gehalten (nur Anzeige; erlaubt wird erst beim Loslassen).
    public private(set) var holdReady = false
    /// Wann zur aktuellen Frage gewechselt wurde (Sperre wie beim Kartenwechsel).
    public private(set) var pageShownAt = Date.distantPast
    /// Die Karte hat gemessen, dass der Inhalt höher ist als sichtbar: Erlauben nur per Halten.
    public var measuredOverflow = false

    public init() {}

    public func isCustomActive(page: Int) -> Bool { customActive[page] ?? false }
    public func isSelected(_ label: String, page: Int) -> Bool { selections[page]?.contains(label) ?? false }
    public var isHolding: Bool { holdStartedAt != nil }

    /// Erlauben verlangt Gedrückthalten (Gefahr, lang, gekürzt oder gemessen zu hoch).
    public func mustHold(_ card: PermissionCard) -> Bool { card.requiresHold || measuredOverflow }

    /// „Immer erlauben" wird angeboten: eine passende Regel von Claude Code und nichts, was Halten verlangt.
    public func offersAlwaysAllow(_ card: PermissionCard) -> Bool { card.alwaysAllow != nil && !mustHold(card) }

    /// Die Zeilen der Freigabe-Auswahl in der Reihenfolge von ↑↓.
    public func choices(for card: PermissionCard) -> [Choice] {
        offersAlwaysAllow(card) ? [.allow, .alwaysAllow, .deny, .stop, .terminal] : [.allow, .deny, .stop, .terminal]
    }

    func isLocked(shownAt: Date, now: Date) -> Bool {
        now < max(shownAt, pageShownAt).addingTimeInterval(Self.lockDuration)
    }

    // MARK: - Tasten

    /// Taste gedrückt. `shownAt`: seit wann die Karte vorn steht.
    public mutating func keyDown(_ key: Key, isRepeat: Bool, card: PendingKind, shownAt: Date, now: Date) -> Command {
        switch card {
        case .permission(let p): permissionKeyDown(key, isRepeat: isRepeat, card: p, shownAt: shownAt, now: now)
        case .question(let q): questionKeyDown(key, isRepeat: isRepeat, card: q, shownAt: shownAt, now: now)
        case .plan: planKeyDown(key, isRepeat: isRepeat, shownAt: shownAt, now: now)
        }
    }

    /// Taste losgelassen: Erst das Loslassen von Enter nach mindestens 1,2 s Halten erlaubt.
    /// `now` ist die Zeit des Tastenereignisses.
    public mutating func keyUp(_ key: Key, shownAt: Date, now: Date) -> Command {
        guard key == .enter, let start = holdStartedAt else { return .ignored }
        holdStartedAt = nil
        holdReady = false
        // Nur ein Halten, das auf dieser Karte (seit sie vorn steht) begonnen hat.
        guard start >= shownAt && now.timeIntervalSince(start) >= Self.holdDuration else { return .holdCancelled }
        return holdChoice == .alwaysAllow ? .alwaysAllow : .allow
    }

    /// Zeitgeber während des Haltens: zeigt nach 1,2 s an, dass Loslassen erlaubt. Erlaubt nie selbst.
    public mutating func tick(shownAt: Date, now: Date) -> Command {
        guard let start = holdStartedAt else { return .ignored }
        guard start >= shownAt else {
            holdStartedAt = nil
            holdReady = false
            return .holdCancelled
        }
        guard !holdReady, now.timeIntervalSince(start) >= Self.holdDuration else { return .ignored }
        holdReady = true
        return .holdReady
    }

    /// Halten abbrechen (Fokus verloren, Fokus abgegeben, Kürzel). `true`, wenn gehalten wurde.
    @discardableResult
    public mutating func cancelHold() -> Bool {
        defer { holdStartedAt = nil; holdReady = false }
        return holdStartedAt != nil
    }

    /// Die Karte kommt (wieder) nach vorn bzw. bekommt den Fokus: Ein altes Halten zählt nicht,
    /// und bei Freigaben gilt wieder die Vorauswahl Ablehnen (eine unsichtbare alte Wahl soll nie überraschen).
    public mutating func appeared() {
        cancelHold()
        choice = .deny
    }

    private mutating func permissionKeyDown(_ key: Key, isRepeat: Bool, card: PermissionCard, shownAt: Date, now: Date) -> Command {
        if holdStartedAt != nil {
            if key == .enter { return .ignored } // Wiederholungen beim Halten
            cancelHold()
            return .holdCancelled
        }
        let rows = choices(for: card)
        // „Immer erlauben" ist inzwischen weggefallen (z. B. gemessen zu hoch): zurück zur Vorauswahl.
        // Ein Enter darauf entscheidet dann nichts, es zeigt nur die neue Markierung.
        if !rows.contains(choice) {
            choice = .deny
            if key == .enter { return .moved }
        }
        switch key {
        case .up, .down:
            let index = rows.firstIndex(of: choice) ?? 0
            let next = min(max(index + (key == .up ? -1 : 1), 0), rows.count - 1)
            guard next != index else { return .ignored }
            choice = rows[next]
            return .moved
        case .left, .right:
            return isRepeat ? .ignored : (key == .left ? .previous : .next)
        case .enter:
            if isRepeat { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            switch choice {
            case .allow:
                guard mustHold(card) else { return .allow }
                holdStartedAt = now
                holdChoice = .allow
                return .holdStarted
            case .alwaysAllow:
                // Dauerhaft: immer nur per Halten.
                holdStartedAt = now
                holdChoice = .alwaysAllow
                return .holdStarted
            case .deny: return .deny
            case .stop: return .stop
            case .terminal: return .terminal
            }
        case .escape:
            if isRepeat { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            return .stop
        case .space, .digit, .other:
            return .ignored
        }
    }

    // MARK: - Plan

    /// Zeilen der Plan-Auswahl: Umsetzen, Überarbeiten (`deny`), Stoppen, Im Terminal.
    public static let planChoices: [Choice] = [.allow, .deny, .stop, .terminal]

    /// Das Feedback-Feld „Was soll Claude ändern?" ist offen.
    public var isFeedbackActive: Bool { isCustomActive(page: 0) }
    public var feedbackText: String {
        get { customText[0] ?? "" }
        set { customText[0] = newValue }
    }

    /// Feedback-Feld öffnen (Knopf „Überarbeiten …" bzw. Enter auf der Zeile).
    public mutating func openFeedback() {
        choice = .deny
        customActive[0] = true
    }

    public mutating func closeFeedback() {
        customActive[0] = false
    }

    /// Feedback schicken; leerer Text tut nichts.
    public func submitFeedback() -> Command {
        let text = feedbackText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .ignored : .revise(text)
    }

    private mutating func planKeyDown(_ key: Key, isRepeat: Bool, shownAt: Date, now: Date) -> Command {
        if holdStartedAt != nil {
            if key == .enter { return .ignored }
            cancelHold()
            return .holdCancelled
        }
        if isFeedbackActive {
            switch key {
            case .enter:
                if isRepeat { return .ignored }
                if isLocked(shownAt: shownAt, now: now) { return .locked }
                return submitFeedback()
            case .escape:
                if isRepeat { return .ignored }
                closeFeedback()
                return .textFieldClosed
            default:
                return .passToTextField
            }
        }
        let rows = Self.planChoices
        if !rows.contains(choice) { choice = .deny }
        switch key {
        case .up, .down:
            let index = rows.firstIndex(of: choice) ?? 1
            let next = min(max(index + (key == .up ? -1 : 1), 0), rows.count - 1)
            guard next != index else { return .ignored }
            choice = rows[next]
            return .moved
        case .left, .right:
            return isRepeat ? .ignored : (key == .left ? .previous : .next)
        case .enter:
            if isRepeat { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            switch choice {
            case .allow, .alwaysAllow:
                // Pläne sind lang: per Tastatur immer nur mit Halten.
                holdStartedAt = now
                holdChoice = .allow
                return .holdStarted
            case .deny:
                openFeedback()
                return .textFieldOpened
            case .stop: return .stop
            case .terminal: return .terminal
            }
        case .escape:
            if isRepeat { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            return .stop
        case .space, .digit, .other:
            return .ignored
        }
    }

    private mutating func questionKeyDown(_ key: Key, isRepeat: Bool, card: QuestionCard, shownAt: Date, now: Date) -> Command {
        let index = min(page, card.questions.count - 1)
        let q = card.questions[index]
        let customRow = q.options.count
        if isCustomActive(page: index) {
            switch key {
            case .enter:
                if isRepeat { return .ignored }
                if isLocked(shownAt: shownAt, now: now) { return .locked }
                return submitCustom(card: card, now: now)
            case .escape:
                if isRepeat { return .ignored }
                customActive[index] = false
                return .textFieldClosed
            default:
                return .passToTextField
            }
        }
        switch key {
        case .up, .down:
            let next = min(max(cursor + (key == .up ? -1 : 1), 0), customRow)
            guard next != cursor else { return .ignored }
            cursor = next
            return .moved
        case .left, .right:
            return isRepeat ? .ignored : (key == .left ? .previous : .next)
        case .digit(let d):
            if isRepeat { return .ignored }
            guard (1...customRow).contains(d) else { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            cursor = d - 1
            return clickOption(d - 1, card: card, now: now)
        case .space:
            if isRepeat || !q.multiSelect || cursor >= customRow { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            return clickOption(cursor, card: card, now: now)
        case .enter:
            if isRepeat { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            if cursor >= customRow {
                openCustom(card: card)
                return .textFieldOpened
            }
            if q.multiSelect { return submitSelection(card: card, now: now) }
            return clickOption(cursor, card: card, now: now)
        case .escape:
            if isRepeat { return .ignored }
            if isLocked(shownAt: shownAt, now: now) { return .locked }
            return .cancel
        case .other:
            return .ignored
        }
    }

    // MARK: - Gemeinsam mit der Maus

    /// Option `option` der aktuellen Frage gewählt: Einfachauswahl antwortet, Mehrfachauswahl schaltet um.
    public mutating func clickOption(_ option: Int, card: QuestionCard, now: Date) -> Command {
        let index = min(page, card.questions.count - 1)
        let q = card.questions[index]
        guard q.options.indices.contains(option) else { return .ignored }
        let label = q.options[option].label
        cursor = option
        if q.multiSelect {
            var set = selections[index] ?? []
            if set.contains(label) { set.remove(label) } else { set.insert(label) }
            selections[index] = set
            return .toggled
        }
        selections[index] = [label]
        return record(label, card: card, now: now)
    }

    /// Mehrfachauswahl senden (bzw. weiter zur nächsten Frage). Ohne Auswahl passiert nichts.
    public mutating func submitSelection(card: QuestionCard, now: Date) -> Command {
        let index = min(page, card.questions.count - 1)
        let q = card.questions[index]
        let chosen = q.options.map(\.label).filter { isSelected($0, page: index) }
        guard !chosen.isEmpty else { return .ignored }
        return record(chosen.joined(separator: ", "), card: card, now: now)
    }

    /// Eigenen Text senden. Leerer Text tut nichts.
    public mutating func submitCustom(card: QuestionCard, now: Date) -> Command {
        let index = min(page, card.questions.count - 1)
        return record(customText[index] ?? "", card: card, now: now)
    }

    /// Textfeld „Eigene Antwort …" öffnen.
    public mutating func openCustom(card: QuestionCard) {
        let index = min(page, card.questions.count - 1)
        cursor = card.questions[index].options.count
        customActive[index] = true
    }

    private mutating func record(_ answer: String, card: QuestionCard, now: Date) -> Command {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .ignored }
        let index = min(page, card.questions.count - 1)
        answers[card.questions[index].question] = trimmed
        if index + 1 < card.questions.count {
            page = index + 1
            cursor = 0
            pageShownAt = now
            return .nextQuestion
        }
        return .answer(answers)
    }
}
