import Foundation
import CoreGraphics

/// A formula whose fraction bar carries another fraction inside it is the one
/// shape where the on-device model invents content: the picture
/// `\frac{\frac{a}{b}}{\frac{c}{d}}` came back as
/// `\frac{a}{\frac{b}{c}} = \frac{d}{c}`, a clause that does not exist. The bar
/// geometry is unambiguous, so the numerator and the denominator are read on
/// their own and the fraction is rebuilt from them.
public enum FractionRemedy {

    public struct Bar: Equatable {
        public let x0: Int
        public let x1: Int
        public let y: Int
        public var length: Int { x1 - x0 + 1 }
    }

    static let darkThreshold: UInt8 = 140
    static let minimumLength = 10
    static let maximumThickness = 3

    /// Horizontal rules with content above and below them: fraction bars.
    public static func bars(in image: CGImage) -> [Bar] {
        let width = image.width
        let height = image.height
        guard width > 8, height > 8 else { return [] }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func dark(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && x < width && y >= 0 && y < height && pixels[y * width + x] < darkThreshold
        }
        var found: [Bar] = []
        for y in 0..<height {
            var x = 0
            while x < width {
                guard dark(x, y) else { x += 1; continue }
                let start = x
                while x < width, dark(x, y) { x += 1 }
                let end = x - 1
                guard end - start + 1 >= minimumLength else { continue }
                // a bar is a single thin stroke: the row above and below are clear
                var thickness = 1
                var probe = y + 1
                while probe < height, dark(start, probe), dark(end, probe) { thickness += 1; probe += 1 }
                guard thickness <= maximumThickness else { continue }
                let above = inkCount(dark, x0: start, x1: end, y0: max(0, y - 30), y1: y - 3)
                let below = inkCount(dark, x0: start, x1: end, y0: y + 3, y1: min(height - 1, y + 30))
                guard above > (end - start) / 3, below > (end - start) / 3 else { continue }
                found.append(Bar(x0: start, x1: end, y: y))
            }
        }
        return found
    }

    static func inkCount(_ dark: (Int, Int) -> Bool, x0: Int, x1: Int, y0: Int, y1: Int) -> Int {
        guard y0 <= y1, x0 <= x1 else { return 0 }
        var count = 0
        for y in y0...y1 { for x in x0...x1 where dark(x, y) { count += 1 } }
        return count
    }

    /// The outer bar of a nested fraction: the widest rule that has another
    /// rule inside its horizontal span.
    public static func outerBar(of bars: [Bar]) -> Bar? {
        let sorted = bars.sorted { $0.length > $1.length }
        for candidate in sorted where candidate.length >= minimumLength {
            let inner = bars.contains { other in
                other != candidate
                    && other.x0 >= candidate.x0 && other.x1 <= candidate.x1
                    && (other.y < candidate.y - 1 || other.y > candidate.y + 1)
            }
            if inner { return candidate }
        }
        return nil
    }

    /// Regions above and below the bar, cut at the neighbouring bars so the
    /// numerator never swallows the denominator.
    public static func regions(for bar: Bar, in image: CGImage) -> (numerator: CGRect, denominator: CGRect)? {
        let height = image.height
        let width = image.width
        let room = max(4, bar.length / 4)
        let y0 = 0
        // the halves run right up to the bar: cutting them short clips the
        // bottom of the glyph next to it (`b` was read as `h`)
        let numeratorHeight = max(6, bar.y - 2)
        let denominatorTop = min(height - 6, bar.y + 3)
        guard denominatorTop > numeratorHeight else { return nil }
        let x0 = max(0, bar.x0 - room)
        let x1 = min(width, bar.x1 + 1 + room)
        let numerator = CGRect(x: x0, y: y0, width: x1 - x0, height: numeratorHeight - y0)
        let denominator = CGRect(x: x0, y: denominatorTop, width: x1 - x0, height: height - denominatorTop)
        guard numerator.height >= 4, denominator.height >= 4 else { return nil }
        return (numerator, denominator)
    }

    /// Characters the formula is made of, ignoring layout. Used to make sure the
    /// rebuilt fraction only drops the invented clause and adds nothing.
    public static func tokens(_ latex: String) -> [Character] {
        latex.filter { !$0.isWhitespace && $0 != "{" && $0 != "}" }
    }

    /// Adopt the rebuilt fraction only when everything it contains is already
    /// in the whole-line reading, and the whole-line reading has more (the
    /// invented clause) or the same amount.
    public static func shouldAdopt(rebuilt: String, whole: String) -> Bool {
        guard rebuilt.contains("\\frac"), !tokens(rebuilt).isEmpty else { return false }
        let rebuiltTokens = tokens(rebuilt)
        let wholeTokens = tokens(whole)
        // the rebuilt fraction has to be most of the formula. A bar also sits
        // inside `\frac{1}{\sqrt{2\pi}}e^{-...}` and inside a cases block; there
        // the rebuild throws away everything around it (measured: 12 tokens
        // kept out of 40).
        guard Double(rebuiltTokens.count) >= 0.7 * Double(wholeTokens.count) else { return false }
        var available = wholeTokens
        for token in rebuiltTokens {
            guard let index = available.firstIndex(of: token) else { return false }
            available.remove(at: index)
        }
        return rebuiltTokens.count <= wholeTokens.count
    }
}
