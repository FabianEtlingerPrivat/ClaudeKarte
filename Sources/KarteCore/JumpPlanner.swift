import Foundation

/// Ein Prozess aus `ps` (für „Zurückspringen", v3 E). `cwd` liest die App nur für `claude`-Prozesse.
public struct ProcessEntry: Sendable, Equatable {
    public var pid: Int32
    public var ppid: Int32
    /// TTY wie bei `ps`, z. B. `ttys003`; `nil` ohne Terminal (`??`).
    public var tty: String?
    /// Pfad bzw. Name des Programms (`ps -o comm`), darf Leerzeichen enthalten.
    public var command: String
    public var cwd: String?

    public init(pid: Int32, ppid: Int32, tty: String?, command: String, cwd: String? = nil) {
        self.pid = pid
        self.ppid = ppid
        self.tty = tty
        self.command = command
        self.cwd = cwd
    }

    /// Letzter Teil des Pfads, z. B. `claude` oder `Terminal`.
    public var name: String { command.split(separator: "/").last.map(String.init) ?? command }
}

/// Wohin ein Klick auf das Projekt springt.
public enum JumpTarget: Sendable, Equatable {
    /// Terminal.app: den Tab mit diesem TTY auswählen und sein Fenster nach vorn holen.
    case terminalTab(tty: String)
    /// VS Code: das Fenster mit diesem Ordner nach vorn holen (`open -a "Visual Studio Code" <Ordner>`).
    case vscode(folder: String)
    /// Mehrere oder unklare Treffer: nur die passende App nach vorn.
    case app(bundleID: String)
    /// Kein `claude`-Prozess mit diesem Ordner gefunden.
    case none

    public static let terminalBundleID = "com.apple.Terminal"
    public static let vscodeBundleID = "com.microsoft.VSCode"

    /// Die App, in der die Sitzung läuft (auch für „Fenster der Sitzung ist schon vorn").
    public var bundleID: String? {
        switch self {
        case .terminalTab: Self.terminalBundleID
        case .vscode: Self.vscodeBundleID
        case .app(let id): id
        case .none: nil
        }
    }
}

/// Sitzung → Prozess → Fenster. Rein: bekommt die Prozessliste, liefert das Ziel.
///
/// Der Hook liefert `cwd`; gesucht wird der `claude`-Prozess mit genau diesem Arbeitsverzeichnis.
/// Sein Elternbaum zeigt, wo er läuft: unter `Terminal` (Terminal.app) zählt sein TTY, unter
/// VS Code (Code Helper bzw. `Visual Studio Code.app`) der Ordner. Mehrere Treffer in derselben
/// App oder ein unbrauchbares TTY: nur die App nach vorn.
public enum JumpPlanner {
    public enum Host: Sendable, Equatable {
        case terminal, vscode, other
    }

    /// Tiefe des Elternbaums, die höchstens durchsucht wird.
    static let maxDepth = 40

    public static func target(cwd: String?, processes: [ProcessEntry]) -> JumpTarget {
        guard let cwd, !cwd.isEmpty else { return .none }
        let wanted = normalize(cwd)
        let byPID = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let matches = processes.filter { $0.name == "claude" && $0.cwd.map(normalize) == wanted }
        guard !matches.isEmpty else { return .none }
        let hosts = matches.map { host(of: $0, byPID: byPID) }
        if matches.count == 1 {
            switch hosts[0] {
            case .terminal:
                guard let tty = matches[0].tty.flatMap(devicePath) else { return .app(bundleID: JumpTarget.terminalBundleID) }
                return .terminalTab(tty: tty)
            case .vscode:
                return .vscode(folder: cwd)
            case .other:
                return .none
            }
        }
        // Mehrere Sitzungen im selben Ordner: nur die App, wenn alle in derselben laufen.
        if hosts.allSatisfy({ $0 == .terminal }) { return .app(bundleID: JumpTarget.terminalBundleID) }
        if hosts.allSatisfy({ $0 == .vscode }) { return .app(bundleID: JumpTarget.vscodeBundleID) }
        return .none
    }

    /// In welcher App ein Prozess läuft (über seine Eltern).
    public static func host(of process: ProcessEntry, byPID: [Int32: ProcessEntry]) -> Host {
        var current = process
        var seen: Set<Int32> = [process.pid]
        for _ in 0..<maxDepth {
            guard current.ppid > 1, let parent = byPID[current.ppid], !seen.contains(parent.pid) else { return .other }
            seen.insert(parent.pid)
            if parent.name == "Terminal" || parent.command.contains("/Terminal.app/") { return .terminal }
            if parent.command.contains("/Visual Studio Code.app/") || parent.name.hasPrefix("Code Helper") { return .vscode }
            current = parent
        }
        return .other
    }

    /// `ttys003` → `/dev/ttys003`. Nur dieses Muster, denn das TTY landet in einem AppleScript.
    public static func devicePath(_ tty: String) -> String? {
        let name = tty.hasPrefix("/dev/") ? String(tty.dropFirst(5)) : tty
        guard name.wholeMatch(of: /ttys\d{1,4}/) != nil else { return nil }
        return "/dev/" + name
    }

    /// Liest `ps -axo pid=,ppid=,tty=,comm=` (der Befehl darf Leerzeichen enthalten).
    public static func parsePS(_ text: String) -> [ProcessEntry] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let ppid = Int32(parts[1]) else { return nil }
            let tty = String(parts[2])
            return ProcessEntry(pid: pid, ppid: ppid, tty: tty == "??" || tty == "-" ? nil : tty,
                                command: String(parts[3]).trimmingCharacters(in: .whitespaces))
        }
    }

    static func normalize(_ path: String) -> String {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return standardized.count > 1 && standardized.hasSuffix("/") ? String(standardized.dropLast()) : standardized
    }

    /// AppleScript für Terminal.app: Tab mit `tty` auswählen, Fenster nach vorn, Terminal aktivieren.
    /// `nil` bei einem TTY, das nicht genau `/dev/ttysNNN` ist (nichts Fremdes im Skript).
    public static func terminalScript(tty: String) -> String? {
        guard let path = devicePath(tty), path == tty else { return nil }
        return """
        tell application "Terminal"
            repeat with w in windows
                repeat with t in tabs of w
                    if tty of t is "\(path)" then
                        set selected of t to true
                        set index of w to 1
                        activate
                        return "ok"
                    end if
                end repeat
            end repeat
        end tell
        return "nicht gefunden"
        """
    }
}
