import AppKit
import KarteCore

/// Ein `KuecheCommand` als `representedObject` eines Menüeintrags.
final class KuecheCommandBox: NSObject {
    let command: KuecheCommand
    init(_ command: KuecheCommand) { self.command = command }
}

/// Untermenü „Küche · <Preset>" (Sous Chef): Presets und Rollen umstellen. Was angezeigt wird, bestimmt
/// `KuecheMenu` (KarteCore, getestet); geschrieben wird nur über `kueche/anrichten.py` im App-Bundle.
extension AppController {
    /// `CLAUDE_CONFIG_DIR` bzw. `~/.claude`.
    static func claudeDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
    }

    /// Ordner mit Anrichten, Codex-Aufruf und Vorlagen. scripts/build.sh legt ihn im Bundle ab.
    /// Zum Ausprobieren ohne Bundle: `CLAUDEKARTE_KUECHE=<Repo>/kueche`.
    static func kuecheDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        if let dir = environment["CLAUDEKARTE_KUECHE"], !dir.isEmpty { return URL(fileURLWithPath: dir, isDirectory: true) }
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("kueche", isDirectory: true),
              FileManager.default.fileExists(atPath: dir.appendingPathComponent("anrichten.py").path) else { return nil }
        return dir
    }

    enum BrigadeState {
        case loaded(Brigade, fromTemplate: Bool)
        case unreadable(String)
        case missingTool
    }

    /// Aktive `brigade.json`; gibt es sie noch nicht, die Vorlage aus dem Bundle (das erste Anrichten legt sie an).
    func loadBrigade() -> BrigadeState {
        guard let tool = Self.kuecheDirectory() else { return .missingTool }
        let file = Brigade.fileURL(claudeDirectory: Self.claudeDirectory())
        if let data = try? Data(contentsOf: file) {
            return Brigade.parse(data).map { .loaded($0, fromTemplate: false) } ?? .unreadable(file.path)
        }
        guard FileManager.default.fileExists(atPath: file.path) == false,
              let data = try? Data(contentsOf: tool.appendingPathComponent("brigade.json")),
              let brigade = Brigade.parse(data) else { return .unreadable(file.path) }
        return .loaded(brigade, fromTemplate: true)
    }

    func kuecheMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.autoenablesItems = false
        func info(_ text: String, indent: Int = 0) {
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.indentationLevel = indent
            sub.addItem(item)
        }
        let item = NSMenuItem(title: "Küche", action: nil, keyEquivalent: "")
        item.submenu = sub

        let brigade: Brigade
        switch loadBrigade() {
        case .missingTool:
            info("Anrichten fehlt im App-Bundle (mit scripts/build.sh bauen)")
            return item
        case .unreadable(let path):
            item.title = "Küche · ?"
            info("Nicht lesbar: \(path)")
            info("Mit /brigade oder anrichten.py zeigen prüfen")
            return item
        case .loaded(let b, _):
            brigade = b
        }
        let model = KuecheMenu.make(brigade: brigade, busy: kuecheBusy, configuredCodexModel: Self.configuredCodexModel(),
                                  availableCodexModels: Self.cachedCodexModels())
        item.title = model.title

        sub.addItem(.sectionHeader(title: "Presets"))
        for choice in model.presets { sub.addItem(choiceItem(choice)) }
        let save = NSMenuItem(title: "Als Preset speichern …", action: #selector(kuecheSaveAction), keyEquivalent: "")
        save.target = self
        save.isEnabled = !model.isBusy
        sub.addItem(save)
        if !model.customPresets.isEmpty {
            let manage = NSMenu()
            manage.autoenablesItems = false
            for name in model.customPresets {
                let one = NSMenu()
                one.autoenablesItems = false
                let rename = NSMenuItem(title: "Umbenennen …", action: #selector(kuecheRenameAction(_:)), keyEquivalent: "")
                let delete = NSMenuItem(title: "Löschen …", action: #selector(kuecheDeleteAction(_:)), keyEquivalent: "")
                for entry in [rename, delete] {
                    entry.target = self
                    entry.representedObject = name
                    entry.isEnabled = !model.isBusy
                    one.addItem(entry)
                }
                let row = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                row.submenu = one
                manage.addItem(row)
            }
            let manageItem = NSMenuItem(title: "Presets verwalten …", action: nil, keyEquivalent: "")
            manageItem.submenu = manage
            sub.addItem(manageItem)
        }

        sub.addItem(.separator())
        sub.addItem(.sectionHeader(title: "Brigade"))
        for role in model.roles {
            let menu = NSMenu()
            menu.autoenablesItems = false
            let head = NSMenuItem(title: role.role.purpose, action: nil, keyEquivalent: "")
            head.isEnabled = false
            menu.addItem(head)
            menu.addItem(.sectionHeader(title: "Modell"))
            for choice in role.models { menu.addItem(choiceItem(choice)) }
            if role.role == .codex {
                let input = NSMenuItem(title: "Modell-ID eingeben …", action: #selector(kuecheCodexModelAction), keyEquivalent: "")
                input.target = self
                input.isEnabled = role.canEnterModel
                menu.addItem(input)
            }
            menu.addItem(.sectionHeader(title: "Aufwand"))
            if let note = role.effortNote {
                let line = NSMenuItem(title: note, action: nil, keyEquivalent: "")
                line.isEnabled = false
                menu.addItem(line)
            }
            for choice in role.efforts { menu.addItem(choiceItem(choice)) }
            let row = NSMenuItem(title: role.title, action: nil, keyEquivalent: "")
            row.submenu = menu
            sub.addItem(row)
        }

        sub.addItem(.separator())
        for warning in model.warnings {
            let line = NSMenuItem(title: warning, action: nil, keyEquivalent: "")
            line.attributedTitle = NSAttributedString(string: warning, attributes: [
                .foregroundColor: NSColor.systemOrange, .font: NSFont.menuFont(ofSize: 0)])
            sub.addItem(line)
        }
        info(weekShares.map { StatsText.weekLine($0) } ?? (tokenScanAt == nil ? "Diese Woche: wird im Hintergrund gelesen …" : StatsText.weekLine([])))
        if let run = MenuModel.CodexRun.latest(claudeDirectory: Self.claudeDirectory()) {
            let log = NSMenuItem(title: run.title, action: #selector(kuecheOpenCodexLog(_:)), keyEquivalent: "")
            log.target = self
            log.representedObject = run.logURL
            sub.addItem(log)
        } else {
            info("Letzter Codex-Lauf: noch keiner")
        }
        info(KuecheMenu.note)
        return item
    }

    private static func codexHome() -> URL {
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
    }

    private static func cachedCodexModels() -> [String] {
        guard let data = try? Data(contentsOf: codexHome().appendingPathComponent("models_cache.json")) else { return [] }
        return Brigade.codexModels(inCache: data)
    }

    private static func configuredCodexModel() -> String? {
        let home: URL
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], !path.isEmpty {
            home = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
        }
        guard let config = try? String(contentsOf: home.appendingPathComponent("config.toml"), encoding: .utf8) else { return nil }
        return Brigade.configuredCodexModel(in: config)
    }

    @objc func kuecheCodexModelAction() {
        guard !kuecheBusy, case .loaded(let brigade, _) = loadBrigade(),
              let current = brigade.roles[.codex]?.model else { return }
        guard let model = askName(title: "Codex-Modell ändern", info: "Gib die Modell-ID aus deiner Codex-Konfiguration ein.",
                                  initial: current, button: "Übernehmen", placeholder: Brigade.codexDefault.model,
                                  check: { raw in
            Brigade.isCodexModelID(raw.trimmingCharacters(in: .whitespacesAndNewlines)) ? nil : "Die Modell-ID ist ungültig."
        }), model != current else { return }
        runKueche(.role(.codex, model: model, effort: nil))
    }

    @objc func kuecheOpenCodexLog(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    private func choiceItem(_ choice: KuecheMenu.Choice) -> NSMenuItem {
        let item = NSMenuItem(title: choice.title, action: choice.command == nil ? nil : #selector(kuecheAction(_:)), keyEquivalent: "")
        item.target = self
        item.state = choice.isOn ? .on : .off
        // Der aktuelle Wert bleibt gut lesbar (Haken), auch wenn er nichts auslöst.
        item.isEnabled = choice.isEnabled && (choice.command != nil || choice.isOn)
        item.representedObject = choice.command.map(KuecheCommandBox.init)
        return item
    }

    @objc func kuecheAction(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? KuecheCommandBox else { return }
        runKueche(box.command)
    }

    @objc func kuecheSaveAction() {
        guard case .loaded(let brigade, _) = loadBrigade() else { return }
        guard let name = askName(title: "Als Preset speichern", info: "Die aktuelle Besetzung bekommt einen Namen.",
                                 initial: "", button: "Speichern", check: { brigade.nameProblem($0) }) else { return }
        if let existing = brigade.customPreset(named: name) {
            let alert = NSAlert()
            alert.messageText = "Preset „\(existing)“ überschreiben?"
            alert.informativeText = "Es bekommt die aktuelle Besetzung. brigade.json wird vorher gesichert."
            alert.addButton(withTitle: "Überschreiben")
            alert.addButton(withTitle: "Abbrechen")
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        runKueche(.save(name))
    }

    @objc func kuecheRenameAction(_ sender: NSMenuItem) {
        guard let old = sender.representedObject as? String, case .loaded(let brigade, _) = loadBrigade() else { return }
        guard let name = askName(title: "Preset umbenennen", info: "Neuer Name für „\(old)“.", initial: old, button: "Umbenennen",
                                 check: { brigade.nameProblem($0, renaming: old) }) else { return }
        guard name != old else { return }
        runKueche(.rename(old, to: name))
    }

    @objc func kuecheDeleteAction(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        let alert = NSAlert()
        alert.messageText = "Preset „\(name)“ löschen?"
        alert.informativeText = "Die aktuelle Besetzung bleibt, wie sie ist. brigade.json wird vorher gesichert."
        alert.alertStyle = .warning
        let delete = alert.addButton(withTitle: "Löschen")
        delete.hasDestructiveAction = true
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        runKueche(.delete(name))
    }

    /// Eingabe eines Namens; bei einem Problem wird erneut gefragt (mit Hinweis). Abbrechen ergibt `nil`.
    private func askName(title: String, info: String, initial: String, button: String, placeholder: String = "z. B. Prüfung mit Opus",
                         check: (String) -> String?) -> String? {
        var text = initial
        var problem: String?
        while true {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = problem ?? info
            alert.addButton(withTitle: button)
            alert.addButton(withTitle: "Abbrechen")
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            field.stringValue = text
            field.placeholderString = placeholder
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            text = field.stringValue
            problem = check(text)
            if problem == nil { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    /// Ruft `anrichten.py` im Hintergrund auf; währenddessen ist das Küche-Menü gesperrt. Fehler zeigt ein Hinweisfenster.
    func runKueche(_ command: KuecheCommand) {
        guard !kuecheBusy, let tool = Self.kuecheDirectory() else { return }
        kuecheBusy = true
        let script = tool.appendingPathComponent("anrichten.py")
        let arguments = command.arguments(claudeDirectory: Self.claudeDirectory().path)
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Self.runPython(script: script, arguments: arguments)
            await MainActor.run {
                guard let self else { return }
                self.kuecheBusy = false
                if result.status != 0 { self.showKuecheError(result.output) }
            }
        }
    }

    nonisolated static func runPython(script: URL, arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        // -I: nur die Standardbibliothek, nichts aus dem Arbeitsordner oder ~/.local.
        process.arguments = ["-I", script.path] + arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (-1, "python3 konnte nicht gestartet werden: \(error.localizedDescription)")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private func showKuecheError(_ output: String) {
        let lines = output.split(separator: "\n", omittingEmptySubsequences: true)
        let important = lines.filter { $0.hasPrefix("Fehler") || $0.hasPrefix("Abbruch") }
        let text = (important.isEmpty ? Array(lines.suffix(6)) : important).joined(separator: "\n")
        let alert = NSAlert()
        alert.messageText = "Anrichten ist abgebrochen"
        alert.informativeText = TextTools.display(TextTools.sanitize(text, showRuns: true), maxChars: 600, maxLines: 8)
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }
}
