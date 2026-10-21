import CryptoKit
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
    /// Anmeldung des Mods per Challenge-Response (ohne Token in der URL).
    public let modAuth: ModAuth?

    public init(token: String, port: UInt16, modAuth: ModAuth? = nil) {
        self.token = token
        self.port = port
        self.modAuth = modAuth
    }

    public func check(_ request: HTTPRequest) -> Verdict {
        // Browser schicken bei Fremd-Anfragen einen Origin-Header mit; Claude Code nicht.
        if request.headers["origin"] != nil { return .rejected(.forbidden) }
        if let fetchSite = request.headers["sec-fetch-site"], fetchSite != "none" { return .rejected(.forbidden) }
        guard let host = request.headers["host"], isAllowedHost(host) else { return .rejected(.forbidden) }
        if request.path == "/mod/next", let modAuth, request.query["a"] != nil {
            return modAuth.verifyRequest(query: request.query) ? .allowed : .rejected(.unauthorized)
        }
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
        s.count == 64 && s.allSatisfy { $0.isASCII && $0.isHexDigit && ($0.isNumber || $0.isLowercase) }
    }

    /// Liest das Token oder legt ein neues an. War die Datei für andere lesbar oder
    /// kaputt, wird ein neues Token erzeugt.
    public func loadOrCreate() throws(TokenStoreError) -> String {
        try loadOrCreateReporting().token
    }

    /// Wie `loadOrCreate`; `replaced` ist `true`, wenn eine vorhandene Token-Datei ersetzt
    /// werden musste (dann passen eingetragene Hooks nicht mehr und `install.sh` muss neu laufen).
    public func loadOrCreateReporting() throws(TokenStoreError) -> (token: String, replaced: Bool) {
        try ensureDirectory()
        let path = fileURL.path
        var st = stat()
        var existed = false
        if lstat(path, &st) == 0 {
            existed = true
            if (st.st_mode & S_IFMT) == S_IFLNK { throw .symlink(path) }
            guard st.st_uid == getuid() else { throw .insecureOwner(path) }
            let leaked = (st.st_mode & 0o077) != 0
            if !leaked, let existing = readToken(path), Self.isValidToken(existing) {
                return (existing, false)
            }
        }
        let token = Self.generateToken()
        try writeToken(token, path: path)
        return (token, existed)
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
        fsync(fd)
        close(fd)
        guard written == bytes.count else { unlink(tmp); throw .io("write \(tmp)") }
        guard rename(tmp, path) == 0 else { unlink(tmp); throw .io("rename \(path): \(errno)") }
    }
}

/// Challenge-Response für den Mod `karte-send`: Der Mod schickt nie das Token, sondern
/// `HMAC(Token, Anfrage)` mit Zufallswert und Zeit; die App signiert ihre Antwort mit
/// `HMAC(Token, Antwort)`. Ein fremder Server auf dem Port erfährt so weder das Token,
/// noch kann er dem Mod Nachrichten unterschieben.
public final class ModAuth: @unchecked Sendable {
    public static let version = "karte-send/1"
    /// Erlaubte Abweichung der Uhrzeit des Mods (Sekunden).
    public static let maxSkew: TimeInterval = 60

    private let key: SymmetricKey
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var seenNonces: [String: Date] = [:]

    public init(token: String, now: @escaping @Sendable () -> Date = { Date() }) {
        self.key = SymmetricKey(data: Data(token.utf8))
        self.now = now
    }

    public static func hex(_ mac: some Sequence<UInt8>) -> String {
        mac.map { String(format: "%02x", $0) }.joined()
    }

    static func mac(key: SymmetricKey, _ message: String) -> String {
        hex(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key))
    }

    public static func requestMessage(nonce: String, timestamp: String, session: String) -> String {
        "\(version) req\n\(timestamp)\n\(nonce)\n\(session)"
    }

    public static func responseMessage(nonce: String, session: String, text: String) -> String {
        "\(version) res\n\(nonce)\n\(session)\n\(text)"
    }

    /// Für Tests und Werkzeuge: die Anmeldung, die der Mod berechnet.
    public static func requestMAC(token: String, nonce: String, timestamp: String, session: String) -> String {
        mac(key: SymmetricKey(data: Data(token.utf8)), requestMessage(nonce: nonce, timestamp: timestamp, session: session))
    }

    /// Prüft `n` (32 Hex-Zeichen), `ts` (Unix-Sekunden, ±60 s), `session` und `a` (HMAC).
    /// Jeder Zufallswert gilt nur einmal.
    public func verifyRequest(query: [String: String]) -> Bool {
        guard let nonce = query["n"], nonce.count == 32, nonce.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let ts = query["ts"], ts.count <= 12, let seconds = Double(ts),
              let session = query["session"], let given = query["a"] else { return false }
        let t = now()
        guard abs(t.timeIntervalSince1970 - seconds) <= Self.maxSkew else { return false }
        let expected = Self.mac(key: key, Self.requestMessage(nonce: nonce, timestamp: ts, session: session))
        guard RequestGuard.constantTimeEquals(given, expected) else { return false }
        lock.lock()
        defer { lock.unlock() }
        seenNonces = seenNonces.filter { t.timeIntervalSince($0.value) <= 2 * Self.maxSkew }
        guard seenNonces[nonce] == nil else { return false }
        seenNonces[nonce] = t
        return true
    }

    /// Signatur einer Nachricht an den Mod.
    public func sign(text: String, nonce: String, session: String) -> String {
        Self.mac(key: key, Self.responseMessage(nonce: nonce, session: session, text: text))
    }
}
