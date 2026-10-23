import AppKit

/// Erzeugt die vier App-Icons aus `design/hawara/AppIcons.dc.html` als .icns (über `scripts/app-icons.sh`,
/// zusammen mit `Sources/KarteCore/HawaraSprite.swift` übersetzt).
///
/// Die Vorlage zeichnet jedes Icon als Fläche 220 × 220 mit Eckradius 49. Hier wird sie auf das Apple-Raster
/// gelegt: 824er Fläche mittig auf 1024 × 1024, alle kleineren Größen daraus verkleinert. Die Figur hat scharfe
/// Kanten (ohne Kantenglättung), die abgerundete Fläche und die Notch sind geglättet.
@main
struct AppIcons {
    struct Icon {
        var name: String
        var title: String
        var background: CGColor
        /// Innenrand (C: 1 px #E3E1D8).
        var innerBorder: CGColor?
        /// Notch oben (D).
        var notch: Bool
        var state: HawaraSprite.State
        var t: Int
        /// Rasterpixel in Punkten der 220er Fläche.
        var px: CGFloat
        var ink: CGColor
        /// Lage der Figur (SVG-Box links oben) in der 220er Fläche.
        var origin: CGPoint
    }

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static let accent = rgb(0xD97757)
    static let box: CGFloat = 220

    /// Wie die Vorlage: Figur mittig (A, B, C) bzw. unten mit 38 px Abstand (D).
    static func centered(columns: Int, px: CGFloat) -> CGPoint {
        CGPoint(x: (box - CGFloat(columns) * px) / 2, y: (box - CGFloat(HawaraSprite.rowCount) * px) / 2)
    }

    static let icons: [Icon] = [
        Icon(name: "A", title: "A · Orange auf Schwarz", background: rgb(0x141413), innerBorder: nil, notch: false,
             state: .idle, t: 0, px: 10, ink: accent, origin: centered(columns: 16, px: 10)),
        Icon(name: "B", title: "B · Weiß auf Orange", background: accent, innerBorder: nil, notch: false,
             state: .idle, t: 0, px: 10, ink: rgb(0xFFFFFF), origin: centered(columns: 16, px: 10)),
        Icon(name: "C", title: "C · Mit Karte", background: rgb(0xF0EEE6), innerBorder: rgb(0xE3E1D8), notch: false,
             state: .waiting, t: 2, px: 9, ink: accent, origin: centered(columns: 21, px: 9)),
        Icon(name: "D", title: "D · Unter der Notch", background: rgb(0x30302E), innerBorder: nil, notch: true,
             state: .reaching, t: 0, px: 9, ink: accent,
             origin: CGPoint(x: (box - 16 * 9) / 2, y: box - 38 - CGFloat(HawaraSprite.rowCount) * 9)),
    ]

