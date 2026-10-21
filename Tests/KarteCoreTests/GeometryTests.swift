import CoreGraphics
import Testing
@testable import KarteCore

@Suite("Notch-Geometrie")
struct GeometryTests {
    // Werte eines MacBook Air 13" (aus NSScreen ausgelesen).
    let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)

    @Test func notchFromAuxiliaryAreas() {
        let g = NotchGeometry.make(screenFrame: screen, safeAreaTop: 32,
                                   topLeftArea: CGRect(x: 0, y: 924, width: 645.5, height: 32),
                                   topRightArea: CGRect(x: 824.5, y: 924, width: 645.5, height: 32))
        #expect(g.hasNotch)
        #expect(g.notchRect == CGRect(x: 645.5, y: 924, width: 179, height: 32))
        #expect(g.contentTopInset == 32)
    }

    @Test func panelIsCenteredUnderNotchAndFlushWithTop() {
        let g = NotchGeometry.make(screenFrame: screen, safeAreaTop: 32,
                                   topLeftArea: CGRect(x: 0, y: 924, width: 645.5, height: 32),
                                   topRightArea: CGRect(x: 824.5, y: 924, width: 645.5, height: 32))
        let f = g.panelFrame(contentSize: CGSize(width: 508, height: 600))
        #expect(f.midX == g.notchRect.midX)
        #expect(f.maxY == screen.maxY)
        #expect(f.width == 508)
    }

    @Test func secondScreenOffsetsAreApplied() {
        let second = CGRect(x: 1470, y: 0, width: 1512, height: 982)
        let g = NotchGeometry.make(screenFrame: second, safeAreaTop: 38,
                                   topLeftArea: CGRect(x: 0, y: 944, width: 662, height: 38),
                                   topRightArea: CGRect(x: 850, y: 944, width: 662, height: 38))
        #expect(g.notchRect.minX == CGFloat(2132))
        #expect(g.notchRect.width == 188)
        #expect(g.notchRect.maxY == second.maxY)
    }

    @Test func screenWithoutNotchUsesMenuBar() {
        let g = NotchGeometry.make(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080), safeAreaTop: 0,
                                   topLeftArea: nil, topRightArea: nil, menuBarHeight: 24)
        #expect(!g.hasNotch)
        #expect(g.notchRect.midX == 960)
        #expect(g.notchRect.height == 24)
        #expect(g.notchRect.maxY == 1080)
    }

    @Test func panelNeverLeavesScreen() {
        let small = CGRect(x: 0, y: 0, width: 400, height: 300)
        let g = NotchGeometry.make(screenFrame: small, safeAreaTop: 0, topLeftArea: nil, topRightArea: nil)
        let f = g.panelFrame(contentSize: CGSize(width: 508, height: 600))
        #expect(small.contains(f))
    }
}
