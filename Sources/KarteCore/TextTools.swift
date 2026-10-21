import Foundation

public enum TextTools {
    /// Unsichtbare Füll-, Nullbreiten- und Richtungszeichen, mit denen sich Text verstecken lässt.
    static let invisibleScalars: Set<UInt32> = [
        0x00AD, 0x034F, 0x061C, 0x115F, 0x1160, 0x17B4, 0x17B5, 0x180E, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F,
        0x2060, 0x2061, 0x2062, 0x2063, 0x2064, 0x2800, 0x3164, 0xFEFF, 0xFFA0,
    ]
    static let invisibleRanges: [ClosedRange<UInt32>] = [
        0x202A...0x202E, 0x2066...0x2069, 0xFE00...0xFE0F, 0xE0000...0xE007F, 0xE0100...0xE01EF,
    ]

    static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        invisibleScalars.contains(scalar.value) || invisibleRanges.contains { $0.contains(scalar.value) }
    }

    /// Vorsichtig geschätzte Breite in Spalten: Lateinisch und übliche Zeichen 1, alles andere 3
    /// (Schriften wie Keilschrift oder ﷽ sind viel breiter als ein Monospace-Zeichen).
    /// Die Karte misst zusätzlich die echte Höhe; die Schätzung ist nur die erste Hürde.
    static func columns(_ scalar: Unicode.Scalar) -> Int {
        let v = scalar.value
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .enclosingMark: return 0
        default: break
        }
        if v < 0x0250 || (0x2000...0x206F).contains(v) || v == 0xFFFD || v == 0x2423 || v == 0x23CE || v == 0x00D7 {
            return 1
        }
        return 3
    }

    /// Geschätzte Zahl der Bildschirmzeilen bei `columns` Zeichen pro Zeile (mit Umbruch).
    public static func wrappedLineCount(_ text: String, columns perLine: Int) -> Int {
        text.components(separatedBy: "\n").reduce(0) { total, line in
            let width = line.unicodeScalars.reduce(0) { $0 + columns($1) }
            return total + max(1, (width + perLine - 1) / perLine)
        }
    }
    /// Zeichen, die wie ein Zeilenumbruch wirken.
    static let lineBreakScalars: Set<UInt32> = [0x000A, 0x000B, 0x000C, 0x000D, 0x0085, 0x2028, 0x2029]

    /// Säubert Text für die Anzeige, ohne zu kürzen: Zeilenumbrüche vereinheitlicht,
    /// Steuer-, Richtungs- und unsichtbare Zeichen sichtbar ersetzt (�).
    /// Mit `showRuns` werden lange Leerzeichen- und Leerzeilen-Folgen sichtbar gemacht,
    /// damit sich kein Teil eines Befehls dahinter verstecken kann.
    public static func sanitize(_ text: String, showRuns: Bool = false) -> String {
        var out = String.UnicodeScalarView()
        var previousWasCR = false
        var marks = 0
        for scalar in text.unicodeScalars {
            defer { previousWasCR = scalar == "\r" }
            // Gestapelte Kombinationszeichen („Zalgo") können andere Zeilen überdecken: höchstens 2 je Zeichen.
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .enclosingMark:
                marks += 1
                if marks == 3 { out.append("\u{FFFD}") }
                if marks >= 3 { continue }
            default:
                marks = 0
            }
            if lineBreakScalars.contains(scalar.value) {
                if scalar == "\n" && previousWasCR { continue }
                out.append("\n")
            } else if scalar == "\t" {
                out.append(" ")
            } else if CharacterSet.controlCharacters.contains(scalar) || isInvisible(scalar) {
                out.append("\u{FFFD}")
            } else {
                out.append(scalar)
            }
        }
        var result = String(out)
        if showRuns {
            // Alle Leerzeichen-Arten (U+0020, U+00A0, U+2000–200A, U+3000 …).
            result = result.replacing(/[\p{Zs}]{3,}/) { " ␣×\($0.output.count) " }
            result = result.replacing(/\n{3,}/) { "\n⏎×\($0.output.count)\n" }
        }
        return result
    }

    /// Gekürzter Anzeigetext mit Angabe, wie viele Zeichen fehlen.
    public struct Clipped: Sendable, Equatable {
        public var text: String
        public var hiddenCharacters: Int
        public var lineCount: Int
        public var isTruncated: Bool { hiddenCharacters > 0 }
    }

    public static func clip(_ text: String, maxChars: Int, maxLines: Int, showRuns: Bool = false) -> Clipped {
        let cleaned = sanitize(text, showRuns: showRuns).trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = cleaned.components(separatedBy: "\n")
        let totalLines = lines.count
        if lines.count > maxLines { lines = Array(lines.prefix(maxLines)) }
        var result = lines.joined(separator: "\n")
        if result.count > maxChars { result = String(result.prefix(maxChars)) }
        let hidden = cleaned.count - result.count
        return Clipped(text: result, hiddenCharacters: max(0, hidden), lineCount: totalLines)
    }

    /// Kürzt Anzeigetext: höchstens `maxLines` Zeilen und `maxChars` Zeichen, dann „ …".
    public static func display(_ text: String, maxChars: Int = 600, maxLines: Int = 12) -> String {
        let c = clip(text, maxChars: maxChars, maxLines: maxLines)
        return c.isTruncated ? c.text.trimmingCharacters(in: .whitespacesAndNewlines) + " …" : c.text
    }

    /// Einzeiliger Kurztext (z. B. für die „Fertig"-Karte).
    public static func oneLine(_ text: String, maxChars: Int = 160) -> String {
        let flat = display(text, maxChars: maxChars * 2, maxLines: 50)
            .replacingOccurrences(of: "\n", with: " ")
            .replacing(/[ ]{2,}/) { _ in " " }
        if flat.count > maxChars { return String(flat.prefix(maxChars)).trimmingCharacters(in: .whitespaces) + " …" }
        return flat
    }

    /// Letzter Ordnername eines Pfades, z. B. für den Projektnamen.
    public static func projectName(cwd: String?) -> String {
        guard let cwd, !cwd.isEmpty else { return "Claude" }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return display(name.isEmpty ? cwd : name, maxChars: 40, maxLines: 1)
    }
}

