import Foundation

/// Was eine Sitzung gerade tut, als kurzer Text (v3, F): „liest CLAUDE.md", „führt `swift test` aus".
/// Quelle ist `tool_input` aus `PreToolUse`. Gekürzt und gesäubert (`MenuModel.text`).
public enum ToolActivity {
    static let targetChars = 40

    public static func describe(toolName: String, toolInput: JSONValue?) -> String {
        func s(_ key: String) -> String? {
            guard let v = toolInput?[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
            return v
        }
        func file(_ key: String) -> String? { s(key).map { URL(fileURLWithPath: $0).lastPathComponent } }
        func short(_ text: String) -> String {
            let first = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? text
            return MenuModel.text(first, targetChars)
        }
        let text: String
        switch toolName {
        case "Read": text = file("file_path").map { "liest \(short($0))" } ?? "liest eine Datei"
        case "Write": text = file("file_path").map { "schreibt \(short($0))" } ?? "schreibt eine Datei"
        case "Edit", "MultiEdit": text = file("file_path").map { "ändert \(short($0))" } ?? "ändert eine Datei"
        case "NotebookEdit": text = file("notebook_path").map { "ändert \(short($0))" } ?? "ändert ein Notebook"
        case "Bash": text = s("command").map { "führt `\(short($0))` aus" } ?? "führt einen Befehl aus"
        case "Grep": text = s("pattern").map { "sucht „\(short($0))“" } ?? "sucht im Projekt"
        case "Glob": text = s("pattern").map { "sucht Dateien \(short($0))" } ?? "sucht Dateien"
        case "WebSearch": text = "sucht im Web"
        case "WebFetch":
            let host = s("url").flatMap { URL(string: $0)?.host }
            text = host.map { "ruft \(short($0)) ab" } ?? "ruft eine Webseite ab"
        case "Task", "Agent": text = s("subagent_type").map { "startet \(short($0))" } ?? "startet einen Subagent"
        case "TodoWrite", "TaskCreate", "TaskUpdate": text = "plant Aufgaben"
        case "AskUserQuestion": text = "fragt dich"
        case "ExitPlanMode": text = "legt einen Plan vor"
        default:
            if toolName.hasPrefix("mcp__") {
                let parts = toolName.split(separator: "_", omittingEmptySubsequences: true)
                text = "benutzt \(short(parts.last.map(String.init) ?? toolName))"
            } else {
                text = "benutzt \(short(toolName))"
            }
        }
        return MenuModel.text(text, targetChars + 20)
    }
}

/// Git-Branch eines Projekts, ohne `git` aufzurufen: `.git/HEAD` bzw. bei Worktrees die `gitdir`-Datei.
public enum GitBranch {
    /// So weit wird von `cwd` aus nach oben nach `.git` gesucht.
    static let maxLevels = 12
    static let maxFileBytes = 4096

    public static func current(cwd: String) -> String? {
        var dir = URL(fileURLWithPath: cwd, isDirectory: true).standardizedFileURL
        for _ in 0..<maxLevels {
            let dotGit = dir.appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDir) {
                if isDir.boolValue { return branch(head: readSmall(dotGit.appendingPathComponent("HEAD").path)) }
                // Worktree oder Submodul: „gitdir: <Pfad>" (relativ zum Ordner der Datei).
                guard let text = readSmall(dotGit.path), let line = text.split(separator: "\n").first,
                      line.hasPrefix("gitdir:") else { return nil }
                let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                let gitDir = URL(fileURLWithPath: path, relativeTo: dir).standardizedFileURL
                return branch(head: readSmall(gitDir.appendingPathComponent("HEAD").path))
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { return nil }
            dir = parent
        }
        return nil
    }

    /// `ref: refs/heads/main` → `main`; losgelöster HEAD → die ersten 7 Zeichen des Commits.
    public static func branch(head: String?) -> String? {
        guard let head = head?.trimmingCharacters(in: .whitespacesAndNewlines), !head.isEmpty else { return nil }
        if head.hasPrefix("ref:") {
            let ref = head.dropFirst(4).trimmingCharacters(in: .whitespaces)
            let name = ref.hasPrefix("refs/heads/") ? String(ref.dropFirst("refs/heads/".count)) : ref
            return name.isEmpty ? nil : MenuModel.text(name, 40)
        }
        guard head.count >= 7, head.allSatisfy({ $0.isHexDigit }) else { return nil }
        return String(head.prefix(7))
    }

    /// Kleine, normale Datei lesen (keine FIFO, kein Gerät; höchstens 4 KiB).
    static func readSmall(_ path: String) -> String? {
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= maxFileBytes else { return nil }
        var buffer = [UInt8](repeating: 0, count: maxFileBytes)
        let n = read(fd, &buffer, buffer.count)
        guard n >= 0 else { return nil }
        return String(decoding: buffer[0..<n], as: UTF8.self)
    }
}

/// Aufgabenliste einer Sitzung (v3, F): aus `TodoWrite`, `TaskCreate`/`TaskUpdate` (`PostToolUse`) und den
/// Hooks `TaskCreated`/`TaskCompleted`. Gespeichert werden nur Titel und Status, solange die Sitzung läuft.
public struct TaskProgress: Sendable, Equatable {
    public enum Status: String, Sendable, Equatable {
        case pending, inProgress = "in_progress", completed
    }

