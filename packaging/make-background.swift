// Generates the StayAwake DMG background (Midnight Teal Classic, Option A):
// deep-teal gradient, coffee-cup mark, capsule-pill motif, drag arrow,
// first-launch Gatekeeper note, Developed by StarterDev credit.
// Usage: swift packaging/make-background.swift <output.png> [version]
// Drawn at 2x for a 660x600pt Finder window (1320x1200 px).
import AppKit

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "background.png"
let version = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""

let W: CGFloat = 1320, H: CGFloat = 1200
let img = NSImage(size: NSSize(width: W, height: H))
img.lockFocus()
guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }

// Midnight Teal palette
let deep = NSColor(calibratedRed: 0.016, green: 0.129, blue: 0.165, alpha: 1)   // #04212A
let teal = NSColor(calibratedRed: 0.024, green: 0.290, blue: 0.345, alpha: 1)   // #064A58
let accent = NSColor(calibratedRed: 0.078, green: 0.722, blue: 0.651, alpha: 1) // #14B8A6
let amber = NSColor(calibratedRed: 0.961, green: 0.620, blue: 0.043, alpha: 1)  // #F59E0B
let white = NSColor.white
let soft = NSColor(calibratedWhite: 1, alpha: 0.72)

// Vertical gradient: teal at top easing into deep midnight at the bottom.
let gradient = NSGradient(colors: [teal, deep])!
gradient.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)

// Soft accent glow behind the title
accent.withAlphaComponent(0.16).setFill()
NSBezierPath(ovalIn: NSRect(x: W / 2 - 460, y: H - 460, width: 920, height: 460)).fill()

func drawCentered(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let size = (text as NSString).size(withAttributes: attrs)
    (text as NSString).draw(at: NSPoint(x: (W - size.width) / 2, y: y), withAttributes: attrs)
}

// Coffee-cup mark: white cup, amber handle, steam swirls, moon + star.
let cx = W / 2, cupY = H - 240
let cup = NSBezierPath()
cup.move(to: NSPoint(x: cx - 105, y: cupY + 70))
cup.line(to: NSPoint(x: cx + 80, y: cupY + 70))
cup.curve(to: NSPoint(x: cx + 30, y: cupY - 55),
          controlPoint1: NSPoint(x: cx + 75, y: cupY - 10),
          controlPoint2: NSPoint(x: cx + 60, y: cupY - 45))
cup.line(to: NSPoint(x: cx - 55, y: cupY - 55))
cup.curve(to: NSPoint(x: cx - 105, y: cupY + 70),
          controlPoint1: NSPoint(x: cx - 85, y: cupY - 45),
          controlPoint2: NSPoint(x: cx - 100, y: cupY - 10))
cup.close()
white.setFill(); cup.fill()
// Handle
ctx.setStrokeColor(amber.cgColor); ctx.setLineWidth(17); ctx.setLineCap(.round)
ctx.beginPath()
ctx.addArc(center: CGPoint(x: cx + 105, y: cupY + 8), radius: 42,
           startAngle: -1.15, endAngle: 1.15, clockwise: false)
ctx.strokePath()
// Steam
ctx.setStrokeColor(white.withAlphaComponent(0.9).cgColor); ctx.setLineWidth(9)
for dx in [-38.0, 28.0] as [CGFloat] {
    ctx.beginPath()
    ctx.move(to: CGPoint(x: cx + dx, y: cupY + 100))
    ctx.addCurve(to: CGPoint(x: cx + dx - 6, y: cupY + 185),
                 control1: CGPoint(x: cx + dx + 34, y: cupY + 130),
                 control2: CGPoint(x: cx + dx - 40, y: cupY + 155))
    ctx.strokePath()
}
// Amber moon (two overlapping circles) + star sparkle
amber.setFill()
NSBezierPath(ovalIn: NSRect(x: cx + 78, y: cupY + 128, width: 62, height: 62)).fill()
teal.setFill()
NSBezierPath(ovalIn: NSRect(x: cx + 58, y: cupY + 140, width: 58, height: 58)).fill()
let star = NSBezierPath()
let sx = cx - 118, sy = cupY + 158
for i in 0..<8 {
    let r: CGFloat = i % 2 == 0 ? 26 : 8
    let a = CGFloat(i) * .pi / 4
    let p = NSPoint(x: sx + r * cos(a), y: sy + r * sin(a))
    if i == 0 { star.move(to: p) } else { star.line(to: p) }
}
star.close(); amber.setFill(); star.fill()

drawCentered("StayAwake" + (version.isEmpty ? "" : "  \(version)"),
             y: H - 382, font: .systemFont(ofSize: 62, weight: .bold), color: white)
drawCentered("Keep your Mac awake — Serious, Idle, Break.",
             y: H - 440, font: .systemFont(ofSize: 32, weight: .regular), color: soft)

// Capsule-pill motif under the slogan
let pill = NSRect(x: W / 2 - 150, y: H - 512, width: 300, height: 52)
NSColor(calibratedWhite: 1, alpha: 0.14).setFill()
NSBezierPath(roundedRect: pill, xRadius: 26, yRadius: 26).fill()
accent.setFill()
NSBezierPath(ovalIn: NSRect(x: pill.minX + 22, y: pill.midY - 9, width: 18, height: 18)).fill()
drawCentered("☕  Serious · 3:59:12", y: pill.minY + 11,
             font: .systemFont(ofSize: 27, weight: .semibold), color: white)

// Drag arrow between the icon slots (icons centred 300pt from the top,
// i.e. y = 600px from the bottom in this 2x image).
let arrowY: CGFloat = 600
ctx.setStrokeColor(accent.cgColor); ctx.setLineWidth(11); ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 520, y: arrowY)); ctx.addLine(to: CGPoint(x: 768, y: arrowY))
ctx.strokePath()
ctx.setFillColor(accent.cgColor)
ctx.move(to: CGPoint(x: 814, y: arrowY))
ctx.addLine(to: CGPoint(x: 756, y: arrowY + 31))
ctx.addLine(to: CGPoint(x: 756, y: arrowY - 31))
ctx.closePath(); ctx.fillPath()
drawCentered("Drag StayAwake to Applications",
             y: 398, font: .systemFont(ofSize: 34, weight: .semibold), color: white)
drawCentered("Then open it from Applications — it lives in your menu bar.",
             y: 348, font: .systemFont(ofSize: 27, weight: .regular), color: soft)

// Honest first-launch note + credit along the bottom.
drawCentered("First launch: right-click StayAwake and choose Open — ad-hoc signed, not notarized.",
             y: 52, font: .systemFont(ofSize: 24, weight: .regular), color: soft)
drawCentered("Developed by StarterDev",
             y: 16, font: .systemFont(ofSize: 23, weight: .semibold), color: accent)

img.unlockFocus()
guard let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: outPath))
print("Wrote \(outPath)")
