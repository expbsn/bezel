// Draws Support/AppIcon.icns: a black squircle with a white "notch card".
// Run: swift scripts/make-icon.swift
import AppKit

func draw(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    let bg = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                          xRadius: 185 * s, yRadius: 185 * s)
    NSColor(white: 0.08, alpha: 1).setFill(); bg.fill()
    // The notch card hanging from the top edge.
    let card = NSBezierPath(roundedRect: NSRect(x: 262 * s, y: 560 * s, width: 500 * s, height: 250 * s),
                            xRadius: 60 * s, yRadius: 60 * s)
    NSColor.black.setFill(); card.fill()
    NSColor(white: 1, alpha: 0.12).setStroke(); card.lineWidth = 6 * s; card.stroke()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 352 * s, y: 690 * s, width: 320 * s, height: 46 * s), xRadius: 23 * s, yRadius: 23 * s).fill()
    NSColor(white: 1, alpha: 0.35).setFill()
    NSBezierPath(roundedRect: NSRect(x: 422 * s, y: 620 * s, width: 180 * s, height: 30 * s), xRadius: 15 * s, yRadius: 15 * s).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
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
