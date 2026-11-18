import Foundation

/// Küche (Sous Chef): Besetzung der Brigade aus `~/.claude/sous-chef/brigade.json`.
///
/// Die App liest die Datei nur. Geschrieben wird sie ausschließlich von `kueche/anrichten.py`
/// (das auch Agents, Skills und `model`/`advisorModel` in settings.json setzt); die App ruft das
/// Skript mit einem `KuecheCommand` auf.
public struct Brigade: Sendable, Equatable {
    public enum Role: String, CaseIterable, Sendable {
        case berater, chefkoch, sous, koch, commis, pruefer, codex

        public var title: String {
            switch self {
            case .berater: "Berater"
            case .chefkoch: "Chefkoch"
            case .sous: "Sous Chef"
            case .koch: "Koch"
            case .commis: "Commis"
            case .pruefer: "Prüfer"
            case .codex: "Codex"
            }
        }

        /// Wofür die Rolle da ist (Hinweis im Menü).
        public var purpose: String {
            switch self {
            case .berater: "advisorModel: wird bei Problemen gefragt"
            case .chefkoch: "plant in /sous-chef"
            case .sous: "Hauptmodell der Sitzung"
            case .koch: "Agent koch: schreibt viel"
            case .commis: "Agent commis: liest viel, nur lesen"
            case .pruefer: "Agent pruefer: prüft die Abnahme"
            case .codex: "übernimmt abgegebene Bons"
            }
        }

        /// Wählbare Aufwände pro Rolle.
        public var efforts: [String] {
            switch self {
            case .berater: []
            case .sous: ["low", "medium", "high", "xhigh"]
            case .codex: ["low", "medium", "high", "xhigh", "max", "ultra"]
            default: Brigade.efforts
            }
        }

        /// Vorgeschlagene Modelle. Beim Berater zusätzlich „aus“.
        public var models: [String] {
            switch self {
            case .berater: Brigade.aliases + [Brigade.advisorOff]
            case .codex: Brigade.codexModels
            default: Brigade.aliases
            }
        }

        func modelLabel(_ model: String) -> String {
            self == .codex ? model : Brigade.modelLabel(model)
        }
    }

    public struct Cast: Sendable, Equatable {
        public var model: String
        public var effort: String

        public init(model: String, effort: String) {
            self.model = model
            self.effort = effort
        }
    }

    public struct Preset: Sendable, Equatable {
        public var name: String
        public var fixed: Bool
        public var roles: [Role: Cast]
    }

    public static let aliases = ["fable", "opus", "sonnet", "haiku"]
    public static let efforts = ["low", "medium", "high", "xhigh", "max"]
    public static let advisorOff = "off"
    public static let codexDefault = Cast(model: "gpt-6.2-sol", effort: "high")

    /// Die guten Codex-Modelle zum Anklicken (Stand `~/.codex/models_cache.json`, nur sichtbare). Das Menü hängt
    /// zusätzlich an, was die Codex-Modellliste und die config.toml auf diesem Mac kennen. „ultra“ kennt GPT-6-Luna und
    /// GPT-5.6-Luna nicht; dann meldet Codex selbst den Fehler.
    public static let codexModels = [
        "gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-sol", "gpt-6.1-terra",
        "gpt-6-sol", "gpt-6-astra", "gpt-6-luna",
        "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna",
    ]

    /// Sichtbare Modelle aus `models_cache.json` (`visibility == "list"`), in der Reihenfolge der Datei.
    public static func codexModels(inCache json: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { entry in
            guard entry["visibility"] as? String == "list", let slug = entry["slug"] as? String,
                  isCodexModelID(slug) else { return nil }
            return slug
        }
    }
    /// Name der Besetzung, die zu keinem Preset passt (reserviert).
    public static let custom = "Eigenes"
    public static let maxNameLength = 40

    public var roles: [Role: Cast]
    public var presets: [Preset]

    public init(roles: [Role: Cast], presets: [Preset]) {
        self.roles = roles
        self.presets = presets
    }

