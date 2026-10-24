import AppKit
import KarteCore
import SwiftUI

/// Rahmenloses, nicht aktivierendes Panel oben in der Bildschirmmitte, über der Menüleiste.
final class NotchPanel: NSPanel {
    /// Feste Fenstergröße; die Karte wird darin oben mittig gezeichnet.
    static let size = CGSize(width: Layout.cardWidth + 2 * Layout.shadowMargin, height: 720)

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
        // Ein Klick auf einen Knopf macht das Panel nicht zum Key-Window (nur ein Klick ins Textfeld,
        // siehe FirstClickHostingView).
        // So landet ohne das globale Kürzel nie eine Taste auf der Karte.
        becomesKeyOnlyIfNeeded = true
    }

    // Damit Karte und Textfeld Tastatureingaben bekommen, ohne die App zu aktivieren.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Position unter der Notch des Bildschirms mit der Menüleiste. `height`: höher nur für die Plan-Karte.
    func reposition(height: CGFloat = NotchPanel.size.height) -> NotchGeometry {
        let geometry = Self.currentGeometry()
        setFrame(geometry.panelFrame(contentSize: CGSize(width: Self.size.width, height: height)), display: true)
        return geometry
    }

    /// Der Bildschirm mit der Notch, sonst der Hauptbildschirm.
    static func notchScreen() -> NSScreen {
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    static func currentGeometry() -> NotchGeometry {
        let screen = notchScreen()
        let menuBar = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        return NotchGeometry.make(screenFrame: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                                  topLeftArea: screen.auxiliaryTopLeftArea, topRightArea: screen.auxiliaryTopRightArea,
                                  menuBarHeight: menuBar)
    }
}

/// Hosting-View, die den ersten Klick sofort an die Knöpfe weitergibt.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // NSHostingView meldet hier `true`, sobald irgendwo ein Textfeld ist; dann machte jeder Klick auf einen
    // Knopf das Panel zum Key-Window. Nur das Textfeld selbst (eigene AppKit-Ansicht) darf das verlangen.
    override var needsPanelToBecomeKey: Bool { false }
}

enum Layout {
    static let cardWidth: CGFloat = 460
    static let shadowMargin: CGFloat = 24
    static let earRadius: CGFloat = 10
    static let bottomRadius: CGFloat = 26
    static let padding: CGFloat = 18
}
