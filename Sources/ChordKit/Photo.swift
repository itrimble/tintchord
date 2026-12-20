import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public struct Reading: Equatable, Sendable {
    public let point: CGPoint
    public let rgb: RGB

    public init(point: CGPoint, rgb: RGB) {
        self.point = point
        self.rgb = rgb
    }
}

/// All coordinates are normalized to the upright image, with origin at top left.
/// Keep an sRGB thumbnail and its pixels in memory only. No filenames or metadata
/// are passed to the saved match.
public final class Photo: @unchecked Sendable {
    public let image: CGImage
    public var size: CGSize { CGSize(width: image.width, height: image.height) }
    private let pixels: Data

    public convenience init(url: URL) throws {
        guard url.isFileURL,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= 80_000_000,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let tag = CGImageSourceGetType(source),
              let type = UTType(tag as String),
              [UTType.heic, .heif, .jpeg, .png].contains(where: { type.conforms(to: $0) })
        else { throw SamplingError.image }
        let options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: 3600,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw SamplingError.image }
        try self.init(image: image)
    }

    public init(image: CGImage) throws {
        let w = image.width, h = image.height
        guard (32...4096).contains(w), (32...4096).contains(h),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                        CGBitmapInfo.byteOrder32Big.rawValue),
              let storage = context.data else { throw SamplingError.image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let converted = context.makeImage() else { throw SamplingError.image }
        self.image = converted
        self.pixels = Data(bytes: storage, count: w * h * 4)
    }

    public func sample(at point: CGPoint, excluding others: [Reading] = []) throws -> Reading {
        guard (0..<1).contains(point.x), (0..<1).contains(point.y) else { throw SamplingError.outside }
        let w = image.width, h = image.height
        let radius = min(18, max(2, min(w, h) / 180))
        let x = Int(point.x * CGFloat(w)), y = Int(point.y * CGFloat(h))
        guard x >= radius, x < w - radius, y >= radius, y < h - radius else { throw SamplingError.outside }
        for other in others {
            let dx = (other.point.x - point.x) * CGFloat(w)
            let dy = (other.point.y - point.y) * CGFloat(h)
            if hypot(dx, dy) <= CGFloat(radius * 4) { throw SamplingError.duplicate }
        }
        // A distant prompter may occupy only a few pixels. Narrow the box
        // around the same center, never move it to a different patch.
        var width = radius
        while true {
            do { return try median(at: point, x: x, y: y, radius: width) }
            catch SamplingError.edge where width > 2 { width = max(2, width / 2) }
        }
    }

    private func median(at point: CGPoint, x: Int, y: Int, radius: Int) throws -> Reading {
        let w = image.width
        var channels = [[UInt8]](repeating: [], count: 3)
        try pixels.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for row in (y - radius)...(y + radius) {
                for col in (x - radius)...(x + radius) {
                    let index = (row * w + col) * 4
                    guard bytes[index + 3] == 255 else { throw SamplingError.edge }
                    for i in 0..<3 { channels[i].append(bytes[index + i]) }
                }
            }
        }
        let median = try channels.map { c -> Double in
            let sorted = c.sorted()
            let span = Int(sorted[sorted.count * 9 / 10]) - Int(sorted[sorted.count / 10])
            guard span <= 30 else { throw SamplingError.edge }
            return Double(sorted[sorted.count / 2])
        }
        let value = RGB(median[0], median[1], median[2])
        try SamplingError.check(value)
        return Reading(point: point, rgb: value)
    }

    /// The code carries just the screen letter. Ignore all other payloads,
    /// including URLs. Try a mirrored pass for teleprompters and mirror displays.
    public func locate(labels: [String]) -> [String: Reading] {
        var found: [String: Reading] = [:]
        for mirrored in [false, true] where found.count < labels.count {
            if Task.isCancelled { break }
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            let handler = VNImageRequestHandler(cgImage: image, orientation: mirrored ? .upMirrored : .up)
            guard (try? handler.perform([request])) != nil else { continue }
            for code in request.results ?? [] {
                guard let payload = code.payloadStringValue,
                      let label = labels.first(where: { payload == CardArt.payload($0) }),
                      found[label] == nil else { continue }
                let a = code.topLeft, b = code.topRight, c = code.bottomLeft, d = code.bottomRight
                let offset = CardArt.offset
                var x = (a.x + b.x + c.x + d.x) / 4 + offset * (b.x + d.x - a.x - c.x) / 2
                let y = (a.y + b.y + c.y + d.y) / 4 + offset * (b.y + d.y - a.y - c.y) / 2
                if mirrored { x = 1 - x }
                if let reading = try? sample(at: CGPoint(x: x, y: 1 - y), excluding: Array(found.values)) {
                    found[label] = reading
                }
            }
        }
        return found
    }
}
