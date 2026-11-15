import Foundation
import CoreGraphics

/// One word/glyph run returned by an OCR pass.
/// box uses Vision's normalized coordinates: origin at the bottom-left,
/// y grows upwards, both axes in 0...1 of the image size.
public struct TextToken {
    public let text: String
    public let box: CGRect

    public init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }
}

/// Turns plain OCR words plus their layout into LaTeX without any model:
/// big glyphs make the baseline, small glyphs that sit higher/lower become
/// superscripts/subscripts, math glyphs become LaTeX commands.
///
/// Limits are honest: a text OCR cannot see integral signs, fraction bars or
/// matrix delimiters reliably, so this path only helps for linear formulas.
public enum TextFormula {

    /// Groups tokens into text lines. Base-size tokens establish the baselines;
    /// smaller tokens are attached to the nearest baseline so a superscript
    /// never opens its own line.
    public static func groupIntoLines(_ tokens: [TextToken]) -> [[TextToken]] {
        guard !tokens.isEmpty else { return [] }
        let medianHeight = median(tokens.map { $0.box.height })
        let threshold = medianHeight * 0.85
        let bases = tokens.filter { $0.box.height >= threshold }
        let smalls = tokens.filter { $0.box.height < threshold }

        guard !bases.isEmpty else {
            let ordered = tokens.sorted { $0.box.midY > $1.box.midY }
            return [ordered]
        }

        var lines: [[TextToken]] = []
        for token in bases.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let lastIndex = lines.indices.last {
                let reference = lines[lastIndex][0]
                let tolerance = max(reference.box.height, token.box.height) * 0.55
                if abs(reference.box.midY - token.box.midY) <= tolerance {
                    lines[lastIndex].append(token)
                    continue
                }
            }
            lines.append([token])
        }

        for small in smalls {
            var bestIndex = 0
            var bestDistance = CGFloat.greatestFiniteMagnitude
            for (index, line) in lines.enumerated() {
                let baseline = mean(line.map { $0.box.midY })
                let distance = abs(small.box.midY - baseline)
                if distance < bestDistance {
                    bestDistance = distance
                    bestIndex = index
                }
            }
            lines[bestIndex].append(small)
        }

        return lines.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }

    public static func latex(from tokens: [TextToken]) -> String {
        groupIntoLines(tokens)
            .map { lineLatex($0) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    enum Kind {
        case base
        case superscript
        case subscripted
    }

    public static func lineLatex(_ tokens: [TextToken]) -> String {
        guard !tokens.isEmpty else { return "" }

        let tallest = tokens.map { $0.box.height }.max() ?? 0
        let referenceTokens = tokens.filter { $0.box.height >= tallest * 0.8 }
        let baseline = mean((referenceTokens.isEmpty ? tokens : referenceTokens).map { $0.box.midY })
        let referenceHeight = referenceTokens.map { $0.box.height }.max() ?? tallest

        var output = ""
        var buffer: [String] = []
        var currentKind: Kind = .base

        func flush() {
            guard !buffer.isEmpty else { return }
            let joined = buffer.joined(separator: " ")
            switch currentKind {
            case .base:
                output += (output.isEmpty ? "" : " ") + joined
            case .superscript:
                output += "^{" + joined + "}"
            case .subscripted:
                output += "_{" + joined + "}"
            }
            buffer.removeAll()
        }

        for token in tokens {
            let small = token.box.height < referenceHeight * 0.82
            let raised = token.box.midY > baseline + referenceHeight * 0.15
            let lowered = token.box.midY < baseline - referenceHeight * 0.2
            let kind: Kind = (small && raised) ? .superscript : ((small && lowered) ? .subscripted : .base)

            if kind != currentKind {
                flush()
                currentKind = kind
            }
            buffer.append(LatexSanitizer.symbolLatex(token.text))
        }
        flush()

        var latex = output
        while latex.contains("  ") { latex = latex.replacingOccurrences(of: "  ", with: " ") }
        return latex.trimmingCharacters(in: .whitespaces)
    }

    static func median(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    static func mean(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / CGFloat(values.count)
    }
}
