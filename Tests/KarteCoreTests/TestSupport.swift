import Foundation
@testable import KarteCore

/// Schickt rohe Bytes an 127.0.0.1:port und liefert die komplette Antwort.
func rawHTTP(port: UInt16, _ text: String, timeout: TimeInterval = 5) -> String {
    rawHTTP(port: port, Data(text.utf8), timeout: timeout)
}

func rawHTTP(port: UInt16, _ bytes: Data, timeout: TimeInterval = 5, closeAfterSend: Bool = false) -> String {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    precondition(fd >= 0)
    defer { close(fd) }
    var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let rc = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    guard rc == 0 else { return "CONNECT-FAILED" }
    _ = bytes.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
    if closeAfterSend { return "" }
    var out = Data()
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = recv(fd, &buf, buf.count, 0)
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return String(decoding: out, as: UTF8.self)
}

/// Öffnet eine Verbindung, schickt die Anfrage und gibt den Socket zurück (zum späteren Schließen).
func openHTTP(port: UInt16, _ text: String) -> Int32 {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    _ = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    _ = text.withCString { send(fd, $0, strlen($0), 0) }
    return fd
}

func post(port: UInt16, path: String, token: String?, body: String, extraHeaders: [String] = [], host: String? = nil) -> String {
    let target = token.map { "\(path)?t=\($0)" } ?? path
    var lines = ["POST \(target) HTTP/1.1", "Host: \(host ?? "127.0.0.1:\(port)")", "Content-Type: application/json",
                 "Content-Length: \(Data(body.utf8).count)"]
    lines += extraHeaders
    return rawHTTP(port: port, lines.joined(separator: "\r\n") + "\r\n\r\n" + body)
}

func statusCode(_ response: String) -> Int? {
    guard let line = response.split(separator: "\r\n").first else { return nil }
    let parts = line.split(separator: " ")
    return parts.count >= 2 ? Int(parts[1]) : nil
}

func bodyOf(_ response: String) -> String {
    guard let r = response.range(of: "\r\n\r\n") else { return "" }
    return String(response[r.upperBound...])
}

/// Temporärer Ordner innerhalb des Projekts (`.work/tests`), nicht im System-Temp.
func tempDirectory(file: String = #filePath) -> URL {
    let root = URL(fileURLWithPath: file).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let base = root.appendingPathComponent(".work/tests", isDirectory: true)
    try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    return base.appendingPathComponent("karte-\(UUID().uuidString)")
}

/// Wartet (pollend) bis eine Bedingung wahr ist.
func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        usleep(10_000)
    }
    return condition()
}

/// Handler für Server-Tests.
final class RecordingHandler: HookRequestHandler, @unchecked Sendable {
    let lock = NSLock()
    var requests: [HTTPRequest] = []
    var heldSinks: [ResponseSink] = []
    var closedCount = 0

    func handle(_ request: HTTPRequest, sink: ResponseSink) {
        lock.lock()
        requests.append(request)
        lock.unlock()
        if request.path == "/hold" {
            lock.lock(); heldSinks.append(sink); lock.unlock()
            sink.onClientClose { [weak self] in
                guard let self else { return }
                self.lock.lock(); self.closedCount += 1; self.lock.unlock()
            }
        } else {
            sink.send(.json(Data("{\"echo\":\(request.body.count)}".utf8)))
        }
    }

    var snapshot: (requests: Int, held: Int, closed: Int) {
        lock.lock(); defer { lock.unlock() }
        return (requests.count, heldSinks.count, closedCount)
    }
}
