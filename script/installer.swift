import AppKit
import Foundation

// Finder uses points. dmgbuild combines the two backdrops into one HiDPI TIFF.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

for factor in [1, 2] {
    let width = 620, height = 378
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * factor, pixelsHigh: height * factor,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(x: 0, y: 0, width: width, height: height)
    let ink = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.2, alpha: 1)
    NSGradient(starting: NSColor(srgbRed: 0.16, green: 0.15, blue: 0.36, alpha: 1), ending: ink)!
        .draw(in: rect, angle: -65)
    func label(_ text: String, y: Double, size: Double, weight: NSFont.Weight, alpha: Double = 1) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor.white.withAlphaComponent(alpha)
        ]
        let string = NSAttributedString(string: text, attributes: attrs)
        string.draw(at: CGPoint(x: (620 - string.size().width) / 2, y: y))
    }
    label("TintChord", y: 301, size: 32, weight: .semibold)
    label("Drag TintChord to Applications.", y: 267, size: 16, weight: .medium, alpha: 0.9)
    let colors = [NSColor.systemRed, .systemOrange, .systemMint, .systemCyan]
    for (i, color) in colors.enumerated() {
        let y = 183.0 + 11 * (1.5 - Double(i))
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 242, y: y))
        line.curve(to: NSPoint(x: 327, y: 183), controlPoint1: NSPoint(x: 290, y: y),
                   controlPoint2: NSPoint(x: 285, y: 183))
        line.lineWidth = 4.5
        line.lineCapStyle = .round
        color.setStroke()
        line.stroke()
    }
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 318, y: 183))
    arrow.line(to: NSPoint(x: 373, y: 183))
    arrow.move(to: NSPoint(x: 360, y: 196))
    arrow.line(to: NSPoint(x: 373, y: 183))
    arrow.line(to: NSPoint(x: 360, y: 170))
    arrow.lineWidth = 4.5
    arrow.lineJoinStyle = .round
    arrow.lineCapStyle = .round
    NSColor.white.setStroke()
    arrow.stroke()
    label("Open the app from Applications to get started.", y: 32, size: 13, weight: .regular, alpha: 0.8)
    NSGraphicsContext.restoreGraphicsState()
    let output = destination.appendingPathComponent(factor == 1 ? "Install.png" : "Install@2x.png")
    try rep.representation(using: .png, properties: [:])!.write(to: output)
}
