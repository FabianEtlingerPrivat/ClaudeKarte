import Foundation
import Security

/// Prüft jede Anfrage, bevor sie ausgewertet wird:
/// Token, `Host`-Header und das Fehlen eines `Origin`-Headers.
public struct RequestGuard: Sendable {
    public enum Verdict: Equatable, Sendable {
        case allowed
        case rejected(HTTPResponse)
    }

    public let token: String
    public let port: UInt16

    public init(token: String, port: UInt16) {
        self.token = token
        self.port = port
    }

    public func check(_ request: HTTPRequest) -> Verdict {
        // Browser schicken bei Fremd-Anfragen einen Origin-Header mit; Claude Code nicht.
        if request.headers["origin"] != nil { return .rejected(.forbidden) }
        if let fetchSite = request.headers["sec-fetch-site"], fetchSite != "none" { return .rejected(.forbidden) }
        guard let host = request.headers["host"], isAllowedHost(host) else { return .rejected(.forbidden) }
        guard let given = request.query["t"], Self.constantTimeEquals(given, token) else {
            return .rejected(.unauthorized)
        }
        return .allowed
    }

    func isAllowedHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "127.0.0.1:\(port)" || h == "localhost:\(port)"
    }

    /// Vergleich ohne frühen Abbruch, damit die Laufzeit nichts über das Token verrät.
    public static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var diff = UInt8(x.count == y.count ? 0 : 1)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0
            let q = i < y.count ? y[i] : 0
            diff |= p ^ q
        }
        return diff == 0
    }
}

public enum TokenStoreError: Error, Equatable, Sendable {
    case notADirectory(String)
    case insecureOwner(String)
    case symlink(String)
    case io(String)
}

/// Verwaltet das zufällige Passwort des lokalen Servers.
/// Ordner mit Rechten 0700, Datei mit Rechten 0600, 32 zufällige Bytes als Hex.
public struct TokenStore: Sendable {
    public let directory: URL
    public var fileURL: URL { directory.appendingPathComponent("hook-token") }

    public init(directory: URL) {
        self.directory = directory
    }

    /// Standardordner `~/.claudekarte`, überschreibbar mit `CLAUDEKARTE_HOME`.
    public static func defaultDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let custom = environment["CLAUDEKARTE_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claudekarte", isDirectory: true)
    }

    public static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "Zufallsquelle nicht verfügbar")
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func isValidToken(_ s: String) -> Bool {
        s.count == 64 && s.allSatisfy { $0.isHexDigit && ($0.isNumber || $0.isLowercase) }
    }

    /// Liest das Token oder legt ein neues an. Falsche Rechte werden korrigiert;
    /// war die Datei für andere lesbar, wird ein neues Token erzeugt.
    public func loadOrCreate() throws(TokenStoreError) -> String {
        try ensureDirectory()
        let path = fileURL.path
        var st = stat()
        if lstat(path, &st) == 0 {
            if (st.st_mode & S_IFMT) == S_IFLNK { throw .symlink(path) }
            guard st.st_uid == getuid() else { throw .insecureOwner(path) }
            let leaked = (st.st_mode & 0o077) != 0
            if !leaked, let existing = readToken(path), Self.isValidToken(existing) {
                return existing
            }
        }
        let token = Self.generateToken()
        try writeToken(token, path: path)
        return token
    }

    /// Neues Token erzeugen (z. B. nach Verdacht auf Weitergabe).
    public func rotate() throws(TokenStoreError) -> String {
        try ensureDirectory()
        let token = Self.generateToken()
        try writeToken(token, path: fileURL.path)
        return token
    }

    private func ensureDirectory() throws(TokenStoreError) {
        let path = directory.path
        var st = stat()
        if lstat(path, &st) != 0 {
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

    private func readToken(_ path: String) -> String? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var buf = [UInt8](repeating: 0, count: 128)
        let n = read(fd, &buf, buf.count)
        guard n > 0 else { return nil }
        return String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func writeToken(_ token: String, path: String) throws(TokenStoreError) {
        // Atomar: temporäre Datei mit 0600 anlegen, dann umbenennen.
        let tmp = path + ".tmp-\(getpid())"
        unlink(tmp)
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw .io("open \(tmp): \(errno)") }
        let bytes = Array((token + "\n").utf8)
        let written = bytes.withUnsafeBufferPointer { write(fd, $0.baseAddress, $0.count) }
        fchmod(fd, 0o600)
        close(fd)
        guard written == bytes.count else { unlink(tmp); throw .io("write \(tmp)") }
        guard rename(tmp, path) == 0 else { unlink(tmp); throw .io("rename \(path): \(errno)") }
    }
}
