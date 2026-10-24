import Foundation

/// Ein Block eines Plans (v3, C). Inline-Formatierung (`**fett**`, `` `Code` ``, Links) bleibt im Text
/// und wird von der Karte mit `AttributedString(markdown:)` gezeichnet (Links ohne Ziel).
public enum PlanBlock: Sendable, Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    /// Listenpunkt: Tiefe 0…3, Zeichen („•", „1.", „☐", „☑").
    case listItem(depth: Int, marker: String, text: String)
    case code(language: String?, text: String)
    case table(header: [String], rows: [[String]])
    case quote(String)
    case rule
}

/// Zerlegt den Plan aus `ExitPlanMode` in Blöcke: Überschriften, Absätze, Listen (auch verschachtelt
/// und als Aufgaben), Code-Blöcke, Tabellen, Zitate und Trennlinien. Rein und ohne AppKit.
public enum PlanMarkdown {
    static let maxDepth = 3

    public static func blocks(_ text: String) -> [PlanBlock] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [PlanBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var i = 0

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))); paragraph = [] }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: " "))); quote = [] }
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Code-Block bis zum schließenden Zaun (fehlt er, bis zum Ende).
            if let fence = fence(line) {
                flush()
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence.marker) {
                    code.append(lines[i])
                    i += 1
                }
                blocks.append(.code(language: fence.language, text: code.joined(separator: "\n")))
                i += 1
                continue
            }
            if trimmed.isEmpty {
                flush()
                i += 1
                continue
            }
            if let heading = heading(trimmed) {
                flush()
                blocks.append(heading)
                i += 1
                continue
            }
            if isRule(trimmed) {
                flush()
                blocks.append(.rule)
                i += 1
                continue
            }
            if trimmed.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                flush()
                let header = cells(trimmed)
                var rows: [[String]] = []
                i += 2
                while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    var row = cells(lines[i].trimmingCharacters(in: .whitespaces))
                    // Jede Zeile so breit wie der Kopf (fehlende Zellen leer, überzählige weg).
                    row = Array((row + Array(repeating: "", count: max(0, header.count - row.count))).prefix(header.count))
                    rows.append(row)
                    i += 1
                }
                blocks.append(.table(header: header, rows: rows))
                continue
            }
            if let item = listItem(line) {
                flush()
                blocks.append(item)
                i += 1
                // Eingerückte Folgezeilen gehören zum Listenpunkt.
                while i < lines.count, let next = continuation(lines[i]) {
                    if case .listItem(let d, let m, let t) = blocks.removeLast() {
                        blocks.append(.listItem(depth: d, marker: m, text: t + " " + next))
                    }
                    i += 1
                }
                continue
            }
            if trimmed.hasPrefix(">") {
                if !paragraph.isEmpty { flush() }
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                i += 1
                continue
            }
            if !quote.isEmpty { flush() }
            paragraph.append(trimmed)
            i += 1
        }
        flush()
        return blocks
    }

    /// Erste Überschrift bzw. erste Zeile als Titel (für Menü und Kopf der Karte).
    public static func title(_ text: String) -> String {
        for block in blocks(text) {
            switch block {
            case .heading(_, let t), .paragraph(let t), .listItem(_, _, let t), .quote(let t): return t
            default: continue
            }
        }
        return "Plan"
    }

    // MARK: - Zeilen

    static func fence(_ line: String) -> (marker: String, language: String?)? {
        let t = line.trimmingCharacters(in: .whitespaces)
        for marker in ["```", "~~~"] where t.hasPrefix(marker) {
            let lang = t.dropFirst(3).trimmingCharacters(in: .whitespaces)
            return (marker, lang.isEmpty ? nil : String(lang.prefix(20)))
        }
        return nil
    }

    static func heading(_ t: String) -> PlanBlock? {
        let hashes = t.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes), t.count > hashes, t[t.index(t.startIndex, offsetBy: hashes)] == " " else { return nil }
        var text = t.dropFirst(hashes).trimmingCharacters(in: .whitespaces)
        // Schließende # entfernen („## Titel ##").
        while text.hasSuffix("#") { text.removeLast() }
        return .heading(level: hashes, text: text.trimmingCharacters(in: .whitespaces))
    }

    static func isRule(_ t: String) -> Bool {
        let compact = t.filter { $0 != " " }
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    static func isTableSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.contains("-") else { return false }
        let parts = cells(t)
        return !parts.isEmpty && parts.allSatisfy { cell in
            !cell.isEmpty && cell.allSatisfy { $0 == "-" || $0 == ":" } && cell.contains("-")
        }
    }

    /// Zellen einer Tabellenzeile; `\|` bleibt als `|` im Text.
    static func cells(_ t: String) -> [String] {
        var s = t
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") && !s.hasSuffix("\\|") { s.removeLast() }
        var result: [String] = []
        var current = ""
        var escaped = false
        for ch in s {
            if escaped { current.append(ch); escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "|" { result.append(current.trimmingCharacters(in: .whitespaces)); current = ""; continue }
            current.append(ch)
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }

    static func indentation(_ line: String) -> Int {
        line.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
    }

    static func listItem(_ line: String) -> PlanBlock? {
        let indent = indentation(line)
        let t = line.trimmingCharacters(in: .whitespaces)
        var marker: String
        var rest: Substring
        if let first = t.first, "-*+".contains(first), t.dropFirst().first == " " {
            marker = "•"
            rest = t.dropFirst(2)
        } else {
            let digits = t.prefix(while: \.isNumber)
            guard !digits.isEmpty, digits.count <= 3 else { return nil }
            let after = t.dropFirst(digits.count)
            guard let dot = after.first, dot == "." || dot == ")", after.dropFirst().first == " " else { return nil }
            marker = "\(digits)."
            rest = after.dropFirst(2)
        }
        var text = rest.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("[ ] ") { marker = "☐"; text.removeFirst(4) }
        else if text.lowercased().hasPrefix("[x] ") { marker = "☑"; text.removeFirst(4) }
        return .listItem(depth: min(indent / 2, maxDepth), marker: marker, text: text)
    }

    /// Eingerückte Zeile ohne eigenes Listenzeichen direkt nach einem Listenpunkt.
    static func continuation(_ line: String) -> String? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, indentation(line) >= 2, listItem(line) == nil, fence(line) == nil else { return nil }
        return t
    }
}

