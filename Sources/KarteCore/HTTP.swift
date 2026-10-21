import Foundation

/// Feste Grenzen des kleinen HTTP-Parsers.
public struct HTTPLimits: Sendable {
    public var maxHeaderBytes: Int
    public var maxHeaderCount: Int
    public var maxBodyBytes: Int

    public init(maxHeaderBytes: Int = 16 * 1024, maxHeaderCount: Int = 64, maxBodyBytes: Int = 2 * 1024 * 1024) {
        self.maxHeaderBytes = maxHeaderBytes
        self.maxHeaderCount = maxHeaderCount
        self.maxBodyBytes = maxBodyBytes
    }

    public static let standard = HTTPLimits()
}

public struct HTTPRequest: Sendable, Equatable {
    public var method: String
    /// Pfad ohne Query, z. B. `/hook/permission`.
    public var path: String
    public var query: [String: String]
    /// Header-Namen in Kleinbuchstaben.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, query: [String: String] = [:], headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }
}

public enum HTTPParseError: Error, Equatable, Sendable {
    case badRequest
    case headerTooLarge
    case bodyTooLarge
    case lengthRequired
    case notImplemented

    public var status: Int {
        switch self {
        case .badRequest: 400
        case .headerTooLarge: 431
        case .bodyTooLarge: 413
        case .lengthRequired: 411
        case .notImplemented: 501
        }
    }
}

/// Inkrementeller Parser für genau eine HTTP/1.1-Anfrage.
public struct HTTPRequestParser: Sendable {
    public let limits: HTTPLimits
    private var buffer = Data()
    private var head: (method: String, path: String, query: [String: String], headers: [String: String], bodyLength: Int)?

    public init(limits: HTTPLimits = .standard) {
        self.limits = limits
    }

    /// Der Kopf der Anfrage (ohne Body), sobald er vollständig gelesen ist.
    /// Damit lässt sich die Anmeldung prüfen, bevor der Body gepuffert wird.
    public var headRequest: HTTPRequest? {
        head.map { HTTPRequest(method: $0.method, path: $0.path, query: $0.query, headers: $0.headers) }
    }

    /// Fügt Bytes hinzu. Gibt die fertige Anfrage zurück, sobald sie vollständig ist.
    public mutating func feed(_ data: Data) throws(HTTPParseError) -> HTTPRequest? {
        buffer.append(data)
        if head == nil {
            let separator = Data("\r\n\r\n".utf8)
            guard let range = buffer.range(of: separator) else {
                if buffer.count > limits.maxHeaderBytes { throw .headerTooLarge }
                return nil
            }
            if range.lowerBound > limits.maxHeaderBytes { throw .headerTooLarge }
            let headData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer = buffer.subdata(in: range.upperBound..<buffer.endIndex)
            head = try Self.parseHead(headData, limits: limits)
        }
        guard let head else { return nil }
        if buffer.count > head.bodyLength {
            // Mehr Bytes als angekündigt (z. B. Pipelining): nicht unterstützt.
            throw .badRequest
        }
        guard buffer.count == head.bodyLength else { return nil }
        return HTTPRequest(method: head.method, path: head.path, query: head.query, headers: head.headers, body: buffer)
    }

    private static func parseHead(_ data: Data, limits: HTTPLimits) throws(HTTPParseError)
        -> (method: String, path: String, query: [String: String], headers: [String: String], bodyLength: Int) {
        guard let text = String(data: data, encoding: .utf8) else { throw .badRequest }
        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { throw .badRequest }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0" else { throw .badRequest }
        let method = String(parts[0])
        guard ["GET", "POST"].contains(method) else { throw .notImplemented }
        let target = String(parts[1])
        guard target.hasPrefix("/"), target.count <= 2048 else { throw .badRequest }

        guard lines.count - 1 <= limits.maxHeaderCount else { throw .headerTooLarge }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw .badRequest }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
                throw .badRequest
            }
            // Doppelte sicherheitsrelevante Header sind nicht erlaubt.
            if headers[name] != nil, ["host", "content-length", "origin", "transfer-encoding", "sec-fetch-site"].contains(name) {
                throw .badRequest
            }
            headers[name] = value
        }
        if headers["transfer-encoding"] != nil { throw .notImplemented }

        var bodyLength = 0
        if let cl = headers["content-length"] {
            guard let n = Int(cl), n >= 0, cl.allSatisfy(\.isNumber) else { throw .badRequest }
            guard n <= limits.maxBodyBytes else { throw .bodyTooLarge }
            bodyLength = n
        } else if method == "POST" {
            throw .lengthRequired
        }

        let (path, query) = splitTarget(target)
        return (method, path, query, headers, bodyLength)
    }

    static func splitTarget(_ target: String) -> (String, [String: String]) {
        guard let q = target.firstIndex(of: "?") else { return (target, [:]) }
        let path = String(target[..<q])
        var query: [String: String] = [:]
        for pair in target[target.index(after: q)...].split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(kv[0]).removingPercentEncoding ?? String(kv[0])
            let value = kv.count > 1 ? (String(kv[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "") : ""
            if query[key] == nil { query[key] = value }
        }
        return (path, query)
    }
}

public struct HTTPResponse: Sendable, Equatable {
    public var status: Int
    public var body: Data
    public var contentType: String?

    public init(status: Int, body: Data = Data(), contentType: String? = nil) {
        self.status = status
        self.body = body
        self.contentType = contentType
    }

    public static func json(_ data: Data, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, body: data, contentType: data.isEmpty ? nil : "application/json")
    }

    public static let ok = HTTPResponse(status: 200)
    public static let noContent = HTTPResponse(status: 204)
    public static let unauthorized = HTTPResponse(status: 401)
    public static let forbidden = HTTPResponse(status: 403)
    public static let notFound = HTTPResponse(status: 404)

    public static func reason(for status: Int) -> String {
        switch status {
        case 200: "OK"
        case 204: "No Content"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 408: "Request Timeout"
        case 411: "Length Required"
        case 413: "Content Too Large"
        case 422: "Unprocessable Content"
        case 431: "Request Header Fields Too Large"
        case 501: "Not Implemented"
        case 503: "Service Unavailable"
        default: "Status"
        }
    }

    /// Serialisiert die Antwort. Die Verbindung wird danach immer geschlossen.
    public func serialized() -> Data {
        var head = "HTTP/1.1 \(status) \(Self.reason(for: status))\r\n"
        if let contentType { head += "Content-Type: \(contentType)\r\n" }
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var data = Data(head.utf8)
        data.append(body)
        return data
    }
}
