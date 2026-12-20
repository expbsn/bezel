// Draws Support/AppIcon.icns from Bezel's mark: a line that dips into a notch, with a card inside.
// Run: swift scripts/make-icon.swift            (writes the icon)
//      swift scripts/make-icon.swift <dir>      (also writes previews to <dir>)
import AppKit

/// The mark in a 100 × 100 box, y pointing down, drawn as a round stroke of width 5.
func markPath() -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: 6, y: 40))
    p.line(to: NSPoint(x: 20, y: 40))
    p.curve(to: NSPoint(x: 34, y: 58), controlPoint1: NSPoint(x: 28, y: 40), controlPoint2: NSPoint(x: 26, y: 58))
    p.line(to: NSPoint(x: 66, y: 58))
    p.curve(to: NSPoint(x: 80, y: 40), controlPoint1: NSPoint(x: 74, y: 58), controlPoint2: NSPoint(x: 72, y: 40))
    p.line(to: NSPoint(x: 94, y: 40))
    p.move(to: NSPoint(x: 41, y: 46.5))
    p.line(to: NSPoint(x: 59, y: 46.5))
    p.lineCapStyle = .round
    p.lineJoinStyle = .round
    return p
}

func draw(_ size: CGFloat, dark: Bool = true) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    let bg = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                          xRadius: 185 * s, yRadius: 185 * s)
    (dark ? NSColor(white: 0.07, alpha: 1) : NSColor(white: 0.95, alpha: 1)).setFill(); bg.fill()

    // The mark spans most of the squircle and sits a little above its middle, like a notch at the top of a screen.
    let mark = markPath()
    let scale = 7.0 * s
    var t = AffineTransform()
    t.translate(x: 512 * s - 50 * scale, y: 512 * s + 49 * scale + 40 * s)
    t.scale(x: scale, y: -scale)
    mark.transform(using: t)
    mark.lineWidth = 5 * scale * (size < 64 ? 1.25 : 1)
    (dark ? NSColor.white : NSColor.black).setStroke()
    mark.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
if CommandLine.arguments.count > 1 {
    let dir = URL(fileURLWithPath: CommandLine.arguments[1])
    try! draw(1024).write(to: dir.appendingPathComponent("icon-dark.png"))
    try! draw(1024, dark: false).write(to: dir.appendingPathComponent("icon-light.png"))
    try! draw(64).write(to: dir.appendingPathComponent("icon-64.png"))
    try! draw(32).write(to: dir.appendingPathComponent("icon-32.png"))
}
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: set)
try! fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! draw(CGFloat(base)).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(CGFloat(base * 2)).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Support/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
print("Wrote Support/AppIcon.icns")
