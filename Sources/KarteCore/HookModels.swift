import Foundation

/// Die Hook-Ereignisse, die ClaudeKarte versteht (Namen laut Claude-Code-Doku).
public enum HookEvent: String, Sendable, CaseIterable, Codable {
    case permissionRequest = "PermissionRequest"
    case preToolUse = "PreToolUse"
    case postToolUse = "PostToolUse"
    case notification = "Notification"
    case stop = "Stop"
    case sessionStart = "SessionStart"
    case sessionEnd = "SessionEnd"
    case userPromptSubmit = "UserPromptSubmit"
    /// Aufgabenliste (v3): neue bzw. erledigte Aufgabe.
    case taskCreated = "TaskCreated"
    case taskCompleted = "TaskCompleted"
}

public enum HookInputError: Error, Equatable, Sendable {
    case notJSONObject
    case missingField(String)
    case invalidField(String)
    case unknownEvent(String)
}

/// Eingabe eines Hooks, so wie Claude Code sie als POST-Body schickt.
/// Unbekannte Felder werden ignoriert; Pflichtfelder werden streng geprüft.
public struct HookInput: Sendable, Equatable {
    public static let maxIdentifierLength = 256

    public var sessionID: String
    public var event: HookEvent
    public var cwd: String?
    public var transcriptPath: String?
    public var permissionMode: String?
    public var agentID: String?
    public var agentType: String?
    public var toolName: String?
    public var toolInput: JSONValue?
    public var toolUseID: String?
    public var message: String?
    public var title: String?
    public var notificationType: String?
    public var lastAssistantMessage: String?
    public var prompt: String?
    public var reason: String?
    public var source: String?
    /// `PermissionRequest`: Claude Codes Vorschläge für „Immer erlauben" (unverändert, nur Arrays).
    public var permissionSuggestions: JSONValue?
    /// `PostToolUse`: Antwort des Werkzeugs (z. B. die Kennung bei `TaskCreate`).
    public var toolResponse: JSONValue?
    /// `TaskCreated` / `TaskCompleted`: Kennung und Titel der Aufgabe.
    public var taskID: String?
    public var taskSubject: String?

    public init(sessionID: String, event: HookEvent, cwd: String? = nil, transcriptPath: String? = nil,
                permissionMode: String? = nil, agentID: String? = nil, agentType: String? = nil,
                toolName: String? = nil, toolInput: JSONValue? = nil, toolUseID: String? = nil,
                message: String? = nil, title: String? = nil, notificationType: String? = nil,
                lastAssistantMessage: String? = nil, prompt: String? = nil, reason: String? = nil,
                source: String? = nil) {
        self.sessionID = sessionID
        self.event = event
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.permissionMode = permissionMode
        self.agentID = agentID
        self.agentType = agentType
        self.toolName = toolName
        self.toolInput = toolInput
        self.toolUseID = toolUseID
        self.message = message
        self.title = title
        self.notificationType = notificationType
        self.lastAssistantMessage = lastAssistantMessage
        self.prompt = prompt
        self.reason = reason
        self.source = source
    }

    /// Liest und prüft einen Hook-Body.
    public static func parse(_ data: Data) throws(HookInputError) -> HookInput {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let o) = root else {
            throw .notJSONObject
        }
        func optionalString(_ key: String) throws(HookInputError) -> String? {
            guard let v = o[key] else { return nil }
            switch v {
            case .null: return nil
            case .string(let s): return s
            default: throw .invalidField(key)
            }
        }
        func identifier(_ key: String) throws(HookInputError) -> String? {
            guard let s = try optionalString(key) else { return nil }
            guard !s.isEmpty, s.count <= maxIdentifierLength,
                  s.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
                throw .invalidField(key)
            }
            return s
        }
        guard let sessionID = try identifier("session_id") else { throw .missingField("session_id") }
        guard let eventName = try optionalString("hook_event_name") else { throw .missingField("hook_event_name") }
        guard let event = HookEvent(rawValue: eventName) else { throw .unknownEvent(eventName) }

        var input = HookInput(sessionID: sessionID, event: event)
        input.cwd = try optionalString("cwd")
        input.transcriptPath = try optionalString("transcript_path")
        input.permissionMode = try optionalString("permission_mode")
        input.agentID = try identifier("agent_id")
        input.agentType = try optionalString("agent_type")
        input.toolName = try identifier("tool_name")
        input.toolUseID = try identifier("tool_use_id")
        input.message = try optionalString("message")
        input.title = try optionalString("title")
        input.notificationType = try optionalString("notification_type")
        input.lastAssistantMessage = try optionalString("last_assistant_message")
        input.prompt = try optionalString("prompt")
        input.reason = try optionalString("reason")
        input.source = try optionalString("source")
        // Nur zur Anzeige eines Zusatzknopfs: eine unerwartete Form wird ignoriert, nicht abgewiesen.
        if case .array? = o["permission_suggestions"] { input.permissionSuggestions = o["permission_suggestions"] }
        // Aufgabenliste: nur Anzeige, darum nachsichtig (unpassende Formen werden ignoriert).
        input.toolResponse = o["tool_response"]
        input.taskID = TaskProgress.taskID(o["task_id"])
        input.taskSubject = (o["task_subject"] ?? o["subject"])?.stringValue
        if let ti = o["tool_input"] {
            guard case .object = ti else { throw .invalidField("tool_input") }
            input.toolInput = ti
        }
        switch event {
        case .permissionRequest, .preToolUse, .postToolUse:
            guard input.toolName != nil else { throw .missingField("tool_name") }
        default: break
        }
        return input
    }
}

