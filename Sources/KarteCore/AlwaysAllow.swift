import Foundation

/// „Immer erlauben (Projekt)" (v3, D): eine Regel, die Claude Code selbst vorschlägt
/// (`permission_suggestions` im `PermissionRequest`), unverändert als `updatedPermissions`
/// zurückgeben. Ziel ist `localSettings`, also `.claude/settings.local.json` des Projekts,
/// wie bei Claude Codes eigenem „Don't ask again". Die App erfindet nie eigene Regeln.
///
/// Angeboten wird der Knopf nur, wenn
/// - eine Suggestion vom Typ `addRules` mit `behavior: "allow"` und `destination: "localSettings"` dabei ist,
/// - jede ihrer Regeln für genau dieses Werkzeug gilt, sichtbar und harmlos ist (siehe `isAcceptable`),
/// - der Befehl weder gefährlich noch lang noch gekürzt ist (`requiresHold`; die Karte prüft
///   zusätzlich die gemessene Höhe).
public struct AlwaysAllowOffer: Sendable, Equatable {
    /// Die Suggestion von Claude Code, unverändert (geht so als `updatedPermissions` zurück).
    public var suggestion: JSONValue
    /// Die Regeln wörtlich, z. B. `Bash(git status:*)`.
    public var rules: [String]

    public static let destination = "localSettings"
    /// Wo die Regel landet (Anzeige).
    public static let fileName = ".claude/settings.local.json"
    static let maxRules = 4
    static let maxRuleLength = 200
    /// Nur diese Felder; eine Suggestion mit weiteren Feldern könnte mehr tun, als die Karte zeigt.
    static let suggestionKeys: Set<String> = ["type", "rules", "behavior", "destination"]
    static let ruleKeys: Set<String> = ["toolName", "ruleContent"]
    /// Präfix-Regeln (`…:*`) für diese Befehle erlauben praktisch alles (Shells, Interpreter, Rechte, Umwege).
    static let broadCommands: Set<String> = [
        "sh", "bash", "zsh", "fish", "dash", "ksh", "csh", "tcsh", "python", "python3", "node", "deno", "bun", "ruby",
        "perl", "php", "lua", "osascript", "eval", "exec", "env", "xargs", "sudo", "doas", "su", "nohup", "time",
        "nice", "command", "builtin", "npx", "bunx", "pnpx", "source", ".",
    ]
    /// Als einzelnes Wort mit `:*` zu weit (z. B. `git:*` schließt `git push --force` ein).
    static let broadAlone: Set<String> = ["git", "curl", "wget", "rm", "chmod", "chown", "dd", "ssh", "scp", "rsync", "mv", "cp"]

    /// Erste passende Suggestion für die Karte, sonst `nil` (dann gibt es den Knopf nicht).
    public static func make(suggestions: JSONValue?, card: PermissionCard) -> AlwaysAllowOffer? {
        guard !card.requiresHold, let list = suggestions?.arrayValue else { return nil }
        for suggestion in list.prefix(16) {
            guard let keys = suggestion.objectValue?.keys, Set(keys).isSubset(of: suggestionKeys),
                  suggestion["type"]?.stringValue == "addRules",
                  suggestion["behavior"]?.stringValue == "allow",
                  suggestion["destination"]?.stringValue == destination,
                  let rules = suggestion["rules"]?.arrayValue, (1...maxRules).contains(rules.count) else { continue }
            var texts: [String] = []
            for rule in rules {
                guard let ruleKeys = rule.objectValue?.keys, Set(ruleKeys).isSubset(of: Self.ruleKeys),
                      let tool = rule["toolName"]?.stringValue, tool == card.toolName else { break }
                let content: String?
                switch rule["ruleContent"] {
                case nil, .null?: content = nil
                case .string(let s)?: content = s
                default: content = ""
                }
                guard isAcceptable(toolName: tool, content: content) else { break }
                texts.append(content.map { "\(tool)(\($0))" } ?? tool)
            }
            if texts.count == rules.count { return AlwaysAllowOffer(suggestion: suggestion, rules: texts) }
        }
        return nil
    }

    /// Eine einzelne Regel ist nur dann annehmbar, wenn man sie vollständig und unverfälscht sieht und
    /// sie nichts Gefährliches dauerhaft erlaubt.
    static func isAcceptable(toolName: String, content: String?) -> Bool {
        guard let content else {
            // Ein ganzes Werkzeug ohne Einschränkung nur bei MCP-Werkzeugen (wie Claude Codes eigener Vorschlag);
            // `Bash`, `Write` usw. ganz zu erlauben, bietet die Karte nie an.
            return toolName.hasPrefix("mcp__")
        }
        guard !content.isEmpty, content.count <= maxRuleLength,
              // Steuer-, Richtungs- und unsichtbare Zeichen, Zeilenumbrüche oder lange Leerraum-Folgen:
              // die Regel sähe anders aus, als sie wirkt.
              TextTools.sanitize(content, showRuns: true) == content, !content.contains("\n") else { return false }
        switch toolName {
        case "Bash":
            // `git status:*` erlaubt alles, was so beginnt; geprüft wird der feste Teil.
            var command = content
            let prefix = command.hasSuffix(":*")
            if prefix { command.removeLast(2) }
            guard !command.contains("*"), !command.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
            if prefix {
                let words = DangerDetector.segments(of: command).first ?? []
                guard DangerDetector.segments(of: command).count == 1, let first = words.first.map(DangerDetector.baseName) else { return false }
                if broadCommands.contains(first) || (words.count == 1 && broadAlone.contains(first)) { return false }
            }
            return DangerDetector.assess(command: command) == nil
        case "Write", "Edit", "MultiEdit", "NotebookEdit", "Read":
            return isSafePathRule(content)
        default:
            return true
        }
    }

    /// Pfad-Regeln (`Edit(/src/**)`): nur innerhalb des Projekts (in Claude-Code-Regeln ist `/x` relativ zum
    /// Projekt, `//x` absolut, `~/x` im Home) und nie in `.git`, `.claude`, `.env*` und anderen Konfigurationsordnern.
    static func isSafePathRule(_ rule: String) -> Bool {
        if rule.hasPrefix("//") || rule.hasPrefix("~") || rule.hasPrefix("$") { return false }
        let parts = rule.lowercased().split(separator: "/").map(String.init)
        if parts.contains("..") { return false }
        let protected = [".git", ".claude", ".vscode", ".husky", ".github", ".githooks"]
        return !parts.contains { part in protected.contains(part) || part.hasPrefix(".env") || part.hasPrefix(".git") }
    }
}
