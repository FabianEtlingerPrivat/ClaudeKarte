import Foundation

public enum TextTools {
    /// Unsichtbare Füll- und Nullbreitenzeichen, mit denen sich Text verstecken lässt.
    static let invisibleScalars: Set<UInt32> = [
        0x00AD, 0x115F, 0x1160, 0x180E, 0x200B, 0x200C, 0x200D, 0x2060, 0x2800, 0x3164, 0xFEFF, 0xFFA0,
    ]
    /// Zeichen, die wie ein Zeilenumbruch wirken.
    static let lineBreakScalars: Set<UInt32> = [0x000A, 0x000B, 0x000C, 0x000D, 0x0085, 0x2028, 0x2029]

    /// Säubert Text für die Anzeige, ohne zu kürzen: Zeilenumbrüche vereinheitlicht,
    /// Steuer-, Richtungs- und unsichtbare Zeichen sichtbar ersetzt (�).
    /// Mit `showRuns` werden lange Leerzeichen- und Leerzeilen-Folgen sichtbar gemacht,
    /// damit sich kein Teil eines Befehls dahinter verstecken kann.
    public static func sanitize(_ text: String, showRuns: Bool = false) -> String {
        var out = String.UnicodeScalarView()
        var previousWasCR = false
        for scalar in text.unicodeScalars {
            defer { previousWasCR = scalar == "\r" }
            if lineBreakScalars.contains(scalar.value) {
                if scalar == "\n" && previousWasCR { continue }
                out.append("\n")
            } else if scalar == "\t" {
                out.append(" ")
            } else if CharacterSet.controlCharacters.contains(scalar) || (0x202A...0x202E).contains(scalar.value)
                        || (0x2066...0x2069).contains(scalar.value) || invisibleScalars.contains(scalar.value) {
                out.append("\u{FFFD}")
            } else {
                out.append(scalar)
            }
        }
        var result = String(out)
        if showRuns {
            result = result.replacing(/[ ]{3,}/) { " ␣×\($0.output.count) " }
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

    public static func assess(command: String) -> String? {
        if let reason = assessSegments(segments(of: unwrapSubstitutingQuotes(command))) { return reason }
        if hasDynamicCommand(command) { return "verschleierter Befehl" }
        return nil
    }

    /// Dateiziele, über die sich Code einschleusen lässt oder die außerhalb des Projekts liegen.
    public static func assessPath(_ path: String?, cwd: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let base = cwd.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let resolved = URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL.path
        let components = resolved.split(separator: "/").map(String.init)
        if components.contains(".git") { return "Git-Ordner" }
        if resolved.hasPrefix(home + "/.claude/") || components.contains(".claude") { return "Claude-Einstellungen" }
        if let cwd {
            let root = URL(fileURLWithPath: cwd, isDirectory: true).standardizedFileURL.path
            if resolved != root && !resolved.hasPrefix(root.hasSuffix("/") ? root : root + "/") {
                return "außerhalb des Projekts"
            }
            let inside = resolved.dropFirst(root.count).split(separator: "/")
            if inside.contains(where: { [".vscode", ".husky", ".github", ".env"].contains(String($0)) || $0.hasPrefix(".env") }) {
                return "Projekt-Konfiguration"
            }
        } else if components.contains(where: { $0.hasPrefix(".") }) {
            return "versteckte Datei"
        }
        return nil
    }

    static func assessSegments(_ parts: [[String]]) -> String? {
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
            // Befehle in Befehlen: eval '…', bash -lc '…'
            for (i, w) in names.enumerated() {
                if w == "eval", i + 1 < words.count,
                   let r = assessSegments(segments(of: unwrapSubstitutingQuotes(words[(i + 1)...].joined(separator: " ")))) {
                    return r
                }
                if shells.contains(w) {
                    var j = i + 1
                    while j < words.count, words[j].hasPrefix("-") {
                        if words[j].dropFirst().contains("c"), j + 1 < words.count,
                           let r = assess(command: words[j + 1]) {
                            return r
                        }
                        j += 1
                    }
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

    /// Ein Befehlswort, das erst zur Laufzeit entsteht (`$(…)`, Backticks, `$VAR`), ist nicht auswertbar.
    static func hasDynamicCommand(_ command: String) -> Bool {
        command.contains(/(?:^|[;&|\n(]|then|do|else)\s*(?:\$\(|`|\$\{?[A-Za-z_])/)
    }

    /// In doppelten Anführungszeichen laufen `$(…)` und Backticks trotzdem: solche
    /// Abschnitte werden für die Prüfung ausgepackt.
    static func unwrapSubstitutingQuotes(_ command: String) -> String {
        command.replacing(/"([^"]*)"/) { m in
            let inner = String(m.output.1)
            return inner.contains("$(") || inner.contains("`") ? " \(inner) " : String(m.output.0)
        }
    }

    /// Zerlegt eine Befehlszeile grob in Wörter je Teilbefehl (`;`, `&&`, `||`, `|`, Zeilen, Klammern).
    /// Backslashes außerhalb einfacher Anführungszeichen werden entfernt (`\rm` = `rm`).
    static func segments(of command: String) -> [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        var word = ""
        var quote: Character?
        var escaped = false
        func endWord() {
            if !word.isEmpty { current.append(word); word = "" }
        }
        func endSegment() {
            endWord()
            if !current.isEmpty { result.append(current); current = [] }
        }
        for ch in command {
            if escaped {
                word.append(ch)
                escaped = false
                continue
            }
            if let q = quote {
                if ch == q { quote = nil }
                else if ch == "\\" && q == "\"" { escaped = true }
                else { word.append(ch) }
                continue
            }
            switch ch {
            case "\\": escaped = true
            case "'", "\"": quote = ch
            case " ", "\t": endWord()
            case ";", "&", "|", "\n", "(", ")", "`", "{", "}": endSegment()
            case "$": endWord()
            default: word.append(ch)
            }
        }
        endSegment()
        return result
    }
}