/// Eine Option einer `AskUserQuestion`-Frage.
public struct QuestionOption: Sendable, Equatable, Hashable {
    public var label: String
    public var description: String?
    public init(label: String, description: String? = nil) {
        self.label = label
        self.description = description
    }
}

/// Eine Frage aus `AskUserQuestion.tool_input.questions`.
public struct Question: Sendable, Equatable, Hashable {
    public var question: String
    public var header: String?
    public var options: [QuestionOption]
    public var multiSelect: Bool

    public init(question: String, header: String? = nil, options: [QuestionOption], multiSelect: Bool = false) {
        self.question = question
        self.header = header
        self.options = options
        self.multiSelect = multiSelect
    }

    /// Liest die Fragen aus einem `tool_input` (1–4 Fragen mit je 1–4 Optionen, wie beim Werkzeug).
    /// Ungültige Form: `nil`, dann zeigt die App keine Karte und Claude Code fragt wie gewohnt.
    public static func parseList(from toolInput: JSONValue?) -> [Question]? {
        guard let list = toolInput?["questions"]?.arrayValue, (1...4).contains(list.count) else { return nil }
        var result: [Question] = []
        var seen = Set<String>()
        for item in list {
            guard let text = item["question"]?.stringValue, !text.isEmpty, !seen.contains(text),
                  let opts = item["options"]?.arrayValue, (1...4).contains(opts.count) else { return nil }
            seen.insert(text)
            var options: [QuestionOption] = []
            for opt in opts {
                guard let label = opt["label"]?.stringValue, !label.isEmpty else { return nil }
                options.append(QuestionOption(label: label, description: opt["description"]?.stringValue))
            }
            result.append(Question(question: text, header: item["header"]?.stringValue, options: options,
                                   multiSelect: item["multiSelect"]?.boolValue ?? false))
        }
        return result
    }
}

/// Fertige Antwort-Bodies für Claude Code.
public enum HookReply {
    /// Leerer 2xx-Body: Claude Code macht normal weiter (zeigt z. B. seine eigene Abfrage).
    public static let passThrough = Data()

    public static func permissionAllow() -> Data {
        encode(["hookSpecificOutput": .object([
            "hookEventName": .string("PermissionRequest"),
            "decision": .object(["behavior": .string("allow")]),
        ])])
    }

    /// „Immer erlauben (Projekt)": erlauben und Claude Codes eigene Suggestion unverändert als
    /// `updatedPermissions` zurückgeben (Claude Code schreibt die Regel dann selbst in `.claude/settings.local.json`).
    public static func permissionAllowAlways(suggestion: JSONValue) -> Data {
        encode(["hookSpecificOutput": .object([
            "hookEventName": .string("PermissionRequest"),
            "decision": .object(["behavior": .string("allow"), "updatedPermissions": .array([suggestion])]),
        ])])
    }

    public static func permissionDeny(message: String) -> Data {
        encode(["hookSpecificOutput": .object([
            "hookEventName": .string("PermissionRequest"),
            "decision": .object(["behavior": .string("deny"), "message": .string(message)]),
        ])])
    }

    /// „Stoppen": ablehnen und Claude anhalten (`interrupt` gilt laut Doku nur für `deny`).
    public static func permissionDenyAndStop(message: String) -> Data {
        encode(["hookSpecificOutput": .object([
            "hookEventName": .string("PermissionRequest"),
            "decision": .object(["behavior": .string("deny"), "message": .string(message), "interrupt": .bool(true)]),
        ])])
    }

    /// Frage abbrechen wie Esc in Claude Code: das Werkzeug ablehnen und Claude anhalten
    /// (`continue: false` beendet laut Doku die Verarbeitung, auch bei PreToolUse).
    public static func askCancel() -> Data {
        encode([
            "continue": .bool(false),
            "stopReason": .string("Frage in ClaudeKarte abgebrochen."),
            "hookSpecificOutput": .object([
                "hookEventName": .string("PreToolUse"),
                "permissionDecision": .string("deny"),
                "permissionDecisionReason": .string("Der Nutzer hat die Frage abgebrochen."),
            ]),
        ])
    }

    /// Antwort auf eine `AskUserQuestion`: die ursprünglichen `questions`
    /// unverändert plus `answers` (Frage-Text → Antwort).
    public static func askAnswer(originalInput: JSONValue, answers: [String: String]) -> Data {
        var updated = originalInput.objectValue ?? [:]
        updated["answers"] = .object(answers.mapValues { .string($0) })
        return encode(["hookSpecificOutput": .object([
            "hookEventName": .string("PreToolUse"),
            "permissionDecision": .string("allow"),
            "updatedInput": .object(updated),
        ])])
    }

    static func encode(_ object: [String: JSONValue]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(JSONValue.object(object))) ?? Data()
    }
}
