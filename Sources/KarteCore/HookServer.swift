import Foundation
import Network

/// Antwortkanal für genau eine Anfrage. Darf nur einmal antworten;
/// meldet, wenn der Client die Verbindung vorher schließt.
public final class ResponseSink: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var closeHandlers: [@Sendable () -> Void] = []
    private var closed = false
    private let sendImpl: @Sendable (HTTPResponse) -> Void

    init(send: @escaping @Sendable (HTTPResponse) -> Void) {
        self.sendImpl = send
    }

    /// Ein Kanal, der die Antwort vor dem Senden umformt (z. B. signiert).
    public static func mapping(_ base: ResponseSink, _ transform: @escaping @Sendable (HTTPResponse) -> HTTPResponse) -> ResponseSink {
        let mapped = ResponseSink { base.send(transform($0)) }
        base.onClientClose { mapped.clientClosed() }
        return mapped
    }

    /// Für Tests: ein Kanal, der die Antwort an eine Closure gibt.
    public static func capturing(_ handler: @escaping @Sendable (HTTPResponse) -> Void) -> ResponseSink {
        ResponseSink(send: handler)
    }

    /// `true`, wenn diese Antwort tatsächlich gesendet wurde.
    @discardableResult
    public func send(_ response: HTTPResponse) -> Bool {
        lock.lock()
        guard !done else { lock.unlock(); return false }
        done = true
        lock.unlock()
        sendImpl(response)
        return true
    }

    public var isFinished: Bool {
        lock.lock(); defer { lock.unlock() }
        return done || closed
    }

    /// Wird aufgerufen, wenn der Client auflegt, bevor geantwortet wurde.
    public func onClientClose(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        if closed {
            lock.unlock()
            handler()
            return
        }
        closeHandlers.append(handler)
        lock.unlock()
    }

    /// Vom Server bzw. in Tests aufgerufen.
    public func clientClosed() {
        lock.lock()
        guard !closed, !done else { lock.unlock(); return }
        closed = true
        done = true
        let handlers = closeHandlers
        closeHandlers = []
        lock.unlock()
        handlers.forEach { $0() }
    }
}

/// Empfänger der geprüften Anfragen.
public protocol HookRequestHandler: AnyObject, Sendable {
    /// Wird auf der Server-Queue aufgerufen. Die Antwort kann später gesendet werden.
    func handle(_ request: HTTPRequest, sink: ResponseSink)
}

public struct HookServerConfig: Sendable {
    public var port: UInt16
    public var token: String
    public var limits: HTTPLimits
    /// Zeit, um eine vollständige Anfrage zu empfangen.
    public var readTimeout: TimeInterval
    /// Zeit, um den Kopf der Anfrage zu empfangen (danach wird angemeldet oder abgewiesen).
    public var headerTimeout: TimeInterval
    /// Maximale Zahl gleichzeitiger Verbindungen.
    public var maxConnections: Int
    /// Davon höchstens so viele, die noch nicht angemeldet sind; der Rest bleibt für Claude Code frei.
    public var maxUnauthenticated: Int

    public init(port: UInt16, token: String, limits: HTTPLimits = .standard, readTimeout: TimeInterval = 10,
                headerTimeout: TimeInterval = 3, maxConnections: Int = 64, maxUnauthenticated: Int = 16) {
        self.port = port
        self.token = token
        self.limits = limits
        self.readTimeout = readTimeout
        self.headerTimeout = headerTimeout
        self.maxConnections = maxConnections
        self.maxUnauthenticated = min(maxUnauthenticated, maxConnections)
    }
}

public enum HookServerError: Error, Sendable {
    case invalidPort
    case startFailed(String)
}

