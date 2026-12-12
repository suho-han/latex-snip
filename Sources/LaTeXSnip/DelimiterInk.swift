import Foundation
import CoreGraphics

/// A tall pair of vertical bars is the one decoration the on-device model likes
/// to add on its own: the dark 18 pt render of `\mathbf{W}\mathbf{x} + \mathbf{b}`
/// came back as `\left| \mathbf{W} \mathbf{x} + \mathbf{b} \right|`, an absolute
/// value the picture never shows. A bar is also the easiest thing to *see*, so
/// the picture gets the last word: when no ink component is tall and thin enough
/// to be a rule, the delimiters the reading invented are dropped.
public enum DelimiterInk {

    public struct Pair: Equatable {
        public let open: String
        public let close: String
    }

    public static let pairs: [Pair] = [
        Pair(open: "\\left|", close: "\\right|"),
        Pair(open: "\\left\\vert", close: "\\right\\vert"),
        Pair(open: "\\left\\lvert", close: "\\right\\rvert"),
        Pair(open: "\\left\\|", close: "\\right\\|"),
        Pair(open: "\\left\\Vert", close: "\\right\\Vert"),
    ]

    /// A rule: much taller than a letter and no wider than a stroke.
    ///
    /// The reference height comes from the **wide** components only: the bars
    /// themselves are height 27 on a 10 pt render where the letters are 13, and
    /// letting them into the average hides them (`\|\mathbf{x}\|_2` lost its
    /// norm bars that way).
    public static func hasRule(in image: CGImage) -> Bool {
        guard let components = AccentAdd.components(of: image) else { return false }
        let letters = components.filter { $0.width >= 4 && $0.height >= 6 }.map { $0.height }.sorted()
        guard !letters.isEmpty else { return false }
        let main = letters[letters.count / 2]
        let barHeight = Int(Double(main) * 1.2)
        return components.contains { component in
            component.width <= 3 && component.height >= barHeight
        }
    }

    /// Returns the reading without a bar pair the picture does not show.
    public static func drop(latex: String, around image: CGImage) -> String? {
        let present = pairs.filter { latex.contains($0.open) && latex.contains($0.close) }
        guard !present.isEmpty, !hasRule(in: image) else { return nil }
        var text = latex
        for pair in present {
            text = text.replacingOccurrences(of: pair.open, with: "")
            text = text.replacingOccurrences(of: pair.close, with: "")
        }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}
