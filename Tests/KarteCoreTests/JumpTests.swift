import Foundation
import Testing
@testable import KarteCore

/// Ausschnitt aus `ps -axo pid=,ppid=,tty=,comm=` auf einem Mac (Pfade mit Leerzeichen).
let psSample = """
    1     0 ??       /sbin/launchd
  500     1 ??       /System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal
  510   500 ttys003  login
  511   510 ttys003  -zsh
  512   511 ttys003  /Users/x/.local/bin/claude
  520   500 ttys004  login
  521   520 ttys004  -zsh
  522   521 ttys004  claude
  600     1 ??       /Applications/Visual Studio Code.app/Contents/MacOS/Electron
  610   600 ??       /Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper (Plugin).app/Contents/MacOS/Code Helper (Plugin)
  611   610 ??       /Users/x/.vscode/extensions/anthropic.claude-code-2.1.0/resources/native-binary/claude
  700     1 ??       /opt/homebrew/bin/tmux
  701   700 ttys009  -zsh
  702   701 ttys009  claude
"""

func sampleProcesses(cwds: [Int32: String] = [512: "/p/karte", 522: "/p/web", 611: "/p/notizen", 702: "/p/tmux"]) -> [ProcessEntry] {
    JumpPlanner.parsePS(psSample).map { p in
        var p = p
        p.cwd = cwds[p.pid]
        return p
    }
}

/// v3 (E): Zurückspringen in Terminal.app und VS Code.
@Suite("Zurückspringen")
struct JumpTests {
    @Test func parsesPSWithSpacesInPaths() throws {
        let list = JumpPlanner.parsePS(psSample)
        #expect(list.count == 14)
        let helper = try #require(list.first { $0.pid == 610 })
        #expect(helper.ppid == 600 && helper.tty == nil)
        #expect(helper.name == "Code Helper (Plugin)")
        #expect(list.first { $0.pid == 512 }?.name == "claude")
        #expect(list.first { $0.pid == 512 }?.tty == "ttys003")
        #expect(JumpPlanner.parsePS("kaputt\n  12 x ?? y\n\n") == [])
    }

    @Test func terminalSessionJumpsToItsTab() {
        #expect(JumpPlanner.target(cwd: "/p/karte", processes: sampleProcesses()) == .terminalTab(tty: "/dev/ttys003"))
        #expect(JumpPlanner.target(cwd: "/p/web/", processes: sampleProcesses()) == .terminalTab(tty: "/dev/ttys004"),
                "Schrägstrich am Ende egal")
        #expect(JumpTarget.terminalTab(tty: "/dev/ttys003").bundleID == "com.apple.Terminal")
    }

    @Test func vscodeSessionOpensItsFolder() {
        let t = JumpPlanner.target(cwd: "/p/notizen", processes: sampleProcesses())
        #expect(t == .vscode(folder: "/p/notizen"))
        #expect(t.bundleID == "com.microsoft.VSCode")
    }

    @Test func unknownHostOrNoMatch() {
        #expect(JumpPlanner.target(cwd: "/p/tmux", processes: sampleProcesses()) == .none, "tmux: kein bekanntes Fenster")
        #expect(JumpPlanner.target(cwd: "/p/anders", processes: sampleProcesses()) == .none)
        #expect(JumpPlanner.target(cwd: nil, processes: sampleProcesses()) == .none)
        #expect(JumpTarget.none.bundleID == nil)
    }

    @Test func severalMatchesOnlyBringTheApp() {
        let both = sampleProcesses(cwds: [512: "/p/karte", 522: "/p/karte"])
        #expect(JumpPlanner.target(cwd: "/p/karte", processes: both) == .app(bundleID: "com.apple.Terminal"))
        let mixed = sampleProcesses(cwds: [512: "/p/karte", 611: "/p/karte"])
        #expect(JumpPlanner.target(cwd: "/p/karte", processes: mixed) == .none, "Terminal und VS Code: unklar")
    }

    @Test func terminalWithoutUsableTTYBringsOnlyTheApp() {
        var list = sampleProcesses()
        if let i = list.firstIndex(where: { $0.pid == 512 }) { list[i].tty = nil }
        #expect(JumpPlanner.target(cwd: "/p/karte", processes: list) == .app(bundleID: "com.apple.Terminal"))
    }

    @Test func parentLoopsDoNotHang() {
        let loop = [ProcessEntry(pid: 10, ppid: 11, tty: "ttys001", command: "claude", cwd: "/p"),
                    ProcessEntry(pid: 11, ppid: 10, tty: nil, command: "zsh")]
        #expect(JumpPlanner.target(cwd: "/p", processes: loop) == .none)
    }

    @Test func ttyIsStrictlyChecked() {
        #expect(JumpPlanner.devicePath("ttys003") == "/dev/ttys003")
        #expect(JumpPlanner.devicePath("/dev/ttys12") == "/dev/ttys12")
        for bad in ["console", "ttys", "ttys003\" then do shell script \"x", "../ttys1", "ttys12345"] {
            #expect(JumpPlanner.devicePath(bad) == nil, "\(bad)")
        }
    }

    @Test func appleScriptOnlyWithCleanTTY() throws {
        let script = try #require(JumpPlanner.terminalScript(tty: "/dev/ttys003"))
        #expect(script.contains(#"if tty of t is "/dev/ttys003" then"#))
        #expect(script.contains("set selected of t to true"))
        #expect(JumpPlanner.terminalScript(tty: "/dev/ttys003\" & (do shell script \"id\") & \"") == nil)
        #expect(JumpPlanner.terminalScript(tty: "ttys003") == nil, "nur der volle Pfad")
    }
}
