import Foundation

/// Das globale Kürzel, das der Karte den Tastatur-Fokus gibt. Standard: ⌃⌥Leertaste.
///
/// Änderbar über die Datei `hotkey` im Datenordner (`~/.claudekarte/hotkey`), z. B.
/// `ctrl+opt+space`, `ctrl+cmd+k` oder `off`. Erlaubt sind Leertaste, Buchstaben und Ziffern
/// mit mindestens ⌃ oder ⌘ (nur ⌥ bzw. ⌥⇧ lässt macOS für globale Kürzel nicht mehr zu).
public struct HotKeySpec: Sendable, Equatable {
    /// Virtueller Tastencode (ANSI-Belegung, wie `kVK_*` in Carbon).
    public var keyCode: UInt32
    public var control = false
    public var option = false
    public var command = false
    public var shift = false
    var keyName: String

    public static let standard = HotKeySpec(keyCode: 49, control: true, option: true, keyName: "space")
    public static let fileName = "hotkey"

    /// Carbon-Modifikatoren für `RegisterEventHotKey` (`cmdKey`, `shiftKey`, `optionKey`, `controlKey`).
    public var carbonModifiers: UInt32 {
        (command ? 0x0100 : 0) | (shift ? 0x0200 : 0) | (option ? 0x0800 : 0) | (control ? 0x1000 : 0)
    }

    /// Anzeige wie in macOS-Menüs, z. B. „⌃⌥␣".
    public var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
            + (keyName == "space" ? "␣" : keyName.uppercased())
    }

    static let keyCodes: [String: UInt32] = [
        "space": 49,
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38,
        "k": 40, "n": 45, "m": 46,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29,
    ]

    public enum ParseResult: Sendable, Equatable {
        case hotKey(HotKeySpec)
        case off
        case invalid
    }

    /// Liest eine Beschreibung wie `ctrl+opt+space` (Groß-/Kleinschreibung egal, Leerraum erlaubt).
    public static func parse(_ text: String) -> ParseResult {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned == "off" { return .off }
        let parts = cleaned.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2, parts.count <= 5, let last = parts.last, let code = keyCodes[last] else { return .invalid }
        var spec = HotKeySpec(keyCode: code, keyName: last)
        for part in parts.dropLast() {
            switch part {
            case "ctrl", "control", "⌃": guard !spec.control else { return .invalid }; spec.control = true
            case "opt", "option", "alt", "⌥": guard !spec.option else { return .invalid }; spec.option = true
            case "cmd", "command", "⌘": guard !spec.command else { return .invalid }; spec.command = true
            case "shift", "⇧": guard !spec.shift else { return .invalid }; spec.shift = true
            default: return .invalid
            }
        }
        guard spec.control || spec.command else { return .invalid }
        return .hotKey(spec)
    }

    /// Kürzel aus dem Datenordner; ohne Datei der Standard. Ungültiger Inhalt: Standard und `invalid = true`.
    public static func load(directory: URL) -> (spec: HotKeySpec?, invalid: Bool) {
        let url = directory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url, options: .uncached), data.count <= 256,
              let text = String(data: data, encoding: .utf8) else {
            return (standard, FileManager.default.fileExists(atPath: url.path))
        }
        switch parse(text) {
        case .hotKey(let spec): return (spec, false)
        case .off: return (nil, false)
        case .invalid: return (standard, true)
        }
    }
}
