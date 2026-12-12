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
        let boldGlyphs = flags.filter { $0.bold }
        let heights = letters.map { Double($0.height) }.sorted()
        let bandHeight = heights.isEmpty ? 0 : heights[min(heights.count - 1, (heights.count * 3) / 4)]
        let boldSymbols = BoldWrap.symbols(in: latex).filter { $0.bold && $0.text.count == 1 }
        lines.append("bold glyphs: " + boldGlyphs.map { "\($0.glyph.height)px" }.joined(separator: ",")
                     + "  band=" + String(format: "%.0f", bandHeight)
                     + "  bold symbols: " + boldSymbols.map { $0.text }.joined(separator: ","))
        lines.append("result: " + wrap(latex: latex, around: image))
        return lines.joined(separator: "\n")
    }

    /// Case from geometry: a bold letter the picture draws at x-height cannot be
    /// a capital.
    ///
    /// The model reads the bold lowercase `x` of `\mathbf{x}_{i}` as a capital
    /// in every single read, and no amount of stroke measurement fixes that.
    /// Height does: the glyph is 12 px tall where the same line's letters reach
    /// 19 px. The bold letters are matched one to one against the bold glyphs,
    /// so only letters that are already known to be bold can be touched, and a
    /// genuine capital (`\mathbf{W}` measures at the band height) is left alone.
    static func correctCase(latex: String,
                            flags: [(glyph: BoldInk.Glyph, bold: Bool)],
                            band: [BoldInk.Glyph],
                            all: [BoldInk.Glyph] = []) -> String {
        let boldGlyphs = flags.filter { $0.bold }.map { $0.glyph }
        let boldSymbols = BoldWrap.symbols(in: latex).filter { $0.bold && $0.text.count == 1 }
        guard !boldGlyphs.isEmpty, boldGlyphs.count == boldSymbols.count else { return latex }
        let heights = band.map { Double($0.height) }.sorted()
        guard !heights.isEmpty else { return latex }
        let bandHeight = heights[min(heights.count - 1, (heights.count * 3) / 4)]

        // Two bold glyphs with the same shape cannot be one lowercase and one
        // uppercase letter, so a reading that claims both contradicts itself.
        // When the line has no capital to measure against (every letter at
        // x-height, as in \mathbf{x}_i\mathbf{x}_i), that contradiction is the
        // only case evidence there is; the tie is broken towards lowercase,
        // which is what the same picture is read as most of the time.
        var signatures: [String: [(BoldInk.Glyph, Symbol)]] = [:]
        for (glyph, symbol) in zip(boldGlyphs, boldSymbols) {
            let key = "\(glyph.height / 2)x\(glyph.width / 4)"
            signatures[key, default: []].append((glyph, symbol))
        }
        var forcedCase: [String: String] = [:]
        for (key, group) in signatures where group.count > 1 {
            let cases = group.map { $0.1.text }
            let lowers = cases.filter { $0 == $0.lowercased() }.count
            let uppers = cases.count - lowers
            guard lowers != uppers else { forcedCase[key] = cases[0].lowercased(); continue }
            forcedCase[key] = uppers > lowers ? cases[0].uppercased() : cases[0].lowercased()
        }

        // A line that carries scripts tells us the main font size: a script is
        // drawn at about 0.7 of it. \mathbf{x}_i has its bold x exactly at the
        // x-height of that estimate, while a capital would be 1.4x taller. That
        // separates lowercase from capital even on a line with no capital of its
        // own to measure against.


        var result = latex
        var pieces: [(Range<String.Index>, String)] = []
        for (glyph, symbol) in zip(boldGlyphs, boldSymbols) {
            // Applied only when the letter carries its own script: a subscript is
            // drawn at about 0.7 of the main size, so \mathbf{x}_{i} tells us the
            // x-height (8 / 0.7 = 11.4 px) and the bold glyph at 12 px is that
            // x-height letter, not a 19 px capital. A letter without a script
            // (\mathbf{W}\mathbf{x}+\mathbf{b}) gives no such evidence and is
            // left exactly as the model read it.
            let scriptHeight = attachedScriptHeight(of: glyph, among: all)
            let xHeight = scriptHeight.map { $0 / 0.7 } ?? 0
            // and the letter must not be the tallest letter of its own line:
            // \mathbf{W}_q is as tall as the line's tallest letter and stays a
            // capital, while the bold x of \sum \mathbf{x}_i sits below it
            let tallestLetter = Double(band.map { $0.height }.max() ?? 0)
            let belowTallest = Double(glyph.height) <= tallestLetter * 0.95
            if xHeight > 0, belowTallest, Double(glyph.height) <= xHeight * 1.15,
               let range = symbol.range, symbol.text != symbol.text.lowercased() {
                let start = latex.index(latex.startIndex, offsetBy: range.lowerBound)
                let end = latex.index(latex.startIndex, offsetBy: range.upperBound)
                pieces.append((start..<end, symbol.text.lowercased()))
                continue
            }
            let key = "\(glyph.height / 2)x\(glyph.width / 4)"
            if let forced = forcedCase[key], forced != symbol.text, let range = symbol.range {
                let start = latex.index(latex.startIndex, offsetBy: range.lowerBound)
                let end = latex.index(latex.startIndex, offsetBy: range.upperBound)
                pieces.append((start..<end, forced))
                continue
            }
            guard let range = symbol.range,
                  let scalar = symbol.text.unicodeScalars.first,
                  CharacterSet.uppercaseLetters.contains(scalar) else { continue }
            guard Double(glyph.height) <= bandHeight * 0.95 else { continue }
            let start = latex.index(latex.startIndex, offsetBy: range.lowerBound)
            let end = latex.index(latex.startIndex, offsetBy: range.upperBound)
            pieces.append((start..<end, symbol.text.lowercased()))
        }
        for (range, replacement) in pieces.reversed() {
            result.replaceSubrange(range, with: replacement)
        }
        return result
    }

    /// Height of a script drawn on a letter (subscript below-right, superscript
    /// above-right), or nil when the letter carries none.
    static func attachedScriptHeight(of glyph: BoldInk.Glyph,
                                     among all: [BoldInk.Glyph]) -> Double? {
        let limit = max(6.0, Double(glyph.height) * 0.8)
        let scripts = all.filter { other in
            let height = Double(other.height)
            guard height <= limit, height >= 5 else { return false }
            let overlapsX = other.minX >= glyph.minX - 2 && other.minX <= glyph.maxX + 6
            let hangsBelow = other.minY >= glyph.maxY - 3
            let floatsAbove = other.maxY <= glyph.minY + 2
            return overlapsX && (hangsBelow || floatsAbove)
        }
        guard !scripts.isEmpty else { return nil }
        let heights = scripts.map { Double($0.height) }.sorted()
        return heights[heights.count / 2]
    }

    /// Bold flags per main-band glyph, left to right.
    /// Alignment between the reading's symbols and the picture's letters, for
    /// `--bold-stats`: which glyph is supposed to carry which letter, and how
    /// wide each glyph is compared with the median letter.
    public static func report(latex: String, around image: CGImage) -> String {
        let glyphs = BoldInk.glyphs(in: image)
        let band = BoldInk.letterBand(glyphs)
        let flags = BoldInk.boldFlags(glyphs).filter { glyph in band.contains { $0.minX == glyph.glyph.minX } }
        let symbols = symbols(in: latex)
        let widths = band.map { $0.width }.sorted()
        let median = widths.isEmpty ? 0 : widths[widths.count / 2]
        var lines = ["symbols: \(symbols.count)  band glyphs: \(band.count)  median width: \(median)"]
        for (index, flag) in flags.enumerated() {
            let glyph = flag.glyph
            let slots = median > 0 ? Double(glyph.width) / Double(median) : 0
            let symbol = index < symbols.count ? symbols[index].text : "?"
            lines.append(String(format: "  #%d x=%d w=%d h=%d slots=%.2f bold=%@ symbol=%@ sw=%.2fxH swpx=%.1f thick=%.2f p75=%.2fxH",
                                index, glyph.minX, glyph.width, glyph.height, slots,
                                flag.bold ? "Y" : "n", symbol,
                                glyph.strokeMax / Double(max(1, glyph.height)),
                                glyph.strokeMax,
                                glyph.thickFraction,
                                glyph.runP75 / Double(max(1, glyph.height))))
        }
        return lines.joined(separator: "\n")
    }

    /// Two bold letters that touch in the picture arrive as **one** ink
    /// component, so the one-glyph-one-symbol rule cannot place the second one
    /// and the letter keeps losing its `\mathbf`: reads of the style corpus came
    /// back as `\operatorname{softmax}(\mathbf{W} h)` instead of
    /// `(\mathbf{W}\mathbf{h})` in 1 of 5 and 2 of 5 runs.
    ///
    /// The component count is the answer. When the picture shows one bold run
    /// with more components than the reading has bold symbols, that difference is
    /// how many letters the run covers beyond the ones already marked: bold that
    /// many plain single letters that follow the bold symbol. Nothing is added
    /// unless the run is one contiguous block (gap ≤ 3 px) and every letter to
    /// extend is wrappable — the same "never guess" rule as the rest of the file.
    static func extendMergedRun(latex: String, around image: CGImage) -> String? {
        let glyphs = BoldInk.glyphs(in: image)
        let band = Set(BoldInk.letterBand(glyphs).map { $0.minX })
        let boldGlyphs = BoldInk.boldFlags(glyphs)
            .filter { $0.bold && band.contains($0.glyph.minX) }
            .map { $0.glyph }
            .sorted { $0.minX < $1.minX }
        guard boldGlyphs.count >= 2 else { return nil }

        var runs: [[BoldInk.Glyph]] = []
        for glyph in boldGlyphs {
            if var current = runs.last, let tail = current.last, glyph.minX - (tail.maxX + 1) <= 3 {
                current.append(glyph)
                runs[runs.count - 1] = current
            } else {
                runs.append([glyph])
            }
        }
        // 한 덩어리일 때만: 여러 덩어리는 아래의 1:1 대응이 맡는다
        guard runs.count == 1, let run = runs.first else { return nil }

        let symbols = symbols(in: latex)
        let marked = symbols.filter { $0.bold }
        guard !marked.isEmpty, marked.count < run.count,
              let lastBold = symbols.lastIndex(where: { $0.bold }) else { return nil }
        let extras = run.count - marked.count

        let characters = Array(latex)
        var pieces: [(range: Range<String.Index>, letter: String)] = []
        var index = lastBold + 1
        while pieces.count < extras, index < symbols.count {
            let symbol = symbols[index]
            guard !symbol.styled, symbol.text.count == 1, let offsets = symbol.range, offsets.count == 1,
                  let scalar = symbol.text.unicodeScalars.first, scalar.isASCII,
                  CharacterSet.letters.contains(scalar) else { return nil }
            let start = latex.index(latex.startIndex, offsetBy: offsets.lowerBound)
            let end = latex.index(latex.startIndex, offsetBy: offsets.upperBound)
            pieces.append((start..<end, String(characters[offsets.lowerBound..<offsets.upperBound])))
            index += 1
        }
        guard pieces.count == extras else { return nil }

        var result = latex
        for piece in pieces.reversed() {
            result.replaceSubrange(piece.range, with: "\\mathbf{" + piece.letter + "}")
        }
        return result
    }

    static func wrap(latex: String, around image: CGImage) -> String {
        let glyphs = BoldInk.glyphs(in: image)
        let band = BoldInk.letterBand(glyphs)
        let letters = Set(band.map { $0.minX })
        let flags = BoldInk.boldFlags(glyphs).filter { letters.contains($0.glyph.minX) }
        guard !flags.isEmpty else { return latex }
        // case correction runs before the wrapping guard: bold-sub already
        // carries the bold, only its letter case is wrong
        let caseFixed = correctCase(latex: latex, flags: flags, band: band, all: glyphs)
        guard flags.count >= 2, flags.contains(where: { $0.bold }) else { return caseFixed }
        let latex = caseFixed
        let symbols = symbols(in: latex)
        // one glyph per symbol, or nothing: a mismatch means the picture and the
        // reading disagree about the formula, and guessing which glyph carries
        // which letter is how wrong bold gets added. The one exception is a
        // single run of touching bold components, where the count itself says
        // how many letters the run holds.
        guard symbols.count == flags.count else {
            return extendMergedRun(latex: latex, around: image) ?? latex
        }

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
