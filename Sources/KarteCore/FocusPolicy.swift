import Foundation

/// Wann die Karte den Tastatur-Fokus hat und wann sie ihn sofort abgibt (v3, Fehler A:
/// „Tippen kommt in anderen Apps nicht an").
///
/// Das nicht aktivierende Panel kann Key-Window werden, ohne dass die App vorn wechselt.
/// Klickt man danach in die App, die ohnehin vorn ist, findet kein App-Wechsel statt, und
/// macOS gibt das Key-Window nicht zurück. Deshalb gibt die Karte den Fokus selbst ab, wenn
///
/// - irgendwo außerhalb der Karte geklickt wird (globaler Maus-Monitor),
/// - eine andere App aktiv wird,
/// - 20 s lang keine Taste auf der Karte ankam,
/// - die letzte offene Karte erledigt ist (Fokus über das Kürzel) bzw. eine andere Karte
///   nach vorn kommt (Fokus aus einem Klick ins Textfeld).
///
/// Nach dem Abgeben aktiviert die App die vorn stehende App gezielt wieder, damit deren
/// Fenster wirklich Key-Window wird. Rein und ohne AppKit; die App meldet nur Ereignisse.
public struct FocusPolicy: Sendable, Equatable {
    /// Woher der Fokus kam.
    public enum Source: String, Sendable, Equatable {
        /// Globales Kürzel (⌃⌥Leertaste): Tasten gehen an die Kartenlogik.
        case hotKey
        /// Klick in ein Textfeld der Karte: Tasten gehören nur diesem Feld.
        case textField
    }

    public enum Event: Sendable, Equatable {
        /// Das Panel ist Key-Window geworden.
        case becameKey(Source)
        /// Das Panel ist kein Key-Window mehr (z. B. weil eine andere App es geholt hat).
        case resignedKey
        /// Eine Taste kam auf der Karte an (auch im Textfeld).
        case cardKey
        /// Mausklick außerhalb der Karte, also in einer anderen App (globaler Monitor).
        case mouseDownOutside
        /// Eine andere App ist aktiv geworden (`isSelf`: ClaudeKarte selbst).
        case appActivated(isSelf: Bool)
        /// Zeitgeber (siehe `nextCheck`).
        case tick
        /// Das globale Kürzel wurde gedrückt; `hasCard`: eine Karte ist offen.
        case hotKey(hasCard: Bool)
        /// Nach einer Entscheidung oder einer Änderung der Anzeige: `openCards` offene Karten,
        /// `displayChanged`: eine andere Karte (bzw. etwas anderes) steht jetzt vorn.
        case cardsChanged(openCards: Int, displayChanged: Bool)
    }

    public enum Action: Sendable, Equatable {
        case none
        /// Fokus holen (Panel zum Key-Window machen, Leuchtrand zeigen).
        case take
        /// Fokus abgeben und die vorn stehende App wieder aktivieren.
        case release
        /// Kürzel ohne offene Karte: Warnton.
        case beep
    }

    /// So lange darf die Karte den Fokus ohne Taste behalten.
    public static let idleTimeout: TimeInterval = 20

    /// Wer den Fokus hat; `nil`: die Karte hat ihn nicht.
    public private(set) var holder: Source?
    /// Letzte Taste auf der Karte bzw. Zeitpunkt, an dem der Fokus kam.
    public private(set) var lastActivity: Date?

    public init() {}

    public var hasFocus: Bool { holder != nil }
    /// Tasten gehen an die Kartenlogik (Leuchtrand), nicht nur an ein Textfeld.
    public var isKeyboardFocus: Bool { holder == .hotKey }

    /// Wann `tick` frühestens etwas bewirkt (nur solange die Karte den Fokus hat).
    public var nextCheck: Date? {
        guard holder != nil, let lastActivity else { return nil }
        return lastActivity.addingTimeInterval(Self.idleTimeout)
    }

    public mutating func handle(_ event: Event, now: Date) -> Action {
        switch event {
        case .becameKey(let source):
            // Ein Kürzel-Fokus bleibt Kürzel-Fokus, auch wenn danach ein Textfeld geklickt wird.
            if holder != .hotKey || source == .hotKey { holder = source }
            lastActivity = now
            return .none
        case .resignedKey:
            holder = nil
            lastActivity = nil
            return .none
        case .cardKey:
            guard holder != nil else { return .none }
            lastActivity = now
            return .none
        case .mouseDownOutside:
            return release()
        case .appActivated(let isSelf):
            return isSelf ? .none : release()
        case .tick:
            guard let next = nextCheck, now >= next else { return .none }
            return release()
        case .hotKey(let hasCard):
            if holder == .hotKey { return release() }
            guard hasCard else { return .beep }
            holder = .hotKey
            lastActivity = now
            return .take
        case .cardsChanged(let openCards, let displayChanged):
            switch holder {
            case nil:
                return .none
            case .hotKey:
                // Fokus über das Kürzel bleibt, solange noch Karten offen sind.
                return openCards == 0 ? release() : .none
            case .textField:
                // Fokus aus einem Klick ins Textfeld gilt nie für die nächste Anzeige.
                return displayChanged ? release() : .none
            }
        }
    }

    /// Soll ein Textfeld der Karte beim Erscheinen den Fokus nehmen? Nur wenn die Karte ihn
    /// schon über das Kürzel hat; nach einem Mausklick nie (sonst würde das Panel Key-Window,
    /// ohne dass man es merkt).
    public static func autoFocusTextField(keyboardFocus: Bool) -> Bool {
        keyboardFocus
    }

    private mutating func release() -> Action {
        guard holder != nil else { return .none }
        holder = nil
        lastActivity = nil
        return .release
    }
}