    /// Liest brigade.json (Version 1). Ältere Besetzungen bekommen den Codex-Standard.
    public static func parse(_ data: Data) -> Brigade? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["version"] as? NSNumber)?.intValue == 1,
              let roles = castMap(object["rollen"]),
              let list = object["presets"] as? [[String: Any]] else { return nil }
        var presets: [Preset] = []
        for entry in list {
            guard let name = entry["name"] as? String, let fixed = entry["fest"] as? Bool, let cast = castMap(entry["rollen"]) else { return nil }
            presets.append(Preset(name: name, fixed: fixed, roles: cast))
        }
        return Brigade(roles: roles, presets: presets)
    }

    private static func castMap(_ value: Any?) -> [Role: Cast]? {
        guard let dict = value as? [String: Any], dict.keys.allSatisfy({ Role(rawValue: $0) != nil }) else { return nil }
        var result: [Role: Cast] = [:]
        for role in Role.allCases {
            if role == .codex, dict[role.rawValue] == nil {
                result[role] = codexDefault
                continue
            }
            guard let entry = dict[role.rawValue] as? [String: Any],
                  let model = entry["modell"] as? String, let effort = entry["aufwand"] as? String else { return nil }
            if role == .codex, !isCodexModelID(model) || !role.efforts.contains(effort) { return nil }
            result[role] = Cast(model: model, effort: effort)
        }
        return result
    }

    public static func isCodexModelID(_ model: String) -> Bool {
        model.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._:\/-]*/) != nil
    }

    /// Liest einen einfachen TOML-Eintrag „model“ vor der ersten Tabelle.
    public static func configuredCodexModel(in config: String) -> String? {
        for line in config.split(whereSeparator: \.isNewline) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("[") { break }
            if let value = text.wholeMatch(of: /model[ \t]*=[ \t]*(?:"([^"]*)"|'([^']*)')[ \t]*(?:#.*)?/),
               let model = (value.1 ?? value.2).map(String.init), isCodexModelID(model) {
                return model
            }
        }
        return nil
    }

    /// Erstes Preset mit genau dieser Besetzung; `nil` heißt „Eigenes".
    public var activePreset: String? {
        presets.first { $0.roles == roles }?.name
    }

    /// „Küche · Ausgewogen" bzw. „Küche · Eigenes".
    public var menuTitle: String { "Küche · " + (activePreset ?? Self.custom) }

    /// Stärke eines Modells (Haiku 1 … Fable 4); unbekannt `nil`.
    public static func rank(_ model: String) -> Int? {
        let m = model.lowercased()
        for (name, rank) in [("haiku", 1), ("sonnet", 2), ("opus", 3), ("fable", 4), ("mythos", 4)]
        where m == name || m.hasPrefix("claude-" + name) {
            return rank
        }
        return nil
    }

    /// Hinweise wie im Skript: Ein schwächerer Berater wird von Claude Code nicht genutzt.
    public var warnings: [String] {
        guard let advisor = roles[.berater]?.model, advisor != Self.advisorOff, let main = roles[.sous]?.model,
              let a = Self.rank(advisor), let m = Self.rank(main), a < m else { return [] }
        return ["Berater \(Self.modelLabel(advisor)) ist schwächer als der Sous Chef (\(Self.modelLabel(main))) und wird nicht genutzt"]
    }

    /// „Fable 5.2", „Opus 5.5", „aus"; volle IDs bleiben, wie sie sind.
    public static func modelLabel(_ model: String) -> String {
        switch model {
        case "fable": "Fable 5.2"
        case "opus": "Opus 5.5"
        case "sonnet": "Sonnet 5.5"
        case "haiku": "Haiku 5.5"
        case advisorOff: "aus"
        default: model
        }
    }

    public static func effortLabel(_ effort: String) -> String {
        switch effort {
        case "low": "niedrig"
        case "medium": "mittel"
        case "high": "hoch"
        case "xhigh": "sehr hoch"
        case "ultra": "äußerst hoch"
        case "max": "maximal"
        default: effort
        }
    }

    /// „Sous Chef: Sonnet 5.5 · mittel", beim Berater ohne Aufwand.
    public func roleTitle(_ role: Role) -> String {
        guard let cast = roles[role] else { return role.title }
        let effort = role.efforts.isEmpty ? "" : " · " + Self.effortLabel(cast.effort)
        return "\(role.title): \(role.modelLabel(cast.model))\(effort)"
    }

    /// Eigenes Preset mit diesem Namen (Groß-/Kleinschreibung egal): Speichern würde es überschreiben.
    public func customPreset(named raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return presets.first { !$0.fixed && $0.name.caseInsensitiveCompare(name) == .orderedSame }?.name
    }

    /// Prüft einen neuen Preset-Namen wie das Skript; Fehlertext oder `nil`, wenn er passt.
    public func nameProblem(_ raw: String, renaming old: String? = nil) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Der Name darf nicht leer sein." }
        // Wie Python (len): Unicode-Zeichen, nicht Grapheme.
        if name.unicodeScalars.count > Self.maxNameLength { return "Höchstens \(Self.maxNameLength) Zeichen." }
        if name.hasPrefix("-") { return "Der Name darf nicht mit „-“ beginnen." }
        if name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format }) {
            return "Der Name enthält Steuerzeichen."
        }
        if name.caseInsensitiveCompare(Self.custom) == .orderedSame { return "„\(Self.custom)“ ist reserviert." }
        if let existing = presets.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            if existing.fixed { return "„\(existing.name)“ ist ein festes Preset." }
            if let old, existing.name.caseInsensitiveCompare(old) != .orderedSame { return "„\(existing.name)“ gibt es schon." }
        }
        return nil
    }

    /// `~/.claude/sous-chef/brigade.json` (bzw. unter `CLAUDE_CONFIG_DIR`).
    public static func fileURL(claudeDirectory: URL) -> URL {
        claudeDirectory.appendingPathComponent("sous-chef", isDirectory: true).appendingPathComponent("brigade.json")
    }
}

