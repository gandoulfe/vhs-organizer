// Images de partage 1200x630 (Open Graph), une par langue.
// Compiler comme l'app (même contournement des Command Line Tools), puis lancer avec le dossier site/ en argument.
import AppKit

let texts: [(String, String, String)] = [
    ("fr", "Vos cassettes VHS, enfin rangées.", "Découpe · Date du caméscope · Son · Image — gratuit pour Mac"),
    ("en", "Your VHS tapes, finally organized.", "Split · Camcorder date · Sound · Picture — free for Mac"),
    ("es", "Tus cintas VHS, por fin ordenadas.", "Corte · Fecha de la cámara · Sonido · Imagen — gratis para Mac"),
    ("it", "Le tue cassette VHS, finalmente in ordine.", "Divisione · Data · Audio · Immagine — gratis per Mac"),
    ("de", "Ihre VHS-Kassetten, endlich sortiert.", "Schnitt · Camcorder-Datum · Ton · Bild — kostenlos für Mac"),
]
let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "site")
let icon = NSImage(contentsOf: dir.appendingPathComponent("../Icon/icon_1024.png").standardized)!
try? FileManager.default.createDirectory(at: dir.appendingPathComponent("og"), withIntermediateDirectories: true)

for (lang, title, sub) in texts {
    let W = 1200, H = 630
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let r = NSRect(x: 0, y: 0, width: W, height: H)
    NSGradient(colors: [NSColor(red: 0.08, green: 0.06, blue: 0.2, alpha: 1), NSColor(red: 0.16, green: 0.08, blue: 0.32, alpha: 1),
                        NSColor(red: 0.36, green: 0.14, blue: 0.52, alpha: 1)])!.draw(in: r, angle: -35)
    // Halos colorés
    for (c, x, y, rad) in [(NSColor(red: 0.93, green: 0.36, blue: 0.42, alpha: 0.35), 1050.0, 120.0, 360.0),
                           (NSColor(red: 0.3, green: 0.85, blue: 0.7, alpha: 0.18), 120.0, 560.0, 300.0)] {
        NSGradient(colors: [c, c.withAlphaComponent(0)])!.draw(in: NSBezierPath(ovalIn: NSRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)),
                                                                 relativeCenterPosition: .zero)
    }
    icon.draw(in: NSRect(x: 80, y: H - 80 - 150, width: 150, height: 150))
    let name: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 44, weight: .heavy), .foregroundColor: NSColor.white]
    NSAttributedString(string: "VHS Organizer", attributes: name).draw(at: NSPoint(x: 260, y: H - 80 - 100))
    let para = NSMutableParagraphStyle(); para.lineSpacing = 2
    let big: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 72, weight: .heavy), .foregroundColor: NSColor.white, .paragraphStyle: para,
                                              .kern: -1.5]
    NSAttributedString(string: title, attributes: big).draw(with: NSRect(x: 80, y: 150, width: 1040, height: 200), options: [.usesLineFragmentOrigin])
    let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 30, weight: .medium),
                                                .foregroundColor: NSColor(red: 0.85, green: 0.81, blue: 0.96, alpha: 1)]
    NSAttributedString(string: sub, attributes: small).draw(at: NSPoint(x: 82, y: 80))
    // Bande arc-en-ciel façon étiquette VHS
    NSGradient(colors: [.init(red: 1, green: 0.42, blue: 0.42, alpha: 1), .init(red: 1, green: 0.7, blue: 0.42, alpha: 1),
                        .init(red: 1, green: 0.89, blue: 0.42, alpha: 1), .init(red: 0.42, green: 0.89, blue: 0.77, alpha: 1),
                        .init(red: 0.55, green: 0.42, blue: 1, alpha: 1)])!.draw(in: NSRect(x: 0, y: 0, width: W, height: 14), angle: 0)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("og/og-\(lang).png"))
}
print("OK")
