import Foundation
import CoreGraphics

/// Puts back the `\mathrm` the model dropped on a differential.
///
/// `\frac{dy}{dx}` and `\frac{\mathrm{d}y}{\mathrm{d}x}` are different formulas:
/// the differential `d` is upright, the variable after it is italic. The model
/// writes the italic one every time and the upright one about half the time
/// (roman-diff: 3 of 5 reads lost it), so the picture has to decide.
///
/// The picture does say it: math italic leans right (`dx/dy ≈ 0.2`), an upright
/// letter stands at `≈ 0`, and the difference survives even at script size. This
/// measures the leftmost letter of the numerator and of the denominator — the
/// two places a differential sits — and only touches the LaTeX when both are
/// straight and the reading has them plain.
public enum UprightInk {

    /// One connected piece of ink, with the drift of its centre line.
    public struct Core {
        public let minX: Int, maxX: Int, minY: Int, maxY: Int
        public let lean: Double
        public var height: Int { maxY - minY + 1 }
        public var width: Int { maxX - minX + 1 }
    }

    /// Below this the letter stands straight enough to be `\mathrm`.
    /// Measured on real TeX at 200 dpi: upright 0.01–0.09, italic 0.15–0.28.
    public static let straightLimit = 0.12
    /// Above this a letter is clearly math italic — the proof that this formula
    /// uses italic variables, so a straight neighbour is not just plain text.
    public static let italicFloor = 0.20
    /// A letter is a piece of ink at least this tall and this wide; dots and
    /// serifs are not letters.
    static let minimumHeight = 6
    static let minimumWidth = 3

    /// Letter-sized pieces inside a region, left to right.
    public static func cores(in image: CGImage, rect: CGRect) -> [Core] {
        let glyphs = BoldInk.glyphs(in: image)
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let inside = rect.intersection(bounds)
        guard !inside.isEmpty else { return [] }
        return glyphs
            .filter { glyph in
                let midY = CGFloat(glyph.minY + glyph.maxY) / 2
                let midX = CGFloat(glyph.minX + glyph.maxX) / 2
                return glyph.height >= minimumHeight && glyph.width >= minimumWidth
                    && inside.contains(CGPoint(x: midX, y: midY))
            }
            .map { Core(minX: $0.minX, maxX: $0.maxX, minY: $0.minY, maxY: $0.maxY, lean: $0.lean) }
            .sorted { $0.minX < $1.minX }
    }

    /// The leftmost letter of a region and whether it stands straight.
    public static func leftmost(in image: CGImage, rect: CGRect) -> (core: Core, straight: Bool)? {
        guard let core = cores(in: image, rect: rect).first else { return nil }
        return (core, abs(core.lean) <= straightLimit)
    }

    /// The fraction bar this work measures around: the longest rule a formula
    /// has. `FractionRemedy.outerBar` answers a different question (a bar with a
    /// nested bar inside it), which a plain `dy/dx` does not have.
    public static func bar(in image: CGImage) -> FractionRemedy.Bar? {
        FractionRemedy.bars(in: image).max { $0.length < $1.length }
    }

    /// Human-readable measurement, for `--upright-stats` and the log.
    public static func report(_ image: CGImage) -> String {
        guard let bar = bar(in: image),
              let regions = FractionRemedy.regions(for: bar, in: image) else {
            return "bars: \(FractionRemedy.bars(in: image).count), 쓸 수 있는 분수 없음"
        }
        var lines = ["bar: x=\(bar.x0)-\(bar.x1) y=\(bar.y)"]
        for (name, rect) in [("분자", regions.numerator), ("분모", regions.denominator)] {
            let list = cores(in: image, rect: rect)
            let detail = list.prefix(4).map {
                "x=\($0.minX) h=\($0.height) lean=\(String(format: "%+.3f", $0.lean))"
            }.joined(separator: " | ")
            lines.append("  \(name) [\(Int(rect.width))x\(Int(rect.height))] \(detail.isEmpty ? "글자 없음" : detail)")
        }
        return lines.joined(separator: "\n")
    }
}