/// HTTP-Server nur auf 127.0.0.1 (Network.framework, keine Fremdbibliotheken).
public final class HookServer: @unchecked Sendable {
    public let config: HookServerConfig
    private let queue = DispatchQueue(label: "claudekarte.server")
    private var listener: NWListener?
    private weak var handler: HookRequestHandler?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    /// Verbindungen, deren Kopf noch nicht geprüft ist (älteste zuerst).
    fileprivate var unauthenticated: [ConnectionSession] = []
    public private(set) var boundPort: UInt16 = 0
    fileprivate private(set) var guardian: RequestGuard
    public let modAuth: ModAuth

    public init(config: HookServerConfig, handler: HookRequestHandler) {
        self.config = config
        self.handler = handler
        self.modAuth = ModAuth(token: config.token)
        self.guardian = RequestGuard(token: config.token, port: config.port, modAuth: modAuth)
    }

    /// Startet den Server und wartet, bis er bereit ist.
    public func start() throws(HookServerError) {
        // Port 0 = freien Port wählen (für Tests).
        guard let port = NWEndpoint.Port(rawValue: config.port) else { throw .invalidPort }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)
        params.acceptLocalOnly = true
        let listener: NWListener
        do {
            listener = try NWListener(using: params)
        } catch {
            throw .startFailed("\(error)")
        }
        let ready = DispatchSemaphore(value: 0)
        let failure = LockedBox<String?>(nil)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                ready.signal()
            case .failed(let error):
                failure.value = "\(error)"
                ready.signal()
            case .waiting(let error):
                failure.value = "\(error)"
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        listener.start(queue: queue)
        if ready.wait(timeout: .now() + 5) == .timedOut {
            listener.cancel()
            throw .startFailed("Zeitüberschreitung beim Start")
        }
        if let message = failure.value {
            listener.cancel()
            throw .startFailed(message)
        }
        self.listener = listener
        boundPort = listener.port?.rawValue ?? config.port
        guardian = RequestGuard(token: config.token, port: boundPort, modAuth: modAuth)
    }

    public func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            for c in connections.values { c.cancel() }
            connections.removeAll()
        }
    }

    private func accept(_ conn: NWConnection) {
        // Zusätzliche Absicherung: nur Verbindungen von der Loopback-Adresse.
        guard case .hostPort(let host, _) = conn.endpoint, Self.isLoopback(host) else {
            conn.cancel()
            return
        }
        guard connections.count < config.maxConnections else {
            conn.start(queue: queue)
            send(HTTPResponse(status: 503), on: conn)
            return
        }
        // Zu viele Verbindungen ohne geprüften Kopf: die älteste verdrängen, wenn sie schon eine
        // Weile hängt. So kommt ein echter Aufruf von Claude Code (Kopf in Millisekunden) immer durch.
        if unauthenticated.count >= config.maxUnauthenticated, let oldest = unauthenticated.first {
            if Date().timeIntervalSince(oldest.createdAt) >= 0.25 {
                oldest.evict()
            } else {
                // Flut ganz frischer Verbindungen: diese ablehnen (Claude Code macht dann normal weiter).
                conn.start(queue: queue)
                send(HTTPResponse(status: 503), on: conn)
                return
            }
        }
        let id = ObjectIdentifier(conn)
        connections[id] = conn
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.connections.removeValue(forKey: id)
            default:
                break
            }
        }
        conn.start(queue: queue)
        let session = ConnectionSession(server: self, connection: conn)
        unauthenticated.append(session)
        session.begin()
    }

    static func isLoopback(_ host: NWEndpoint.Host) -> Bool {
        switch host {
        case .ipv4(let a): return a == .loopback
        case .ipv6(let a): return a == .loopback
        case .name(let n, _): return n == "127.0.0.1" || n == "localhost"
        @unknown default: return false
        }
    }

    fileprivate func send(_ response: HTTPResponse, on conn: NWConnection) {
        conn.send(content: response.serialized(), contentContext: .finalMessage, isComplete: true,
                  completion: .contentProcessed { _ in conn.cancel() })
    }

    /// `request` ist bereits angemeldet (der Kopf wurde in `ConnectionSession` geprüft).
    fileprivate func dispatch(_ request: HTTPRequest, conn: NWConnection) {
        let sink = ResponseSink { [weak self] response in
            guard let self else { conn.cancel(); return }
            self.queue.async { self.send(response, on: conn) }
        }
        watchForClose(conn, sink: sink)
        guard let handler else {
            sink.send(HTTPResponse(status: 503))
            return
        }
        handler.handle(request, sink: sink)
    }

    /// Nach der vollständigen Anfrage schickt Claude Code nichts mehr.
    /// Kommt EOF oder ein Fehler, hat der Client aufgelegt.
    private func watchForClose(_ conn: NWConnection, sink: ResponseSink) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, isComplete, error in
            if isComplete || error != nil {
                sink.clientClosed()
                conn.cancel()
            } else if data != nil, !sink.isFinished {
                self?.watchForClose(conn, sink: sink)
            }
        }
    }

    var queueForSessions: DispatchQueue { queue }
}

