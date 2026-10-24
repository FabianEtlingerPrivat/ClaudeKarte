import Foundation
import Testing
@testable import KarteCore

/// v3 (B): Bildschirm an Claude – Ziel, Größe, Text, Ablage mit Rechten und Aufräumen.
@Suite("Bildschirm an Claude", .serialized)
@MainActor
struct ScreenShotTests {
    @Test func targetIsLatestSessionAndNeedsMod() {
        let store = KarteStore()
        #expect(ShotPlan.target(store: store) == .none)
        #expect(ShotPlan.subtitle(.none) == "keine Claude-Sitzung")
        store.receiveStatus(hook(.sessionStart, session: "alt", cwd: "/p/alt"))
        store.pollMessage(sessionID: "alt", wait: .zero, sink: CapturedSink().sink)
        #expect(ShotPlan.target(store: store) == .send(sessionID: "alt", project: "alt"))
        // Eine neuere Sitzung ohne Mod (z. B. im VS-Code-Panel): dorthin nur über die Zwischenablage.
        store.receiveStatus(hook(.userPromptSubmit, session: "neu", cwd: "/p/neu"))
        #expect(ShotPlan.target(store: store) == .clipboard(project: "neu"))
        #expect(ShotPlan.subtitle(.clipboard(project: "neu")) == "neu ohne Mod: Pfad und Bild in die Zwischenablage")
        #expect(ShotPlan.subtitle(.send(sessionID: "x", project: "alt")) == "an alt (zuletzt aktiv)")
    }

    @Test func projectNameInSubtitleIsSanitized() {
        let s = SessionInfo(id: "s", cwd: nil, projectName: "a\u{202E}b\nc", phase: .idle, startedAt: Date(), lastActivity: Date())
        guard case .clipboard(let project) = ShotPlan.target(sessions: [s], isModConnected: { _ in false }) else {
            Issue.record("falsches Ziel"); return
        }
        #expect(!project.unicodeScalars.contains { $0.value == 0x202E || $0 == "\n" })
    }

    @Test func scalesToLongestEdge() {
        #expect(ShotPlan.scaledSize(width: 3024, height: 1964) == (1568, 1018))
        #expect(ShotPlan.scaledSize(width: 1964, height: 3024) == (1018, 1568), "Hochformat")
        #expect(ShotPlan.scaledSize(width: 1440, height: 900) == (1440, 900), "nie vergrößert")
        #expect(ShotPlan.scaledSize(width: 1568, height: 1568) == (1568, 1568))
        #expect(ShotPlan.scaledSize(width: 4000, height: 4000) == (1568, 1568))
        #expect(ShotPlan.scaledSize(width: 0, height: 10) == (1, 10))
    }

    @Test func messageContainsPathAndNote() {
        let path = "/Users/x/.claudekarte/shots/2026-10-24 18-40-05.png"
        #expect(ShotPlan.message(path: path, note: "  ") == "Schau dir dieses Bildschirmfoto an: \(path)")
        #expect(ShotPlan.message(path: path, note: " Warum ist der Knopf grau? ")
                == "Schau dir dieses Bildschirmfoto an: \(path)\n\nWarum ist der Knopf grau?")
        #expect(ShotPlan.message(path: path, note: String(repeating: "x", count: 5000)).count
                == "Schau dir dieses Bildschirmfoto an: \(path)\n\n".count + ShotPlan.maxNoteLength)
    }

    /// Über den Mod geht genau dieser Text in die Sitzung (derselbe Weg wie „Antwort an Claude").
    @Test func sendsThroughModPoll() async {
        let store = KarteStore()
        let poll = CapturedSink()
        store.pollMessage(sessionID: "s", wait: .seconds(5), sink: poll.sink)
        guard case .send(let sid, _) = ShotPlan.target(store: store) else { Issue.record("kein Mod"); return }
        let text = ShotPlan.message(path: "/tmp/a.png", note: "Fehler?")
        #expect(store.sendReply(sessionID: sid, text: text))
        #expect(poll.bodyJSON?["text"]?.stringValue == text)
    }

    @Test func fileNamesUseLocalTime() throws {
        let store = ShotStore(directory: URL(fileURLWithPath: "/x"), timeZone: try #require(TimeZone(identifier: "Europe/Vienna")))
        let date = Date(timeIntervalSince1970: 1_792_860_005) // 2026-10-24 16:40:05 UTC
        #expect(store.fileName(for: date) == "2026-10-24 18-40-05.png")
        #expect(store.fileName(for: date, attempt: 2) == "2026-10-24 18-40-05 2.png")
        #expect(ShotStore.isShotName("2026-10-24 18-40-05.png"))
        #expect(ShotStore.isShotName("2026-10-24 18-40-05 12.png"))
        #expect(!ShotStore.isShotName("notizen.png"))
        #expect(!ShotStore.isShotName("2026-10-24 18-40-05.png.txt"))
        #expect(!ShotStore.isShotName("../2026-10-24 18-40-05.png"))
    }

    @Test func savesWithStrictPermissions() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let shots = ShotStore(directory: dir.appendingPathComponent("shots"))
        let now = Date()
        let a = try shots.save(png: Data([1, 2, 3]), now: now)
        let b = try shots.save(png: Data([4]), now: now)
        #expect(a != b, "zweites Foto in derselben Sekunde überschreibt nichts")
        #expect(b.lastPathComponent.hasSuffix(" 2.png"))
        #expect(try Data(contentsOf: a) == Data([1, 2, 3]))
        #expect(mode(dir.appendingPathComponent("shots").path) == 0o700)
        #expect(mode(a.path) == 0o600)
    }

    @Test func refusesSymlinkedFolder() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("woanders"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("shots"), withDestinationURL: dir.appendingPathComponent("woanders"))
        #expect(throws: ShotStoreError.self) { try ShotStore(directory: dir.appendingPathComponent("shots")).save(png: Data([1]), now: Date()) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("woanders").path).isEmpty)
    }

    @Test func cleanupRemovesOnlyOldOwnShots() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let shots = ShotStore(directory: dir.appendingPathComponent("shots"))
        let now = Date()
        let old = try shots.save(png: Data([1]), now: now.addingTimeInterval(-90_000))
        let fresh = try shots.save(png: Data([2]), now: now)
        let foreign = shots.directory.appendingPathComponent("notizen.png")
        try Data([3]).write(to: foreign)
        let old25h = now.addingTimeInterval(-25 * 3600)
        for url in [old, foreign] {
            try FileManager.default.setAttributes([.modificationDate: old25h], ofItemAtPath: url.path)
        }
        // Ein alter Symlink mit Foto-Namen wird nicht verfolgt und nicht gelöscht.
        let link = shots.directory.appendingPathComponent("2020-01-01 00-00-00.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: foreign)
        #expect(shots.cleanup(now: now) == 1)
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: shots.directory.path))
        #expect(left == [fresh.lastPathComponent, "notizen.png", "2020-01-01 00-00-00.png"])
        #expect(shots.cleanup(now: now) == 0)
    }

    @Test func removeOnlyTouchesOwnShots() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let shots = ShotStore(directory: dir.appendingPathComponent("shots"))
        let url = try shots.save(png: Data([1]), now: Date())
        let other = dir.appendingPathComponent("2026-10-24 18-40-05.png")
        try Data([2]).write(to: other)
        shots.remove(other)
        #expect(FileManager.default.fileExists(atPath: other.path), "nur im eigenen Ordner")
        shots.remove(url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    private func mode(_ path: String) -> Int {
        var st = stat()
        guard lstat(path, &st) == 0 else { return -1 }
        return Int(st.st_mode) & 0o777
    }
}
