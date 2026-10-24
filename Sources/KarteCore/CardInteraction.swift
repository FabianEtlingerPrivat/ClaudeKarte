import Foundation
import Observation

/// Bedienzustand aller offenen Karten (je Karten-ID, bleibt beim Blättern erhalten) und
/// der eine Weg, auf dem Tasten zu Entscheidungen werden. Tastatur der Karte und
/// Test-Schnittstelle (`key`) laufen beide hier durch.
@MainActor
@Observable
public final class CardInteraction {
    public let store: KarteStore
    private var states: [UUID: CardKeyboard] = [:]
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var appearedID: UUID?
    /// Wird nach jeder ausgeführten Entscheidung aufgerufen (z. B. für Fokus-Regeln der App).
    @ObservationIgnored public var onDecision: (@MainActor (CardKeyboard.Command) -> Void)?

    public init(store: KarteStore, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
    }

    /// Zustand einer Karte (neu: Vorauswahl Ablehnen, erste Zeile).
    public subscript(id: UUID) -> CardKeyboard {
        get { states[id] ?? CardKeyboard() }
        set { states[id] = newValue }
    }

    /// Zustände erledigter Karten verwerfen.
    public func prune() {
        let open = Set(store.queue.map(\.id))
        for id in states.keys where !open.contains(id) { states.removeValue(forKey: id) }
    }

    /// Taste gedrückt (auf die vorn gezeigte Karte). Führt Entscheidungen und Blättern aus.
    /// `at`: Zeit des Tastenereignisses (für Sperre und Halten), sonst jetzt.
    @discardableResult
    public func keyDown(_ key: CardKeyboard.Key, isRepeat: Bool, at time: Date? = nil) -> CardKeyboard.Command {
        guard let item = currentAppeared() else { return .ignored }
        let command = self[item.id].keyDown(key, isRepeat: isRepeat, card: item.kind, shownAt: store.currentShownAt, now: time ?? now())
        if command == .holdStarted { scheduleHoldTick(for: item.id) }
        if command == .holdCancelled { holdTask?.cancel() }
        perform(command, on: item.id)
        return command
    }

    /// Taste losgelassen. Nur hier kann ein Halten zu „Erlauben" werden.
    @discardableResult
    public func keyUp(_ key: CardKeyboard.Key, at time: Date? = nil) -> CardKeyboard.Command {
        guard let item = currentAppeared() else { return .ignored }
        let command = self[item.id].keyUp(key, shownAt: store.currentShownAt, now: time ?? now())
        if command != .ignored { holdTask?.cancel() }
        perform(command, on: item.id)
        return command
    }

    /// Halten abbrechen, z. B. wenn die Karte den Fokus verliert (das Loslassen käme dann nie an).
    public func cancelHold() {
        holdTask?.cancel()
        for id in states.keys where states[id]?.isHolding == true { states[id]?.cancelHold() }
    }

    /// Die Karte `id` steht jetzt vorn bzw. bekommt den Fokus (Vorauswahl wieder Ablehnen, kein altes Halten).
    public func appear(_ id: UUID) {
        appearedID = id
        holdTask?.cancel()
        if states[id] != nil { states[id]?.appeared() }
    }

    /// Entscheidung bzw. Blättern ausführen. Nur `.allow` führt zu einer Freigabe.
    @discardableResult
    public func perform(_ command: CardKeyboard.Command, on id: UUID) -> Bool {
        let done: Bool
        switch command {
        case .allow: done = store.allow(id)
        case .alwaysAllow: done = store.allowAlways(id)
        case .deny: done = store.deny(id)
        case .stop: done = store.denyAndStop(id)
        case .terminal: done = store.passThrough(id)
        case .cancel: done = store.cancelQuestion(id)
        case .answer(let answers): done = store.answer(id, answers: answers)
        case .revise(let feedback): done = store.revisePlan(id, feedback: feedback)
        case .previous: return store.selectPrevious()
        case .next: return store.selectNext()
        default: return false
        }
        if done {
            prune()
            onDecision?(command)
        }
        return done
    }

    /// Die vorn gezeigte Karte; ist sie neu vorn, zählt ein altes Halten nicht mehr.
    private func currentAppeared() -> PendingItem? {
        guard let item = store.current else { return nil }
        if appearedID != item.id { appear(item.id) }
        return item
    }

    private func scheduleHoldTick(for id: UUID) {
        holdTask?.cancel()
        holdTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(CardKeyboard.holdDuration + 0.02))
            guard !Task.isCancelled, let self, self.store.current?.id == id else { return }
            // Zeigt nur an, dass Loslassen jetzt erlaubt; der Zeitgeber selbst entscheidet nie.
            _ = self[id].tick(shownAt: self.store.currentShownAt, now: self.now())
        }
    }
}
