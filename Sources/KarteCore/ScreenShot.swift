import Foundation

/// „Bildschirm an Claude schicken" (v3, B): die reinen Teile.
///
/// Ein Klick im Menü fotografiert den Bildschirm mit der Notch, speichert das Bild in
/// `~/.claudekarte/shots` und schickt über den Mod `karte-send` den Pfad in die zuletzt
/// aktive Sitzung; Claude öffnet das Bild dann mit dem Read-Werkzeug. Ohne Mod kommen
/// Pfad und Bild in die Zwischenablage. Nur auf Klick, nie automatisch.
public enum ShotPlan {
    /// Längste Kante in Pixeln (mehr nutzt Claude ohnehin nicht; etwa 1,5 k Tokens je Bild).
    public static let maxEdge = 1568
    /// Freitext zum Bild, höchstens so lang.
    public static let maxNoteLength = 2000

    public enum Target: Sendable, Equatable {
        /// Über den Mod in diese Sitzung schicken.
        case send(sessionID: String, project: String)
        /// Kein Mod in der zuletzt aktiven Sitzung: Pfad und Bild in die Zwischenablage.
        case clipboard(project: String)
        /// Keine Claude-Sitzung bekannt: Menüpunkt ausgegraut.
        case none
    }

    /// Ziel ist immer die zuletzt aktive Sitzung; schicken nur, wenn dort der Mod verbunden ist.
    public static func target(sessions: [SessionInfo], isModConnected: (String) -> Bool) -> Target {
        guard let latest = sessions.max(by: { $0.lastActivity < $1.lastActivity }) else { return .none }
        let project = MenuModel.text(latest.projectName, 40)
        return isModConnected(latest.id) ? .send(sessionID: latest.id, project: project) : .clipboard(project: project)
    }

    @MainActor
    public static func target(store: KarteStore) -> Target {
        target(sessions: Array(store.sessions.values), isModConnected: store.isModConnected(sessionID:))
    }

    /// Untertitel des Menüpunkts: wohin das Foto geht.
    public static func subtitle(_ target: Target) -> String {
        switch target {
        case .send(_, let project): "an \(project) (zuletzt aktiv)"
        case .clipboard(let project): "\(project) ohne Mod: Pfad und Bild in die Zwischenablage"
        case .none: "keine Claude-Sitzung"
        }
    }

    /// Größe des Bildes: Seitenverhältnis bleibt, die längste Kante höchstens `maxEdge`, nie vergrößert.
    public static func scaledSize(width: Int, height: Int, maxEdge: Int = maxEdge) -> (width: Int, height: Int) {
        guard width > 0, height > 0, maxEdge > 0 else { return (max(width, 1), max(height, 1)) }
        let longest = max(width, height)
        guard longest > maxEdge else { return (width, height) }
        let factor = Double(maxEdge) / Double(longest)
        let w = width >= height ? maxEdge : max(1, Int((Double(width) * factor).rounded()))
        let h = height > width ? maxEdge : max(1, Int((Double(height) * factor).rounded()))
        return (w, h)
    }

    /// Text an Claude: der Pfad und, falls angegeben, was Claude sich ansehen soll.
    public static func message(path: String, note: String) -> String {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = "Schau dir dieses Bildschirmfoto an: \(path)"
        guard !trimmed.isEmpty else { return first }
        return first + "\n\n" + String(trimmed.prefix(maxNoteLength))
    }
}

public enum ShotStoreError: Error, Equatable, Sendable {
    case notADirectory(String)
    case insecureOwner(String)
    case symlink(String)
    case io(String)
}

/// Ablage der Bildschirmfotos: Ordner 0700, Dateien 0600, Namen `YYYY-MM-DD HH-MM-SS.png`.
/// Fotos älter als 24 h löscht `cleanup` (die App ruft es beim Start und stündlich auf).
public struct ShotStore: Sendable {
    public static let maxAge: TimeInterval = 24 * 3600

    public let directory: URL
    public let timeZone: TimeZone

    public init(directory: URL, timeZone: TimeZone = .current) {
        self.directory = directory
        self.timeZone = timeZone
    }

    /// `~/.claudekarte/shots` (bzw. unter `CLAUDEKARTE_HOME`).
    public static func defaultDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        TokenStore.defaultDirectory(environment: environment).appendingPathComponent("shots", isDirectory: true)
    }

    /// Dateiname für ein Foto zur Zeit `date` (Ortszeit), z. B. `2026-10-24 18-40-05.png`.
    public func fileName(for date: Date, attempt: Int = 1) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return f.string(from: date) + (attempt > 1 ? " \(attempt)" : "") + ".png"
    }

    /// Nur Dateien, die so heißen wie die eigenen Fotos, werden je gelöscht.
    static func isShotName(_ name: String) -> Bool {
        name.wholeMatch(of: /\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}( \d{1,3})?\.png/) != nil
    }

    /// Speichert ein PNG (neue Datei, nie überschreiben, kein Symlink) und gibt den Pfad zurück.
    @discardableResult
    public func save(png: Data, now: Date) throws(ShotStoreError) -> URL {
        try ensureDirectory()
        for attempt in 1...50 {
            let url = directory.appendingPathComponent(fileName(for: now, attempt: attempt))
            let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            if fd < 0 {
                if errno == EEXIST { continue }
                throw .io("open \(url.path): \(errno)")
            }
            let written = png.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            fchmod(fd, 0o600)
            close(fd)
            guard written == png.count else {
                unlink(url.path)
                throw .io("write \(url.path)")
            }
            return url
        }
        throw .io("zu viele Fotos in derselben Sekunde")
    }

    /// Löscht eigene Fotos, die älter als `maxAge` sind. Fremde Dateien, Ordner und Symlinks bleiben.
    @discardableResult
    public func cleanup(now: Date, maxAge: TimeInterval = ShotStore.maxAge) -> Int {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return 0 }
        var removed = 0
        for name in names where Self.isShotName(name) {
            let path = directory.appendingPathComponent(name).path
            // Liest die Datei selbst, nicht das Ziel eines Symlinks.
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  let modified = attrs[.modificationDate] as? Date,
                  now.timeIntervalSince(modified) > maxAge else { continue }
            if unlink(path) == 0 { removed += 1 }
        }
        return removed
    }

    /// Löscht genau ein eigenes Foto (z. B. wenn das Schicken abgebrochen wurde).
    public func remove(_ url: URL) {
        guard url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path,
              Self.isShotName(url.lastPathComponent) else { return }
        unlink(url.path)
    }

    private func ensureDirectory() throws(ShotStoreError) {
        let path = directory.path
        var st = stat()
        if lstat(path, &st) != 0 {
            // Der Datenordner selbst (0700) entsteht beim Start mit dem Token.
            guard mkdir(path, 0o700) == 0 || errno == EEXIST else { throw .io("mkdir \(path): \(errno)") }
            guard lstat(path, &st) == 0 else { throw .io("stat \(path)") }
        }
        if (st.st_mode & S_IFMT) == S_IFLNK { throw .symlink(path) }
        guard (st.st_mode & S_IFMT) == S_IFDIR else { throw .notADirectory(path) }
        guard st.st_uid == getuid() else { throw .insecureOwner(path) }
        if (st.st_mode & 0o777) != 0o700 {
            guard chmod(path, 0o700) == 0 else { throw .io("chmod \(path)") }
        }
    }
}
