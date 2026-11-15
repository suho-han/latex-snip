import Foundation

/// Turns whatever a vision model (or an OCR fallback) produced into a single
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
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "$").union(.whitespacesAndNewlines))

        return text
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
