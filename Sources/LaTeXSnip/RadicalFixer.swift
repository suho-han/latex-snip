import Foundation

/// Corrects the one systematic misreading of the on-device model: it usually
/// pulls the factor that follows a square root inside `\sqrt{...}`.
///
/// The fix uses a second reading of the radicand region only (see
/// `RadicalDetector`). The two readings do not have to agree character by
/// character — the second one is a tight crop and picks up accent noise,
/// wrapper parentheses and neighbouring punctuation — so the decision is made
/// on the **boundary**: which images belong under the bar. Everything here is
/// pure string work so the rules are testable: rewrite only when the extra text
/// is a clean suffix, never guess.
public enum RadicalFixer {

    public struct Outcome: Equatable {
        public let latex: String
        public let applied: Bool
        public let note: String?
    }

    // MARK: - entry point

    public static func apply(latex: String,
                            radicand: String,
                            spanIndex: Int = 0,
                            spanCount: Int = 1) -> Outcome {
        let reading = stripPunctuation(stripBarWrapper(radicand))
        guard !reading.isEmpty else {
            return Outcome(latex: latex, applied: false, note: nil)
        }

        let spans = sqrtSpans(in: latex)
        let arguments = spans.map { $0.argument }
        guard arguments.count == spanCount, spanIndex < arguments.count else {
            // zero: nothing to fix; a different count: the bars and the roots do
            // not line up, so we cannot tell which bar belongs to which root
            let note = arguments.isEmpty ? nil : "근호가 여러 개라 범위를 자동 교정하지 않았습니다"
            return Outcome(latex: latex, applied: false, note: note)
        }
        let argument = arguments[spanIndex]

        if isSameRadicand(argument, reading) {
            return Outcome(latex: latex, applied: false, note: nil)
        }

        // the tight crop sometimes wraps the whole body in parentheses, or
        // appends the neighbour's punctuation
        var candidates = [reading]
        let unwrapped = stripOuterParens(reading)
        if unwrapped != reading { candidates.append(unwrapped) }

        for candidate in candidates {
            if let cut = boundary(in: argument, matching: candidate) {
                let fixed = rewriting(latex, span: spans[spanIndex],
                                      radicand: cut.inside, remainder: cut.outside)
                return Outcome(latex: fixed,
                               applied: fixed != latex,
                               note: "근호 범위를 원본에서 다시 읽어 교정했습니다")
            }
        }
        return Outcome(latex: latex,
                       applied: false,
                       note: "근호 범위를 확인하세요 — 자동 교정하지 못했습니다")
    }

    /// The bar spans the whole formula, so the whole formula is the radicand —
    /// and the crop read of it *is* the answer. This is the case where the model
    /// pulls the root inward around one term: `\sqrt{\frac{a+b}{c}}` comes back
    /// as `\frac{\sqrt{a+b}}{c}`, which the boundary rule above cannot fix
    /// because nothing has to move *out* of the root.
    ///
    /// Nothing is rewritten unless the atoms of the current root argument all
    /// survive, in order, inside the new reading: a crop that lost or invented a
    /// term is rejected.
    public static func wholeRoot(latex: String, reading raw: String) -> Outcome? {
        let reading = stripPunctuation(stripBarWrapper(raw))
        guard !reading.isEmpty, !reading.contains("\\sqrt") else { return nil }
        let spans = sqrtSpans(in: latex)
        guard spans.count == 1 else { return nil }
        let argument = spans[0].argument
        guard !isSameRadicand(argument, reading) else { return nil }
        guard keepsAtoms(inside: argument, of: reading) else { return nil }
        let fixed = "\\sqrt{" + reading + "}"
        guard fixed != latex else { return nil }
        return Outcome(latex: fixed, applied: true,
                       note: "근호가 수식 전체를 덮고 있어 범위를 다시 세웠습니다")
    }

    /// Every atom of `argument` appears, in order, among the atoms of `reading`.
    static func keepsAtoms(inside argument: String, of reading: String) -> Bool {
        let needle = comparableAtoms(argument)
        let haystack = comparableAtoms(reading)
        guard !needle.isEmpty, haystack.count >= needle.count else { return false }
        var index = 0
        for atom in haystack where index < needle.count {
            if atom.text == needle[index].text { index += 1 }
        }
        return index == needle.count
    }

    // MARK: - boundary decision

    struct Split {
        let inside: String      // radicand as the first reading spelled it
        let outside: String     // the part that belongs after the root
    }

