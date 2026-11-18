import AppKit
import KarteCore

/// Macht aus einem Bild des Hawara (`HawaraSprite.Frame`) das Menüleisten-Symbol.
///
/// Scharfe Bitmap in doppelter Auflösung, mit 3 × 3 Gerätepixeln pro Rasterpixel (im Schlaf 2 × 2).
/// Bei „Frage“ und im Schlaf bleiben die orangefarbenen Teile beim Zeichnen in der Menüleiste erhalten.
enum HawaraImage {
    static let scale: CGFloat = 2
    /// Rand rundum für den Kartenrand und den Schatten der Z.
    static let inset = 1
    /// Abstand zwischen Figur und Zahl (wie in der Vorlage: 4 px).
    static let badgeGap: CGFloat = 4

    static let accent = NSColor(srgbRed: CGFloat(HawaraSprite.accent.r) / 255, green: CGFloat(HawaraSprite.accent.g) / 255,
                                blue: CGFloat(HawaraSprite.accent.b) / 255, alpha: 1)
    /// Rand der weißen Karte (Vorlage: rgba(0,0,0,0.3), 1 px = 1 pt).
    static let cardBorder = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.3)

    static func devicePixels(for frame: HawaraSprite.Frame) -> Int {
        frame.state == .sleeping ? 2 : 3
    }

    static func badgeText(_ badge: String) -> NSAttributedString {
        NSAttributedString(string: badge, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: accent])
    }

    static func image(_ frame: HawaraSprite.Frame, badge: String?, dark: Bool = false) -> NSImage {
        let d = devicePixels(for: frame)
        let spriteWidth = frame.columns * d + 2 * inset
        let rows = frame.rows
        let height = rows.count * d + 2 * inset
        let text = frame.isAccent ? badge.map(badgeText) : nil
        let textWidth = text.map { Int(ceil(($0.size().width + badgeGap) * scale)) } ?? 0
        let width = spriteWidth + textWidth
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return NSImage() }
        ctx.setShouldAntialias(false)
        ctx.setAllowsAntialiasing(false)
        ctx.interpolationQuality = .none
        // Rasterzeile y in Gerätepixeln, Ursprung unten links.
        func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect {
            CGRect(x: inset + x * d, y: height - inset - (y - rows.lowerBound + h) * d, width: w * d, height: h * d)
        }
        ctx.setFillColor(frame.isAccent ? accent.cgColor : CGColor(gray: dark ? 1 : 0, alpha: 1))
        for p in frame.figure { ctx.fill(rect(p.x, p.y, 1, 1)) }
        let sleepMarks = frame.sleepMarks.joined()
        if !dark {
            // Ein Gerätepixel Schatten erhöht den Kontrast der Z auf der hellen Leiste.
            ctx.setFillColor(CGColor(gray: 0.24, alpha: 1))
            for p in sleepMarks { ctx.fill(rect(p.x, p.y, 1, 1).offsetBy(dx: 1, dy: -1)) }
        }
        ctx.setFillColor(accent.cgColor)
        for p in sleepMarks { ctx.fill(rect(p.x, p.y, 1, 1)) }
        if let card = frame.card {
            let r = rect(card.x, card.y, card.width, card.height)
            ctx.setFillColor(.white)
            ctx.fill(r)
            // Rand 1 pt (2 Gerätepixel), mittig auf der Kante wie ein SVG-Strich.
            ctx.addRect(r.insetBy(dx: -1, dy: -1))
            ctx.addRect(r.insetBy(dx: 1, dy: 1))
            ctx.setFillColor(cardBorder)
            ctx.fillPath(using: .evenOdd)
            ctx.setFillColor(accent.cgColor)
            for p in frame.mark { ctx.fill(rect(p.x, p.y, 1, 1)) }
        }
        if let text {
            ctx.setShouldAntialias(true)
            ctx.setAllowsAntialiasing(true)
            NSGraphicsContext.saveGraphicsState()
            let g = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.current = g
            ctx.scaleBy(x: scale, y: scale)
            let size = text.size()
            text.draw(at: CGPoint(x: CGFloat(spriteWidth) / scale + badgeGap, y: (CGFloat(height) / scale - size.height) / 2))
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let cg = ctx.makeImage() else { return NSImage() }
        let rep = NSBitmapImageRep(cgImage: cg)
        let points = CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        rep.size = points
        let image = NSImage(size: points)
        image.addRepresentation(rep)
        image.isTemplate = frame.isTemplate
        image.accessibilityDescription = "\(KarteInfo.name): \(description(frame.state))"
        return image
    }

    static func description(_ state: HawaraSprite.State) -> String {
        switch state {
        case .idle: "bereit"
        case .sleeping: "schläft"
        case .working: "arbeitet"
        case .waiting: "wartet auf dich"
        case .done: "fertig"
        case .error: "Fehler"
        case .reaching: "bereit"
        }
    }
}
