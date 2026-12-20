import XCTest
import ImageIO
@testable import ChordKit

final class PhotoTests: XCTestCase {
    let labels = ["A", "B", "C", "D"]

    func testPartialPhotoNeedsTheReferenceAndAWritableTarget() {
        XCTAssertTrue(Profile.canCompare(reference: "A", samples: ["A", "C"], adjustable: ["B", "C", "D"]))
        XCTAssertFalse(Profile.canCompare(reference: "A", samples: ["B", "C"], adjustable: ["B", "C", "D"]))
        XCTAssertFalse(Profile.canCompare(reference: "A", samples: ["A"], adjustable: ["A", "B"]))
        XCTAssertFalse(Profile.canCompare(reference: "A", samples: ["A", "C"], adjustable: ["A", "B"]))
    }

    func testDetectedCentersMatchEveryCard() throws {
        let photo = try CardArt.example()
        let samples = photo.locate(labels: labels)
        XCTAssertEqual(samples.count, 4)
        for (index, letter) in labels.enumerated() {
            let sample = try XCTUnwrap(samples[letter])
            XCTAssertEqual(sample.rgb, CardArt.exampleColors[index])
            XCTAssertEqual(sample.point.x, (572 + Double(index % 2) * 1072) / 2216, accuracy: 0.02)
        }
    }

    func testMirroredCard() throws {
        let photo = try CardArt.example(mirrorLast: true)
        let found = photo.locate(labels: labels)
        XCTAssertEqual(found.count, 4)
        XCTAssertEqual(found["D"]?.rgb, CardArt.exampleColors[3])
    }

    func testIgnoresUnknownLetters() throws {
        let photo = try CardArt.example()
        XCTAssertEqual(Set(photo.locate(labels: ["A", "C", "X"]).keys), Set(["A", "C"]))
    }

    func testManualAndDuplicateSample() throws {
        let photo = try CardArt.example()
        let sample = try photo.sample(at: CGPoint(x: 0.26, y: 0.25))
        XCTAssertEqual(sample.rgb, .gray)
        XCTAssertThrowsError(try photo.sample(at: sample.point, excluding: [sample])) {
            XCTAssertEqual($0 as? SamplingError, .duplicate)
        }
        for invalid in [CGPoint.zero, CGPoint(x: 1, y: 1), CGPoint(x: CGFloat.nan, y: 0.5)] {
            XCTAssertThrowsError(try photo.sample(at: invalid))
        }
        XCTAssertThrowsError(try photo.sample(at: CGPoint(x: 0.1, y: 0.40)))
    }

    func testSmallPatchFallsBackToCleanCenterAndRejectsTheEdge() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1440, height: 1440, bitsPerComponent: 8,
                                             bytesPerRow: 1440 * 4, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1440, height: 1440))
        context.setFillColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        context.fill(CGRect(x: 716, y: 716, width: 9, height: 9))
        let image = try Photo(image: XCTUnwrap(context.makeImage()))
        let value = try image.sample(at: CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(value.rgb.r, 128, accuracy: 1)
        XCTAssertThrowsError(try image.sample(at: CGPoint(x: 716.0 / 1440, y: 0.5)))
    }

    func testCardUsesDarkerNeutralToLeaveCameraHeadroom() {
        XCTAssertEqual(RGB.gray, RGB(104, 104, 104))
    }

    func testBadAndExtremeSamples() throws {
        for sample in [RGB(20, 20, 20), RGB(255, 190, 190), RGB(199, 55, 55), RGB(.nan, 0, 100)] {
            XCTAssertThrowsError(try SamplingError.check(sample))
        }
    }

    func testOrientationAndFormats() throws {
        let input = try CardArt.make(label: "A")
        for type in ["public.png", "public.jpeg", "public.heic"] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
            CGImageDestinationAddImage(dest, input, [kCGImagePropertyOrientation: 6] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
            let photo = try Photo(url: url)
            if type == "public.jpeg" { XCTAssertEqual(photo.image.width, input.height) }
            let rgb = try photo.sample(at: CGPoint(x: 0.5, y: 0.5)).rgb
            for value in rgb.values { XCTAssertEqual(value, RGB.gray.g, accuracy: 5) }
        }
    }

    func testRejectsNonImagesAndRemoteURLs() throws {
        XCTAssertThrowsError(try Photo(url: URL(fileURLWithPath: #filePath)))
        XCTAssertThrowsError(try Photo(url: XCTUnwrap(URL(string: "https://example.invalid/image.png"))))
    }

    func testColorOnlyAndBrightnessEstimates() throws {
        let a = try Recommendation(reference: .gray, measured: RGB(130, 130, 130), reduceBrightness: false)
        let b = try Recommendation(reference: .gray, measured: RGB(130, 130, 130), reduceBrightness: true)
        XCTAssertEqual(a.adjustment, .neutral)
        XCTAssertEqual(b.adjustment.brightness, 0.8)
        for rgb in CardArt.exampleColors {
            let result = try Recommendation(reference: .gray, measured: rgb, reduceBrightness: false)
            XCTAssertTrue(result.adjustment.valid)
            XCTAssertEqual(result.adjustment.gain.peak, 1)
            let balanced = result.adjustment.estimate(rgb)
            XCTAssertEqual(balanced.r, balanced.g, accuracy: 0.18)
            XCTAssertEqual(balanced.g, balanced.b, accuracy: 0.18)
        }
    }

    func testLimitedAndExposureInvariant() throws {
        let first = try Recommendation(reference: .gray, measured: RGB(190, 150, 120), reduceBrightness: false)
        let second = try Recommendation(reference: RGB(52, 52, 52), measured: RGB(95, 75, 60), reduceBrightness: false)
        XCTAssertEqual(first, second)
        XCTAssertTrue(first.limited)
        XCTAssertTrue(first.adjustment.valid)
        let dim = try Recommendation(reference: .gray, measured: RGB(85, 85, 85), reduceBrightness: true)
        XCTAssertTrue(dim.limited)
        XCTAssertEqual(dim.adjustment, .neutral)
    }
}