    /// Returns how to cut the first reading's radicand argument when the second
    /// reading says the body ends earlier, or nil when that is not clear.
    static func boundary(in argument: String, matching reading: String) -> Split? {
        let argumentAtoms = comparableAtoms(argument)
        let readingAtoms = comparableAtoms(reading)
        guard readingAtoms.count >= 1, argumentAtoms.count > readingAtoms.count else { return nil }

        var matched = 0
        while matched < readingAtoms.count,
              matched < argumentAtoms.count,
              argumentAtoms[matched].text == readingAtoms[matched].text {
            matched += 1
        }
        guard matched == readingAtoms.count else { return nil }

        let remaining = argumentAtoms.count - matched
        // never let a short misreading truncate the formula: what stays outside
        // the root may not be much longer than what goes inside
        guard remaining >= 1, remaining <= max(2, readingAtoms.count * 2) else { return nil }

        var cut = argumentAtoms[matched].start
        let characters = Array(argument)
        var depth = 0
        for index in 0..<cut {
            if characters[index] == "{" { depth += 1 }
            if characters[index] == "}" { depth -= 1 }
        }
        // close the groups the radicand opened before the cut lands
        while depth > 0, cut < characters.count {
            if characters[cut].isWhitespace { cut += 1; continue }
            if characters[cut] == "}" { depth -= 1; cut += 1; continue }
            return nil      // the cut would land inside a group: do not guess
        }
        while cut < characters.count, characters[cut].isWhitespace { cut += 1 }

        let inside = String(characters[0..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
        let outside = String(characters[cut...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !inside.isEmpty, !outside.isEmpty else { return nil }
        return Split(inside: inside, outside: outside)
    }

    /// Do both readings describe the same radicand? Accents, accents' placement
    /// noise, braces, spacing and overline/bar spelling are all forgiven.
    static func isSameRadicand(_ argument: String, _ reading: String) -> Bool {
        let left = comparableAtoms(argument).map(\.text)
        let right = comparableAtoms(reading).map(\.text)
        return left == right
    }

    struct Atom {
        let text: String
        let start: Int          // index in the raw argument's Character array
    }

    /// Atoms that matter for the boundary: far more forgiving than the raw text.
    /// Accent commands are dropped (they decorate, they do not delimit), braces
    /// are dropped (grouping only) and spacing commands vanish with the spaces.
    static func comparableAtoms(_ text: String) -> [Atom] {
        let characters = Array(text)
        var atoms: [Atom] = []
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace || character == "{" || character == "}" {
                index += 1
                continue
            }
            if character == "\\" {
                var probe = index + 1
                var name = ""
                while probe < characters.count, characters[probe].isLetter {
                    name.append(characters[probe])
                    probe += 1
                }
                let end = name.isEmpty ? min(index + 2, characters.count) : probe
                let text = String(characters[index..<end])
                if !ignoredCommands.contains(text) {
                    atoms.append(Atom(text: text, start: index))
                }
                index = end
                continue
            }
            atoms.append(Atom(text: String(character), start: index))
            index += 1
        }
        return atoms
    }

    static let ignoredCommands: Set<String> = [
        // accents: they sit on top of a glyph, they do not mark a boundary
        "\\bar", "\\overline", "\\hat", "\\widehat", "\\tilde", "\\widetilde",
        "\\ddot", "\\dot", "\\vec", "\\acute", "\\grave", "\\check", "\\breve",
        // spacing
        "\\,", "\\;", "\\:", "\\!", "\\ ", "\\quad", "\\qquad"
    ]

    /// "((a))" → "(a)": the tight crop likes to add a wrapper pair.
    static func stripOuterParens(_ text: String) -> String {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while body.hasPrefix("("), body.hasSuffix(")") {
            var depth = 0
            var closesEarly = false
            for (offset, character) in body.enumerated() {
                if character == "(" { depth += 1 }
                if character == ")" {
                    depth -= 1
                    if depth == 0, offset != body.count - 1 { closesEarly = true; break }
                }
            }
            guard !closesEarly, depth == 0 else { return body }
            body = String(body.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return body
    }

    // MARK: - string helpers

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

    /// Puts the corrected radicand back into the formula, keeping every other
    /// character of the first reading as it was.
    static func rewriting(_ latex: String,
                          span: SqrtSpan,
                          radicand: String,
                          remainder: String) -> String {
        let characters = Array(latex)
        guard span.open < characters.count, span.close < characters.count, span.close > span.open else {
            return latex
        }
        var head = String(characters[0..<span.open])
        while head.hasSuffix(" ") { head.removeLast() }
        let tail = span.close + 1 < characters.count ? String(characters[(span.close + 1)...]) : ""
        return head + "{" + radicand + "}" + remainder + tail
    }

}
