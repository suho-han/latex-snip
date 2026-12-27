import Foundation

/// Turns whatever the recogniser produced into a single
/// clean LaTeX expression that can be pasted straight into a document.
public enum LatexSanitizer {

    /// Delimiter pairs a model often wraps around the answer.
    private static let displayDelimiters: [(String, String)] = [
        ("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"),
    ]

    public static func sanitize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        text = stripFences(text)
        text = stripPreamble(text)
        text = stripDelimiters(text)
        text = stripQuotes(text)
        text = collapseWhitespace(text)
        text = compactUprightLabels(text)
        text = stripRadicandBar(text)
        text = normalizeBold(text)
        text = compactMathSpacing(text)
        text = collapseDuplicateAccents(text)
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "$").union(.whitespacesAndNewlines))

        return text
    }

    /// `\mathbf{\beta}` does not make a beta bold in most math fonts — `\mathbf`
    /// switches to an upright text font that has no Greek, so the letter stays
    /// as it was (or turns upright). `\boldsymbol` is what bolds a Greek letter,
    /// and that is what the picture shows: the model wrote `\mathbf{\beta}` in
    /// 2 of 10 reads of `\hat{\mathbf{y}} = \mathbf{X}\boldsymbol{\beta}`.
    ///
    /// Only Greek commands are rewritten, and only when `\mathbf` wraps nothing
    /// else — an ASCII letter inside keeps `\mathbf`.
    public static func boldGreekWithBoldsymbol(_ text: String) -> String {
        let greek: Set<String> = ["alpha", "beta", "gamma", "delta", "epsilon", "varepsilon",
                                  "zeta", "eta", "theta", "vartheta", "iota", "kappa",
                                  "lambda", "mu", "nu", "xi", "pi", "varpi", "rho", "varrho",
                                  "sigma", "varsigma", "tau", "upsilon", "phi", "varphi",
                                  "chi", "psi", "omega", "Gamma", "Delta", "Theta", "Lambda",
                                  "Xi", "Pi", "Sigma", "Upsilon", "Phi", "Psi", "Omega"]
        var result = text
        var searchStart = result.startIndex
        while let range = result.range(of: "\\mathbf{", range: searchStart..<result.endIndex) {
            guard let close = matchingBrace(result, from: result.index(before: range.upperBound)) else { break }
            let inner = String(result[range.upperBound..<close])
            var names: [String] = []
            var cursor = inner.startIndex
            var onlyGreek = !inner.isEmpty
            while cursor < inner.endIndex {
                if inner[cursor] == "\\" {
                    var end = inner.index(after: cursor)
                    while end < inner.endIndex, inner[end].isLetter { end = inner.index(after: end) }
                    let name = String(inner[inner.index(after: cursor)..<end])
                    guard greek.contains(name) else { onlyGreek = false; break }
                    names.append(name)
                    cursor = end
                } else {
                    onlyGreek = false
                    break
                }
            }
            if onlyGreek, !names.isEmpty {
                let wrapped = "\\boldsymbol{" + inner + "}"
                result.replaceSubrange(range.lowerBound..<result.index(after: close), with: wrapped)
                searchStart = result.index(range.lowerBound, offsetBy: wrapped.count)
            } else {
                searchStart = result.index(after: close)
            }
        }
        return result
    }

    /// `\sqrt{\overline{a}}` draws one bar, not two: the radical already has
    /// one. The model wrote this in 5 of 5 reads of `\frac{\sqrt{a}}{b}` — the
    /// bar of a small root looks like an overline once the radical's tail is out
    /// of context — and the extra `\overline` then renders as a second line.
    public static func stripRadicandBar(_ text: String) -> String {
        let pattern = try! NSRegularExpression(pattern: #"\\sqrt\s*\{\s*\\overline\s*\{([^{}]*)\}\s*\}"#)
        // one extra brace layer shows up too (`\overline{{a}}`)
        let doubled = try! NSRegularExpression(pattern: #"\\sqrt\s*\{\s*\\overline\s*\{\s*\{([^{}]*)\}\s*\}\s*\}"#)
        let once = pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                    withTemplate: #"\\sqrt{$1}"#)
        return doubled.stringByReplacingMatches(in: once, range: NSRange(once.startIndex..., in: once),
                                                withTemplate: #"\\sqrt{$1}"#)
    }

    /// A second bold command adds nothing: `\mathbf{\boldsymbol{\beta}}`,
    /// `\mathbf{\mathbf{y}}` and `\mathbf{\dot{\boldsymbol \beta}}` all say
    /// "bold" twice. The model wrote one of these in 3 of 15 reads of
    /// `bold-accent`, once through an accent. Dropping the outer layer keeps
    /// every letter bold and makes the clipboard match what people write.
    ///
    /// The outer `\mathbf` only goes when the inner piece already carries the
    /// bold — a bold `a` next to a bold `\beta` (`\mathbf{a\boldsymbol\beta}`)
    /// keeps its `\mathbf`, because there the outer command bolds `a`.
    public static func collapseNestedBold(_ text: String) -> String {
        // `\boldsymbol \beta` without braces first: the model writes both forms,
        // and the nested rule below matches the brace form.
        let bare = try! NSRegularExpression(pattern: #"\\(boldsymbol|bm)\s+\\([A-Za-z]+)"#)
        let bold = try! NSRegularExpression(pattern: #"\\mathbf\{\s*\\(boldsymbol|bm|mathbf)\s*\{([^{}]*)\}\s*\}"#)
        let accented = try! NSRegularExpression(pattern: #"\\mathbf\{\s*(\\(?:hat|dot|bar|tilde|vec|ddot)\s*\{\s*\\(?:boldsymbol|bm)\s*\{[^{}]*\}\s*\})\s*\}"#)
        func replace(_ pattern: NSRegularExpression, _ template: String, in text: String) -> String {
            pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                             withTemplate: template)
        }
        var result = replace(bare, #"\\$1{\\$2}"#, in: text)
        for _ in 0..<3 {
            result = replace(bold, #"\\boldsymbol{$2}"#, in: result)
            result = replace(accented, "$1", in: result)
        }
        return result
    }

    /// Everything the bold commands need: Greek letters become `\boldsymbol`,
    /// a doubled bold layer is dropped. Cheap and idempotent, so the pipeline
    /// can run it again after a stage removes an accent and leaves `\mathbf`
    /// around a bare Greek letter.
    public static func normalizeBold(_ text: String) -> String {
        collapseNestedBold(boldGreekWithBoldsymbol(text))
    }

    /// The model spreads everything out (`\mathbf{P} _ { i } ^ { \{ p o s \} }`).
    /// In math mode those spaces do nothing, so pull the formula together:
    /// no space around `_`, `^` and braces, none before `,;.)]` or after
    /// `([{`. `\text{...}` keeps its spaces, because there they are content.
    public static func compactMathSpacing(_ text: String) -> String {
        let characters = Array(text)
        var output: [Character] = []
        var index = 0
        while index < characters.count {
            if let verbatim = verbatimGroup(characters, at: index) {
                output.append(contentsOf: verbatim.characters)
                index = verbatim.end
                continue
            }
            let character = characters[index]
            if character == " " {
                var next = index + 1
                while next < characters.count, characters[next] == " " { next += 1 }
                let before = output.last ?? " "
                var after: Character = next < characters.count ? characters[next] : " "
                // "\{", "\}" are braces too, so look through the backslash
                if after == "\\", next + 1 < characters.count,
                   characters[next + 1] == "{" || characters[next + 1] == "}" {
                    after = characters[next + 1]
                }
                // "f (x)" is a function call worth tightening; "= (" keeps its space
                let callParen = after == "(" && (before == "}" || before.isLetter)
                if tightBefore.contains(after) || tightAfter.contains(before) || callParen {
                    index = next
                    continue
                }
                output.append(" ")
                index = next
                continue
            }
            output.append(character)
            index += 1
        }
        return String(output)
    }

    /// Groups whose spaces are content, copied over untouched.
    static func verbatimGroup(_ characters: [Character], at index: Int)
        -> (characters: [Character], end: Int)? {
        guard characters[index] == "\\" else { return nil }
        var probe = index + 1
        var name = ""
        while probe < characters.count, characters[probe].isLetter {
            name.append(characters[probe])
            probe += 1
        }
        guard name == "text" || name == "mbox" else { return nil }
        while probe < characters.count, characters[probe] == " " { probe += 1 }
        guard probe < characters.count, characters[probe] == "{",
              let closing = matchingBrace(characters, from: probe) else { return nil }
        return (Array(characters[index...closing]), closing + 1)
    }

    /// No space in front of these characters.
    static let tightBefore: Set<Character> = ["_", "^", "{", "}", ")", "]", ",", ";", "."]
    /// No space after these characters.
    static let tightAfter: Set<Character> = ["_", "^", "{", "(", "["]

    /// Did the recogniser simply read a sentence?
    ///
    /// Measured on 25 prose crops and 70 formula crops: this catches 24/25 of the
    /// prose without a single false positive. Paragraphs come back either as
    /// plain English or wrapped in `\text{...}`, both of which are easy to spot.
    ///
    /// `\mathrm{...}` also carries labels (`\mathrm{MS}`, `\mathrm{id}`), so a
    /// body only counts when it holds several real words — a two-letter label
    /// used to turn a matrix equation into "prose", which silently skipped the
    /// copy and left the previous clipboard content in place.
    public static func looksLikeProse(_ latex: String) -> Bool {
        // Structure that only a formula has: a table, a fraction, a root or a
        // big operator. A paragraph never comes back with these.
        for marker in ["\\begin{", "\\frac", "\\sqrt", "\\sum", "\\int", "\\prod", "\\mathbf"]
        where latex.contains(marker) {
            return false
        }
        var wordsInText = 0
        var searchRange = latex.startIndex..<latex.endIndex
        for command in ["\\text{", "\\mathrm{", "\\textrm{"] {
            searchRange = latex.startIndex..<latex.endIndex
            while let found = latex.range(of: command, range: searchRange) {
                let bodyStart = found.upperBound
                var depth = 1
                var index = bodyStart
                while index < latex.endIndex {
                    if latex[index] == "{" { depth += 1 }
                    if latex[index] == "}" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    index = latex.index(after: index)
                }
                let body = latex[bodyStart..<index].replacingOccurrences(of: "~", with: " ")
                wordsInText += body.split(whereSeparator: { $0 == " " }).filter(Self.isWord).count
                searchRange = index..<latex.endIndex
            }
        }
        if wordsInText >= 3 { return true }
        // no LaTeX at all and several real words: it is a sentence
        if !latex.contains("\\") {
            let words = latex.split(whereSeparator: { $0 == " " }).filter(Self.isWord)
            return words.count >= 4
        }
        return false
    }

    /// A token that reads as an English word: at least three letters, no digits
    /// and no LaTeX left in it (`MS`, `id`, `2`, `\\alpha` are not words).
    static func isWord(_ token: Substring) -> Bool {
        token.count >= 3 && token.allSatisfy { $0.isLetter }
    }

    /// The on-device model sometimes stacks the same accent twice
    /// (`\hat { \hat { y } }`); the glyph only needs one, so drop the repeat.
    static func collapseDuplicateAccents(_ text: String) -> String {
        let accents = ["hat", "bar", "tilde", "vec", "dot", "ddot", "overline"]
        var current = text
        var changed = true
        while changed {
            changed = false
            var index = current.startIndex
            while index < current.endIndex {
                if current[index] == "\\",
                   let outer = accentGroup(current, at: index, names: accents) {
                    var bodyStart = outer.body.startIndex
                    while bodyStart < outer.body.endIndex, current[bodyStart] == " " {
                        bodyStart = current.index(after: bodyStart)
                    }
                    if bodyStart < outer.body.endIndex,
                       let inner = accentGroup(current, at: bodyStart, names: accents),
                       inner.name == outer.name {
                        let head = String(current[current.startIndex..<index])
                        let tail = String(current[outer.end...])
                        let accentName: String = inner.name
                        let innerText = String(inner.body)
                        let replacement = "\\\(accentName){\(innerText)}"
                        current = head + replacement + tail
                        changed = true
                        break
                    }
                }
                index = current.index(after: index)
            }
        }
        return current
    }

    /// Parses `\name{ ... }` at `index`, allowing spaces before the brace.
    static func accentGroup(_ text: String, at index: String.Index,
                            names: [String]) -> (name: String, body: Substring, end: String.Index)? {
        guard index < text.endIndex, text[index] == "\\" else { return nil }
        var probe = text.index(after: index)
        var name = ""
        while probe < text.endIndex, text[probe].isLetter {
            name.append(text[probe])
            probe = text.index(after: probe)
        }
        guard names.contains(name) else { return nil }
        var open = probe
        while open < text.endIndex, text[open] == " " { open = text.index(after: open) }
        guard open < text.endIndex, text[open] == "{",
              let close = matchingBrace(text, from: open) else { return nil }
        let body = text[text.index(after: open)..<close]
        return (name, body, text.index(after: close))
    }

    static func matchingBrace(_ text: String, from open: String.Index) -> String.Index? {
        var depth = 0
        var index = open
        while index < text.endIndex {
            let character = text[index]
            if character == "\\" {
                index = text.index(index, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex
                continue
            }
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }


    /// Removes fenced code blocks and keeps the body.
    static func stripFences(_ text: String) -> String {
        let fence = String(repeating: "\u{0060}", count: 3)
        guard let fenceRange = text.range(of: fence) else { return text }
        let afterOpen = text[fenceRange.upperBound...]
        let body: Substring
        if let newline = afterOpen.firstIndex(where: { $0 == "\n" }) {
            body = afterOpen[afterOpen.index(after: newline)...]
        } else {
            body = afterOpen
        }
        if let closeRange = body.range(of: fence) {
            return String(body[body.startIndex..<closeRange.lowerBound])
        }
        return String(body)
    }

    /// Drops a full document wrapper when the model returned one.
    static func stripPreamble(_ text: String) -> String {
        var body = text
        if let begin = body.range(of: "\\begin{document}") {
            body = String(body[begin.upperBound...])
        }
        if let end = body.range(of: "\\end{document}") {
            body = String(body[body.startIndex..<end.lowerBound])
        }
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        let kept = lines.filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("\\documentclass") && !t.hasPrefix("\\usepackage")
                && !t.hasPrefix("\\pagestyle") && !t.hasPrefix("\\title")
        }
        return kept.joined(separator: "\n")
    }

    static func stripDelimiters(_ text: String) -> String {
        var body = text
        for (open, close) in displayDelimiters {
            if body.hasPrefix(open) && body.hasSuffix(close) && body.count > open.count + close.count {
                body = String(body.dropFirst(open.count).dropLast(close.count))
                break
            }
        }
        if body.hasPrefix("$$") && body.hasSuffix("$$") && body.count > 4 {
            body = String(body.dropFirst(2).dropLast(2))
        }
        if body.hasPrefix("$") && body.hasSuffix("$") && body.count > 2 {
            body = String(body.dropFirst(1).dropLast(1))
        }
        return body
    }

    static func stripQuotes(_ text: String) -> String {
        var body = text
        let pairs: [(Character, Character)] = [("\"", "\""), ("\u{201C}", "\u{201D}"), ("'", "'")]
        for (open, close) in pairs {
            if body.first == open && body.last == close && body.count > 2 {
                body = String(body.dropFirst().dropLast())
                body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return body
    }

    static func collapseWhitespace(_ text: String) -> String {
        var out = text.replacingOccurrences(of: "\r\n", with: "\n")
        out = out.replacingOccurrences(of: "\n", with: " ")
        while out.contains("  ") {
            out = out.replacingOccurrences(of: "  ", with: " ")
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Commands whose argument is upright text; math mode ignores whitespace
    /// inside them, so "p o s" and "pos" typeset identically. \text is
    /// deliberately absent: there a space is real content.
    static let compactableCommands: Set<String> = [
        "mathrm", "mathbf", "mathit", "mathcal", "mathscr", "mathsf", "mathtt",
        "mathbb", "mathfrak", "mathnormal", "boldsymbol", "operatorname",
    ]

    /// Rewrites \mathrm { p o s } as \mathrm{pos}: same output in math mode,
    /// far easier to read in the clipboard.
    public static func compactUprightLabels(_ text: String) -> String {
        let characters = Array(text)
        var output = ""
        var index = 0
        while index < characters.count {
            if characters[index] == "\\" {
                var probe = index + 1
                var name = ""
                while probe < characters.count, characters[probe].isLetter {
                    name.append(characters[probe])
                    probe += 1
                }
                if !name.isEmpty, compactableCommands.contains(name) {
                    var command = "\\" + name
                    if probe < characters.count, characters[probe] == "*" {
                        command += "*"
                        probe += 1
                    }
                    while probe < characters.count, characters[probe] == " " { probe += 1 }
                    if probe < characters.count, characters[probe] == "{",
                       let closing = matchingBrace(characters, from: probe) {
                        let inner = String(characters[(probe + 1)..<closing])
                        output += command + "{" + compactSpaces(inner) + "}"
                        index = closing + 1
                        continue
                    }
                    // `\mathbf y` without braces: the space ends the command name
                    let needsSpace = probe < characters.count && characters[probe].isLetter
                    output += needsSpace ? command + " " : command
                    index = probe
                    continue
                }
            }
            output.append(characters[index])
            index += 1
        }
        return output
    }

    private static func matchingBrace(_ characters: [Character], from open: Int) -> Int? {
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

    /// Drops spaces that only separate two letters/digits, and trims the edges.
    /// True when `text` ends with a control sequence (`\beta`, `\mathbf`): the
    /// space after it is what ends the command name, so `\mathbf{\beta x}` must
    /// not become `\mathbf{\betax}` (an unknown command).
    static func endsWithControlSequence(_ text: String) -> Bool {
        var index = text.endIndex
        while index > text.startIndex {
            let previous = text.index(before: index)
            guard text[previous].isLetter else { break }
            index = previous
        }
        guard index < text.endIndex, index > text.startIndex else { return false }
        return text[text.index(before: index)] == "\\"
    }

    private static func compactSpaces(_ inner: String) -> String {
        let characters = Array(inner)
        var output = ""
        for index in characters.indices {
            let character = characters[index]
            if character == " " {
                var probe = index + 1
                while probe < characters.count, characters[probe] == " " { probe += 1 }
                let previous = output.last
                let next = probe < characters.count ? characters[probe] : nil
                if let previous, let next,
                   previous.isLetter || previous.isNumber,
                   next.isLetter || next.isNumber,
                   !endsWithControlSequence(output) {
                    continue
                }
            }
            output.append(character)
        }
        return output.trimmingCharacters(in: .whitespaces)
    }

    /// Maps the math glyphs inside one OCR token to LaTeX commands.
    public static func symbolLatex(_ token: String) -> String {
        let source = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbols: [Character: String] = [
            "\u{222B}": "\\int", "\u{2211}": "\\sum", "\u{220F}": "\\prod", "\u{221E}": "\\infty",
            "\u{221A}": "\\sqrt", "\u{2202}": "\\partial", "\u{2207}": "\\nabla",
            "\u{00B1}": "\\pm", "\u{00D7}": "\\times", "\u{00F7}": "\\div", "\u{00B7}": "\\cdot",
            "\u{2264}": "\\leq", "\u{2265}": "\\geq", "\u{2260}": "\\neq", "\u{2248}": "\\approx",
            "\u{2192}": "\\to", "\u{2212}": "-", "\u{2208}": "\\in", "\u{2200}": "\\forall",
            "\u{2203}": "\\exists", "\u{2229}": "\\cap", "\u{222A}": "\\cup",
            "\u{03B1}": "\\alpha", "\u{03B2}": "\\beta", "\u{03B3}": "\\gamma", "\u{03B4}": "\\delta",
            "\u{03B5}": "\\epsilon", "\u{03B6}": "\\zeta", "\u{03B7}": "\\eta", "\u{03B8}": "\\theta",
            "\u{03BB}": "\\lambda", "\u{03BC}": "\\mu", "\u{03BD}": "\\nu", "\u{03C0}": "\\pi",
            "\u{03C1}": "\\rho", "\u{03C3}": "\\sigma", "\u{03C4}": "\\tau", "\u{03C6}": "\\phi",
            "\u{03C7}": "\\chi", "\u{03C8}": "\\psi", "\u{03C9}": "\\omega",
            "\u{0394}": "\\Delta", "\u{03A3}": "\\Sigma", "\u{03A6}": "\\Phi", "\u{03A9}": "\\Omega",
            "\u{00B2}": "^{2}", "\u{00B3}": "^{3}", "\u{00B9}": "^{1}", "\u{2070}": "^{0}",
            "\u{2074}": "^{4}", "\u{2075}": "^{5}", "\u{2076}": "^{6}", "\u{2077}": "^{7}",
            "\u{2078}": "^{8}", "\u{2079}": "^{9}", "\u{207F}": "^{n}", "\u{2081}": "_{1}",
            "\u{2082}": "_{2}", "\u{2083}": "_{3}", "\u{2084}": "_{4}", "\u{2080}": "_{0}",
            "\u{2085}": "_{5}", "\u{2086}": "_{6}", "\u{2087}": "_{7}", "\u{2088}": "_{8}",
            "\u{2089}": "_{9}",
        ]
        var mapped = ""
        for ch in source {
            if let replacement = symbols[ch] {
                mapped += replacement
                if replacement.hasPrefix("\\") { mapped += " " }
            } else {
                mapped.append(ch)
            }
        }
        return mapped.trimmingCharacters(in: .whitespaces)
    }

    /// Cheap offline fallback: maps Unicode math glyphs to LaTeX commands.
    /// It is intentionally conservative; it is not a real formula recognizer.
    public static func fromUnicode(_ text: String) -> String {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbols: [Character: String] = [
            "\u{03B1}": "\\alpha", "\u{03B2}": "\\beta", "\u{03B3}": "\\gamma",
            "\u{03B4}": "\\delta", "\u{03B5}": "\\epsilon", "\u{03B8}": "\\theta",
            "\u{03BB}": "\\lambda", "\u{03BC}": "\\mu", "\u{03C0}": "\\pi",
            "\u{03C3}": "\\sigma", "\u{03C4}": "\\tau", "\u{03C6}": "\\phi",
            "\u{03C9}": "\\omega", "\u{0394}": "\\Delta", "\u{03A9}": "\\Omega",
            "\u{2202}": "\\partial", "\u{2207}": "\\nabla",
            "\u{222B}": "\\int", "\u{2211}": "\\sum", "\u{221E}": "\\infty",
            "\u{221A}": "\\sqrt", "\u{00B1}": "\\pm", "\u{00D7}": "\\times",
            "\u{00B7}": "\\cdot", "\u{2264}": "\\leq", "\u{2265}": "\\geq",
            "\u{2260}": "\\neq", "\u{2248}": "\\approx", "\u{2192}": "\\to",
            "\u{00B2}": "^{2}", "\u{00B3}": "^{3}", "\u{00B9}": "^{1}", "\u{207F}": "^{n}",
        ]

        var mapped = ""
        for ch in source {
            if let replacement = symbols[ch] {
                mapped += replacement
                if replacement.hasPrefix("\\") { mapped += " " }
            } else if ch == "\u{2212}" {
                mapped.append("-")
            } else {
                mapped.append(ch)
            }
        }
        return collapseWhitespace(mapped)
    }

    /// Balanced-brace check used by the sanity tests.
    public static func hasBalancedBraces(_ text: String) -> Bool {
        var depth = 0
        var escaped = false
        for ch in text {
            if escaped { escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "{" { depth += 1 }
            if ch == "}" { depth -= 1; if depth < 0 { return false } }
        }
        return depth == 0
    }
}
