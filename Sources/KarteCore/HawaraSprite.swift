import Foundation

/// Der Claude-Code-Hawara: die Pixel-Figur im Menüleisten-Symbol und in den App-Icons.
///
/// Raster und Bilder 1:1 aus `design/hawara/Hawara.dc.html` (`renderVals`): Körper meist Spalten 2–13 × Zeilen 0–7,
/// Arme in den Spalten 0–1 und 14–15 (je 2 Zeilen hoch), Beine in den Spalten 3, 5, 10 und 12 ab Zeile 8,
/// Augen als Löcher in Spalte 4 und gespiegelt in Spalte 11. Das Grundraster umfasst die Zeilen −1…9.
/// Bei „Frage“ liegt rechts die Karte (Spalten 16–20), im Schlaf steigen Z rechts neben der Figur auf.
///
/// Rein und ohne AppKit: Die App macht aus einem `Frame` ein Bild, das Icon-Skript ebenso.
/// Diese Datei hängt von nichts anderem in KarteCore ab (`scripts/app-icons.sh` übersetzt sie allein mit).
public enum HawaraSprite {
    public enum State: String, CaseIterable, Sendable {
        case idle = "ruhe"
        case sleeping = "schlaf"
        case working = "arbeitet"
        /// Frage oder Freigabe wartet.
        case waiting = "frage"
        case done = "fertig"
        case error = "fehler"
        /// Arme hoch (nur App-Icon D).
        case reaching = "hoch"
    }

    public enum Eyes: String, Sendable {
        case open = "auf", closed = "zu", blink = "blinzeln", down = "unten", up = "oben", happy = "froh", cross = "x"

        /// Löcher des linken Auges; das rechte ist gespiegelt (x → 15 − x).
        public var holes: [Pixel] {
            switch self {
            case .open: [Pixel(4, 2), Pixel(4, 3)]
            case .closed: [Pixel(4, 3), Pixel(5, 3)]
            case .blink: [Pixel(4, 3)]
            case .down: [Pixel(4, 3), Pixel(4, 4)]
            case .up: [Pixel(4, 1), Pixel(4, 2)]
            case .happy: [Pixel(4, 2), Pixel(3, 3), Pixel(5, 3)]
            case .cross: [Pixel(3, 1), Pixel(5, 1), Pixel(4, 2), Pixel(3, 3), Pixel(5, 3)]
            }
        }
    }

    public struct Pixel: Hashable, Sendable, Comparable, CustomStringConvertible {
        public var x: Int
        public var y: Int
        public init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
        public static func < (a: Pixel, b: Pixel) -> Bool { (a.y, a.x) < (b.y, b.x) }
        public var description: String { "(\(x),\(y))" }
    }

    public struct Rect: Hashable, Sendable {
        public var x: Int, y: Int, width: Int, height: Int
    }

    /// Ein Bild der Figur. Koordinaten in Rasterpixeln, y nach unten.
    public struct Frame: Hashable, Sendable {
        public var state: State
        /// 16 Spalten, bei „Frage“ 21 und im Schlaf 22.
        public var columns: Int
        public var rows: ClosedRange<Int> { HawaraSprite.rows }
        /// Pixel der Figur (Schwarz/Weiß bzw. Orange bei „Frage“).
        public var figure: Set<Pixel>
        public var eyes: Eyes
        /// Versatz nach oben beim Hüpfen (−1) oder 0.
        public var dy: Int
        /// Die Karte (weiß mit dünnem Rand) bei „Frage“, sonst `nil`.
        public var card: Rect?
        /// Das „!“ auf der Karte (Akzentfarbe).
        public var mark: [Pixel]
        /// Je ein aufsteigendes Z in Akzentfarbe. Eine leere Liste steht für ein verschwundenes Z.
        public var sleepMarks: [[Pixel]]
        /// Die Figur ist orange statt in der Schablonenfarbe.
        public var isAccent: Bool { state == .waiting }
        /// Reine Schablonen färbt macOS beim Zeichnen der Menüleiste ein.
        public var isTemplate: Bool { !isAccent && sleepMarks.isEmpty }
    }

    /// Sichtbare Zeilen.
    public static let rows = -1...9
    public static let rowCount = 11
    /// Ein Takt außerhalb des Schlafs.
    public static let tick: TimeInterval = 0.15
    /// Ein Bild der Schlafanimation.
    public static let sleepTick: TimeInterval = 0.4
    /// So lange hüpft die Figur nach einem Stop.
    public static let doneDuration: TimeInterval = 3
    /// Akzentfarbe (#D97757).
    public static let accent: (r: UInt8, g: UInt8, b: UInt8) = (0xD9, 0x77, 0x57)

