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

    /// Gray pixels, normalized so that **ink is dark**: a dark-mode capture (white
    /// ink on a near-black page) is inverted here once, and every ink measurement
    /// further down can then assume "dark pixels are ink". The background is the
    /// most common brightness, so a light page stays as it is.
    public static func inkOnLight(_ image: CGImage) -> (pixels: [UInt8], width: Int, height: Int)? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return nil
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var histogram = [Int](repeating: 0, count: 256)
        for value in pixels { histogram[Int(value)] += 1 }
        let background = histogram.enumerated().max { $0.element < $1.element }?.offset ?? 255
        // A rendered crop can carry a one-pixel frame that is the *opposite* tone
        // (a dark page whose last column came out white): after normalization it
        // would ink every column and defeat run splitting, so edge lines that are
        // uniform apart from already-erased pixels are erased first.
        func eraseUniformEdges() {
            let backgroundValue = UInt8(background)
            func erase(_ indices: [Int]) {
                let values = indices.map { pixels[$0] }.filter { $0 != backgroundValue }
                guard let first = values.first, values.allSatisfy({ $0 == first }) else { return }
                for index in indices { pixels[index] = backgroundValue }
            }
            for _ in 0..<3 {
                for row in [0, height - 1] {
                    erase((0..<width).map { row * width + $0 })
                }
                for column in [0, width - 1] {
                    erase((0..<height).map { $0 * width + column })
                }
            }
        }
        eraseUniformEdges()
        if background < 128 {
            for index in 0..<pixels.count { pixels[index] = 255 - pixels[index] }
        }
        return (pixels, width, height)
    }

    /// Below this, the selection is blank (or a single stray pixel).
    /// Measured: blank crops are 0.000–0.05 %, real formulas 2.8–11.7 %.
    public static let minimumCoverage = 0.001

    public static func hasContent(_ image: CGImage) -> Bool {
        coverage(image) >= minimumCoverage
    }
}
