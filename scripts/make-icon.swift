// Draws the app icon (blue-green tile, white mountains, dashed trail) into an .iconset folder.
// Usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * s, y: y * s) }

    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                            xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(red: 0.22, green: 0.50, blue: 0.56, alpha: 1),
               ending: NSColor(red: 0.12, green: 0.30, blue: 0.36, alpha: 1))!.draw(in: tile, angle: -90)
    tile.addClip()

    // Back mountain
    NSColor(red: 0.70, green: 0.82, blue: 0.84, alpha: 1).setFill()
    let back = NSBezierPath(); back.move(to: p(420, 100)); back.line(to: p(690, 640)); back.line(to: p(960, 100)); back.close(); back.fill()
    // Front mountain with snow cap
    NSColor(red: 0.95, green: 0.96, blue: 0.94, alpha: 1).setFill()
    let front = NSBezierPath(); front.move(to: p(60, 100)); front.line(to: p(400, 760)); front.line(to: p(740, 100)); front.close(); front.fill()
    // Dashed trail
    let trail = NSBezierPath()
    trail.move(to: p(300, 120)); trail.curve(to: p(400, 560), controlPoint1: p(560, 260), controlPoint2: p(260, 400))
    trail.lineWidth = 26 * s; trail.lineCapStyle = .round
    trail.setLineDash([1, 54 * s], count: 2, phase: 0)
    NSColor(red: 0.85, green: 0.45, blue: 0.20, alpha: 1).setStroke(); trail.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
print("Icon drawn in \(out.path)")