    /// Drei Z steigen auf leicht versetzten Bahnen auf, wachsen, schrumpfen und verschwinden.
    private static let sleepPaths: [[[Pixel]]] = {
        let small = [".##", ".#.", "##."]
        let medium = ["####", "..#.", ".#..", "####"]
        let large = ["#####", "...#.", "..#..", ".#...", "#####"]
        let glyphs = [small, medium, large, large, medium, small]
        // Die sichtbaren Buchstaben liegen in jedem Bild mindestens eine freie Zeile auseinander.
        let origins = [
            [(14, 7), (17, 5), (17, 3), (17, 1), (18, 0), (19, -1)],
            [(15, 7), (17, 6), (17, 4), (17, 1), (18, -1), (19, -1)],
            [(16, 7), (17, 5), (17, 4), (17, 1), (18, 0), (19, 0)],
        ]
        return origins.map { path in
            let visible = zip(path, glyphs).map { origin, glyph in
                glyph.enumerated().flatMap { row, line in
                    line.enumerated().compactMap { column, cell in
                        cell == "#" ? Pixel(origin.0 + column, origin.1 + row) : nil
                    }
                }
            }
            return [[]] + visible + [[], []]
        }
    }()

    /// Bild zum Takt `t` im Zustand `state`, genau wie `renderVals` der Vorlage.
    public static func frame(_ state: State, t: Int) -> Frame {
        var dy = 0, eyes = Eyes.open, armL = 4, armR = 4, legs = [2, 2, 2, 2]
        var cardY: Int?
        let blink = t % 24 == 23
        var sleepMarks: [[Pixel]] = []
        switch state {
        case .idle:
            if blink { eyes = .blink }
        case .sleeping:
            eyes = .closed
            sleepMarks = sleepPaths.enumerated().map { index, path in
                path[(max(0, t) % path.count + index * 3) % path.count]
            }
        case .working:
            let f = (t / 2) % 2
            armL = f == 1 ? 3 : 5
            armR = f == 1 ? 5 : 3
            legs = f == 1 ? [2, 1, 2, 1] : [1, 2, 1, 2]
            eyes = .down
        case .waiting:
            let y = [-1, 1, 3, 1][(t / 2) % 4]
            cardY = y
            armR = y + 2
            if blink { eyes = .blink }
        case .done:
            let p = t % 8
            dy = p >= 1 && p <= 3 ? -1 : 0
            armL = dy != 0 ? 2 : 3
            armR = armL
            eyes = .happy
        case .error:
            armL = 6
            armR = 6
            eyes = .cross
        case .reaching:
            armL = -1
            armR = -1
            eyes = .up
        }
        var g = Set<Pixel>()
        for y in 0..<8 {
            for x in 2..<14 { g.insert(Pixel(x, y + dy)) }
        }
        for y in 0..<2 {
            g.insert(Pixel(0, armL + y + dy)); g.insert(Pixel(1, armL + y + dy))
            g.insert(Pixel(14, armR + y + dy)); g.insert(Pixel(15, armR + y + dy))
        }
        for (i, x) in [3, 5, 10, 12].enumerated() {
            for y in 0..<legs[i] { g.insert(Pixel(x, 8 + y + dy)) }
        }
        for p in eyes.holes {
            g.remove(Pixel(p.x, p.y + dy))
            g.remove(Pixel(15 - p.x, p.y + dy))
        }
        let columns = state == .sleeping ? 22 : (state == .waiting ? 21 : 16)
        // Wie die Vorlage: nur was im Raster liegt, wird gezeichnet.
        g = g.filter { rows.contains($0.y) && (0..<columns).contains($0.x) }
        var card: Rect?
        var mark: [Pixel] = []
        if let y = cardY {
            card = Rect(x: 16, y: y, width: 5, height: 6)
            mark = [Pixel(18, y + 1), Pixel(18, y + 2), Pixel(18, y + 4)]
        }
        return Frame(state: state, columns: columns, figure: g, eyes: eyes, dy: dy, card: card, mark: mark, sleepMarks: sleepMarks)
    }

    /// Erster Takt nach `t`, an dem sich das Bild ändert; `nil`, wenn es sich nie ändert.
    /// Damit läuft der Timer der Menüleiste nur, wenn sich wirklich etwas bewegt.
    public static func nextChange(_ state: State, after t: Int) -> Int? {
        let now = frame(state, t: t)
        // Das Suchfenster umfasst auch den längsten Durchlauf (24 Takte beim Blinzeln).
        for n in (t + 1)...(t + 24) where frame(state, t: n) != now { return n }
        return nil
    }

    /// Welcher Zustand angezeigt wird. Vorrang von Frage, Fehler und Arbeit vor dem Schlaf.
    ///
    /// - Parameters:
    ///   - waiting: Eine Karte ist offen oder eine Sitzung wartet (`MenuModel.isWaiting`).
    ///   - serverError: Der lokale Server läuft nicht.
    ///   - working: Mindestens eine Sitzung arbeitet.
    ///   - lastStop: Zeit des letzten Stop (Claude ist fertig geworden).
    ///   - sleepDue: Die Ruhezeit seit dem letzten Hook ist abgelaufen.
    public static func state(waiting: Bool, serverError: Bool, working: Bool, lastStop: Date?, now: Date,
                             sleepDue: Bool = false) -> State {
        if waiting { return .waiting }
        if serverError { return .error }
        if working { return .working }
        if sleepDue { return .sleeping }
        if let lastStop, now >= lastStop, now.timeIntervalSince(lastStop) < doneDuration { return .done }
        return .idle
    }
}