/// Decides whether the reading's fraction is a differential whose `d` the model
/// left italic, using the measurement above.
public enum UprightWrap {

    /// `\frac{d y}{d x} = f(x)` → `\frac{\mathrm{d} y}{\mathrm{d} x} = f(x)` when
    /// the picture says the leading letter of both halves stands straight.
    ///
    /// Nothing happens unless: the first fraction of the reading starts, on both
    /// sides, with the same plain lowercase letter; that letter is not already
    /// styled; the picture's outer fraction bar gives regions where both leading
    /// letters are straight; and some letter in those regions is clearly italic
    /// (so this is math, not upright text). Any doubt keeps the reading.
    public static func wrap(latex: String, around image: CGImage) -> String {
        guard let fraction = firstFraction(latex) else { return latex }
        guard let numeratorLetter = leadingLetter(fraction.numerator),
              let denominatorLetter = leadingLetter(fraction.denominator),
              numeratorLetter == denominatorLetter else { return latex }
        guard let bar = UprightInk.bar(in: image),
              let regions = FractionRemedy.regions(for: bar, in: image) else { return latex }
        let numeratorCores = UprightInk.cores(in: image, rect: regions.numerator)
        let denominatorCores = UprightInk.cores(in: image, rect: regions.denominator)
        guard let firstNumerator = numeratorCores.first, let firstDenominator = denominatorCores.first,
              abs(firstNumerator.lean) <= UprightInk.straightLimit,
              abs(firstDenominator.lean) <= UprightInk.straightLimit else { return latex }
        // 증명: 이 수식의 다른 글자는 이탤릭이다. 아니면 그냥 직립 본문이라 건드리지 않는다.
        let others = (numeratorCores + denominatorCores).dropFirst().dropFirst()
        guard others.contains(where: { abs($0.lean) >= UprightInk.italicFloor }) else { return latex }

        let letter = String(numeratorLetter)
        return replacingFirstFraction(in: latex, with: fraction,
                                      numerator: "\\mathrm{" + letter + "}" + fraction.numerator.dropFirst(),
                                      denominator: "\\mathrm{" + letter + "}" + fraction.denominator.dropFirst())
    }

    struct Fraction {
        let range: Range<String.Index>     // \frac{…}{…} 전체
        let numerator: String
        let denominator: String
    }

    /// The first `\frac{A}{B}` in the reading, with its place in the string.
    static func firstFraction(_ latex: String) -> Fraction? {
        guard let start = latex.range(of: "\\frac")?.lowerBound else { return nil }
        var index = latex.index(start, offsetBy: "\\frac".count)
        func group() -> (text: String, end: String.Index)? {
            while index < latex.endIndex, latex[index] == " " { index = latex.index(after: index) }
            guard index < latex.endIndex, latex[index] == "{" else { return nil }
            var depth = 0
            var cursor = index
            let contentStart = latex.index(after: index)
            while cursor < latex.endIndex {
                if latex[cursor] == "{" { depth += 1 }
                if latex[cursor] == "}" {
                    depth -= 1
                    if depth == 0 {
                        let text = String(latex[contentStart..<cursor])
                        index = latex.index(after: cursor)
                        return (text, cursor)
                    }
                }
                cursor = latex.index(after: cursor)
            }
            return nil
        }
        guard let numerator = group(), let denominator = group() else { return nil }
        let end = latex.index(after: denominator.end)
        return Fraction(range: start..<end, numerator: numerator.text, denominator: denominator.text)
    }

    static func replacingFirstFraction(in latex: String, with fraction: Fraction,
                                       numerator: String, denominator: String) -> String {
        var result = latex
        result.replaceSubrange(fraction.range,
                               with: "\\frac{" + numerator + "}{" + denominator + "}")
        return result
    }

    /// The first character of a group, when it is a plain lowercase letter.
    static func leadingLetter(_ group: String) -> Character? {
        let trimmed = group.drop { $0 == " " }
        guard let first = trimmed.first, first.isLowercase, first.isLetter else { return nil }
        return first
    }
}
