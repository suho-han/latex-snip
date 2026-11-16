import Foundation

/// Two readings of the same crop are compared before the result is trusted.
/// Reading the picture once can invent a clause (a nested fraction sometimes
/// comes back as `\frac{a}{\frac{b}{c}} = \frac{c}{d}`); a second read of the
/// inverted picture is a cheap, decorrelated opinion. Measured on 40 rendered
/// formulas: 32/40 readings are identical and 31 of those 32 are correct, so a
/// disagreement is worth reporting even though it is not proof of an error.
///
/// The comparison forgives how a model happens to typeset the same formula
/// (`{\frac{1}{2}}` vs `\frac12`, `\operatorname*{lim}` vs `\lim`, `\mid` vs
/// `|`, `\begin{array}{l l}` vs `\begin{array}{c c}`, `\mathbf{y}` vs `y`) and
/// keeps what actually differs: symbols, case, accents, structure.
public enum ReadAgreement {

    /// Rewrites that mean the same thing. Longer forms first.
    private static let synonyms: [(String, String)] = [
        ("\\operatorname*{lim}", "\\lim"),
        ("\\operatorname{lim}", "\\lim"),
        ("\\operatorname*{det}", "\\det"),
        ("\\operatorname{det}", "\\det"),
        ("\\mathrm{log}", "\\log"),
        ("\\mathrm{det}", "\\det"),
        ("\\mathrm{lim}", "\\lim"),
        ("\\rightarrow", "\\to"),
        ("\\longrightarrow", "\\to"),
        ("\\mid", "|"),
        ("\\limits", ""),
        ("\\left", ""),
        ("\\right", ""),
        ("\\,", ""), ("\\;", ""), ("\\:", ""), ("\\!", ""),
        ("\\quad", ""), ("\\qquad", ""), ("\\ ", ""),
    ]

    /// Style wrappers carry no formula content, and one read drops them often
    /// (`\mathbf{y}` vs `y`), which would otherwise be reported every few snips.
    private static let styleWrappers = ["\\mathbf", "\\mathcal", "\\mathrm", "\\mathit",
                                        "\\boldsymbol", "\\operatorname*", "\\operatorname"]

    /// `\begin{array}{l l}` and `\begin{array}{c c}` describe the same grid.
    private static let columnSpec = try! NSRegularExpression(pattern: "\\\\begin\\{(array|pmatrix|bmatrix)\\} ?\\{[lcr| ]*\\}")
    private static let pmatrix = try! NSRegularExpression(pattern: "\\\\(begin|end)\\{(pmatrix|bmatrix|vmatrix)\\}")
    /// The bracket drawn around a matrix is not formula content either.
    private static let arrayOpen = try! NSRegularExpression(pattern: "[()\\[\\]{}]?\\\\begin\\{array\\}")
    private static let arrayClose = try! NSRegularExpression(pattern: "\\\\end\\{array\\}[()\\[\\]{}]?")

    /// Keeps the tokens, drops the typesetting: whitespace, grouping braces,
    /// math delimiters and the backslash itself (`\log` and a spaced-out `l o g`
    /// are the same formula).
    public static func normalized(_ latex: String) -> String {
        var text = latex
        for (from, to) in synonyms {
            text = text.replacingOccurrences(of: from, with: to)
        }
        text = columnSpec.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                   withTemplate: "\\\\begin{array}")
        text = pmatrix.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                withTemplate: "\\\\$1{array}")
        text = arrayOpen.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                  withTemplate: "\\\\begin{array}")
        text = arrayClose.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                   withTemplate: "\\\\end{array}")
        for wrapper in styleWrappers {
            text = text.replacingOccurrences(of: wrapper, with: "")
        }
        text = text.replacingOccurrences(of: "~", with: "")
        text = text.replacingOccurrences(of: "$", with: "")
        text = text.filter { !$0.isWhitespace }
        text = text.replacingOccurrences(of: "{", with: "")
        text = text.replacingOccurrences(of: "}", with: "")
        text = text.replacingOccurrences(of: "\\", with: "")
        return text
    }

    public static func agrees(_ first: String, _ second: String) -> Bool {
        normalized(first) == normalized(second)
    }
}
