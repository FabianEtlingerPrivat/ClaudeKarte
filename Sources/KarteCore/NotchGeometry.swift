import CoreGraphics

/// Lage der Notch und der Karte auf einem Bildschirm (AppKit-Koordinaten, Ursprung unten links).
public struct NotchGeometry: Sendable, Equatable {
    public var screenFrame: CGRect
    /// Rechteck der Notch, oder ein gedachtes Rechteck oben in der Mitte, falls keine Notch existiert.
    public var notchRect: CGRect
    public var hasNotch: Bool

    /// Breite einer gedachten Notch auf Bildschirmen ohne Notch.
    public static let fallbackNotchSize = CGSize(width: 180, height: 24)

    public init(screenFrame: CGRect, notchRect: CGRect, hasNotch: Bool) {
        self.screenFrame = screenFrame
        self.notchRect = notchRect
        self.hasNotch = hasNotch
    }

    /// Aus den Werten von `NSScreen` (`safeAreaInsets.top`, `auxiliaryTopLeftArea`, `auxiliaryTopRightArea`).
    public static func make(screenFrame: CGRect, safeAreaTop: CGFloat, topLeftArea: CGRect?, topRightArea: CGRect?,
                            menuBarHeight: CGFloat = 24) -> NotchGeometry {
        if safeAreaTop > 0, let left = topLeftArea, let right = topRightArea, right.minX > left.maxX {
            // Die Hilfsbereiche sind relativ zum Bildschirm; in globale Koordinaten umrechnen.
            let minX = screenFrame.minX + left.maxX
            let maxX = screenFrame.minX + right.minX
            let rect = CGRect(x: minX, y: screenFrame.maxY - safeAreaTop, width: maxX - minX, height: safeAreaTop)
            return NotchGeometry(screenFrame: screenFrame, notchRect: rect, hasNotch: true)
        }
        let size = CGSize(width: fallbackNotchSize.width, height: max(menuBarHeight, 1))
        let rect = CGRect(x: screenFrame.midX - size.width / 2, y: screenFrame.maxY - size.height,
                          width: size.width, height: size.height)
        return NotchGeometry(screenFrame: screenFrame, notchRect: rect, hasNotch: false)
    }

    /// Fenster für die Karte: oben bündig mit dem Bildschirmrand, mittig unter der Notch,
    /// mindestens so breit wie die Notch und nie über den Bildschirmrand hinaus.
    public func panelFrame(contentSize: CGSize) -> CGRect {
        let width = min(max(contentSize.width, notchRect.width), screenFrame.width)
        let height = min(contentSize.height, screenFrame.height)
        var x = notchRect.midX - width / 2
        x = max(screenFrame.minX, min(x, screenFrame.maxX - width))
        return CGRect(x: x, y: screenFrame.maxY - height, width: width, height: height)
    }

    /// Höhe des Bereichs oben in der Karte, der hinter der Notch bzw. Menüleiste liegt (dort kein Inhalt).
    public var contentTopInset: CGFloat { notchRect.height }
}

extension NotchGeometry {
    /// Die Plan-Karte (v3) darf bis zu 70 % der Bildschirmhöhe einnehmen.
    public static let planShare: CGFloat = 0.7
    /// Platz für Kopf, Knöpfe und Fußzeile der Plan-Karte (ohne das Rollfeld).
    public static let planChrome: CGFloat = 170

    /// Höchste Höhe des Rollfelds mit dem Plan.
    public static func planScrollHeight(screenHeight: CGFloat) -> CGFloat {
        max(200, screenHeight * planShare - planChrome)
    }

    /// Höhe des Panels: sonst `standard`, bei der Plan-Karte so hoch, dass 70 % des Bildschirms hineinpassen.
    public static func panelHeight(screenHeight: CGFloat, plan: Bool, standard: CGFloat = 720) -> CGFloat {
        guard plan else { return standard }
        return min(screenHeight, max(standard, screenHeight * planShare + 120))
    }
}