/// Erkennt gefährliche Befehle und Dateiziele, die nur per Gedrückthalten erlaubt werden.
/// Im Zweifel (nicht auswertbare Konstrukte) gilt ein Befehl als gefährlich.
public enum DangerDetector {
    static let shells: Set<String> = ["bash", "sh", "zsh", "dash", "ksh", "fish", "csh", "tcsh"]

    public static func assess(toolName: String, toolInput: JSONValue?, cwd: String? = nil) -> String? {
        switch toolName {
        case "Bash":
            guard let command = toolInput?["command"]?.stringValue else { return nil }
            return assess(command: command)
        case "Write", "Edit", "MultiEdit":
            return assessPath(toolInput?["file_path"]?.stringValue, cwd: cwd)
        case "NotebookEdit":
            return assessPath(toolInput?["notebook_path"]?.stringValue, cwd: cwd)
        default:
            return nil
        }
    }

    /// Höchste Verschachtelung (eval, sh -c, $(…)), danach gilt ein Befehl als verschleiert.
    static let maxDepth = 4

    /// Längere Befehle werden nicht ausgewertet (sie verlangen ohnehin Gedrückthalten).
    static let maxAnalyzedLength = 20_000
    /// Höchstzahl verschachtelter Auswertungen je Befehl (eval, sh -c, $(…)).
    static let maxEvaluations = 256

    /// Zähler, damit eine Prüfung nie mehr als `maxEvaluations` Teilauswertungen braucht.
    final class Budget {
        var remaining = DangerDetector.maxEvaluations
    }

    public static func assess(command: String) -> String? {
        guard command.utf8.count <= maxAnalyzedLength else { return "verschleierter Befehl" }
        return assess(command: command, depth: 0, budget: Budget())
    }

    static func assess(command: String, depth: Int, budget: Budget) -> String? {
        budget.remaining -= 1
        guard depth <= maxDepth, budget.remaining >= 0 else { return "verschleierter Befehl" }
        let parsed = parse(command)
        if let reason = assessSegments(parsed.segments, depth: depth, budget: budget) { return reason }
        // Befehlsersetzungen in doppelten Anführungszeichen laufen trotzdem.
        for inner in parsed.substitutions {
            if let reason = assess(command: inner, depth: depth + 1, budget: budget) { return reason }
        }
        if hasDynamicCommand(command) { return "verschleierter Befehl" }
        if feedsShell(parsed) { return "Ausführung über Pipe" }
        return nil
    }

