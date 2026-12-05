// Draws Duffer's app icon: a rainbow wheel with a popular file type on each arm.
// Usage: swift scripts/make_icon.swift <output.png>   (1024x1024). `make icon` wraps this into Resources/AppIcon.icns.
import AppKit

let size: CGFloat = 1024
let center = CGPoint(x: size / 2, y: size / 2)
let outerRadius: CGFloat = 340
let innerRadius: CGFloat = 130
let hubRadius: CGFloat = 118
let strokeWidth: CGFloat = 14
let gapDegrees: CGFloat = 8

// One arm per file type, clockwise from the top.
let symbols = [
    "folder.fill", "doc.text.fill", "photo.fill", "music.note",
    "film.fill", "doc.richtext.fill", "doc.zipper", "chevron.left.forwardslash.chevron.right"
]

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make_icon.swift <output.png>\n".utf8))
    exit(1)
}

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: size, height: size)
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context

func point(_ degrees: CGFloat, _ radius: CGFloat) -> CGPoint {
    let r = degrees * .pi / 180
    return CGPoint(x: center.x + cos(r) * radius, y: center.y + sin(r) * radius)
}

// macOS icon body: 824pt rounded square on a 1024 canvas, with a soft shadow.
let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.shadowBlurRadius = 24
shadow.set()
NSColor.black.setFill()
body.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(starting: NSColor(red: 0.17, green: 0.18, blue: 0.27, alpha: 1),
           ending: NSColor(red: 0.07, green: 0.07, blue: 0.12, alpha: 1))!.draw(in: body, angle: -90)

// Wedges. Radii are pulled in by half the stroke so the rounded stroke lands on the nominal edge.
let inset = strokeWidth / 2
for i in 0..<symbols.count {
    let top = 90 - 45 * CGFloat(i)
    let a1 = top - gapDegrees / 2
    let a2 = top - 45 + gapDegrees / 2
    let color = NSColor(hue: CGFloat(i) / CGFloat(symbols.count), saturation: 0.82, brightness: 0.98, alpha: 1)

    let wedge = NSBezierPath()
    wedge.appendArc(withCenter: center, radius: outerRadius - inset, startAngle: a1, endAngle: a2, clockwise: true)
    wedge.appendArc(withCenter: center, radius: innerRadius + inset, startAngle: a2, endAngle: a1, clockwise: false)
    wedge.close()
    wedge.lineWidth = strokeWidth
    wedge.lineJoinStyle = .round
    color.setFill()
    color.setStroke()
    wedge.fill()
    wedge.stroke()

    // Soft highlight toward the rim keeps the arms from looking flat.
    NSGraphicsContext.saveGraphicsState()
    wedge.addClip()
    NSGradient(starting: NSColor.white.withAlphaComponent(0.0), ending: NSColor.white.withAlphaComponent(0.28))!
        .draw(fromCenter: center, radius: innerRadius, toCenter: center, radius: outerRadius, options: [])
    NSGraphicsContext.restoreGraphicsState()
}

// File icons, upright and white, centred on each arm.
let iconRadius: CGFloat = 238
let iconBox: CGFloat = 112
let config = NSImage.SymbolConfiguration(pointSize: 220, weight: .semibold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
for (i, name) in symbols.enumerated() {
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else {
        FileHandle.standardError.write(Data("missing symbol \(name)\n".utf8))
        exit(1)
    }
    let mid = 90 - 45 * CGFloat(i) - 22.5
    let at = point(mid, iconRadius)
    let scale = iconBox / max(image.size.width, image.size.height)
    let w = image.size.width * scale
    let h = image.size.height * scale
    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow()
    glow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    glow.shadowOffset = NSSize(width: 0, height: -4)
    glow.shadowBlurRadius = 8
    glow.set()
    image.draw(in: NSRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
}

// Spin cue: faint arcs trailing around the rim.
for (k, alpha) in [0.55, 0.35, 0.18].enumerated() {
    let arc = NSBezierPath()
    let start = 100 - CGFloat(k) * 4
    arc.appendArc(withCenter: center, radius: outerRadius + 28 + CGFloat(k) * 12, startAngle: start, endAngle: start + 70 - CGFloat(k) * 14)
    arc.lineWidth = 8
    arc.lineCapStyle = .round
    NSColor.white.withAlphaComponent(alpha).setStroke()
    arc.stroke()
}

// Hub.
let hub = NSBezierPath(ovalIn: NSRect(x: center.x - hubRadius, y: center.y - hubRadius, width: hubRadius * 2, height: hubRadius * 2))
NSGradient(starting: NSColor(red: 0.2, green: 0.21, blue: 0.3, alpha: 1),
           ending: NSColor(red: 0.08, green: 0.08, blue: 0.13, alpha: 1))!.draw(in: hub, angle: -90)
NSColor.white.setStroke()
hub.lineWidth = 10
hub.stroke()
let dot = NSBezierPath(ovalIn: NSRect(x: center.x - 28, y: center.y - 28, width: 56, height: 56))
NSColor.white.setFill()
dot.fill()

NSGraphicsContext.current = nil
let png = rep.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