/// Liest eine Anfrage von einer Verbindung, mit Zeitlimit.
fileprivate final class ConnectionSession: @unchecked Sendable {
    private let server: HookServer
    private let conn: NWConnection
    private var parser: HTTPRequestParser
    private var timer: DispatchSourceTimer?
    private var headTimer: DispatchSourceTimer?
    private var finished = false
    private var counted = true
    let createdAt = Date()

    init(server: HookServer, connection: NWConnection) {
        self.server = server
        self.conn = connection
        self.parser = HTTPRequestParser(limits: server.config.limits)
    }

    func begin() {
        let t = DispatchSource.makeTimerSource(queue: server.queueForSessions)
        t.schedule(deadline: .now() + server.config.readTimeout)
        t.setEventHandler { [self] in
            guard !finished else { return }
            finish()
            server.send(HTTPResponse(status: 408), on: conn)
        }
        t.resume()
        timer = t
        let h = DispatchSource.makeTimerSource(queue: server.queueForSessions)
        h.schedule(deadline: .now() + server.config.headerTimeout)
        h.setEventHandler { [self] in
            guard !finished, parser.headRequest == nil else { return }
            finish()
            server.send(HTTPResponse(status: 408), on: conn)
        }
        h.resume()
        headTimer = h
        readMore()
    }

    /// Nicht mehr als „unangemeldet" zählen (Kopf geprüft oder Verbindung vorbei).
    private func uncount() {
        guard counted else { return }
        counted = false
        server.unauthenticated.removeAll { $0 === self }
    }

    /// Verdrängt diese (unangemeldete) Verbindung.
    func evict() {
        guard !finished else { return }
        finish()
        server.send(HTTPResponse(status: 503), on: conn)
    }

    private func readMore() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, isComplete, error in
            guard !finished else { return }
            if let data, !data.isEmpty {
                do throws(HTTPParseError) {
                    let request = try parser.feed(data)
                    if counted, let head = parser.headRequest {
                        // Anmeldung prüfen, bevor der Body gepuffert wird.
                        headTimer?.cancel()
                        headTimer = nil
                        if case .rejected(let response) = server.guardian.check(head) {
                            finish()
                            server.send(response, on: conn)
                            return
                        }
                        uncount()
                    }
                    if let request {
                        guard !counted else {
                            // Kann nicht vorkommen: der Kopf wird immer vor dem Body geprüft.
                            finish()
                            server.send(.unauthorized, on: conn)
                            return
                        }
                        finish()
                        server.dispatch(request, conn: conn)
                        return
                    }
                } catch {
                    finish()
                    server.send(HTTPResponse(status: error.status), on: conn)
                    return
                }
            }
            if isComplete || error != nil {
                finish()
                conn.cancel()
                return
            }
            readMore()
        }
    }

    private func finish() {
        finished = true
        timer?.cancel()
        timer = nil
        headTimer?.cancel()
        headTimer = nil
        uncount()
    }
}

/// Kleiner thread-sicherer Behälter.
final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); _value = newValue; lock.unlock() }
    }
}
