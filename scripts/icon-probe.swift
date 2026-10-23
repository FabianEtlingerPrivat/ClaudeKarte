import AppKit
import UniformTypeIdentifiers

// Prüft die App-Icons eines gebauten Bundles:
//   icon-probe icon <App> <Ausgabe.png>   – Icon, wie macOS es für das Bundle zeigt, als PNG (128 pt)
//   icon-probe seticon <App>              – NSWorkspace.setIcon auf das Bundle (nur an einer Kopie!)
let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "icon" where args.count == 4:
    let image = NSWorkspace.shared.icon(forFile: args[2])
    image.size = CGSize(width: 128, height: 128)
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
    print("Icon von \(args[2]) → \(args[3])")
case "seticon" where args.count == 3:
    let image = NSWorkspace.shared.icon(for: .folder)
    print("NSWorkspace.setIcon: \(NSWorkspace.shared.setIcon(image, forFile: args[2], options: []))")
default:
    print("Aufruf: icon-probe icon <App> <Ausgabe.png> | icon-probe seticon <App>")
    exit(2)
}
