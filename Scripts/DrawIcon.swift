import AppKit

// Use pixel-backed canvases so the icon does not depend on the display scale.
func icon(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)

    func round(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: r, yRadius: r)
    }
    if CommandLine.arguments.contains("--offline") {
        NSColor(white: 0.68, alpha: 0.56).setFill()
        round(188, 60, 648, 904, 86).fill()
        NSColor(white: 0.25, alpha: 0.92).setFill()
        for line in 0..<3 {
            round(290, CGFloat(760 - line * 105), 443, 44, 22).fill()
        }
        round(332, 142, 360, 221, 55).fill()
        let lock = round(409, 214, 206, 244, 98)
        NSColor(white: 0.25, alpha: 0.92).setStroke()
        lock.lineWidth = 56
        lock.stroke()
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }
    let base = round(100, 100, 824, 824, 189)
    let navy = NSColor(srgbRed: 0.045, green: 0.11, blue: 0.25, alpha: 1)
    let blue = NSColor(srgbRed: 0.14, green: 0.38, blue: 0.84, alpha: 1)
    NSGradient(starting: navy, ending: blue)?.draw(in: base, angle: 80)
    NSColor.white.withAlphaComponent(0.20).setStroke()
    base.lineWidth = 6
    base.stroke()

    let back = NSColor(srgbRed: 0.44, green: 0.72, blue: 1, alpha: 1)
    back.setFill()
    round(202, 283, 620, 400, 60).fill()
    round(202, 601, 275, 143, 54).fill()
    NSColor.white.setFill()
    round(235, 308, 555, 335, 36).fill()
    let mint = NSColor(srgbRed: 0.39, green: 0.99, blue: 0.88, alpha: 1)
    let cyan = NSColor(srgbRed: 0.03, green: 0.62, blue: 0.86, alpha: 1)
    NSGradient(starting: cyan, ending: mint)?.draw(in: round(187, 264, 650, 337, 66), angle: 83)
    navy.setStroke()
    let bridge = NSBezierPath()
    bridge.lineCapStyle = .round
    bridge.lineWidth = 42
    for x in [CGFloat(414), 610] {
        let half = round(x - 86, 368, 172, 124, 61)
        half.lineWidth = 40
        half.stroke()
    }
    bridge.move(to: NSPoint(x: 435, y: 430))
    bridge.line(to: NSPoint(x: 589, y: 430))
    bridge.stroke()
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let suffix = multiplier == 2 ? "@2x" : ""
        let name = "icon_\(size)x\(size)\(suffix).png"
        try icon(pixels: size * multiplier).write(to: directory.appendingPathComponent(name))
    }
}
