import Foundation

public struct RGB: Equatable, Codable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static let one = RGB(1, 1, 1)
    public static let gray = RGB(104, 104, 104)
    public var values: [Double] { [r, g, b] }
    public var peak: Double { max(r, g, b) }

    public func map(_ transform: (Double) -> Double) -> RGB {
        RGB(transform(r), transform(g), transform(b))
    }

    public static func * (lhs: RGB, rhs: RGB) -> RGB {
        RGB(lhs.r * rhs.r, lhs.g * rhs.g, lhs.b * rhs.b)
    }

    public static func / (lhs: RGB, rhs: RGB) -> RGB {
        RGB(lhs.r / rhs.r, lhs.g / rhs.g, lhs.b / rhs.b)
    }
}

public struct Adjustment: Codable, Equatable, Sendable {
    public var gain: RGB
    public var brightness: Double
    public var exponent: Double

    public init(gain: RGB = .one, brightness: Double = 1, exponent: Double = 1) {
        self.gain = gain
        self.brightness = brightness
        self.exponent = exponent
    }

    public static let neutral = Adjustment()
    public static let channelRange = 0.65...1.0
    public static let brightnessRange = 0.70...1.0
    public static let exponentRange = 0.80...1.20

    public var valid: Bool {
        gain.values.allSatisfy(Self.channelRange.contains)
        && Self.brightnessRange.contains(brightness)
        && Self.exponentRange.contains(exponent)
    }

    public var channels: RGB { gain.map { $0 * brightness } }

    public func estimate(_ sample: RGB) -> RGB {
        sample * channels.map { $0 * pow(RGB.gray.g / 255.0, exponent - 1) }
    }
}

public enum SamplingError: String, LocalizedError, Equatable, Sendable {
    case outside = "Pick the center of the large gray patch."
    case shadow = "This spot is too dark. Try the gray patch or increase the exposure."
    case clipped = "The highlights are clipped. Lower the exposure and try again."
    case colored = "This looks like a color swatch. Choose the large gray patch."
    case edge = "This area crosses an edge. Move closer to the center of the gray patch."
    case duplicate = "That spot is already assigned. Choose a different screen."
    case image = "This photo could not be opened. Choose a HEIC, JPEG or PNG under 80 MB."

    public var errorDescription: String? { rawValue }

    public static func check(_ sample: RGB) throws {
        guard sample.values.allSatisfy({ $0.isFinite && $0 >= 32 }) else { throw SamplingError.shadow }
        guard sample.peak <= 242 else { throw SamplingError.clipped }
        guard sample.peak <= min(sample.r, sample.g, sample.b) * 1.85 else { throw SamplingError.colored }
    }
}

public struct Recommendation: Equatable, Sendable {
    public let adjustment: Adjustment
    public let limited: Bool

    /// Compare the same patch in one exposure. Normalize to the largest required
    /// gain so no channel is amplified. This is a visual estimate, not an ICC fit.
    public init(reference: RGB, measured: RGB, reduceBrightness: Bool) throws {
        try SamplingError.check(reference)
        try SamplingError.check(measured)
        let ratio = reference / measured
        let gain = ratio.map { $0 / ratio.peak }
        let brightness = reduceBrightness ? min(1, ratio.peak) : 1
        let bounded = gain.map { max(Adjustment.channelRange.lowerBound, min(1, $0)) }
        let level = max(Adjustment.brightnessRange.lowerBound, brightness)
        let rounded = bounded.map { ($0 * 1000).rounded() / 1000 }
        self.limited = gain != bounded || level != brightness || (reduceBrightness && ratio.peak > 1.04)
        self.adjustment = Adjustment(gain: rounded, brightness: (level * 1000).rounded() / 1000)
    }
}

public struct Profile: Codable, Equatable, Sendable {
    public let displays: [String]
    public let reference: String
    public let adjustments: [String: Adjustment]

    public init(displays: [String], reference: String, adjustments: [String: Adjustment]) {
        self.displays = displays.sorted()
        self.reference = reference
        self.adjustments = adjustments.filter { $0.value != .neutral }
    }

    public static func canCompare(reference: String, samples: Set<String>, adjustable: Set<String>) -> Bool {
        samples.contains(reference) && !samples.intersection(adjustable).subtracting([reference]).isEmpty
    }

    public func matches(_ connected: [String]) -> Bool {
        displays == connected.sorted() && !displays.isEmpty && displays.count == Set(displays).count
        && displays.contains(reference) && adjustments[reference] == nil
        && !adjustments.isEmpty
        && adjustments.allSatisfy { displays.contains($0.key) && $0.value.valid && $0.value != .neutral }
    }
}