    /// Dateiziele, über die sich Code einschleusen lässt oder die außerhalb des Projekts liegen.
    public static func assessPath(_ path: String?, cwd: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let base = cwd.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let target = URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL
        // Ist das Ziel selbst ein Symlink, schreibt das Werkzeug womöglich anderswohin.
        var st = stat()
        if lstat(target.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK { return "Ziel ist ein Symlink" }
        // Symlinks in bestehenden Ordnern auflösen (z. B. ein Link im Projekt, der nach außen zeigt).
        let resolved = target.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(target.lastPathComponent).path
        // APFS unterscheidet Groß-/Kleinschreibung meist nicht: `.GIT` ist `.git`.
        let lower = resolved.lowercased()
        let components = lower.split(separator: "/").map(String.init)
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path.lowercased()
        if components.contains(".git") { return "Git-Ordner" }
        if lower.hasPrefix(home + "/.claude/") || components.contains(".claude") { return "Claude-Einstellungen" }
        if let cwd {
            let root = URL(fileURLWithPath: cwd, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if lower != root && !lower.hasPrefix(prefix) {
                return "außerhalb des Projekts"
            }
            let inside = lower.dropFirst(root.count).split(separator: "/").map(String.init)
            if inside.contains(where: { [".vscode", ".husky", ".github", ".githooks"].contains($0) || $0.hasPrefix(".env") }) {
                return "Projekt-Konfiguration"
            }
        } else if components.contains(where: { $0.hasPrefix(".") }) {
            return "versteckte Datei"
        }
        return nil
    }

    static func assessSegments(_ parts: [[String]], depth: Int, budget: Budget) -> String? {
        for words in parts where !words.isEmpty {
            let names = words.map(baseName)
            if names.contains("sudo") || names.contains("doas") { return "sudo" }
            for (i, w) in names.enumerated() where w == "rm" {
                if isRecursiveForce(Array(words[(i + 1)...])) { return "rm -rf" }
            }
            for (g, w) in names.enumerated() where w == "git" {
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
            // Befehle in Befehlen: nur das erste eval bzw. sh -c je Teilbefehl (es umfasst den Rest),
            // mit begrenzter Tiefe – sonst wächst die Laufzeit exponentiell.
            if let i = names.firstIndex(of: "eval"), i + 1 < words.count {
                if let r = assess(command: words[(i + 1)...].joined(separator: " "), depth: depth + 1, budget: budget) { return r }
            }
            if let i = names.firstIndex(where: { shells.contains($0) }) {
                var j = i + 1
                while j < words.count, words[j].hasPrefix("-") {
                    if words[j].dropFirst().contains("c"), j + 1 < words.count {
                        if let r = assess(command: words[j + 1], depth: depth + 1, budget: budget) { return r }
                        break
                    }
                    j += 1
                }
            }
        }
        return nil
    }
    static func baseName(_ word: String) -> String {
        word.split(separator: "/").last.map(String.init) ?? word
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

    /// Ein Befehlswort, das erst zur Laufzeit entsteht (`$(…)`, Backticks, `$VAR`), ist nicht auswertbar –
    /// auch hinter Präfix-Befehlen wie `env`, `command`, `exec`, `nohup`, `nice`, `time`, `xargs`.
    nonisolated(unsafe) static let dynamicCommand = #/(?:^|[;&|\n(]|\bthen|\bdo|\belse)\s*(?:(?:env|command|exec|nohup|nice|time|xargs|builtin|sudo)\s+(?:-\S+\s+(?:\d+\s+)?)*)*["']?(?:\$\(|`|\$\{?[A-Za-z_])/#

    static func hasDynamicCommand(_ command: String) -> Bool {
        command.contains(dynamicCommand)
    }

    /// Präfix-Befehle, nach denen das eigentliche Befehlswort kommt.
    static let commandPrefixes: Set<String> = ["sudo", "doas", "env", "exec", "command", "nohup", "nice", "time", "builtin", "xargs"]

    /// Das eigentliche Befehlswort eines Teilbefehls (ohne `sudo`, `env A=b`, `nice -n 5` …).
    static func commandWord(_ words: [String]) -> String? {
        var i = 0
        while i < words.count {
            let w = baseName(words[i])
            if commandPrefixes.contains(w) || words[i].contains("=") && !words[i].hasPrefix("=") {
                i += 1
                while i < words.count, words[i].hasPrefix("-") {
                    i += 1
                    if i < words.count, words[i].allSatisfy(\.isNumber) { i += 1 }
                }
                continue
            }
            return w
        }
        return nil
    }

    /// Text, der in eine Shell geleitet wird: `… | sh`, `bash <<< '…'`, `sh <(…)`, `source <(…)`.
    /// Ohne Regex (lineare Laufzeit): nutzt die Zerlegung des Tokenizers.
    static func feedsShell(_ parsed: Parsed) -> Bool {
        for (index, words) in parsed.segments.enumerated() {
            guard let cmd = commandWord(words) else { continue }
            let isShell = shells.contains(cmd) || cmd == "source" || cmd == "."
            guard isShell else { continue }
            if parsed.piped[index] { return true }
            if words.contains(where: { $0.hasPrefix("<") }) { return true }
        }
        return false
    }

    /// Zerlegt eine Befehlszeile grob in Wörter je Teilbefehl (`;`, `&&`, `||`, `|`, Zeilen, Klammern).
    /// Backslashes außerhalb einfacher Anführungszeichen werden entfernt (`\rm` = `rm`).
    /// `$(…)` und Backticks innerhalb doppelter Anführungszeichen werden als eigene Befehle gesammelt.
    static func segments(of command: String) -> [[String]] {
        parse(command).segments
    }

    struct Parsed {
        var segments: [[String]] = []
        /// Für jeden Teilbefehl: Steht direkt davor ein `|` (er liest also eine Pipe)?
        var piped: [Bool] = []
        var substitutions: [String] = []
    }

    static func parse(_ command: String) -> Parsed {
        let chars = Array(command)
        var parsed = Parsed()
        var current: [String] = []
        var currentPiped = false
        var word = ""
        var quote: Character?
        var i = 0
        func endWord() {
            if !word.isEmpty { current.append(word); word = "" }
        }
        func endSegment() {
            endWord()
            if !current.isEmpty {
                parsed.segments.append(current)
                parsed.piped.append(currentPiped)
                current = []
            }
        }
        /// Liest ab `start` bis zur passenden Klammer bzw. zum nächsten Backtick.
        func capture(from start: Int, open: Character?, close: Character) -> (String, Int) {
            var depth = 1
            var j = start
            var inner = ""
            while j < chars.count {
                let c = chars[j]
                if c == "\\", j + 1 < chars.count { inner.append(c); inner.append(chars[j + 1]); j += 2; continue }
                if let open, c == open { depth += 1 }
                if c == close { depth -= 1; if depth == 0 { return (inner, j + 1) } }
                inner.append(c)
                j += 1
            }
            return (inner, j)
        }
        while i < chars.count {
            let ch = chars[i]
            if let q = quote {
                if ch == q {
                    quote = nil
                } else if q == "\"" && ch == "\\" && i + 1 < chars.count {
                    word.append(chars[i + 1])
                    i += 1
                } else if q == "\"" && ch == "$" && i + 1 < chars.count && chars[i + 1] == "(" {
                    let (inner, next) = capture(from: i + 2, open: "(", close: ")")
                    parsed.substitutions.append(inner)
                    word.append(contentsOf: "$(\(inner))")
                    i = next
                    continue
                } else if q == "\"" && ch == "`" {
                    let (inner, next) = capture(from: i + 1, open: nil, close: "`")
                    parsed.substitutions.append(inner)
                    i = next
                    continue
                } else {
                    word.append(ch)
                }
                i += 1
                continue
            }
            switch ch {
            case "\\":
                if i + 1 < chars.count { word.append(chars[i + 1]); i += 1 }
            case "'", "\"": quote = ch
            case " ", "\t": endWord()
            case "|":
                endSegment()
                currentPiped = true
            case "(", "{", "&":
                // `| (sh)`, `| { sh; }`, `|& sh`: direkt nach einer Pipe bleibt die Markierung erhalten.
                let empty = current.isEmpty && word.isEmpty
                endSegment()
                if !(empty && currentPiped) { currentPiped = false }
            case ";", "\n", ")", "`", "}":
                endSegment()
                currentPiped = false
            case "$": endWord()
            default: word.append(ch)
            }
            i += 1
        }
        endSegment()
        return parsed
    }
}
