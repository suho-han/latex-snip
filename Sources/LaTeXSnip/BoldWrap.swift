import Foundation
import CoreGraphics

/// Puts back the `\mathbf` the model dropped, using the stroke widths measured
/// from the picture.
///
/// The two readings say *what* the formula is; the ink says *which letters are
/// bold*. Nothing is added unless the picture's main-band glyphs line up
/// one-to-one with the symbols in the LaTeX, which is what keeps an ordinary
/// formula from gaining a `\mathbf` it never had.
public enum BoldWrap {

    struct Symbol {
        let text: String           // what it is, e.g. "W", "\lambda"
        let bold: Bool             // already wrapped in \mathbf/\boldsymbol
        let styled: Bool           // wrapped in any style command (\mathbb, \mathrm, ...)
        let range: Range<Int>?     // character offsets of a plain letter, when wrappable
    }

    static let styleCommands: Set<String> = ["mathbf", "boldsymbol", "mathcal", "mathbb",
                                             "mathrm", "mathit", "mathsf", "mathtt", "text"]

    static let structuralCommands: Set<String> = [
        "frac", "sqrt", "sum", "prod", "int", "lim", "partial", "hat", "bar", "tilde",
        "vec", "dot", "ddot", "left", "right", "begin", "end", "operatorname", "ln", "log",
        "exp", "sin", "cos", "tan", "max", "min", "det", "top", "infty", "pm", "neq",
        "leq", "geq", "to", "cdot", "times", "cdots", "ldots", "quad", "qquad",
    ]

    /// Symbols in reading order. A symbol is one letter, one digit or one
    /// single-character command (`\lambda`); structures like `\frac` are not
    /// symbols because they have no glyph of their own.
    static func symbols(in latex: String) -> [Symbol] {
        var result: [Symbol] = []
        let characters = Array(latex)
        var index = 0

        func text(_ range: Range<Int>) -> String {
            String(characters[range.lowerBound..<range.upperBound])
        }

        while index < characters.count {
            let character = characters[index]
            if character == "\\" {
                var end = index + 1
                while end < characters.count, characters[end].isLetter { end += 1 }
                let name = String(characters[(index + 1)..<end])
                if styleCommands.contains(name) {
                    // \mathbf{W} or \mathbf{Wh}: every letter inside is a symbol
                    var cursor = end
                    while cursor < characters.count, characters[cursor] == " " { cursor += 1 }
                    if cursor < characters.count, characters[cursor] == "{" {
                        var depth = 0
                        var close = cursor
                        while close < characters.count {
                            if characters[close] == "{" { depth += 1 }
                            if characters[close] == "}" {
                                depth -= 1
                                if depth == 0 { break }
                            }
                            close += 1
                        }
                        let inner = Array(characters[(cursor + 1)..<min(close, characters.count)])
                        let isBold = (name == "mathbf" || name == "boldsymbol")
                        if inner.count <= 4, inner.allSatisfy({ $0.isLetter }) {
                            for (offset, letter) in inner.enumerated() {
                                let letterText: String = String(letter)
                                let lower: Int = cursor + 1 + offset
                                let upper: Int = lower + 1
                                let symbol = Symbol(text: letterText, bold: isBold, styled: true,
                                                    range: lower..<upper)
                                result.append(symbol)
                            }
                        } else {
                            result.append(Symbol(text: text(cursor..<min(close + 1, characters.count)),
                                                 bold: isBold, styled: true, range: nil))
                        }
                        index = min(close + 1, characters.count)
                        continue
                    }
                    result.append(Symbol(text: "\\" + name, bold: name == "mathbf", styled: true, range: nil))
                    index = end
                    continue
                }
                if structuralCommands.contains(name) {
                    // its own arguments are ordinary symbols: the letters inside
                    // \hat{y} or \operatorname{softmax} are glyphs in the
                    // picture, so they take part in the one-to-one match
                    index = end
                    continue
                }
                // \lambda, \alpha, ... : one glyph, but not a letter we can wrap
                result.append(Symbol(text: "\\" + name, bold: false, styled: false, range: nil))
                index = end
                continue
            }
            if character.isLetter || character.isNumber {
                result.append(Symbol(text: String(character), bold: false, styled: false,
                                     range: index..<(index + 1)))
                index += 1
                continue
            }
            index += 1
        }
        return result
    }

    /// Why the repair did or did not fire, for `--bold-debug`.
    public static func debug(latex: String, around image: CGImage) -> String {
        let glyphs = BoldInk.glyphs(in: image)
        let letters = BoldInk.letterBand(glyphs)
        let flags = BoldInk.boldFlags(glyphs).filter { flagged in letters.contains { $0.minX == flagged.glyph.minX } }
        let symbols = symbols(in: latex)
        var lines = ["letters: \(letters.count) flagged: \(flags.filter { $0.bold }.count) symbols: \(symbols.count)"]
        for (index, symbol) in symbols.enumerated() {
            let flag = index < flags.count ? (flags[index].bold ? "bold" : ".") : "-"
            lines.append("  \(index) \(flag) \(symbol.text) styled=\(symbol.styled)")
        }
        lines.append("result: " + wrap(latex: latex, around: image))
        return lines.joined(separator: "\n")
    }

    /// Bold flags per main-band glyph, left to right.
    static func wrap(latex: String, around image: CGImage) -> String {
        let glyphs = BoldInk.glyphs(in: image)
        let letters = Set(BoldInk.letterBand(glyphs).map { $0.minX })
        let flags = BoldInk.boldFlags(glyphs).filter { letters.contains($0.glyph.minX) }
        guard flags.count >= 2, flags.contains(where: { $0.bold }) else { return latex }
        let symbols = symbols(in: latex)
        // one glyph per symbol, or nothing: a mismatch means the picture and the
        // reading disagree about the formula, and guessing which glyph carries
        // which letter is how wrong bold gets added.
        guard symbols.count == flags.count else { return latex }

        var pieces: [(range: Range<String.Index>, letter: String)] = []
        let all = Array(latex)
        for (symbol, glyph) in zip(symbols, flags) where glyph.bold {
            guard !symbol.styled, symbol.text.count == 1,
                  let first = symbol.text.unicodeScalars.first, first.isASCII, CharacterSet.letters.contains(first),
                  let offsets = symbol.range else { continue }
            let start = latex.index(latex.startIndex, offsetBy: offsets.lowerBound)
            let end = latex.index(latex.startIndex, offsetBy: offsets.upperBound)
            pieces.append((start..<end, String(all[offsets.lowerBound..<offsets.upperBound])))
        }
        guard !pieces.isEmpty else { return latex }

        var result = latex
        for piece in pieces.reversed() {
            result.replaceSubrange(piece.range, with: "\\mathbf{" + piece.letter + "}")
        }
        return result
    }
}
