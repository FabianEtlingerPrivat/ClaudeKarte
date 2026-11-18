import AppKit
import KarteCore
import Testing
@testable import ClaudeKarte

@Suite("Hawara: Menüleistenbild")
@MainActor
struct HawaraImageTests {
    @Test("Die Z haben das Orange der Freigabe. Die Figur folgt der Menüleiste.", arguments: [false, true])
    func sleepColors(dark: Bool) throws {
        let waiting = HawaraSprite.frame(.waiting, t: 0)
        let waitingBitmap = try #require(HawaraImage.image(waiting, badge: nil).representations.first as? NSBitmapImageRep)
        let accent = rgba(waitingBitmap, frame: waiting, at: HawaraSprite.Pixel(2, 0))
        #expect(accent == [0xD9, 0x77, 0x57, 255])

        let ink = dark ? [255, 255, 255, 255] : [0, 0, 0, 255]
        for t in 0..<9 {
            let frame = HawaraSprite.frame(.sleeping, t: t)
            let image = HawaraImage.image(frame, badge: nil, dark: dark)
            let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
            #expect(image.isTemplate == false && image.size == NSSize(width: 34, height: 17.5))
            #expect(bitmap.pixelsWide == 68 && bitmap.pixelsHigh == 35)
            #expect(frame.figure.allSatisfy { rgba(bitmap, frame: frame, at: $0) == ink })
            #expect(frame.sleepMarks.joined().allSatisfy { rgba(bitmap, frame: frame, at: $0) == accent })
            #expect(rgba(bitmap, frame: frame, at: HawaraSprite.Pixel(4, 3))[3] == 0, "Das Auge bleibt durchsichtig")
        }
    }

    @Test("Ein Rasterpixel der Figur misst im Schlaf genauso viel wie in Ruhe")
    func sleepKeepsIdlePixelSize() throws {
        let idle = HawaraImage.image(HawaraSprite.frame(.idle, t: 0), badge: nil)
        let idlePixel = try legWidth(in: idle)
        #expect(idlePixel == 1.5)
        for t in 0..<9 {
            let sleeping = HawaraImage.image(HawaraSprite.frame(.sleeping, t: t), badge: nil)
            #expect(try legWidth(in: sleeping) == idlePixel, "Bild \(t)")
            #expect(sleeping.size.height == idle.size.height)
        }
    }

    @Test("Die übrigen Menüleistenbilder behalten ihre Maße und Schabloneneinstellung")
    func originalImageSizes() {
        for state in HawaraSprite.State.allCases where state != .sleeping {
            let frame = HawaraSprite.frame(state, t: 0)
            let image = HawaraImage.image(frame, badge: nil)
            #expect(image.size == NSSize(width: state == .waiting ? 32.5 : 25, height: 17.5))
            #expect(image.isTemplate == (state != .waiting))
        }
    }

    /// Das linke Bein ist genau ein Rasterpixel breit. Gemessen wird an der fertigen Bitmap.
    private func legWidth(in image: NSImage) throws -> CGFloat {
        let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
        let leftHalf = 0..<(bitmap.pixelsWide / 2)
        let bottomRow = try #require((0..<bitmap.pixelsHigh).reversed().first { y in
            leftHalf.contains { rgba(bitmap, x: $0, y: y)[3] != 0 }
        })
        let alpha = leftHalf.map { rgba(bitmap, x: $0, y: bottomRow)[3] }
        let width = alpha.drop(while: { $0 == 0 }).prefix(while: { $0 != 0 }).count
        return CGFloat(width) * image.size.width / CGFloat(bitmap.pixelsWide)
    }

    private func rgba(_ bitmap: NSBitmapImageRep, frame: HawaraSprite.Frame, at pixel: HawaraSprite.Pixel) -> [Int] {
        let d = HawaraImage.devicePixels
        let x = HawaraImage.inset + pixel.x * d
        let y = HawaraImage.inset + (pixel.y - frame.rows.lowerBound) * d
        return rgba(bitmap, x: x, y: y)
    }

    private func rgba(_ bitmap: NSBitmapImageRep, x: Int, y: Int) -> [Int] {
        var components = [Int](repeating: 0, count: 4)
        bitmap.getPixel(&components, atX: x, y: y)
        return components
    }
}
