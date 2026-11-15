import Foundation

/// Corrects the one systematic misreading of the on-device model: it usually
/// pulls the factor that follows a square root inside `\sqrt{...}`.
///
/// The fix uses a second reading of the radicand region only (see
/// `RadicalDetector`). Everything here is pure string work so the rules are
/// testable: rewrite only when the extra text is a clean suffix, never guess.
public enum RadicalFixer {

    public struct Outcome: Equatable {
        public let latex: String
        public let applied: Bool
        public let note: String?
    }

    public static func apply(latex: String, radicand: String) -> Outcome {
        let reading = stripPunctuation(stripBarWrapper(radicand))
        guard !reading.isEmpty else {
            return Outcome(latex: latex, applied: false, note: nil)
        }

        let spans = sqrtSpans(in: latex)
        let arguments = spans.map { $0.argument }
        guard arguments.count == 1 else {
            // zero: nothing to fix; several: we cannot tell which bar is which
            let note = arguments.isEmpty ? nil : "근호가 여러 개라 범위를 자동 교정하지 않았습니다"
            return Outcome(latex: latex, applied: false, note: note)
        }
        let argument = arguments[0]

        let normalizedArgument = normalize(argument)
        let normalizedReading = normalize(reading)
        if normalizedArgument == normalizedReading {
            return Outcome(latex: latex, applied: false, note: nil)
        }
        // the crop can pick up the neighbour's punctuation; that is not a
        // disagreement about the radicand
        if normalizedReading.hasPrefix(normalizedArgument),
           normalizedReading.dropFirst(normalizedArgument.count).allSatisfy({ ":;,.".contains($0) }) {
            return Outcome(latex: latex, applied: false, note: nil)
        }
        guard normalizedArgument.hasPrefix(normalizedReading),
              normalizedArgument.count > normalizedReading.count,
              normalizedReading.count >= 2 else {
            return Outcome(latex: latex,
                           applied: false,
                           note: "근호 범위를 확인하세요 — 자동 교정하지 못했습니다")
        }

        // the part after the radicand, compared in normalised form so brace and
        // spacing differences between the two readings do not matter
        let remainder = String(normalizedArgument.dropFirst(normalizedReading.count))
        guard !remainder.isEmpty else {
            return Outcome(latex: latex, applied: false, note: nil)
        }
        guard remainder.count <= max(3, normalizedReading.count * 2) else {
            return Outcome(latex: latex,
                           applied: false,
                           note: "근호 범위를 확인하세요 — 자동 교정하지 못했습니다")
        }
        let fixed = rewriting(latex, span: spans[0], reading: reading, remainder: remainder)
        return Outcome(latex: fixed,
                       applied: fixed != latex,
                       note: "근호 범위를 원본에서 다시 읽어 교정했습니다")
    }

    /// Neighbouring punctuation ends up in the crop; it is not part of the body.
    static func stripPunctuation(_ text: String) -> String {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = body.last, ":;,.".contains(last) {
            body.removeLast()
            body = body.trimmingCharacters(in: .whitespaces)
        }
        return body
    }

    /// A radicand read on its own often keeps the bar as `\overline{...}`.
    static func stripBarWrapper(_ text: String) -> String {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while true {
            if body.hasPrefix("\\overline{"), body.hasSuffix("}") {
                let inner = String(body.dropFirst("\\overline{".count).dropLast())
                if hasBalancedBraces(inner) {
                    body = inner.trimmingCharacters(in: .whitespaces)
                    continue
                }
            }
            if body.hasPrefix("\\sqrt{"), body.hasSuffix("}") {
                let inner = String(body.dropFirst("\\sqrt{".count).dropLast())
                if hasBalancedBraces(inner) {
                    body = inner.trimmingCharacters(in: .whitespaces)
                    continue
                }
            }
            return body
        }
    }

    static func hasBalancedBraces(_ text: String) -> Bool {
        var depth = 0
        var escaped = false
        for character in text {
            if escaped { escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1; if depth < 0 { return false } }
        }
        return depth == 0
    }

    struct SqrtSpan {
        let open: Int       // index of the opening brace
        let close: Int      // index of the closing brace
        let argument: String
    }

    /// Balanced sqrt spans, in order. Spaces between the command and the brace
    /// are allowed, because models emit "\sqrt { ... }".
    static func sqrtSpans(in latex: String) -> [SqrtSpan] {
        let characters = Array(latex)
        var spans: [SqrtSpan] = []
        var index = 0
        while index < characters.count {
            if characters[index] == "\\" {
                var probe = index + 1
                var name = ""
                while probe < characters.count, characters[probe].isLetter {
                    name.append(characters[probe])
                    probe += 1
                }
                if name == "sqrt" {
                    while probe < characters.count, characters[probe] == " " { probe += 1 }
                    if probe < characters.count, characters[probe] == "[" {   // optional index
                        while probe < characters.count, characters[probe] != "]" { probe += 1 }
                        if probe < characters.count { probe += 1 }
                        while probe < characters.count, characters[probe] == " " { probe += 1 }
                    }
                    if probe < characters.count, characters[probe] == "{",
                       let closing = matchingBrace(characters, from: probe) {
                        spans.append(SqrtSpan(open: probe,
                                              close: closing,
                                              argument: String(characters[(probe + 1)..<closing])))
                        index = closing + 1
                        continue
                    }
                }
                index = probe
                continue
            }
            index += 1
        }
        return spans
    }

    static func matchingBrace(_ characters: [Character], from open: Int) -> Int? {
        var depth = 0
        var index = open
        while index < characters.count {
            let character = characters[index]
            if character == "\\" {
                index += 2
                continue
            }
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index += 1
        }
        return nil
    }

    /// Whitespace and spacing commands do not change the formula, and some
    /// commands are only different spellings of each other.
    static func normalize(_ latex: String) -> String {
        var text = latex
        for (from, to) in [("\\overline", "\\bar"), ("\\widetilde", "\\tilde"), ("\\widehat", "\\hat")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        for command in ["\\,", "\\;", "\\:", "\\!", "\\ "] {
            text = text.replacingOccurrences(of: command, with: "")
        }
        text = text.filter { !$0.isWhitespace }
        return strippingSingleCharacterBraces(text)
    }

    /// "{t}" and "t" are the same subscript argument.
    static func strippingSingleCharacterBraces(_ text: String) -> String {
        var current = text
        var changed = true
        while changed {
            changed = false
            let characters = Array(current)
            var output: [Character] = []
            var index = 0
            while index < characters.count {
                if characters[index] == "{", index + 2 < characters.count,
                   characters[index + 2] == "}",
                   characters[index + 1].isLetter || characters[index + 1].isNumber {
                    let previous = output.last
                    if previous != "\\" {
                        output.append(characters[index + 1])
                        index += 3
                        changed = true
                        continue
                    }
                }
                output.append(characters[index])
                index += 1
            }
            current = String(output)
        }
        return current
    }

    /// Rebuilds the formula with the radicand replaced and the rest appended.
    static func rewriting(_ latex: String,
                          span: SqrtSpan,
                          reading: String,
                          remainder: String) -> String {
        let characters = Array(latex)
        guard span.open < characters.count, span.close < characters.count, span.close > span.open else {
            return latex
        }
        var head = String(characters[0..<span.open])
        while head.hasSuffix(" ") { head.removeLast() }
        let tail = span.close + 1 < characters.count ? String(characters[(span.close + 1)...]) : ""
        return head + "{" + reading + "}" + remainder + tail
    }

}
