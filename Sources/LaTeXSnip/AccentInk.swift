import Foundation
import CoreGraphics

/// Checks the accents the model claims against the accents the picture shows.
///
/// The model adds accents that are not there: `\hat{\mathbf{y}}` came back as
/// `\hat{\mathbf{\dot{y}}}` in 7 of 10 reads of the same picture, and there is
/// no dot above that letter in the image. An accent is a separate, small mark
/// above a glyph, so the picture can be counted.
public enum AccentInk {

    enum Kind {
        case wide    // hat, bar, tilde, vec, check, breve: wider than it is tall
        case dot     // dot, acute, grave: about as wide as it is tall
    }

    struct Claim {
        let kind: Kind
        let command: String
        let range: Range<Int>     // the whole `\dot{y}` span, unwrapped on removal
    }

    static let wideCommands: Set<String> = ["hat", "widehat", "bar", "overline", "tilde",
                                            "widetilde", "vec", "check", "breve"]
    static let dotCommands: Set<String> = ["dot", "ddot", "acute", "grave"]
    /// Wide on normal text, but under 5 px at 8 pt or on a low-resolution capture,
    /// where the picture cannot tell them from a dot.
    static let shrinkingCommands: Set<String> = ["check", "breve"]

    /// Accent commands in the LaTeX, in order, with the span they cover.
    static func claims(in latex: String) -> [Claim] {
        let characters = Array(latex)
        var out: [Claim] = []
        var index = 0
        while index < characters.count {
            guard characters[index] == "\\" else { index += 1; continue }
            var end = index + 1
            while end < characters.count, characters[end].isLetter { end += 1 }
            let name = String(characters[(index + 1)..<end])
            let kind: Kind?
            switch name {
            case _ where wideCommands.contains(name): kind = .wide
            case _ where dotCommands.contains(name): kind = .dot
            default: kind = nil
            }
            guard let kind else { index = end; continue }

            // the group the accent applies to: `\dot{y}` or `\dot y`
            var close = end
            var applies = false
            while close < characters.count, characters[close] == " " { close += 1 }
            if close < characters.count, characters[close] == "{" {
                var depth = 0
                while close < characters.count {
                    if characters[close] == "{" { depth += 1 }
                    if characters[close] == "}" {
                        depth -= 1
                        if depth == 0 { close += 1; break }
                    }
                    close += 1
                }
                applies = true
            } else if close < characters.count {
                close += 1        // \dot y
                applies = true
            }
            if applies {
                out.append(Claim(kind: kind, command: name, range: index..<close))
                // keep scanning inside the group: accents nest, and the inner
                // one is the one that has to go when the ink shows one mark
                index += 1
            } else {
                index = end
            }
        }
        return out
    }

    /// Ink levels the marks are counted at. On a low-resolution capture a bar or a
    /// hat is a one-pixel stroke that anti-aliasing leaves lighter than mid gray,
    /// so at 128 alone it is not there and a correct `\bar` is stripped. The two
    /// lighter levels see it, but can also join a mark to its letter, so the
    /// largest count wins: this check only removes, and must not remove a real one.
    static let inkLevels: [UInt8] = [128, 176, 216]

    /// Accent marks the picture actually contains, counted by shape.
    public static func marks(in image: CGImage) -> (wide: Int, dot: Int) {
        inkLevels.map { marks(in: image, darkerThan: $0) }
            .reduce((wide: 0, dot: 0)) { (max($0.wide, $1.wide), max($0.dot, $1.dot)) }
    }

    private static func marks(in image: CGImage, darkerThan level: UInt8) -> (wide: Int, dot: Int) {
        let glyphs = BoldInk.glyphs(in: image, darkerThan: level)
        let band = BoldInk.mainBand(glyphs)
        guard !band.isEmpty else { return (0, 0) }
        let heights = band.map { Double($0.height) }.sorted()
        let main = heights[heights.count / 2]
        // An arrow head reaches almost half the letter height (9 px over a 20 px
        // letter at 18 pt). A tighter limit misses it, and `verify` then strips a
        // `\vec` the model read correctly.
        let limit = max(5.0, main * 0.5)
        var wide = 0, dot = 0
        for glyph in glyphs where Double(glyph.height) <= limit {
            // above at least one main-band glyph and horizontally over it
            let above = band.contains { letter in
                glyph.maxY < letter.minY + 2 && glyph.minX < letter.maxX && glyph.maxX > letter.minX
            }
            guard above else { continue }
            // by proportion, not pixels alone: a dot is 5 px wide or more on large text
            if glyph.width >= 5 && glyph.width * 5 >= glyph.height * 7 { wide += 1 } else { dot += 1 }
        }
        return (wide, dot)
    }

    /// Unwraps accents the picture does not have. Only ever removes, and only
    /// when the picture shows strictly fewer marks of that kind than the reading
    /// claims, so a missed mark cannot invent a change.
    public static func verify(latex: String, around image: CGImage) -> String {
        let claims = claims(in: latex)
        guard !claims.isEmpty else { return latex }
        let marks = marks(in: image)
        var wideClaimed = claims.filter { $0.kind == .wide }.count
        var dotClaimed = claims.filter { $0.kind == .dot }.count
        // a small `\check` shows up as a dot: a dot nothing else claims vouches for it
        var vouched = min(claims.filter { shrinkingCommands.contains($0.command) }.count,
                          max(0, wideClaimed - marks.wide), max(0, marks.dot - dotClaimed))
        wideClaimed -= vouched
        guard wideClaimed > marks.wide || dotClaimed > marks.dot else { return latex }

        var remove = Set<Int>()     // indices into `claims`, innermost last
        for index in stride(from: claims.count - 1, through: 0, by: -1) {
            let claim = claims[index]
            if vouched > 0, shrinkingCommands.contains(claim.command) {
                vouched -= 1
                continue
            }
            switch claim.kind {
            case .wide where wideClaimed > marks.wide:
                remove.insert(index)
                wideClaimed -= 1
            case .dot where dotClaimed > marks.dot:
                remove.insert(index)
                dotClaimed -= 1
            default:
                continue
            }
        }
        guard !remove.isEmpty else { return latex }

        var characters = Array(latex)
        for index in remove.sorted(by: >) {
            let claim = claims[index]
            // unwrap: `\dot{y}` becomes `y`
            let inner = Array(characters[claim.range])
            var body = inner
            if let open = body.firstIndex(of: "{"), let close = body.lastIndex(of: "}"), open < close {
                body = Array(body[(open + 1)..<close])
            } else {
                // `\dot y` form: drop the command and keep the rest
                var cut = 0
                while cut < body.count, body[cut] != " " { cut += 1 }
                body = Array(body[min(cut + 1, body.count)...])
            }
            characters.replaceSubrange(claim.range, with: body)
        }
        return String(characters)
    }
}
