import Foundation

/// Arbeitsordner, deren Sitzungen die Karte nicht anzeigt (z. B. die Agenten von OpenBot).
///
/// OpenBot startet seine Agenten als eigene `claude`-Prozesse; sie laden die globalen Hooks und würden
/// sonst bei jeder Nachricht eine Karte und einen Status auslösen. Der Vergleich geht über ganze
/// Pfadteile: `~/OpenBot/Agents/x` gehört dazu, `~/OpenBotNotizen` nicht.
public struct IgnoredProjects: Sendable, Equatable {
    public let prefixes: [String]

    public init(prefixes: [String]) {
        self.prefixes = prefixes.map { Self.normalize($0) }
    }

    public static let none = IgnoredProjects(prefixes: [])

    /// `~/OpenBot` (Agenten unter `Agents/`, gemeinsamer Ordner `Shared/`).
    public static func standard(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> IgnoredProjects {
        IgnoredProjects(prefixes: [home.appendingPathComponent("OpenBot").path])
    }

    public func contains(cwd: String?) -> Bool {
        guard let cwd, !prefixes.isEmpty else { return false }
        let path = Self.normalize(cwd)
        return prefixes.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    private static func normalize(_ path: String) -> String {
        var result = URL(fileURLWithPath: path).standardizedFileURL.path
        while result.count > 1, result.hasSuffix("/") { result.removeLast() }
        return result
    }
}
