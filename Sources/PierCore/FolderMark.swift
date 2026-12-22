import AppKit
import UniformTypeIdentifiers

enum FolderMark {
    static func set(on url: URL, connected: Bool) throws {
        guard NSWorkspace.shared.setIcon(image(connected: connected), forFile: url.path, options: [])
        else { throw LinkProblem.inaccessible }
    }

    private static func image(connected: Bool) -> NSImage {
        let pixels = 512
        let image = NSImage(size: .init(width: pixels, height: pixels))
        let base = NSWorkspace.shared.icon(for: .folder)
        let ink = NSColor(srgbRed: 0.045, green: 0.12, blue: 0.19, alpha: 1)
        let tint = connected ? NSColor(srgbRed: 0.16, green: 0.91, blue: 0.52, alpha: 1)
                             : NSColor(srgbRed: 0.68, green: 0.71, blue: 0.75, alpha: 1)
        image.lockFocus()
        base.draw(in: CGRect(x: 0, y: 0, width: 495, height: 495), from: .zero,
                  operation: .sourceOver, fraction: connected ? 1 : 0.32)
        ink.setFill()
        NSBezierPath(ovalIn: NSRect(x: 242, y: 6, width: 264, height: 264)).fill()
        tint.setFill()
        NSBezierPath(ovalIn: NSRect(x: 258, y: 22, width: 232, height: 232)).fill()
        ink.setStroke()
        for x in [282, 388] {
            let loop = NSBezierPath(roundedRect: NSRect(x: x, y: 107, width: 78, height: 62),
                                    xRadius: 30, yRadius: 30)
            loop.lineWidth = 19
            loop.stroke()
        }
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 335, y: 138))
        line.line(to: NSPoint(x: 413, y: 138))
        line.lineWidth = 19
        line.lineCapStyle = .round
        line.stroke()
        image.unlockFocus()
        return image
    }
}
