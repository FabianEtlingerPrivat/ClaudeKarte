import Foundation

public enum TextTools {
    /// Kürzt Anzeigetext: Steuerzeichen raus, höchstens `maxLines` Zeilen und `maxChars` Zeichen.
    public static func display(_ text: String, maxChars: Int = 600, maxLines: Int = 12) -> String {
        var cleaned = String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            if scalar == "\n" { return scalar }
            if scalar == "\t" { return " " }
            if CharacterSet.controlCharacters.contains(scalar) || (0x202A...0x202E).contains(scalar.value)
                || (0x2066...0x2069).contains(scalar.value) {
                // Steuer- und Richtungszeichen können Text optisch verfälschen.
                return "\u{FFFD}"
            }
            return scalar
        }))
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = cleaned.components(separatedBy: "\n")
        var truncated = false
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            truncated = true
        }
        var result = lines.joined(separator: "\n")
        if result.count > maxChars {
            result = String(result.prefix(maxChars))
            truncated = true
        }
        return truncated ? result.trimmingCharacters(in: .whitespacesAndNewlines) + " …" : result
    }

    /// Einzeiliger Kurztext (z. B. für die „Fertig"-Karte).
    public static func oneLine(_ text: String, maxChars: Int = 160) -> String {
        let flat = display(text, maxChars: maxChars * 2, maxLines: 50)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
        if flat.count > maxChars { return String(flat.prefix(maxChars)).trimmingCharacters(in: .whitespaces) + " …" }
        return flat
    }

    /// Letzter Ordnername eines Pfades, z. B. für den Projektnamen.
    public static func projectName(cwd: String?) -> String {
        guard let cwd, !cwd.isEmpty else { return "Claude" }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.isEmpty ? cwd : display(name, maxChars: 40, maxLines: 1)
    }
}

/// Erkennt gefährliche Befehle, die nur per Gedrückthalten erlaubt werden.
public enum DangerDetector {
    public static func assess(toolName: String, toolInput: JSONValue?) -> String? {
        guard toolName == "Bash", let command = toolInput?["command"]?.stringValue else { return nil }
        return assess(command: command)
    }

    public static func assess(command: String) -> String? {
        for segment in segments(of: command) {
            let words = segment
            guard !words.isEmpty else { continue }
            if words.contains("sudo") || words.contains("doas") { return "sudo" }
            for (i, w) in words.enumerated() where w == "rm" || w.hasSuffix("/rm") {
                if isRecursiveForce(Array(words[(i + 1)...])) { return "rm -rf" }
            }
            for (g, w) in words.enumerated() where w == "git" || w.hasSuffix("/git") {
                // Globale Optionen überspringen (`git -C dir push …`).
                var i = g + 1
                while i < words.count, words[i].hasPrefix("-") {
                    i += ["-C", "-c", "--git-dir", "--work-tree", "--namespace"].contains(words[i]) ? 2 : 1
                }
                guard i < words.count else { continue }
                let sub = words[i]
                let args = Array(words[(i + 1)...])
                if sub == "push", args.contains(where: isForcePushArg) { return "git push --force" }
                if sub == "reset", args.contains("--hard") { return "git reset --hard" }
            }
        }
        return nil
    }

    static func isRecursiveForce(_ args: [String]) -> Bool {
        var recursive = false, force = false
        for a in args {
            if a == "--" { break }
            if a == "--recursive" { recursive = true }
            else if a == "--force" { force = true }
            else if a.hasPrefix("-"), !a.hasPrefix("--") {
                if a.contains("r") || a.contains("R") { recursive = true }
                if a.contains("f") { force = true }
            }
        }
        return recursive && force
    }

    static func isForcePushArg(_ a: String) -> Bool {
        if a == "--force" || a.hasPrefix("--force-with-lease") || a == "--force-if-includes" { return true }
        if a.hasPrefix("-"), !a.hasPrefix("--"), a.contains("f") { return true }
        if a.hasPrefix("+"), a.count > 1 { return true }
        return false
    }

    /// Zerlegt eine Befehlszeile grob in Wörter je Teilbefehl (`;`, `&&`, `||`, `|`, Zeilen, Klammern).
    static func segments(of command: String) -> [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        var word = ""
        var quote: Character?
        func endWord() {
            if !word.isEmpty { current.append(word); word = "" }
        }
        func endSegment() {
            endWord()
            if !current.isEmpty { result.append(current); current = [] }
        }
        for ch in command {
            if let q = quote {
                if ch == q { quote = nil } else { word.append(ch) }
                continue
            }
            switch ch {
            case "'", "\"": quote = ch
            case " ", "\t": endWord()
            case ";", "&", "|", "\n", "(", ")", "`", "{", "}": endSegment()
            case "$": endWord()
            default: word.append(ch)
            }
        }
        endSegment()
        // Inhalte von bash -c "…" bzw. sh -c '…' zusätzlich prüfen.
        var nested: [[String]] = []
        for seg in result {
            for (i, w) in seg.enumerated() where w == "-c" && i + 1 < seg.count && i > 0 && ["bash", "sh", "zsh"].contains(seg[i - 1]) {
                nested += segments(of: seg[i + 1])
            }
        }
        return result + nested
    }
}
