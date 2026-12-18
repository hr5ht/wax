// Draws the app icon. Run from the project root after changing it: swift App/icon.swift
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func disc(_ center: NSPoint, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
}

func shadowed(_ blur: CGFloat, _ x: CGFloat, _ y: CGFloat, _ alpha: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: x, height: y)
    shadow.shadowColor = .black.withAlphaComponent(alpha)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

/// Draws on Apple's 1024-point grid: an 824-point tile with room for its shadow.
func drawIcon(pixels: CGFloat) {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    shadowed(24 * pixels / 1024, 0, -10 * pixels / 1024, 0.35) { color(0x5A1420).setFill(); tile.fill() }
    tile.addClip()
    NSGradient(starting: color(0xA32A36), ending: color(0x3A0B16))!.draw(in: tile, angle: -60)

    // Record, half out of its sleeve.
    let center = NSPoint(x: 600, y: 512)
    let record = disc(center, 252)
    shadowed(40 * pixels / 1024, 0, -16 * pixels / 1024, 0.5) { color(0x0E0C0D).setFill(); record.fill() }
    NSGraphicsContext.saveGraphicsState()
    record.addClip()
    for (angle, strength) in [(38.0, 0.30), (218.0, 0.16)] {
        for step in 0..<24 {
            let half = 26 - Double(step)
            let wedge = NSBezierPath()
            wedge.move(to: center)
            wedge.appendArc(withCenter: center, radius: 260, startAngle: angle - half, endAngle: angle + half)
            NSColor.white.withAlphaComponent(strength / 24).setFill()
            wedge.fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    if pixels >= 128 {
        for radius in stride(from: 124.0, through: 236, by: 16) {
            let groove = disc(center, radius)
            groove.lineWidth = 3
            color(0x000000, 0.55).setStroke()
            groove.stroke()
        }
    }
    color(0xFF6A3D).setFill(); disc(center, 96).fill()
    color(0x3A0B16).setFill(); disc(center, 18).fill()

    // Sleeve with the thumb notch that shows the label.
    let body = NSBezierPath()
    body.move(to: NSPoint(x: 222, y: 260))
    body.line(to: NSPoint(x: 600, y: 260))
    body.line(to: NSPoint(x: 600, y: 404))
    body.appendArc(withCenter: NSPoint(x: 600, y: 512), radius: 108, startAngle: 270, endAngle: 90, clockwise: true)
    body.line(to: NSPoint(x: 600, y: 764))
    body.line(to: NSPoint(x: 222, y: 764))
    body.appendArc(withCenter: NSPoint(x: 222, y: 746), radius: 18, startAngle: 90, endAngle: 180)
    body.line(to: NSPoint(x: 204, y: 278))
    body.appendArc(withCenter: NSPoint(x: 222, y: 278), radius: 18, startAngle: 180, endAngle: 270)
    body.close()
    shadowed(36 * pixels / 1024, 8 * pixels / 1024, -10 * pixels / 1024, 0.5) { color(0xF4E7D3).setFill(); body.fill() }
    NSGradient(starting: color(0xFFF6E8), ending: color(0xE6D3B8))!.draw(in: body, angle: -60)
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(pixels) / 1024)
        transform.concat()
        drawIcon(pixels: CGFloat(pixels))
        try image.representation(using: .png, properties: [:])!
            .write(to: iconset.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", "App/AppIcon.icns"])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
exit(iconutil.terminationStatus)