/// Die Plan-Karte: der Plan aus `ExitPlanMode`, gesäubert, gekürzt und in Blöcke zerlegt.
public struct PlanCard: Sendable, Equatable {
    /// Längster Plan, der gezeigt wird (der Rest ist gekürzt; Umsetzen dann nur per Halten).
    public static let maxChars = 40_000
    /// Feedback für „Überarbeiten", höchstens so lang.
    public static let maxFeedback = 5000

    public var plan: String
    public var blocks: [PlanBlock]
    public var title: String
    /// Zeichen des Plans, die nicht gezeigt werden.
    public var hiddenCharacters: Int

    public static func make(plan raw: String) -> PlanCard {
        // Steuer-, Richtungs- und unsichtbare Zeichen sichtbar ersetzen; Einrückungen bleiben (Code-Blöcke).
        let cleaned = TextTools.sanitize(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = String(cleaned.prefix(maxChars))
        return PlanCard(plan: shown, blocks: PlanMarkdown.blocks(shown),
                        title: TextTools.oneLine(PlanMarkdown.title(shown), maxChars: 80),
                        hiddenCharacters: cleaned.count - shown.count)
    }

    /// Text an Claude bei „Überarbeiten" (als `deny`-Nachricht; Claude bleibt im Plan-Modus).
    public static func feedbackMessage(_ feedback: String) -> String {
        "Der Nutzer möchte den Plan überarbeitet haben. Bleib im Plan-Modus und überarbeite den Plan mit diesem Feedback:\n\n"
            + String(feedback.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxFeedback))
    }
}
