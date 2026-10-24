import Foundation
import Testing
@testable import KarteCore

/// v3 (F): Werkzeug-Ziel, Branch und Aufgabenliste.
@Suite("Werkzeug, Branch, Aufgaben")
struct SessionDetailsTests {
    func describe(_ tool: String, _ json: String) -> String {
        ToolActivity.describe(toolName: tool, toolInput: try? JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
    }

    @Test func describesWhatTheToolDoes() {
        #expect(describe("Read", #"{"file_path":"/p/karte/CLAUDE.md"}"#) == "liest CLAUDE.md")
        #expect(describe("Write", #"{"file_path":"/p/x/README.md","content":"x"}"#) == "schreibt README.md")
        #expect(describe("Edit", #"{"file_path":"/p/x/a.swift"}"#) == "ändert a.swift")
        #expect(describe("Bash", #"{"command":"swift test\nswift build"}"#) == "führt `swift test` aus", "nur die erste Zeile")
        #expect(describe("WebSearch", #"{"query":"swift testing"}"#) == "sucht im Web")
        #expect(describe("WebFetch", #"{"url":"https://code.claude.com/docs/en/hooks"}"#) == "ruft code.claude.com ab")
        #expect(describe("Grep", #"{"pattern":"FocusPolicy"}"#) == "sucht „FocusPolicy“")
        #expect(describe("Task", #"{"subagent_type":"Explore"}"#) == "startet Explore")
        #expect(describe("TodoWrite", "{}") == "plant Aufgaben")
        #expect(describe("mcp__notizen__lesen", "{}") == "benutzt lesen")
        #expect(describe("Read", "{}") == "liest eine Datei")
    }

    @Test func activityIsShortAndClean() {
        let long = describe("Bash", #"{"command":"echo \#(String(repeating: "x", count: 300))"}"#)
        #expect(long.count <= 62 && long.contains("…"))
        let evil = describe("Read", #"{"file_path":"/p/a‮b.txt"}"#)
        #expect(!evil.unicodeScalars.contains { $0.value == 0x202E })
    }

    @Test func branchFromHead() {
        #expect(GitBranch.branch(head: "ref: refs/heads/main\n") == "main")
        #expect(GitBranch.branch(head: "ref: refs/heads/feature/v3") == "feature/v3")
        #expect(GitBranch.branch(head: "4caefd5a1b2c3d4e5f60718293a4b5c6d7e8f901") == "4caefd5", "losgelöster HEAD")
        #expect(GitBranch.branch(head: "") == nil)
        #expect(GitBranch.branch(head: "kaputt") == nil)
        #expect(GitBranch.branch(head: "ref: refs/heads/a\u{202E}b")?.unicodeScalars.contains { $0.value == 0x202E } == false)
    }

    @Test func branchFromRepoAndWorktree() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = dir.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("Sources/sub"), withIntermediateDirectories: true)
        try "ref: refs/heads/v3\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        #expect(GitBranch.current(cwd: repo.path) == "v3")
        #expect(GitBranch.current(cwd: repo.appendingPathComponent("Sources/sub").path) == "v3", "auch aus Unterordnern")
        // Worktree: .git ist eine Datei mit „gitdir: …" (relativ).
        let wt = dir.appendingPathComponent("wt")
        let gitDir = repo.appendingPathComponent(".git/worktrees/wt")
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: wt, withIntermediateDirectories: true)
        try "ref: refs/heads/hawara\n".write(to: gitDir.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        try "gitdir: ../repo/.git/worktrees/wt\n".write(to: wt.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        #expect(GitBranch.current(cwd: wt.path) == "hawara")
        // .git-Datei ohne gitdir: nichts.
        let odd = dir.appendingPathComponent("odd")
        try FileManager.default.createDirectory(at: odd, withIntermediateDirectories: true)
        try "irgendwas".write(to: odd.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        #expect(GitBranch.current(cwd: odd.path) == nil)
    }

    @Test func todoWriteReplacesList() {
        var t = TaskProgress()
        #expect(t.countText == nil && t.bar == nil && t.current == nil)
        t.applyTodoWrite(try! JSONDecoder().decode(JSONValue.self, from: Data("""
        {"todos":[{"content":"Plan lesen","status":"completed","activeForm":"Liest Plan"},
                  {"content":"Tests schreiben","status":"in_progress","activeForm":"Schreibt Tests"},
                  {"content":"Commit","status":"pending","activeForm":"Committet"}]}
        """.utf8)))
        #expect(t.countText == "1 von 3")
        #expect(t.current == "Tests schreiben")
        #expect(t.bar == "▰▰▰▱▱▱▱▱▱▱")
        t.applyTodoWrite(.object(["todos": .array([])]))
        #expect(t.isEmpty)
    }

    @Test func taskToolsAndHooks() {
        var t = TaskProgress()
        t.applyTaskCreate(input: .object(["subject": .string("Fokus beheben")]), response: .object(["task": .object(["id": .string("1")])]))
        t.applyTaskCreate(input: .object(["subject": .string("Handtest")]), response: .object(["id": .number(2)]))
        t.applyTaskCreate(input: .object(["subject": .string("README")]), response: nil)
        #expect(t.items.map(\.id) == ["1", "2", "#3"])
        t.applyTaskUpdate(.object(["taskId": .string("1"), "status": .string("in_progress")]))
        #expect(t.current == "Fokus beheben")
        t.applyTaskUpdate(.object(["taskId": .string("1"), "status": .string("completed")]))
        t.applyTaskUpdate(.object(["taskId": .number(2), "status": .string("deleted")]))
        #expect(t.countText == "1 von 2")
        #expect(t.current == "README")
        t.applyHook(created: false, id: "#3", subject: nil)
        #expect(t.countText == "2 von 2" && t.bar == "▰▰▰▰▰▰▰▰▰▰")
        t.applyHook(created: true, id: "9", subject: "Neu aus dem Hook")
        #expect(t.countText == "2 von 3" && t.current == "Neu aus dem Hook")
        t.applyHook(created: true, id: nil, subject: "ohne Kennung")
        #expect(t.total == 3)
    }

    @Test func taskListIsBounded() {
        var t = TaskProgress()
        for n in 0..<150 { t.applyHook(created: true, id: "\(n)", subject: "Aufgabe \(n)") }
        #expect(t.total == TaskProgress.maxItems)
    }
}

@Suite("Werkzeug, Branch, Aufgaben im Store", .serialized)
@MainActor
struct SessionDetailsStoreTests {
    @Test func branchShowsInMenuCardsAndFinished() throws {
        let store = KarteStore(gitBranch: { $0 == "/p/karte" ? "v3" : nil })
        store.receiveStatus(hook(.sessionStart, cwd: "/p/karte"))
        #expect(store.sessions["s1"]?.branch == "v3")
        store.receivePermission(hook(.permissionRequest, tool: "Bash", input: bashLS, cwd: "/p/karte"), sink: CapturedSink().sink)
        #expect(store.current?.branch == "v3")
        #expect(MenuModel.make(store: store).sessions[0].title == "karte · v3 – wartet auf dich · 1 offen")
        store.receiveStatus(hook(.stop, cwd: "/p/karte", last: "Fertig."))
        #expect(store.finished?.branch == "v3")
        store.receiveStatus(hook(.sessionStart, session: "ohne", cwd: "/p/ohne-git"))
        #expect(MenuModel.make(store: store).sessions.first { $0.id == "ohne" }?.title == "ohne-git – bereit")
    }

    @Test func branchIsReadAgainAtTurnBoundaries() {
        var branch = "main"
        let store = KarteStore(gitBranch: { _ in branch })
        store.receiveStatus(hook(.sessionStart))
        branch = "feature"
        store.receiveStatus(hook(.preToolUse, tool: "Bash", input: bashLS))
        #expect(store.sessions["s1"]?.branch == "main", "nicht bei jedem Werkzeug")
        store.receiveStatus(hook(.userPromptSubmit))
        #expect(store.sessions["s1"]?.branch == "feature")
    }

    @Test func activityFollowsTools() {
        let store = KarteStore(gitBranch: { _ in nil })
        store.receiveStatus(hook(.preToolUse, tool: "Read", input: #"{"file_path":"/p/CLAUDE.md"}"#))
        #expect(store.sessions["s1"]?.statusText == "arbeitet · liest CLAUDE.md")
        store.receiveStatus(hook(.preToolUse, tool: "Grep", input: "{}", agentID: "a1"))
        #expect(store.sessions["s1"]?.statusText == "arbeitet · liest CLAUDE.md", "Subagents überschreiben nicht")
        store.receiveStatus(hook(.postToolUse, tool: "Read", input: #"{"file_path":"/p/CLAUDE.md"}"#))
        #expect(store.sessions["s1"]?.statusText == "arbeitet")
    }

    @Test func tasksFromPostToolUseAndHooks() throws {
        let store = KarteStore(gitBranch: { _ in nil })
        let todos = #"{"todos":[{"content":"A","status":"completed"},{"content":"B","status":"in_progress"},{"content":"C","status":"pending"}]}"#
        store.receiveStatus(hook(.postToolUse, tool: "TodoWrite", input: todos))
        #expect(store.sessions["s1"]?.tasks.countText == "1 von 3")
        #expect(MenuModel.make(store: store).sessions[0].tasks == "▰▰▰▱▱▱▱▱▱▱ 1 von 3 · B")
        // Subagents führen eigene Listen: zählen nicht.
        store.receiveStatus(hook(.postToolUse, tool: "TodoWrite", input: #"{"todos":[]}"#, agentID: "a1"))
        #expect(store.sessions["s1"]?.tasks.total == 3)
        // Hooks TaskCreated/TaskCompleted aus dem Body.
        let created = #"{"session_id":"s1","hook_event_name":"TaskCreated","task_id":"t9","task_subject":"D"}"#
        store.receiveStatus(try HookInput.parse(Data(created.utf8)))
        let completed = #"{"session_id":"s1","hook_event_name":"TaskCompleted","task_id":"t9"}"#
        store.receiveStatus(try HookInput.parse(Data(completed.utf8)))
        #expect(store.sessions["s1"]?.tasks.countText == "2 von 4")
        store.receiveStatus(hook(.stop, last: "Fertig."))
        #expect(store.finished?.tasksLine == "Aufgaben: 2 von 4 erledigt")
    }

    @Test func taskCreateUsesToolResponse() throws {
        let store = KarteStore(gitBranch: { _ in nil })
        let body = #"{"session_id":"s1","hook_event_name":"PostToolUse","tool_name":"TaskCreate","tool_input":{"subject":"X"},"tool_response":{"task":{"id":"42"}}}"#
        store.receiveStatus(try HookInput.parse(Data(body.utf8)))
        #expect(store.sessions["s1"]?.tasks.items.first?.id == "42")
    }

    @Test func finishedWithoutTasksHasNoLine() {
        let store = KarteStore(gitBranch: { _ in nil })
        store.receiveStatus(hook(.stop, last: "Fertig."))
        #expect(store.finished?.tasksLine == nil)
    }
}
