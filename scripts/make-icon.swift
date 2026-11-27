// Draws the UsageBar app icon (1024×1024 PNG): a gauge whose arc runs
// green → yellow → orange → red, the same scale the menu bar numbers use.
// Usage: swift scripts/make-icon.swift <out.png>
import AppKit

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// Body: macOS icon grid, 824 pt rounded square centred on the canvas.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(0x1C2029).setFill()
shape.fill()
ctx.restoreGState()

NSGradient(starting: rgb(0x343B4C), ending: rgb(0x171A22))!.draw(in: shape, angle: -90)
rgb(0xFFFFFF, 0.08).setStroke()
shape.lineWidth = 3
shape.stroke()

// Gauge arc: four segments with small gaps, upper half circle.
let center = NSPoint(x: 512, y: 468)
let radius: CGFloat = 268
let width: CGFloat = 78
let colors: [UInt32] = [0x34C759, 0xFFCC00, 0xFF9500, 0xFF3B30]
let gap: CGFloat = 4
for (i, c) in colors.enumerated() {
    let start = 180 - CGFloat(i) * 45 - (i == 0 ? 0 : gap / 2)
    let end = 180 - CGFloat(i + 1) * 45 + (i == colors.count - 1 ? 0 : gap / 2)
    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
    arc.lineWidth = width
    arc.lineCapStyle = .butt
    rgb(c).setStroke()
    arc.stroke()
}

// Tick marks inside the arc.
rgb(0xFFFFFF, 0.28).setStroke()
for k in 0...8 {
    let a = (180 - CGFloat(k) * 22.5) * .pi / 180
    let r1 = radius - width / 2 - 26, r2 = r1 - (k % 2 == 0 ? 34 : 20)
    let t = NSBezierPath()
    t.move(to: NSPoint(x: center.x + cos(a) * r1, y: center.y + sin(a) * r1))
    t.line(to: NSPoint(x: center.x + cos(a) * r2, y: center.y + sin(a) * r2))
    t.lineWidth = k % 2 == 0 ? 10 : 7
    t.lineCapStyle = .round
    t.stroke()
}

// Needle pointing into the yellow zone.
let angle: CGFloat = 122 * .pi / 180
let tip = NSPoint(x: center.x + cos(angle) * 232, y: center.y + sin(angle) * 232)
let needle = NSBezierPath()
needle.move(to: center)
needle.line(to: tip)
needle.lineWidth = 30
needle.lineCapStyle = .round
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: NSColor.black.withAlphaComponent(0.4).cgColor)
rgb(0xF5F5F7).setStroke()
needle.stroke()
rgb(0xF5F5F7).setFill()
NSBezierPath(ovalIn: NSRect(x: center.x - 52, y: center.y - 52, width: 104, height: 104)).fill()
ctx.restoreGState()
rgb(0x1C2029).setFill()
NSBezierPath(ovalIn: NSRect(x: center.x - 20, y: center.y - 20, width: 40, height: 40)).fill()

// Three small "provider" bars under the gauge.
let barColors: [UInt32] = [0x34C759, 0xFFCC00, 0xFF9500]
let fills: [CGFloat] = [0.85, 0.5, 0.22]
for (i, c) in barColors.enumerated() {
    let y = CGFloat(318 - i * 54)
    let track = NSRect(x: 302, y: y - 15, width: 420, height: 30)
    rgb(0xFFFFFF, 0.12).setFill()
    NSBezierPath(roundedRect: track, xRadius: 15, yRadius: 15).fill()
    rgb(c).setFill()
    NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * fills[i], height: track.height),
                 xRadius: 15, yRadius: 15).fill()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
