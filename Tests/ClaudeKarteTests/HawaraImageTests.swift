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
        for t in stride(from: 0, to: 22, by: 2) {
            let frame = HawaraSprite.frame(.sleeping, t: t)
            let image = HawaraImage.image(frame, badge: nil, dark: dark)
            let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
            #expect(!image.isTemplate && image.size == NSSize(width: 26, height: 22))
            #expect(bitmap.pixelsWide == 52 && bitmap.pixelsHigh == 44)
            #expect(frame.figure.allSatisfy { rgba(bitmap, frame: frame, at: $0) == ink })
            #expect(frame.sleepMarks.joined().allSatisfy { rgba(bitmap, frame: frame, at: $0) == accent })
            #expect(rgba(bitmap, frame: frame, at: HawaraSprite.Pixel(4, 3))[3] == 0, "Das Auge bleibt durchsichtig")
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

    private func rgba(_ bitmap: NSBitmapImageRep, frame: HawaraSprite.Frame, at pixel: HawaraSprite.Pixel) -> [Int] {
        let d = HawaraImage.devicePixels(for: frame)
        let x = HawaraImage.inset + pixel.x * d
        let y = HawaraImage.inset + (pixel.y - frame.rows.lowerBound) * d
        var components = [Int](repeating: 0, count: 4)
        bitmap.getPixel(&components, atX: x, y: y)
        return components
    }
}
