// Dessine l'icône de l'app (1024x1024) : cassette VHS rétro + frise de séquences.
import AppKit

let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// Fond : carré arrondi façon macOS, dégradé nuit → violet.
let inset: CGFloat = 100
let bg = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset), xRadius: 185, yRadius: 185)
ctx.saveGState()
let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.35); shadow.shadowBlurRadius = 28; shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSColor.black.setFill(); bg.fill()
ctx.restoreGState()
bg.addClip()
NSGradient(colors: [NSColor(red: 0.10, green: 0.07, blue: 0.25, alpha: 1), NSColor(red: 0.36, green: 0.13, blue: 0.48, alpha: 1), NSColor(red: 0.85, green: 0.30, blue: 0.40, alpha: 1)],
           atLocations: [0, 0.6, 1], colorSpace: .sRGB)!.draw(in: bg, angle: -70)

// Lignes de balayage discrètes (écran cathodique).
NSColor.white.withAlphaComponent(0.035).setFill()
var y: CGFloat = inset
while y < S - inset { NSRect(x: inset, y: y, width: S - 2 * inset, height: 3).fill(); y += 9 }

// Cassette.
let cw: CGFloat = 640, ch: CGFloat = 390
let cx = (S - cw) / 2, cy: CGFloat = 395
ctx.saveGState()
let sh2 = NSShadow(); sh2.shadowColor = NSColor.black.withAlphaComponent(0.5); sh2.shadowBlurRadius = 30; sh2.shadowOffset = NSSize(width: 0, height: -14); sh2.set()
let body = NSBezierPath(roundedRect: NSRect(x: cx, y: cy, width: cw, height: ch), xRadius: 34, yRadius: 34)
NSColor(white: 0.09, alpha: 1).setFill(); body.fill()
ctx.restoreGState()
NSGradient(starting: NSColor(white: 0.20, alpha: 1), ending: NSColor(white: 0.07, alpha: 1))!.draw(in: body, angle: -90)
NSColor(white: 0.32, alpha: 1).setStroke(); body.lineWidth = 4; body.stroke()

// Étiquette rétro à bandes arc-en-ciel.
let lab = NSRect(x: cx + 48, y: cy + 210, width: cw - 96, height: 140)
let labPath = NSBezierPath(roundedRect: lab, xRadius: 14, yRadius: 14)
NSColor(red: 0.97, green: 0.94, blue: 0.86, alpha: 1).setFill(); labPath.fill()
let stripes: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue]
let sh: CGFloat = 13
for (i, c) in stripes.enumerated() {
    c.setFill()
    NSRect(x: lab.minX, y: lab.minY + 16 + CGFloat(i) * sh, width: lab.width, height: sh - 2).fill()
}
let para = NSMutableParagraphStyle(); para.alignment = .center
("VHS" as NSString).draw(in: NSRect(x: lab.minX, y: lab.maxY - 62, width: lab.width, height: 56),
    withAttributes: [.font: NSFont.systemFont(ofSize: 46, weight: .black), .foregroundColor: NSColor(white: 0.15, alpha: 1), .paragraphStyle: para, .kern: 10])

// Fenêtre centrale + bobines.
let win = NSRect(x: cx + 150, y: cy + 55, width: cw - 300, height: 125)
let winPath = NSBezierPath(roundedRect: win, xRadius: 20, yRadius: 20)
NSColor(white: 0.03, alpha: 1).setFill(); winPath.fill()
for rx in [win.minX + 70, win.maxX - 70] {
    let r: CGFloat = rx < S / 2 ? 50 : 38   // bande enroulée inégale : la cassette « tourne »
    NSColor(red: 0.25, green: 0.17, blue: 0.12, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: rx - r, y: win.midY - r, width: 2 * r, height: 2 * r)).fill()
    NSColor(white: 0.92, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: rx - 22, y: win.midY - 22, width: 44, height: 44)).fill()
    NSColor(white: 0.25, alpha: 1).setFill()
    for k in 0..<6 {
        let a = CGFloat(k) * .pi / 3
        let p = NSBezierPath(); p.lineWidth = 6
        p.move(to: NSPoint(x: rx, y: win.midY)); p.line(to: NSPoint(x: rx + cos(a) * 18, y: win.midY + sin(a) * 18))
        NSColor(white: 0.3, alpha: 1).setStroke(); p.stroke()
    }
    NSColor(white: 0.15, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: rx - 7, y: win.midY - 7, width: 14, height: 14)).fill()
}
// Vis.
NSColor(white: 0.35, alpha: 1).setFill()
for p in [NSPoint(x: cx + 26, y: cy + 26), NSPoint(x: cx + cw - 26, y: cy + 26), NSPoint(x: cx + 26, y: cy + ch - 26), NSPoint(x: cx + cw - 26, y: cy + ch - 26)] {
    NSBezierPath(ovalIn: NSRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)).fill()
}

// Frise de séquences (la timeline de l'app), avec une tête de lecture.
let tl = NSRect(x: cx, y: 225, width: cw, height: 70)
let parts: [(CGFloat, NSColor)] = [(0.34, .systemBlue), (0.12, .systemOrange), (0.27, .systemPurple), (0.27, .systemTeal)]
var x = tl.minX
for (i, (w, c)) in parts.enumerated() {
    let wpx = w * tl.width - (i < parts.count - 1 ? 10 : 0)
    c.setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: tl.minY, width: wpx, height: tl.height), xRadius: 14, yRadius: 14).fill()
    x += wpx + 10
}
let ph = tl.minX + tl.width * 0.46
NSColor.white.setFill()
NSBezierPath(roundedRect: NSRect(x: ph - 5, y: tl.minY - 22, width: 10, height: tl.height + 44), xRadius: 5, yRadius: 5).fill()
let tri = NSBezierPath(); tri.move(to: NSPoint(x: ph - 18, y: tl.maxY + 34)); tri.line(to: NSPoint(x: ph + 18, y: tl.maxY + 34)); tri.line(to: NSPoint(x: ph, y: tl.maxY + 12)); tri.close(); tri.fill()

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