/// Ein Aufruf von `kueche/anrichten.py` aus dem Menü. Schreibt immer (`--apply --yes`): Der Klick im Menü ist die Bestätigung.
public enum KuecheCommand: Sendable, Equatable {
    case preset(String)
    case role(Brigade.Role, model: String?, effort: String?)
    case save(String)
    case rename(String, to: String)
    case delete(String)

    /// Argumente nach `anrichten.py` (ohne Shell, jedes Argument einzeln).
    public func arguments(claudeDirectory: String) -> [String] {
        var args = ["--claude-dir", claudeDirectory]
        switch self {
        case .preset(let name): args += ["preset", name]
        case .role(let role, let model, let effort):
            args += ["rolle", role.rawValue]
            if let model { args += ["--modell", model] }
            if let effort { args += ["--aufwand", effort] }
        case .save(let name): args += ["speichern", name.trimmingCharacters(in: .whitespacesAndNewlines)]
        case .rename(let old, let new): args += ["umbenennen", old, new.trimmingCharacters(in: .whitespacesAndNewlines)]
        case .delete(let name): args += ["loeschen", name]
        }
        return args + ["--apply", "--yes"]
    }
}

/// Inhalt des Untermenüs „Küche · <Preset>" (rein und testbar; die App baut daraus das `NSMenu`).
public struct KuecheMenu: Sendable, Equatable {
    public struct Choice: Sendable, Equatable {
        public var title: String
        public var isOn: Bool
        public var isEnabled: Bool
        public var command: KuecheCommand?
    }

    public struct RoleMenu: Sendable, Equatable {
        public var role: Brigade.Role
        public var title: String
        public var models: [Choice]
        public var efforts: [Choice]
        public var canEnterModel: Bool
        /// Statt der Aufwände (Berater): warum es keine gibt.
        public var effortNote: String?
    }

    public var title: String
    public var presets: [Choice]
    /// Eigene Presets (umbenennen, löschen).
    public var customPresets: [String]
    public var roles: [RoleMenu]
    public var warnings: [String]
    public var isBusy: Bool

    public static let note = "Sofort: Agents, Skills, Berater an/aus · Berater-Modell nach /clear · Sous Chef ab der nächsten Sitzung"

