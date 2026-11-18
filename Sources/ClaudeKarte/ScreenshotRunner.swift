import AppKit
import KarteCore

/// Erzeugt Abbilder aller Demo-Zustände aus dem eigenen Fenster
/// (ohne das Recht „Bildschirmaufnahme") und beendet danach die App.
///
/// Je Zustand zwei Dateien:
/// - `<n>-<name>.png`: das Panel selbst, wie es gezeichnet wird
/// - `<n>-<name>-kontext.png`: das Panel an seiner berechneten Position über einem
///   nachgezeichneten oberen Bildschirmrand mit der echten Notch-Lage (türkis umrandet)
@MainActor
struct ScreenshotRunner {
    let controller: AppController
    let directory: URL

    func run() async {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var report: [String] = []
        let geometry = NotchPanel.currentGeometry()
        report.append("Bildschirm: \(geometry.screenFrame), Notch: \(geometry.notchRect), echte Notch: \(geometry.hasNotch)")
        report.append("Panel-Rahmen: \(controller.notchPanel.frame)")
        let states = AppController.demoEntries.map(\.0)
        for (n, key) in states.enumerated() {
            controller.showDemo(key)
            try? await Task.sleep(for: .milliseconds(1400))
            let name = String(format: "%02d-%@", Self.number(demoIndex: n), key)
            guard let rep = capturePanel() else {
                report.append("\(name): FEHLER beim Abbild")
                continue
            }
            write(rep, to: directory.appendingPathComponent("\(name).png"))
            let bounds = opaqueBounds(rep)
            report.append("\(name): Karte (Pixel) \(bounds.map { "\($0)" } ?? "leer"), Bild \(rep.pixelsWide)x\(rep.pixelsHigh)")
            if let context = contextImage(card: rep, geometry: geometry) {
                write(context, to: directory.appendingPathComponent("\(name)-kontext.png"))
            }
        }
        // Menüleisten-Knopf mit Zahl (3 offene Karten) und der Inhalt des Menüs.
        controller.showDemo("blaettern")
        try? await Task.sleep(for: .milliseconds(900))
        let menuName = String(format: "%02d-menueleiste", Self.menuNumber)
        if let button = controller.statusButton, let rep = captureStatusButton(button) {
            write(rep, to: directory.appendingPathComponent("\(menuName).png"))
            report.append("\(menuName): Knopf \(button.bounds.size), Bild \(button.image?.size ?? .zero), Schablone \(button.image?.isTemplate ?? true), Hinweis \"\(button.toolTip ?? "")\"")
        } else {
            report.append("\(menuName): FEHLER beim Abbild des Menüleisten-Knopfs")
        }
        report += await hawaraShots(number: Self.menuNumber + 1)
        report.append(appIconSheet(to: directory.appendingPathComponent(String(format: "%02d-app-icons.png", Self.menuNumber + 2))))
        if let icons = controller.statusMenu?.items.first(where: { $0.title == "App-Icon" })?.submenu {
            report.append("Menü „App-Icon“: " + icons.items.filter { !$0.isSeparatorItem }.map {
                ($0.state == .on ? "✓ " : "") + $0.title + ($0.image != nil ? " [Bild \(Int($0.image!.size.width)) pt]" : "")
            }.joined(separator: " | "))
        }
        let model = MenuModel.make(store: controller.store)
        report.append("Menü (MenuModel): \(model.pendingCount) offen, Zahl \(model.badge ?? "-"), wartet \(model.isWaiting)")
        for session in model.sessions {
            report.append("  \(session.title)")
            for card in session.cards { report.append("    \(card.isSelected ? "✓" : " ") \(card.title)") }
        }
        // Fokus-Probe: dasselbe takeFocus/releaseFocus wie beim globalen Kürzel (wenige Millisekunden).
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        controller.takeFocus()
        try? await Task.sleep(for: .milliseconds(150))
        let keyWhileFocused = controller.notchPanel.isKeyWindow
        let activeWhileFocused = NSApp.isActive
        let frontWhileFocused = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        controller.releaseFocus()
        try? await Task.sleep(for: .milliseconds(150))
        let activeAfter = NSApp.isActive
        try? await Task.sleep(for: .milliseconds(500))
        report.append("Fokus-Probe: vorn vorher \(front); mit Fokus: Panel Key-Window \(keyWhileFocused), App aktiv \(activeWhileFocused), vorn \(frontWhileFocused); "
            + "nach Abgabe: Panel Key-Window \(controller.notchPanel.isKeyWindow), App aktiv \(activeAfter) (nach 0,5 s \(NSApp.isActive)), "
            + "Key-Window der App \(NSApp.keyWindow.map { "\($0)" } ?? "keins"), vorn \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")")
        // Anmeldung des Standard-Kürzels ohne Bedienungshilfen-Recht (sofort wieder abgemeldet).
        let probe = GlobalHotKey(spec: .standard) {}
        report.append("Kürzel-Probe: RegisterEventHotKey(\(HotKeySpec.standard.display)) = \(probe.status) (0 = noErr), aktiv \(probe.isActive)")
        probe.unregister()

        controller.clearDemo()
        try? await Task.sleep(for: .milliseconds(800))
        if let rep = capturePanel() {
            write(rep, to: directory.appendingPathComponent("99-eingeklappt.png"))
            report.append("99-eingeklappt: Karte (Pixel) \(opaqueBounds(rep).map { "\($0)" } ?? "leer")")
        }
        if ProcessInfo.processInfo.environment["CLAUDEKARTE_KUECHE_PROBE"] == "1" { report += await kuecheProbe() }
        try? report.joined(separator: "\n").appending("\n").write(to: directory.appendingPathComponent("bericht.txt"), atomically: true, encoding: .utf8)
        print("SCREENSHOTS \(directory.path)")
        fflush(stdout)
        NSApp.terminate(nil)
    }

