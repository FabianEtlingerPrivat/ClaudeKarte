import Foundation

/// Zähler eines Tages (v3, J). Nur Zahlen: keine Befehle, keine Texte, keine Projekte.
public struct DayCounters: Codable, Sendable, Equatable {
    public var sessions = 0
    public var allowed = 0
    public var denied = 0
    public var questions = 0
    /// Summe der Arbeitet-Phasen in Sekunden.
    public var workSeconds: Double = 0

    public init(sessions: Int = 0, allowed: Int = 0, denied: Int = 0, questions: Int = 0, workSeconds: Double = 0) {
        self.sessions = sessions
        self.allowed = allowed
        self.denied = denied
        self.questions = questions
        self.workSeconds = workSeconds
    }
}

/// Tageszähler, gespeichert in `~/.claudekarte/stats.json` (0600). Ältere Tage als 60 fallen weg.
public struct StatsBook: Codable, Sendable, Equatable {
    public static let keepDays = 60
    /// Schlüssel `2026-10-24` (Ortszeit).
    public var days: [String: DayCounters] = [:]

    public init(days: [String: DayCounters] = [:]) {
        self.days = days
    }

    public static func dayKey(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public mutating func update(at date: Date, timeZone: TimeZone = .current, _ change: (inout DayCounters) -> Void) {
        let key = Self.dayKey(date, timeZone: timeZone)
        var counters = days[key] ?? DayCounters()
        change(&counters)
        days[key] = counters
    }

    public func day(_ date: Date, timeZone: TimeZone = .current) -> DayCounters {
        days[Self.dayKey(date, timeZone: timeZone)] ?? DayCounters()
    }

    /// Nur die letzten `keepDays` Tage behalten.
    public mutating func prune(now: Date, timeZone: TimeZone = .current) {
        let oldest = Self.dayKey(now.addingTimeInterval(-Double(Self.keepDays) * 86400), timeZone: timeZone)
        days = days.filter { $0.key >= oldest }
    }
}

public enum StatsFileError: Error, Equatable, Sendable {
    case io(String)
}

/// Lesen und Schreiben von `stats.json`: Datei 0600, atomar, kein Symlink, höchstens 1 MiB.
public enum StatsFile {
    public static let fileName = "stats.json"
    static let maxBytes = 1024 * 1024

    public static func url(directory: URL = TokenStore.defaultDirectory()) -> URL {
        directory.appendingPathComponent(fileName)
    }

    /// Fehlt die Datei oder ist sie kaputt, beginnt die Statistik leer.
    public static func load(_ url: URL) -> StatsBook {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return StatsBook() }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == getuid(),
              info.st_size <= maxBytes else { return StatsBook() }
        var buffer = [UInt8](repeating: 0, count: Int(info.st_size))
        let n = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        guard n == buffer.count, let book = try? JSONDecoder().decode(StatsBook.self, from: Data(buffer)) else { return StatsBook() }
        return book
    }

    public static func save(_ book: StatsBook, to url: URL) throws(StatsFileError) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(book) else { throw .io("encode") }
        let path = url.path
        let tmp = path + ".tmp-\(getpid())"
        unlink(tmp)
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw .io("open \(tmp): \(errno)") }
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        fchmod(fd, 0o600)
        close(fd)
        guard written == data.count else { unlink(tmp); throw .io("write \(tmp)") }
        guard rename(tmp, path) == 0 else { unlink(tmp); throw .io("rename \(path): \(errno)") }
    }
}

/// Tokens einer Antwort aus `~/.claude/projects/*/*.jsonl` (nur die `usage`-Felder, wie ccusage).
public struct TokenUsageRecord: Sendable, Equatable {
    public var date: Date
    public var model: String?
    public var input: Int
    public var output: Int
    public var cacheWrite: Int
    public var cacheRead: Int
    /// Von Claude Code selbst berechnete Kosten (ältere Fassungen schreiben `costUSD`).
    public var costUSD: Double?
    /// Zum Entfernen doppelter Einträge (`message.id` + `requestId`).
    public var key: String?

    public var tokens: Int { input + output + cacheWrite + cacheRead }
}