    public static func make(brigade: Brigade, busy: Bool, configuredCodexModel: String? = nil,
                            availableCodexModels: [String] = []) -> KuecheMenu {
        let active = brigade.activePreset
        var presets = brigade.presets.map {
            Choice(title: $0.name, isOn: $0.name == active, isEnabled: !busy, command: .preset($0.name))
        }
        if active == nil {
            presets.append(Choice(title: Brigade.custom, isOn: true, isEnabled: false, command: nil))
        }
        let roles = Brigade.Role.allCases.map { role -> RoleMenu in
            let cast = brigade.roles[role]
            var modelNames = role.models
            if role == .codex {
                for extra in availableCodexModels + [configuredCodexModel].compactMap({ $0 }) where !modelNames.contains(extra) {
                    modelNames.append(extra)
                }
            }
            if let current = cast?.model, !modelNames.contains(current) { modelNames.append(current) }
            let models = modelNames.map {
                Choice(title: role.modelLabel($0), isOn: $0 == cast?.model, isEnabled: !busy,
                       command: $0 == cast?.model ? nil : .role(role, model: $0, effort: nil))
            }
            let efforts = role.efforts.map {
                Choice(title: Brigade.effortLabel($0), isOn: $0 == cast?.effort, isEnabled: !busy,
                       command: $0 == cast?.effort ? nil : .role(role, model: nil, effort: $0))
            }
            return RoleMenu(role: role, title: brigade.roleTitle(role), models: models, efforts: efforts,
                            canEnterModel: role == .codex && !busy,
                            effortNote: role.efforts.isEmpty ? "Aufwand legt Claude Code fest" : nil)
        }
        return KuecheMenu(title: brigade.menuTitle + (busy ? " (richtet an …)" : ""), presets: presets,
                          customPresets: brigade.presets.filter { !$0.fixed }.map(\.name), roles: roles,
                          warnings: brigade.warnings, isBusy: busy)
    }
}

extension UsageLog {
    /// Kosten und Tokens je Modellfamilie (Fable, Opus, Sonnet, Haiku, Andere) ab `since`,
    /// doppelte Einträge zählen einmal; nach Kosten absteigend.
    public static func modelShares(_ records: [TokenUsageRecord], since: Date) -> [(family: String, cost: Double, tokens: Int)] {
        var seen = Set<String>()
        var totals: [String: (cost: Double, tokens: Int)] = [:]
        for r in records where r.date >= since {
            if let key = r.key, !seen.insert(key).inserted { continue }
            let family = Self.family(r.model)
            var t = totals[family] ?? (0, 0)
            t.cost += cost(of: r) ?? 0
            t.tokens += r.tokens
            totals[family] = t
        }
        return totals.map { (family: $0.key, cost: $0.value.cost, tokens: $0.value.tokens) }
            .sorted { ($0.cost, $0.tokens, $1.family) > ($1.cost, $1.tokens, $0.family) }
    }

    /// „Fable", „Opus", „Sonnet", „Haiku" oder „Andere".
    public static func family(_ model: String?) -> String {
        let m = (model ?? "").lowercased()
        for (needle, name) in [("fable", "Fable"), ("mythos", "Fable"), ("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku")]
        where m.contains(needle) {
            return name
        }
        return "Andere"
    }
}

extension StatsText {
    /// Beginn der Woche (Montag 0:00 Ortszeit).
    public static func weekStart(_ now: Date, timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        return calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
    }

    /// „Diese Woche: Opus 62 % · Sonnet 30 % · Haiku 8 %" (Anteil an den geschätzten Kosten;
    /// ohne bekannte Preise nach Tokens). Anteile unter 0,5 % fallen weg; Modelle mit Tokens, aber ohne Preis,
    /// stehen am Ende als „… ohne Preis".
    public static func weekLine(_ shares: [(family: String, cost: Double, tokens: Int)]) -> String {
        let cost = shares.reduce(0) { $0 + $1.cost }
        let tokens = shares.reduce(0) { $0 + $1.tokens }
        guard cost > 0 || tokens > 0 else { return "Diese Woche: noch keine Einträge" }
        let parts = shares.compactMap { s -> String? in
            let share = cost > 0 ? s.cost / cost : Double(s.tokens) / Double(tokens)
            let percent = Int((share * 100).rounded())
            return percent > 0 ? "\(s.family) \(percent) %" : nil
        }
        let unpriced = cost > 0 ? shares.filter { $0.cost == 0 && $0.tokens > 0 }.map { "\($0.family) ohne Preis" } : []
        return "Diese Woche: " + (parts + unpriced).joined(separator: " · ")
    }
}
