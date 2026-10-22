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
            let name = String(format: "%02d-%@", n + 1, key)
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
        let menuName = String(format: "%02d-menueleiste", states.count + 1)
        if let button = controller.statusButton, let rep = captureStatusButton(button) {
            write(rep, to: directory.appendingPathComponent("\(menuName).png"))
            report.append("\(menuName): Knopf \(button.bounds.size), Bild \(button.image?.size ?? .zero), Schablone \(button.image?.isTemplate ?? true), Hinweis \"\(button.toolTip ?? "")\"")
        } else {
            report.append("\(menuName): FEHLER beim Abbild des Menüleisten-Knopfs")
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
        try? report.joined(separator: "\n").appending("\n").write(to: directory.appendingPathComponent("bericht.txt"), atomically: true, encoding: .utf8)
        print("SCREENSHOTS \(directory.path)")
        fflush(stdout)
        NSApp.terminate(nil)
    }

    private func capturePanel() -> NSBitmapImageRep? {
        guard let view = controller.notchPanel.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// Abbild des Menüleisten-Knopfs (`cacheDisplay`) auf einem nachgezeichneten dunklen Menüleisten-Streifen.
    private func captureStatusButton(_ button: NSStatusBarButton) -> NSBitmapImageRep? {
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
        NSColor(white: 0.16, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        raw.draw(in: CGRect(x: pad, y: (size.height - button.bounds.height) / 2, width: button.bounds.width, height: button.bounds.height),
                 from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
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
