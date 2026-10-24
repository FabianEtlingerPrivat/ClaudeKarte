import AppKit
import ImageIO
import KarteCore
import ScreenCaptureKit

/// Bildschirmfoto für „Bildschirm an Claude schicken" (ScreenCaptureKit, macOS 14+).
/// Braucht einmalig das Recht „Bildschirmaufnahme". Die eigenen Fenster (Karte, Menüleisten-Symbol)
/// sind nie im Bild. Läuft nicht auf dem Main Actor; heraus kommt nur das fertige PNG.
enum ScreenGrabber {
    enum Failure: Error {
        case noDisplay
        case encoding
    }

    /// Recht „Bildschirmaufnahme" erteilt? (fragt nicht nach)
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Fragt einmalig nach dem Recht (macOS zeigt dann seinen eigenen Dialog bzw. trägt die App in der Liste ein).
    static func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    /// Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- & Systemaudioaufnahme.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    /// Der ganze Bildschirm `displayID` als PNG, längste Kante höchstens `maxEdge` Pixel.
    static func capturePNG(displayID: CGDirectDisplayID, maxEdge: Int) async throws -> Data {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw Failure.noDisplay
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let own = content.applications.filter { $0.processID == pid }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        // Pixel des Bildschirms (Punkte × Faktor), dann höchstens `maxEdge` an der längsten Kante.
        let scale = Double(filter.pointPixelScale)
        let size = ShotPlan.scaledSize(width: Int(Double(display.width) * scale), height: Int(Double(display.height) * scale),
                                       maxEdge: maxEdge)
        config.width = size.width
        config.height = size.height
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        // PNG mit ImageIO (läuft ohne AppKit, also nicht auf dem Main Actor).
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else {
            throw Failure.encoding
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encoding }
        return data as Data
    }

    /// Kennung des Bildschirms für ScreenCaptureKit.
    @MainActor
    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Ohne Mod: Bild und Text (mit Pfad) als ein Eintrag in die Zwischenablage. Ein Terminal fügt den Text
    /// ein, Apps mit Bildern (z. B. das Eingabefeld im VS-Code-Panel) das Bild.
    @MainActor
    static func copyToPasteboard(png: Data, text: String, url: URL) {
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setString(url.absoluteString, forType: .fileURL)
        item.setString(text, forType: .string)
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects([item])
    }
}