/// Liest die Protokolle von Claude Code und rechnet Tokens und geschätzte Kosten je Tag.
/// Die Protokolle gehören Claude Code; ClaudeKarte liest sie nur und speichert davon nichts.
public enum UsageLog {
    /// Listenpreise in $ je Million Tokens (Input, Output, Cache lesen). Cache schreiben = 1,25 × Input.
    /// Stand November 2026 (Fable 5.2 seit 2026-11-09); die längste passende Vorsilbe gewinnt. Unbekannte Modelle: keine Schätzung.
    public static let prices: [(prefix: String, input: Double, output: Double, cacheRead: Double)] = [
        ("claude-fable-5-2", 8, 40, 0.2), ("claude-fable-5-1", 10, 50, 0.25), ("claude-mythos-5-1", 10, 50, 0.25),
        ("claude-fable-5", 10, 50, 1), ("claude-mythos-5", 10, 50, 1),
        ("claude-opus-5-5", 4, 20, 0.2), ("claude-opus-5", 5, 25, 0.5),
        ("claude-opus-4-8", 5, 25, 0.5), ("claude-opus-4-7", 5, 25, 0.5), ("claude-opus-4-6", 5, 25, 0.5), ("claude-opus-4-5", 5, 25, 0.5),
        ("claude-opus-4", 15, 75, 1.5), ("claude-3-opus", 15, 75, 1.5),
        ("claude-sonnet-5-5", 2, 10, 0.2), ("claude-sonnet-5", 2, 10, 0.2),
        ("claude-sonnet-4", 3, 15, 0.3), ("claude-3-7-sonnet", 3, 15, 0.3), ("claude-3-5-sonnet", 3, 15, 0.3),
        ("claude-haiku-5-5", 0.1, 0.5, 0.01), ("claude-haiku-4-5", 1, 5, 0.1), ("claude-3-5-haiku", 0.8, 4, 0.08),
    ]

    /// Geschätzte Kosten in $: `costUSD` aus dem Protokoll, sonst nach Preisliste; unbekanntes Modell `nil`.
    public static func cost(of r: TokenUsageRecord) -> Double? {
        if let c = r.costUSD { return c }
        guard let model = r.model,
              let p = prices.filter({ model.hasPrefix($0.prefix) }).max(by: { $0.prefix.count < $1.prefix.count }) else { return nil }
        let m = 1_000_000.0
        return (Double(r.input) * p.input + Double(r.output) * p.output + Double(r.cacheWrite) * p.input * 1.25
            + Double(r.cacheRead) * p.cacheRead) / m
    }

    /// Eine Zeile des Protokolls; `nil` für alles ohne `message.usage`.
    public static func parseLine(_ line: Data) -> TokenUsageRecord? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let message = object["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let stamp = object["timestamp"] as? String, let date = parseDate(stamp) else { return nil }
        func int(_ key: String) -> Int { max(0, (usage[key] as? NSNumber)?.intValue ?? 0) }
        let record = TokenUsageRecord(
            date: date, model: message["model"] as? String,
            input: int("input_tokens"), output: int("output_tokens"),
            cacheWrite: int("cache_creation_input_tokens"), cacheRead: int("cache_read_input_tokens"),
            costUSD: (object["costUSD"] as? NSNumber)?.doubleValue,
            key: (message["id"] as? String).map { $0 + "|" + ((object["requestId"] as? String) ?? "") })
        return record.tokens > 0 || record.costUSD != nil ? record : nil
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// Alle Einträge einer Datei (schnell: nur Zeilen mit `"usage"` werden gelesen).
    public static func records(in data: Data) -> [TokenUsageRecord] {
        let needle = Data("\"usage\"".utf8)
        var result: [TokenUsageRecord] = []
        for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: needle) != nil {
            if let r = parseLine(Data(line)) { result.append(r) }
        }
        return result
    }

    public struct DayTotal: Sendable, Equatable {
        public var tokens = 0
        public var cost = 0.0
        /// Für einen Teil der Tokens war kein Preis bekannt.
        public var costIncomplete = false
    }

