import Foundation
import CoreGraphics

/// How much of an image is ink, and is that enough to be worth recognising?
///
/// The on-device model happily invents a formula for a blank crop — an empty
/// white selection comes back as `\int_0^\infty e^{-x^2} dx` — so the pipeline
/// checks the pixels itself before spending a model call.
public enum ImageInk {

    /// Fraction of pixels that differ from the dominant background colour.
    /// Runs in a few milliseconds on a full-screen snip.
    public static func coverage(_ image: CGImage) -> Double {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return 0 }

        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return 1        // cannot tell: do not block the recognition
        }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var histogram = [Int](repeating: 0, count: 256)
        for value in pixels { histogram[Int(value)] += 1 }
        let background = histogram.enumerated().max { $0.element < $1.element }?.offset ?? 255

        var ink = 0
        for value in pixels where abs(Int(value) - background) > 48 { ink += 1 }
        return Double(ink) / Double(width * height)
    }

    /// Below this, the selection is blank (or a single stray pixel).
    /// Measured: blank crops are 0.000–0.05 %, real formulas 2.8–11.7 %.
    public static let minimumCoverage = 0.001

    public static func hasContent(_ image: CGImage) -> Bool {
        coverage(image) >= minimumCoverage
    }
}
