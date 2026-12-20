import CoreGraphics
import CoreImage
import CoreText
import Foundation

public enum CardArt {
    public static let width = 1000
    public static let height = 420
    // Version 1 QR, 21 modules at 12 px. Center at (184, 163).
    static let offset: CGFloat = (500.0 - 184.0) / (21.0 * 12)
    static func payload(_ letter: String) -> String { "TC-\(letter)" }
    private static let renderer = CIContext(options: [.cacheIntermediates: false])

    private static func surface(_ w: Int, _ h: Int) throws -> CGContext {
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: sRGB,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw SamplingError.image }
        context.interpolationQuality = .none
        return context
    }

    private static func qr(_ text: String) throws -> CGImage {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { throw SamplingError.image }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let qr = filter.outputImage,
              let image = renderer.createCGImage(qr, from: qr.extent) else { throw SamplingError.image }
        return image
    }

    public static func make(label: String, sample: RGB = .gray) throws -> CGImage {
        let ctx = try surface(width, height)
        let tint = sample / RGB.gray
        func swatch(_ rgb: RGB, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            let value = (rgb * tint).map { min(1, $0 / 255) }
            ctx.setFillColor(red: value.r, green: value.g, blue: value.b, alpha: 1)
            ctx.fill(CGRect(x: x, y: height - y - h, width: w, height: h))
        }
        swatch(RGB(30, 30, 30), 0, 0, width, height)
        swatch(RGB(255, 255, 255), 18, 4, 316, 316)
        ctx.draw(try qr(payload(label)), in: CGRect(x: 46, y: height - 301, width: 276, height: 276))
        swatch(.gray, 350, 14, 300, 298)
        for (index, level) in [32.0, 68, 166, 214].enumerated() {
            swatch(RGB(level, level, level), 666 + (index % 2) * 162, 14 + (index / 2) * 155, 150, 143)
        }
        let colors = [
            RGB(200, 77, 74), RGB(225, 164, 63), RGB(76, 163, 96),
            RGB(54, 163, 180), RGB(83, 111, 210), RGB(171, 90, 170)
        ]
        for (index, color) in colors.enumerated() {
            swatch(color, 18 + index * 143, 334, 132, 72)
        }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 70, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
        ]
        ctx.textPosition = CGPoint(x: 886, y: 24)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attributes)), ctx)
        guard let image = ctx.makeImage() else { throw SamplingError.image }
        return image
    }

    /// A synthetic in-app exercise using the actual card generator and detector.
    /// The photographic workflow itself never depends on these coordinates.
    public static let exampleColors = [RGB.gray, RGB(122, 105, 92), RGB(92, 105, 123), RGB(102, 119, 105)]

    public static func example(mirrorLast: Bool = false) throws -> Photo {
        let ctx = try surface(2216, 1096)
        ctx.setFillColor(red: 0.115, green: 0.133, blue: 0.18, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        for (index, label) in ["A", "B", "C", "D"].enumerated() {
            let x = 72 + 1072 * (index % 2), y = 76 + 524 * (1 - index / 2)
            let rect = CGRect(x: x, y: y, width: width, height: height)
            ctx.setFillColor(gray: 0.07, alpha: 1)
            ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: -22, dy: -22), cornerWidth: 26, cornerHeight: 26, transform: nil))
            ctx.fillPath()
            ctx.saveGState()
            if mirrorLast && label == "D" {
                ctx.translateBy(x: rect.midX * 2, y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            ctx.draw(try make(label: label, sample: exampleColors[index]), in: rect)
            ctx.restoreGState()
        }
        guard let image = ctx.makeImage() else { throw SamplingError.image }
        return try Photo(image: image)
    }
}
