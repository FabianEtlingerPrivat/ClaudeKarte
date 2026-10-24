import AppKit
import Darwin
import KarteCore

/// „Zurückspringen" (v3, E): holt das Fenster einer Sitzung nach vorn. Die Entscheidung trifft
/// `JumpPlanner` (rein, getestet); hier liegen nur Prozessliste, AppleScript und `open`.
enum WindowJumper {
    enum Outcome: Equatable {
        case done
        /// Recht „Automation → Terminal" fehlt (AppleScript-Fehler -1743).
        case needsAutomation
        case notFound
    }

    /// Systemeinstellungen → Datenschutz & Sicherheit → Automation.
    static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!

    /// Alle Prozesse (`ps`), für `claude`-Prozesse mit Arbeitsverzeichnis (`proc_pidinfo`). Läuft nicht auf dem Main Actor.
    static func snapshot() async -> [ProcessEntry] {
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-axo", "pid=,ppid=,tty=,comm="]
        let pipe = Pipe()
        ps.standardOutput = pipe
        ps.standardError = FileHandle.nullDevice
        do {
            try ps.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        return JumpPlanner.parsePS(String(decoding: data, as: UTF8.self)).map { entry in
            var entry = entry
            if entry.name == "claude" { entry.cwd = workingDirectory(of: entry.pid) }
            return entry
        }
    }

    /// Arbeitsverzeichnis eines eigenen Prozesses (fremde liefern `nil`).
    static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    @MainActor
    static func perform(_ target: JumpTarget) -> Outcome {
        switch target {
        case .terminalTab(let tty):
            guard let source = JumpPlanner.terminalScript(tty: tty) else { return bringApp(JumpTarget.terminalBundleID) }
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let code = error?[NSAppleScript.errorNumber] as? Int, code == -1743 { return .needsAutomation }
            if result?.stringValue == "ok" { return .done }
            // Tab nicht gefunden (oder anderer Fehler): wenigstens Terminal nach vorn.
            return bringApp(JumpTarget.terminalBundleID)
        case .vscode(let folder):
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: JumpTarget.vscodeBundleID) else { return .notFound }
            // Wie `open -a "Visual Studio Code" <Ordner>`: ist der Ordner offen, kommt sein Fenster nach vorn.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.open([URL(fileURLWithPath: folder, isDirectory: true)], withApplicationAt: app,
                                    configuration: configuration, completionHandler: nil)
            return .done
        case .app(let bundleID):
            return bringApp(bundleID)
        case .none:
            return .notFound
        }
    }

    @MainActor
    private static func bringApp(_ bundleID: String) -> Outcome {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return .notFound }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: app, configuration: configuration, completionHandler: nil)
        return .done
    }
}
