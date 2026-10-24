import Foundation

/// Nutzungslimits aus der Statuszeile von Claude Code (v3, G): `rate_limits.five_hour` und
/// `rate_limits.seven_day` mit Prozent und `resets_at` (laut Statusline-Doku nur bei Pro/Max).
/// Die Statuszeile schickt ihr JSON an `POST /statusline`; die App behält nur diese Zahlen im Speicher.
/// Bewusst nicht: die interne OAuth-Schnittstelle. ClaudeKarte bleibt ohne Verbindungen nach außen.
public struct UsageLimits: Sendable, Equatable {
    public struct Window: Sendable, Equatable {
        /// Verbrauch in Prozent (0…100).
        public var percent: Double
        public var resetsAt: Date?

        public init(percent: Double, resetsAt: Date?) {
            self.percent = percent
            self.resetsAt = resetsAt
        }
    }

    /// Eine Menüzeile: Text, Balken und ob sie orange (ab 80 %) bzw. grau (älter als 30 min) erscheint.
    public struct Line: Sendable, Equatable {
        public var text: String
        public var isHigh: Bool
        public var isStale: Bool
    }

    public static let highPercent = 80.0
    public static let staleAfter: TimeInterval = 30 * 60

    public var fiveHour: Window?
    public var sevenDay: Window?
    /// Wann die Werte kamen.
    public var updatedAt: Date

    public init(fiveHour: Window?, sevenDay: Window?, updatedAt: Date) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.updatedAt = updatedAt
    }

    /// Liest das JSON der Statuszeile. `nil`, wenn keine Limits darin stehen (z. B. API-Schlüssel statt Abo).
    public static func parse(statusLine root: JSONValue, now: Date) -> UsageLimits? {
        guard let limits = root["rate_limits"] else { return nil }
        let five = window(limits["five_hour"])
        let seven = window(limits["seven_day"])
        guard five != nil || seven != nil else { return nil }
        return UsageLimits(fiveHour: five, sevenDay: seven, updatedAt: now)
    }

    static func window(_ value: JSONValue?) -> Window? {
        guard let value else { return nil }
        // Verschiedene Schreibweisen zulassen; `utilization` ist ein Anteil (0…1), die anderen Prozent.
        var percent: Double?
        for (key, factor) in [("used_percentage", 1.0), ("used_percent", 1), ("percentage", 1), ("percent", 1), ("utilization", 100)] {
            if case .number(let n)? = value[key] { percent = n * factor; break }
        }
        guard let p = percent, p.isFinite, p >= 0, p <= 1000 else { return nil }
        return Window(percent: min(p, 100), resetsAt: date(value["resets_at"]))
    }

    /// `resets_at` als ISO-8601-Text oder als Unix-Zeit (Sekunden oder Millisekunden).
    static func date(_ value: JSONValue?) -> Date? {
        switch value {
        case .string(let s)?:
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s)
        case .number(let n)?:
            guard n.isFinite, n > 0 else { return nil }
            return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n)
        default:
            return nil
        }
    }

    /// Die beiden Menüzeilen, z. B. „5 Std.: ▰▰▰▰▰▰▱▱▱▱ 63 % · neu um 18:40" und „Woche: … · neu Mo 09:00".
    public func lines(now: Date, timeZone: TimeZone = .current) -> [Line] {
        let stale = now.timeIntervalSince(updatedAt) > Self.staleAfter
        let suffix = stale ? " · Stand \(Self.clock(updatedAt, timeZone: timeZone))" : ""
        var result: [Line] = []
        for (label, window) in [("5 Std.", fiveHour), ("Woche", sevenDay)] {
            guard let window else { continue }
            if let reset = window.resetsAt, reset <= now {
                // Das Fenster ist inzwischen neu; der alte Wert gilt nicht mehr.
                let since = Self.resetText(reset, now: now, timeZone: timeZone)
                result.append(Line(text: "\(label): neu seit \(since.hasPrefix("um ") ? String(since.dropFirst(3)) : since)",
                                   isHigh: false, isStale: true))
                continue
            }
            let percent = Int(window.percent.rounded())
            var text = "\(label): \(Self.bar(window.percent)) \(percent) %"
            if let reset = window.resetsAt { text += " · neu \(Self.resetText(reset, now: now, timeZone: timeZone))" }
            result.append(Line(text: text + suffix, isHigh: window.percent >= Self.highPercent, isStale: stale))
        }
        return result
    }

    /// Balken aus 10 Teilen.
    public static func bar(_ percent: Double) -> String {
        let filled = max(0, min(10, Int((percent / 10).rounded())))
        return String(repeating: "▰", count: filled) + String(repeating: "▱", count: 10 - filled)
    }

    static let weekdays = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]

    /// „um 18:40" (heute), „Mo 09:00" (in der nächsten Woche), sonst „am 03.11. 09:00".
    static func resetText(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let time = clock(date, timeZone: timeZone)
        if calendar.isDate(date, inSameDayAs: now) { return "um \(time)" }
        if abs(date.timeIntervalSince(now)) < 6.5 * 86400 {
            return "\(weekdays[calendar.component(.weekday, from: date) - 1]) \(time)"
        }
        let c = calendar.dateComponents([.day, .month], from: date)
        return "am " + String(format: "%02d.%02d.", c.day ?? 0, c.month ?? 0) + " " + time
    }

    public static func clock(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