    public struct Item: Sendable, Equatable {
        public var id: String
        public var title: String
        public var status: Status
    }

    static let maxItems = 100

    public private(set) var items: [Item] = []

    public init() {}

    public var total: Int { items.count }
    public var done: Int { items.filter { $0.status == .completed }.count }
    public var isEmpty: Bool { items.isEmpty }

    /// Die Aufgabe, an der gerade gearbeitet wird (sonst die nächste offene).
    public var current: String? {
        (items.first { $0.status == .inProgress } ?? items.first { $0.status == .pending })?.title
    }

    /// „3 von 7".
    public var countText: String? { isEmpty ? nil : "\(done) von \(total)" }

    /// Kleiner Balken aus 10 Teilen, z. B. „▰▰▰▱▱▱▱▱▱▱".
    public var bar: String? {
        guard total > 0 else { return nil }
        let filled = Int((Double(done) / Double(total) * 10).rounded())
        return String(repeating: "▰", count: filled) + String(repeating: "▱", count: 10 - filled)
    }

    static func status(_ text: String?) -> Status? {
        switch text {
        case "pending": .pending
        case "in_progress": .inProgress
        case "completed": .completed
        default: nil
        }
    }

    static func title(_ text: String) -> String { MenuModel.text(text, 80) }

    /// `TodoWrite`: die ganze Liste wird ersetzt.
    public mutating func applyTodoWrite(_ input: JSONValue?) {
        guard let todos = input?["todos"]?.arrayValue else { return }
        items = todos.prefix(Self.maxItems).enumerated().compactMap { n, todo in
            guard let content = todo["content"]?.stringValue ?? todo["activeForm"]?.stringValue, !content.isEmpty else { return nil }
            return Item(id: todo["id"]?.stringValue ?? "todo-\(n)", title: Self.title(content),
                        status: Self.status(todo["status"]?.stringValue) ?? .pending)
        }
    }

    /// `TaskCreate`: neue Aufgabe; die Kennung steht in der Antwort des Werkzeugs (sonst fortlaufend).
    public mutating func applyTaskCreate(input: JSONValue?, response: JSONValue?) {
        guard let subject = input?["subject"]?.stringValue ?? input?["title"]?.stringValue, !subject.isEmpty else { return }
        let id = Self.taskID(response?["task"]?["id"]) ?? Self.taskID(response?["id"]) ?? Self.taskID(response?["taskId"])
            ?? "#\(items.count + 1)"
        upsert(id: id, title: subject, status: Self.status(input?["status"]?.stringValue) ?? .pending)
    }

    /// `TaskUpdate`: Status bzw. Titel einer Aufgabe ändern; `deleted` entfernt sie.
    public mutating func applyTaskUpdate(_ input: JSONValue?) {
        guard let id = Self.taskID(input?["taskId"]) ?? Self.taskID(input?["task_id"]) ?? Self.taskID(input?["id"]) else { return }
        if input?["status"]?.stringValue == "deleted" {
            items.removeAll { $0.id == id }
            return
        }
        guard let i = items.firstIndex(where: { $0.id == id }) else {
            if let subject = input?["subject"]?.stringValue, !subject.isEmpty {
                upsert(id: id, title: subject, status: Self.status(input?["status"]?.stringValue) ?? .pending)
            }
            return
        }
        if let status = Self.status(input?["status"]?.stringValue) { items[i].status = status }
        if let subject = input?["subject"]?.stringValue, !subject.isEmpty { items[i].title = Self.title(subject) }
    }

    /// Hooks `TaskCreated` / `TaskCompleted`.
    public mutating func applyHook(created: Bool, id: String?, subject: String?) {
        guard let id, !id.isEmpty else { return }
        if let i = items.firstIndex(where: { $0.id == id }) {
            if !created { items[i].status = .completed }
            return
        }
        upsert(id: id, title: subject ?? "Aufgabe \(id)", status: created ? .pending : .completed)
    }

    private mutating func upsert(id: String, title: String, status: Status) {
        if let i = items.firstIndex(where: { $0.id == id }) {
            items[i].title = Self.title(title)
            items[i].status = status
        } else if items.count < Self.maxItems {
            items.append(Item(id: id, title: Self.title(title), status: status))
        }
    }

    /// Kennungen kommen als Text oder Zahl.
    static func taskID(_ value: JSONValue?) -> String? {
        switch value {
        case .string(let s)?: s.isEmpty || s.count > 64 ? nil : s
        case .number(let n)?: n.rounded() == n && abs(n) < 1e9 ? String(Int(n)) : nil
        default: nil
        }
    }
}