    /// Küche-Probe: klickt im echten Menü ein Preset und eine Rolle an und berichtet, was anrichten.py geschrieben hat.
    /// Nur mit `CLAUDE_CONFIG_DIR` auf einen Testordner (nie das echte `~/.claude`).
    private func kuecheProbe() async -> [String] {
        let real = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").standardizedFileURL.path
        let dir = AppController.claudeDirectory()
        guard ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] != nil, dir.standardizedFileURL.path != real else {
            return ["Küche-Probe: übersprungen (CLAUDE_CONFIG_DIR muss auf einen Testordner zeigen)"]
        }
        var lines: [String] = []
        func kueche() -> NSMenuItem? {
            guard let menu = controller.statusMenu else { return nil }
            controller.menuNeedsUpdate(menu)
            return menu.items.first { $0.title.hasPrefix("Küche") }
        }
        func click(_ path: [String]) async -> Bool {
            var menu = kueche()?.submenu
            for title in path.dropLast() { menu = menu?.items.first { $0.title == title }?.submenu }
            guard let menu, let index = menu.items.firstIndex(where: { $0.title == path.last }) else { return false }
            menu.performActionForItem(at: index)
            for _ in 0..<150 where controller.kuecheBusy { try? await Task.sleep(for: .milliseconds(100)) }
            return true
        }
        func titles(_ item: NSMenuItem?) -> String {
            (item?.submenu?.items ?? []).map { $0.isSeparatorItem ? "—" : ($0.state == .on ? "✓ " : "") + $0.title }.joined(separator: " | ")
        }
        lines.append("Küche-Probe in \(dir.path)")
        lines.append("Menü vorher: \(kueche()?.title ?? "fehlt") → \(titles(kueche()))")
        lines.append("Klick Sparsam: \(await click(["Sparsam"]))")
        lines.append("Menü danach: \(kueche()?.title ?? "fehlt")")
        let sous = kueche()?.submenu?.items.first { $0.title.hasPrefix("Sous Chef") }?.title ?? "fehlt"
        lines.append("Klick \(sous) → hoch: \(await click([sous, "hoch"]))")
        lines.append("Menü danach: \(kueche()?.title ?? "fehlt") → \(titles(kueche()))")
        let berater = kueche()?.submenu?.items.first { $0.title.hasPrefix("Berater") }
        lines.append("Untermenü \(berater?.title ?? "fehlt"): \(titles(berater))")
        for file in ["sous-chef/brigade.json", "settings.json", "agents/commis.md", "skills/sous-chef/SKILL.md"] {
            let text = (try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)) ?? "FEHLT"
            lines.append("--- \(file)\n" + text.split(separator: "\n").prefix(file.hasSuffix(".md") ? 8 : 40).joined(separator: "\n"))
        }
        return lines
    }

    /// Feste Nummern, damit die Bilder in der README nicht verrutschen: die zwölf Demos von v1/v2 sind 01–12,
    /// Menüleiste, Hawara und App-Icons 13–15, alle späteren Demos (v3) ab 20.
    static let menuNumber = 13
    static func number(demoIndex n: Int) -> Int { n < 12 ? n + 1 : n + 8 }

    private func capturePanel() -> NSBitmapImageRep? {
        guard let view = controller.notchPanel.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// Abbild des Menüleisten-Knopfs (`cacheDisplay`) auf einem nachgezeichneten dunklen Menüleisten-Streifen.
    private func captureStatusButton(_ button: NSStatusBarButton, background: NSColor = NSColor(white: 0.16, alpha: 1)) -> NSBitmapImageRep? {
        button.layoutSubtreeIfNeeded()
        guard let raw = button.bitmapImageRepForCachingDisplay(in: button.bounds) else { return nil }
        button.cacheDisplay(in: button.bounds, to: raw)
        let pad: CGFloat = 10, scale: CGFloat = 2
        let size = CGSize(width: button.bounds.width + 2 * pad, height: max(button.bounds.height, 24) + 2 * pad)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        background.setFill()
        CGRect(origin: .zero, size: size).fill()
        raw.draw(in: CGRect(x: pad, y: (size.height - button.bounds.height) / 2, width: button.bounds.width, height: button.bounds.height),
                 from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        return rep
    }

    /// Hawara je Zustand auf heller und dunkler Menüleiste (echter Knopf mit erzwungenem Erscheinungsbild),
    /// eine Übersicht mit allen Bildern vergrößert, und Prüfungen: Kantenglättung, Größe, Kontrast der Karte.
    private func hawaraShots(number: Int) async -> [String] {
        var report: [String] = []
        guard let button = controller.statusButton else { return ["Hawara: FEHLER, kein Menüleisten-Knopf"] }
        // Im Schlaf zeigt Takt 16 drei unterschiedlich große Z mit gut sichtbaren Abständen.
        let states: [(HawaraSprite.State, Int)] = [(.idle, 0), (.working, 0), (.waiting, 0), (.done, 1), (.error, 0), (.sleeping, 16)]
        let bars: [(String, NSAppearance.Name, NSColor)] = [
            ("hell", .aqua, NSColor(srgbRed: 0xE9 / 255, green: 0xE8 / 255, blue: 0xE6 / 255, alpha: 1)),
            ("dunkel", .darkAqua, NSColor(srgbRed: 0x2C / 255, green: 0x2B / 255, blue: 0x2A / 255, alpha: 1)),
        ]
        var strips: [String: NSBitmapImageRep] = [:]
        for (state, t) in states {
            controller.hawaraOverride = (state, t)
            try? await Task.sleep(for: .milliseconds(120))
            for (name, appearance, color) in bars {
                button.appearance = NSAppearance(named: appearance)
                button.needsDisplay = true
                let file = String(format: "%02d-hawara-%@-%@", number, state.rawValue, name)
                if let rep = captureStatusButton(button, background: color) {
                    write(rep, to: directory.appendingPathComponent("\(file).png"))
                    strips["\(state.rawValue)-\(name)"] = rep
                }
            }
            button.appearance = nil
            let image = button.image
            let bitmap = image?.representations.first as? NSBitmapImageRep
            report.append("Hawara \(state.rawValue) (Takt \(t)): Bild \(image?.size ?? .zero) pt, Bitmap \(bitmap.map { "\($0.pixelsWide)x\($0.pixelsHigh)" } ?? "-") px, "
                + "Schablone \(image?.isTemplate ?? false), Alphawerte \(bitmap.map { alphaValues($0, width: spriteWidth(state)) } ?? "-"), "
                + "Hinweis \"\(button.toolTip ?? "")\"")
        }
        controller.hawaraOverride = nil
        report.append(contentsOf: cardContrast(bars: bars.map { ($0.0, $0.2) } + [("weiß (ungünstigster Fall)", .white)]))
        if let sheet = hawaraSheet(strips: strips, states: states.map(\.0)) {
            write(sheet, to: directory.appendingPathComponent(String(format: "%02d-hawara-zustaende.png", number)))
        }
        return report
    }

    /// Die vier App-Icons aus dem Bundle wie in `design/hawara/AppIcons.dc.html`: groß (220 pt Fläche),
    /// im Dock (64 pt) und im Finder (32 pt). Die Fläche ist 824/1024 des ganzen Icons.
    private func appIconSheet(to url: URL) -> String {
        let width: CGFloat = 1320, height: CGFloat = 300, scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return "App-Icons: FEHLER" }
        rep.size = CGSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor(srgbRed: 0xFA / 255, green: 0xF9 / 255, blue: 0xF5 / 255, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: width, height: height).fill()
        let title: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18, weight: .semibold),
                                                    .foregroundColor: NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)]
        var found: [String] = []
        for (i, (key, label)) in AppController.appIcons.enumerated() {
            guard let file = Bundle.main.url(forResource: "AppIcon-\(key)", withExtension: "icns"), let image = NSImage(contentsOf: file) else { continue }
            found.append("\(key) (\(image.representations.map { "\($0.pixelsWide)" }.joined(separator: "/")) px)")
            let x0 = 40 + CGFloat(i) * 320
            for (box, x, y): (CGFloat, CGFloat, CGFloat) in [(220, x0, 24), (64, x0 + 240, 180), (32, x0 + 240, 128)] {
                let full = box * 1024 / 824, inset = (full - box) / 2
                image.draw(in: CGRect(x: x - inset, y: y - inset, width: full, height: full))
            }
            ("\(key) · \(label)" as NSString).draw(at: CGPoint(x: x0, y: 260), withAttributes: title)
        }
        NSGraphicsContext.restoreGraphicsState()
        write(rep, to: url)
        let current = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String) ?? "-"
        return "\(url.deletingPathExtension().lastPathComponent): Icons im Bundle \(found.joined(separator: ", ")); CFBundleIconFile \(current)"
    }

    /// Namen wie in `design/hawara/Main.dc.html`.
    static let hawaraNames: [HawaraSprite.State: NSString] = [
        .idle: "Ruhe", .working: "Arbeitet", .waiting: "Frage / Freigabe", .done: "Fertig", .error: "Fehler", .sleeping: "Schläft",
    ]

    private func spriteWidth(_ state: HawaraSprite.State) -> Int {
        let frame = HawaraSprite.frame(state, t: 0)
        return frame.columns * HawaraImage.devicePixels(for: frame) + 2 * HawaraImage.inset
    }

    /// Verschiedene Alphawerte im Bereich der Figur (ohne die Zahl): {0, 255} heißt keine Kantenglättung.
    private func alphaValues(_ rep: NSBitmapImageRep, width: Int) -> String {
        var seen = Set<Int>()
        for y in 0..<rep.pixelsHigh {
            for x in 0..<min(width, rep.pixelsWide) {
                var p = [Int](repeating: 0, count: 4)
                rep.getPixel(&p, atX: x, y: y)
                seen.insert(p[3])
            }
        }
        return "{" + seen.sorted().map(String.init).joined(separator: ",") + "}"
    }

    /// Kontrast des Kartenrands: äußere Hälfte gegen die Menüleiste, innere gegen das Weiß der Karte (WCAG-Verhältnis).
    private func cardContrast(bars: [(String, NSColor)]) -> [String] {
        let frame = HawaraSprite.frame(.waiting, t: 2)
        guard let rep = HawaraImage.image(frame, badge: nil).representations.first as? NSBitmapImageRep, let card = frame.card else { return [] }
        let d = HawaraImage.devicePixels(for: frame), inset = HawaraImage.inset
        // Rechte Kante der Karte, mittlere Zeile (Bitmap-Zeilen von oben gezählt).
        let row = inset + (card.y + 1 + card.height / 2) * d
        let right = inset + (card.x + card.width) * d
        func pixel(_ x: Int) -> (r: Double, g: Double, b: Double, a: Double) {
            var p = [Int](repeating: 0, count: 4)
            rep.getPixel(&p, atX: x, y: row)
            let a = Double(p[3]) / 255
            // Unvormultipliziert lesen.
            return a == 0 ? (0, 0, 0, 0) : (Double(p[0]) / 255 / a, Double(p[1]) / 255 / a, Double(p[2]) / 255 / a, a)
        }
        func over(_ p: (r: Double, g: Double, b: Double, a: Double), _ bg: (Double, Double, Double)) -> (Double, Double, Double) {
            (p.r * p.a + bg.0 * (1 - p.a), p.g * p.a + bg.1 * (1 - p.a), p.b * p.a + bg.2 * (1 - p.a))
        }
        func luminance(_ c: (Double, Double, Double)) -> Double {
            func l(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * l(c.0) + 0.7152 * l(c.1) + 0.0722 * l(c.2)
        }
        func ratio(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
            let (x, y) = (luminance(a), luminance(b))
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }
        func hex(_ c: (Double, Double, Double)) -> String {
            String(format: "#%02X%02X%02X", Int((c.0 * 255).rounded()), Int((c.1 * 255).rounded()), Int((c.2 * 255).rounded()))
        }
        let outer = pixel(right), inner = pixel(right - 1), inside = pixel(right - 3)
        var lines = ["Karte (Frage, Takt 2): Pixel rechts außen a=\(String(format: "%.2f", outer.a)), innen a=\(String(format: "%.2f", inner.a)), Karte \(hex(over(inside, (0, 0, 0))))"]
        for (name, color) in bars {
            let c = color.usingColorSpace(.sRGB)!
            let bg = (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
            let o = over(outer, bg), i = over(inner, bg), white = over(inside, bg)
            lines.append("Kontrast Karte auf Menüleiste \(name) \(hex(bg)): Rand außen \(hex(o)) zur Leiste \(String(format: "%.2f", ratio(o, bg))):1, "
                + "Rand innen \(hex(i)) zur Karte \(String(format: "%.2f", ratio(i, white))):1, Karte zur Leiste \(String(format: "%.2f", ratio(white, bg))):1")
        }
        return lines
    }

    /// Übersicht wie `design/hawara/Main.dc.html`: je Zustand hell, dunkel und alle Bilder eines Durchlaufs vergrößert.
    private func hawaraSheet(strips: [String: NSBitmapImageRep], states: [HawaraSprite.State]) -> NSBitmapImageRep? {
        let rowHeight: CGFloat = 96, labelWidth: CGFloat = 170, stripWidth: CGFloat = 120
        let width: CGFloat = 1240, height = rowHeight * CGFloat(states.count) + 20
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = CGSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .none
        NSColor(srgbRed: 0xFA / 255, green: 0xF9 / 255, blue: 0xF5 / 255, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: width, height: height).fill()
        let ink = NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)
        let label: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: ink]
        for (i, state) in states.enumerated() {
            let top = height - 10 - rowHeight * CGFloat(i)
            let mid = top - rowHeight / 2
            (Self.hawaraNames[state] ?? state.rawValue as NSString)
                .draw(at: CGPoint(x: 16, y: mid - 9), withAttributes: label)
            var x = labelWidth
            for name in ["hell", "dunkel"] {
                if let strip = strips["\(state.rawValue)-\(name)"] {
                    let w = min(stripWidth, strip.size.width), h = strip.size.height
                    strip.draw(in: CGRect(x: x, y: mid - h / 2, width: w, height: h), from: CGRect(x: 0, y: 0, width: w, height: h),
                               operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                }
                x += stripWidth + 16
            }
            // Alle verschiedenen Bilder eines Durchlaufs (24 Takte), vergrößert.
            var frames: [HawaraSprite.Frame] = []
            for t in 0..<24 where !frames.contains(HawaraSprite.frame(state, t: t)) { frames.append(HawaraSprite.frame(state, t: t)) }
            // Die elf Schlafbilder passen mit kleineren Kacheln in dieselbe Zeile.
            let zoom: CGFloat = state == .sleeping ? 2.5 : 4
            let padding: CGFloat = state == .sleeping ? 4 : 6
            for frame in frames {
                let fw = CGFloat(frame.columns) * zoom, fh = CGFloat(frame.rows.count) * zoom
                guard x + fw < width - 8 else { break }
                let target = CGRect(x: x, y: mid - fh / 2, width: fw, height: fh)
                let box = target.insetBy(dx: -padding, dy: -padding)
                NSColor.white.setFill()
                NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
                let image = HawaraImage.image(frame, badge: nil)
                image.isTemplate = false
                let inset = CGFloat(HawaraImage.inset) * zoom / CGFloat(HawaraImage.devicePixels(for: frame))
                let drawRect = target.insetBy(dx: -inset, dy: -inset)
                if !frame.isTemplate {
                    image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
                } else {
                    // Schablone in Tinte einfärben.
                    let tinted = NSImage(size: image.size, flipped: false) { r in
                        image.draw(in: r)
                        ink.set()
                        r.fill(using: .sourceAtop)
                        return true
                    }
                    tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
                }
                x += fw + (state == .sleeping ? 10 : 22)
            }
        }
        return rep
    }

    /// Bereich mit sichtbaren (nicht transparenten) Pixeln, um abgeschnittene Inhalte zu erkennen.
    private func opaqueBounds(_ rep: NSBitmapImageRep) -> CGRect? {
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.9 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    private func contextImage(card: NSBitmapImageRep, geometry: NotchGeometry) -> NSBitmapImageRep? {
        let screen = geometry.screenFrame
        let panelFrame = controller.notchPanel.frame
        // Ausschnitt: obere 640 pt, 1000 pt breit um die Notch.
        let width: CGFloat = min(1000, screen.width), height: CGFloat = 640
        let originX = max(screen.minX, min(geometry.notchRect.midX - width / 2, screen.maxX - width))
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = CGSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        // Punkt-Koordinaten im Bild: Ursprung unten links, oberer Rand = Bildschirm-Oberkante.
        func toImage(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX - originX, y: height - (screen.maxY - r.minY) + 0 - 0, width: r.width, height: r.height)
                .offsetBy(dx: 0, dy: 0)
        }
        // Hintergrund (Schreibtisch) und Menüleiste.
        NSGradient(starting: NSColor(calibratedRed: 0.20, green: 0.32, blue: 0.52, alpha: 1),
                   ending: NSColor(calibratedRed: 0.55, green: 0.42, blue: 0.62, alpha: 1))?
            .draw(in: CGRect(x: 0, y: 0, width: width, height: height), angle: -90)
        let menuBar = CGRect(x: 0, y: height - geometry.notchRect.height, width: width, height: geometry.notchRect.height)
        NSColor(white: 0.12, alpha: 0.55).setFill()
        menuBar.fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]
        ("Menüleiste (nachgezeichnet)" as NSString).draw(at: CGPoint(x: 16, y: height - geometry.notchRect.height + 8), withAttributes: attrs)
        // Echte Notch-Lage.
        let notch = toImage(geometry.notchRect)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: notch, xRadius: 9, yRadius: 9).fill()
        notch.offsetBy(dx: 0, dy: notch.height / 2).fill()
        // Karte an ihrer berechneten Position.
        let cardRect = toImage(panelFrame)
        card.draw(in: cardRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        // Notch-Rand zur Kontrolle.
        let outline = NSBezierPath(rect: notch.insetBy(dx: -0.5, dy: -0.5))
        outline.lineWidth = 1
        outline.setLineDash([4, 3], count: 2, phase: 0)
        NSColor.cyan.setStroke()
        outline.stroke()
        let label: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.cyan]
        ("Notch \(Int(geometry.notchRect.width))×\(Int(geometry.notchRect.height)) pt" as NSString)
            .draw(at: CGPoint(x: notch.maxX + 6, y: notch.minY + 2), withAttributes: label)
        return rep
    }

    private func write(_ rep: NSBitmapImageRep, to url: URL) {
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }
}
