import AppKit

// Rebuild the repository's project diagram with “swift Scripts/DrawOverview.swift”.
let width = 1200, height = 406
let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * 2, pixelsHigh: height * 2,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)!
NSGraphicsContext.current!.cgContext.scaleBy(x: 2, y: 2)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat,
         _ fill: NSColor, border: NSColor? = nil) -> NSBezierPath {
    let path = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    fill.setFill()
    path.fill()
    if let border { border.setStroke(); path.stroke() }
    return path
}

func label(_ title: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
           _ weight: NSFont.Weight = .medium, _ ink: NSColor = .white, tracking: CGFloat = 0) {
    (title as NSString).draw(at: NSPoint(x: x, y: y),
                             withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                              .foregroundColor: ink, .kern: tracking])
}

func line(_ points: [(CGFloat, CGFloat)], _ ink: NSColor, _ thickness: CGFloat = 1.5) {
    let path = NSBezierPath()
    for (index, point) in points.enumerated() {
        let p = NSPoint(x: point.0, y: point.1)
        if index == 0 { path.move(to: p) } else { path.line(to: p) }
    }
    path.lineWidth = thickness
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    ink.setStroke()
    path.stroke()
}

let navy = color(0x081326), mist = color(0xc0d5f5), mint = color(0x56f3d9)
let frame = box(0, 0, 1200, 406, 24, navy)
frame.addClip()
NSGradient(colors: [color(0x11386b), navy])!.draw(in: frame, relativeCenterPosition: NSPoint(x: 0.41, y: 0.12))
for i in 0..<18 {
    let curve = NSBezierPath()
    let k = CGFloat(i) * 10
    curve.move(to: NSPoint(x: 285 + k, y: -2))
    curve.curve(to: NSPoint(x: 1240, y: 396 - k),
                controlPoint1: NSPoint(x: 615 + k, y: 128),
                controlPoint2: NSPoint(x: 724, y: 385 - k))
    color(0x57ccff, 0.105).setStroke()
    curve.stroke()
}
NSImage(contentsOfFile: "docs/FolderPier.png")!.draw(in: NSRect(x: 51, y: 252, width: 106, height: 106))
label("FolderPier", 166, 266, 63, .bold, .white, tracking: -2.5)
label("One project.", 64, 183, 43, .semibold, .white, tracking: -1.2)
label("Across drives.", 64, 133, 43, .semibold, mint, tracking: -1.2)
label("A native Mac app and command-line tool", 66, 70, 21, .regular, mist)

let edge = color(0x9ecbff, 0.30)
_ = box(558, 48, 340, 310, 23, color(0x101e36), border: edge)
for (i, fill) in [0xff716b, 0xffc257, 0x4bd78a].enumerated() {
    _ = box(582 + CGFloat(i * 19), 327, 12, 12, 6, color(fill))
}
label("Studio", 689, 320, 21, .semibold)
line([(558, 305), (898, 305)], edge, 1)
func folder(_ y: CGFloat, _ text: String, linked: Bool) {
    _ = box(597, y - 16, 49, 32, 5, color(0x3886d8))
    _ = box(597, y + 9, 21, 12, 4, color(0x3886d8))
    _ = box(600, y + 3, 43, 10, 3, .white)
    let front = box(596, y - 17, 51, 27, 5, .clear)
    NSGradient(starting: color(0x449fe9), ending: color(0x97e2ff))!.draw(in: front, angle: 90)
    label(text, 667, y - 14, 23, .medium)
    if linked {
        _ = box(631, y - 22, 21, 21, 11, .white)
        line([(637, y - 16), (646, y - 7), (639, y - 7)], navy, 2)
        line([(646, y - 7), (646, y - 14)], navy, 2)
        _ = box(858, y - 5, 10, 10, 5, mint)
    }
}
folder(260, "Notes", linked: false)
label("Mac", 822, 248, 19, .medium, mist)
for y in [CGFloat(222), 143] { line([(591, y), (866, y)], edge, 0.8) }
folder(182, "Footage", linked: true)
folder(103, "Renders", linked: true)
line([(864, 182), (935, 182), (935, 103), (864, 103)], mint, 2.4)
line([(935, 143), (1006, 143)], mint, 2.4)
_ = box(930, 138, 10, 10, 5, mint)
let disk = box(996, 103, 134, 184, 20, .clear)
NSGradient(colors: [color(0x849fbc), color(0xf7fbff), color(0xabc4de)])!.draw(in: disk, angle: 36)
_ = box(1000, 107, 126, 176, 17, color(0x152941))
let top = box(1004, 124, 118, 155, 14, .clear)
NSGradient(starting: color(0x32496a), ending: color(0x587396))!.draw(in: top, angle: 60)
for i in 0..<9 {
    let x = 1015 + CGFloat(i) * 12
    line([(x, 151), (x, 259)], color(0x132941, 0.44), 4.5)
    line([(x + 2.7, 151), (x + 2.7, 259)], color(0xc3ddff, 0.26), 1)
}
_ = box(1051, 113, 24, 4, 2, mint)
label("Studio SSD", 1005, 62, 21, .semibold)
try canvas.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/Overview.png"))