    /// Zeichnet ein Icon in `size` × `size` Pixel (Apple-Raster: Fläche 824/1024 der Kantenlänge).
    static func render(_ icon: Icon, size: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let s = CGFloat(size) / 1024
        let k = 824 / box * s
        // Koordinaten der Vorlage: Ursprung links oben der 220er Fläche, y nach unten.
        ctx.translateBy(x: 100 * s, y: CGFloat(size) - 100 * s)
        ctx.scaleBy(x: k, y: -k)
        let shape = CGPath(roundedRect: CGRect(x: 0, y: 0, width: box, height: box), cornerWidth: 49, cornerHeight: 49, transform: nil)
        ctx.addPath(shape)
        ctx.setFillColor(icon.background)
        ctx.fillPath()
        ctx.addPath(shape)
        ctx.clip()
        if let border = icon.innerBorder {
            // box-shadow: inset 0 0 0 1px
            ctx.addPath(shape)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 1, y: 1, width: box - 2, height: box - 2), cornerWidth: 48, cornerHeight: 48, transform: nil))
            ctx.setFillColor(border)
            ctx.fillPath(using: .evenOdd)
        }
        if icon.notch {
            let notch = CGMutablePath()
            notch.move(to: CGPoint(x: 55, y: 0))
            notch.addLine(to: CGPoint(x: 165, y: 0))
            notch.addArc(tangent1End: CGPoint(x: 165, y: 26), tangent2End: CGPoint(x: 55, y: 26), radius: 16)
            notch.addArc(tangent1End: CGPoint(x: 55, y: 26), tangent2End: CGPoint(x: 55, y: 0), radius: 16)
            notch.closeSubpath()
            ctx.addPath(notch)
            ctx.setFillColor(rgb(0x000000))
            ctx.fillPath()
        }
        let frame = HawaraSprite.frame(icon.state, t: icon.t)
        let px = icon.px, o = icon.origin
        func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect {
            CGRect(x: o.x + CGFloat(x) * px, y: o.y + CGFloat(y + 1) * px, width: CGFloat(w) * px, height: CGFloat(h) * px)
        }
        ctx.setShouldAntialias(false)
        ctx.setFillColor(icon.ink)
        for p in frame.figure { ctx.fill(rect(p.x, p.y, 1, 1)) }
        if let card = frame.card {
            // Karte „schwarz“ wie in der Vorlage: #141413 mit Rand rgba(255,255,255,0.35), 1 px.
            let r = rect(card.x, card.y, card.width, card.height)
            ctx.setFillColor(rgb(0x141413))
            ctx.fill(r)
            ctx.addRect(r.insetBy(dx: -0.5, dy: -0.5))
            ctx.addRect(r.insetBy(dx: 0.5, dy: 0.5))
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.35))
            ctx.fillPath(using: .evenOdd)
            ctx.setFillColor(accent)
            for p in frame.mark { ctx.fill(rect(p.x, p.y, 1, 1)) }
        }
        return ctx.makeImage()!
    }

    static func scaled(_ image: CGImage, to size: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        return ctx.makeImage()!
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 3 else {
            print("Aufruf: app-icons <Ausgabeordner für .icns> <Arbeitsordner> [Vorschau.png]")
            exit(2)
        }
        let out = URL(fileURLWithPath: args[1], isDirectory: true)
        let work = URL(fileURLWithPath: args[2], isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        // Name im Iconset → Kantenlänge in Pixeln.
        let sizes: [(String, Int)] = [16, 32, 128, 256, 512].flatMap { n in
            [("icon_\(n)x\(n).png", n), ("icon_\(n)x\(n)@2x.png", n * 2)]
        }
        for icon in icons {
            let set = work.appendingPathComponent("AppIcon-\(icon.name).iconset", isDirectory: true)
            try? fm.removeItem(at: set)
            try fm.createDirectory(at: set, withIntermediateDirectories: true)
            let master = render(icon, size: 1024)
            for (file, size) in sizes {
                try writePNG(size == 1024 ? master : scaled(master, to: size), to: set.appendingPathComponent(file))
            }
            let icns = out.appendingPathComponent("AppIcon-\(icon.name).icns")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
            p.arguments = ["-c", "icns", set.path, "-o", icns.path]
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw NSError(domain: "iconutil", code: Int(p.terminationStatus)) }
            print("\(icns.lastPathComponent): \(sizes.map { "\($0.1)" }.joined(separator: ", ")) px")
        }
        if args.count >= 4 { try preview(out: out, to: URL(fileURLWithPath: args[3])) }
    }

    /// Vorschau wie die Vorlage: jedes Icon groß (220 pt), im Dock (64 pt) und im Finder (32 pt),
    /// gelesen aus den fertigen .icns-Dateien.
    static func preview(out: URL, to url: URL) throws {
        let width: CGFloat = 1320, height: CGFloat = 300, scale: CGFloat = 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = CGSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(srgbRed: 0xFA / 255, green: 0xF9 / 255, blue: 0xF5 / 255, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: width, height: height).fill()
        let title: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18, weight: .semibold),
                                                    .foregroundColor: NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)]
        for (i, icon) in icons.enumerated() {
            guard let image = NSImage(contentsOf: out.appendingPathComponent("AppIcon-\(icon.name).icns")) else { continue }
            let x0 = 40 + CGFloat(i) * 320
            // 220er Fläche → ganzes Icon (1024er Raster) ist 220 · 1024/824 groß. Daneben Dock (64) und Finder (32).
            for (box, x, y): (CGFloat, CGFloat, CGFloat) in [(220, x0, 24), (64, x0 + 240, 180), (32, x0 + 240, 128)] {
                let full = box * 1024 / 824
                let inset = (full - box) / 2
                image.draw(in: CGRect(x: x - inset, y: y - inset, width: full, height: full))
            }
            (icon.title as NSString).draw(at: CGPoint(x: x0, y: 260), withAttributes: title)
        }
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: url)
        print("Vorschau: \(url.path)")
    }
}