    /// Je Tag (Ortszeit) ab `since`; doppelte Einträge (gleiche Nachricht in mehreren Dateien) zählen einmal.
    public static func summarize(_ records: [TokenUsageRecord], since: Date, timeZone: TimeZone = .current) -> [String: DayTotal] {
        var seen = Set<String>()
        var days: [String: DayTotal] = [:]
        for r in records where r.date >= since {
            if let key = r.key, !seen.insert(key).inserted { continue }
            let day = StatsBook.dayKey(r.date, timeZone: timeZone)
            var total = days[day] ?? DayTotal()
            total.tokens += r.tokens
            if let c = cost(of: r) { total.cost += c } else { total.costIncomplete = true }
            days[day] = total
        }
        return days
    }

    /// Zwischenspeicher je Datei (Pfad → Änderungszeit, Größe, Einträge), damit unveränderte Dateien
    /// nicht neu gelesen werden. Nur im Speicher.
    public struct ScanCache: Sendable {
        var files: [String: (modified: Date, size: Int, records: [TokenUsageRecord])] = [:]
        public init() {}
    }

    /// `*.jsonl` unter `projects` (bis 4 Ebenen tief, auch `<Sitzung>/subagents/`), nur seit `since` geänderte Dateien.
    public static func scan(projects: URL, since: Date, cache: inout ScanCache, maxFileBytes: Int = 200 * 1024 * 1024) -> [TokenUsageRecord] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: projects, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
                                         options: [.skipsHiddenFiles]) else { return [] }
        var all: [TokenUsageRecord] = []
        var alive = Set<String>()
        while let url = walker.nextObject() as? URL {
            if walker.level > 4 { walker.skipDescendants(); continue }
            guard url.pathExtension == "jsonl",
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true, let modified = values.contentModificationDate, modified >= since,
                  let size = values.fileSize, size <= maxFileBytes else { continue }
            let path = url.path
            alive.insert(path)
            if let cached = cache.files[path], cached.modified == modified, cached.size == size {
                all += cached.records
                continue
            }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
            let found = records(in: data)
            cache.files[path] = (modified, size, found)
            all += found
        }
        cache.files = cache.files.filter { alive.contains($0.key) }
        return all
    }
}

/// Texte für den Menüabschnitt „Heute" und das Untermenü „Letzte 30 Tage".
public enum StatsText {
    /// „2 h 15 min", „12 min", „0 min".
    public static func duration(_ seconds: Double) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    /// „1,2 Mio.", „850 k", „120".
    public static func tokens(_ n: Int) -> String {
        if n >= 1_000_000 { return decimal(Double(n) / 1_000_000, digits: 1) + " Mio." }
        if n >= 1_000 { return "\(Int((Double(n) / 1000).rounded())) k" }
        return "\(n)"
    }

    /// „3,40 $".
    public static func dollars(_ d: Double) -> String { decimal(d, digits: 2) + " $" }

    static func decimal(_ value: Double, digits: Int) -> String {
        String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
    }

    public static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    /// Zwei Zeilen für „Heute".
    public static func today(_ c: DayCounters) -> [String] {
        ["\(plural(c.sessions, "Sitzung", "Sitzungen")) · Arbeitszeit \(duration(c.workSeconds))",
         "Freigaben: \(c.allowed) erlaubt, \(c.denied) abgelehnt · \(plural(c.questions, "Frage", "Fragen"))"]
    }

    static let weekdays = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]

    /// „Fr 24.10.   1,2 Mio. Tokens · ~3,40 $" (aus dem Tagesschlüssel `2026-10-24`).
    public static func dayLine(_ key: String, _ total: UsageLog.DayTotal, timeZone: TimeZone = .current) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        var label = key
        if parts.count == 3 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            if let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) {
                label = "\(weekdays[calendar.component(.weekday, from: date) - 1]) " + String(format: "%02d.%02d.", parts[2], parts[1])
            }
        }
        let cost = "~" + dollars(total.cost) + (total.costIncomplete ? "+" : "")
        return "\(label)  \(tokens(total.tokens)) Tokens · \(cost)"
    }
}
