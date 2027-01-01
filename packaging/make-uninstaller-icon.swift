// Generates the StayAwake Uninstaller iconset (Midnight Teal variant of the
// app icon: teal rounded square, white cup, amber trash badge).
// Usage: swift packaging/make-uninstaller-icon.swift <iconset-dir>
// Then:  iconutil -c icns <iconset-dir> -o UninstallerIcon.icns
import AppKit

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "UninstallerIcon.iconset"
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

func drawIcon(size: CGFloat) -> Data {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }
    let s = size / 1024  // design on a 1024 grid

    let deep = NSColor(calibratedRed: 0.016, green: 0.129, blue: 0.165, alpha: 1)
    let teal = NSColor(calibratedRed: 0.024, green: 0.290, blue: 0.345, alpha: 1)
    let amber = NSColor(calibratedRed: 0.961, green: 0.620, blue: 0.043, alpha: 1)

    // Rounded-square tile with gradient (macOS icon grid inset).
    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
    ctx.saveGState(); tilePath.addClip()
    NSGradient(colors: [teal, deep])!.draw(in: tile, angle: -90)
    ctx.restoreGState()

    // White cup + amber handle, centred slightly high.
    let cx = 512 * s, cupY = 430 * s
    let cup = NSBezierPath()
    cup.move(to: NSPoint(x: cx - 215 * s, y: cupY + 150 * s))
    cup.line(to: NSPoint(x: cx + 165 * s, y: cupY + 150 * s))
    cup.curve(to: NSPoint(x: cx + 60 * s, y: cupY - 120 * s),
              controlPoint1: NSPoint(x: cx + 155 * s, y: cupY - 20 * s),
              controlPoint2: NSPoint(x: cx + 125 * s, y: cupY - 100 * s))
    cup.line(to: NSPoint(x: cx - 115 * s, y: cupY - 120 * s))
    cup.curve(to: NSPoint(x: cx - 215 * s, y: cupY + 150 * s),
              controlPoint1: NSPoint(x: cx - 175 * s, y: cupY - 100 * s),
              controlPoint2: NSPoint(x: cx - 205 * s, y: cupY - 20 * s))
    cup.close()
    NSColor.white.setFill(); cup.fill()
    ctx.setStrokeColor(amber.cgColor); ctx.setLineWidth(36 * s); ctx.setLineCap(.round)
    ctx.beginPath()
    ctx.addArc(center: CGPoint(x: cx + 215 * s, y: cupY + 15 * s), radius: 88 * s,
               startAngle: -1.15, endAngle: 1.15, clockwise: false)
    ctx.strokePath()
    // Steam
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
    ctx.setLineWidth(20 * s)
    for dx in [-80.0, 55.0] as [CGFloat] {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx + dx * s, y: cupY + 215 * s))
        ctx.addCurve(to: CGPoint(x: cx + (dx - 12) * s, y: cupY + 390 * s),
                     control1: CGPoint(x: cx + (dx + 70) * s, y: cupY + 280 * s),
                     control2: CGPoint(x: cx + (dx - 82) * s, y: cupY + 330 * s))
        ctx.strokePath()
    }

    // Amber trash badge, bottom-right.
    let badge = NSRect(x: 600 * s, y: 118 * s, width: 300 * s, height: 300 * s)
    amber.setFill(); NSBezierPath(ovalIn: badge).fill()
    NSColor.white.setStroke(); ctx.setLineWidth(14 * s)
    NSBezierPath(ovalIn: badge.insetBy(dx: 7 * s, dy: 7 * s)).stroke()
    // Trash can glyph
    let tx = badge.midX, ty = badge.midY
    NSColor.white.setFill()
    NSRect(x: tx - 62 * s, y: ty + 52 * s, width: 124 * s, height: 20 * s).fill()  // lid
    NSRect(x: tx - 26 * s, y: ty + 78 * s, width: 52 * s, height: 18 * s).fill()   // handle
    let can = NSBezierPath()
    can.move(to: NSPoint(x: tx - 52 * s, y: ty + 38 * s))
    can.line(to: NSPoint(x: tx + 52 * s, y: ty + 38 * s))
    can.line(to: NSPoint(x: tx + 40 * s, y: ty - 82 * s))
    can.line(to: NSPoint(x: tx - 40 * s, y: ty - 82 * s))
    can.close(); can.fill()
    // Slats cut back out in amber
    amber.setFill()
    for dx in [-26.0, 0.0, 26.0] as [CGFloat] {
        NSRect(x: tx + (dx - 6) * s, y: ty - 62 * s, width: 12 * s, height: 82 * s).fill()
    }

    img.unlockFocus()
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
    return png
}

for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32),
                   ("icon_32x32@2x", 64), ("icon_128x128", 128), ("icon_128x128@2x", 256),
                   ("icon_256x256", 256), ("icon_256x256@2x", 512),
                   ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    try! drawIcon(size: CGFloat(px)).write(
        to: URL(fileURLWithPath: "\(dir)/\(name).png"))
}
print("Wrote iconset to \(dir)")
