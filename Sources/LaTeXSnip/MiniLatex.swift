import Foundation
import CoreGraphics

/// Minimal LaTeX subset model. Just enough structure to lay the expression out
/// for a preview: no macros, no packages, no real TeX — deliberately small.
public indirect enum LatexNode: Equatable {
    case glyphs(String)
    case space(CGFloat)
    case row([LatexNode])
    case frac(LatexNode, LatexNode)
    case sqrt(LatexNode)
    case script(LatexNode, sup: LatexNode?, sub: LatexNode?)
    case matrix([[LatexNode]])
    /// \left( ... \right) and pmatrix/bmatrix delimiters
    case delimited(LatexNode, LatexNode, LatexNode)
    /// \mathbf, \mathrm, \mathcal, \mathit, \text …
    case style(LatexStyle, LatexNode)
    /// \hat, \bar, \tilde, \vec, \dot, \overline
    case accent(LatexAccent, LatexNode)
    case unknown(String)
}

public enum LatexStyle: Equatable {
    /// \mathbf: bold and upright, the way TeX sets a bold variable
    case bold
    /// \boldsymbol / \bm: bold and italic, what a bold Greek letter needs
    case boldItalic
    case roman
    case italic
    case script
    /// \mathbb
    case blackboard
}

public enum LatexAccent: Equatable {
    case hat
    case bar
    case tilde
    case vec
    case dot
    case overline
}

public struct LatexParseResult: Equatable {
    public let root: LatexNode
    public let unknownCommands: [String]
}

public enum MiniLatex {

    /// Commands that map to a single Unicode glyph in a math font.
    static let symbolMap: [String: String] = [
        "alpha": "\u{03B1}", "beta": "\u{03B2}", "gamma": "\u{03B3}", "delta": "\u{03B4}",
        "epsilon": "\u{03B5}", "varepsilon": "\u{03F5}", "zeta": "\u{03B6}", "eta": "\u{03B7}",
        "theta": "\u{03B8}", "lambda": "\u{03BB}", "mu": "\u{03BC}", "nu": "\u{03BD}",
        "xi": "\u{03BE}", "pi": "\u{03C0}", "rho": "\u{03C1}", "sigma": "\u{03C3}",
        "tau": "\u{03C4}", "phi": "\u{03C6}", "chi": "\u{03C7}", "psi": "\u{03C8}",
        "omega": "\u{03C9}", "Gamma": "\u{0393}", "Delta": "\u{0394}", "Theta": "\u{0398}",
        "Lambda": "\u{039B}", "Pi": "\u{03A0}", "Sigma": "\u{03A3}", "Phi": "\u{03A6}",
        "Psi": "\u{03A8}", "Omega": "\u{03A9}",
        "int": "\u{222B}", "iint": "\u{222C}", "oint": "\u{222E}",
        "sum": "\u{2211}", "prod": "\u{220F}", "infty": "\u{221E}",
        "partial": "\u{2202}", "nabla": "\u{2207}",
        // Text styles of a single symbol; the recogniser emits these for the
        // italic/symbol letters that a paper sets (ℓ is in nearly every paper).
        "ell": "\u{2113}", "hbar": "\u{210F}", "Re": "\u{211C}", "Im": "\u{2111}",
        "prime": "\u{2032}", "dprime": "\u{2033}", "degree": "\u{00B0}",
        "varphi": "\u{03C6}", "vartheta": "\u{03D1}", "varsigma": "\u{03C2}",
        "varkappa": "\u{03F0}", "varrho": "\u{03F1}", "varpi": "\u{03D6}",
        "top": "\u{22A4}", "bot": "\u{22A5}", "perp": "\u{27C2}", "parallel": "\u{2225}",
        "dagger": "\u{2020}", "ddagger": "\u{2021}", "circ": "\u{2218}",
        "bullet": "\u{2219}", "otimes": "\u{2297}", "oplus": "\u{2295}", "odot": "\u{2299}",
        "triangle": "\u{25B3}", "square": "\u{25A1}", "Box": "\u{25A1}",
        "varnothing": "\u{2205}",
        "therefore": "\u{2234}", "because": "\u{2235}", "angle": "\u{2220}",
        "mapsto": "\u{21A6}", "longrightarrow": "\u{27F6}", "longleftarrow": "\u{27F5}",
        "iff": "\u{21D4}", "implies": "\u{21D2}",
        "uparrow": "\u{2191}", "downarrow": "\u{2193}", "leftrightarrow": "\u{2194}",
        "simeq": "\u{2243}", "cong": "\u{2245}",
        "subseteq": "\u{2286}", "supseteq": "\u{2287}", "setminus": "\u{2216}",
        "wedge": "\u{2227}", "vee": "\u{2228}",
        "coloneqq": "\u{2254}", "coloneq": "\u{2254}", "eqqcolon": "\u{2255}",
        "vdots": "\u{22EE}", "ddots": "\u{22F1}",
        "pm": "\u{00B1}", "mp": "\u{2213}", "times": "\u{00D7}", "div": "\u{00F7}",
        "cdot": "\u{00B7}", "ast": "\u{2217}", "star": "\u{22C6}",
        "leq": "\u{2264}", "le": "\u{2264}", "geq": "\u{2265}", "ge": "\u{2265}",
        "neq": "\u{2260}", "ne": "\u{2260}", "approx": "\u{2248}", "equiv": "\u{2261}",
        "sim": "\u{223C}", "propto": "\u{221D}", "ll": "\u{226A}", "gg": "\u{226B}",
        "to": "\u{2192}", "rightarrow": "\u{2192}", "leftarrow": "\u{2190}",
        "Rightarrow": "\u{21D2}", "Leftrightarrow": "\u{21D4}",
        "in": "\u{2208}", "notin": "\u{2209}", "subset": "\u{2282}", "supset": "\u{2283}",
        "cup": "\u{222A}", "cap": "\u{2229}", "emptyset": "\u{2205}",
        "forall": "\u{2200}", "exists": "\u{2203}", "neg": "\u{00AC}",
        "cdots": "\u{22EF}", "ldots": "\u{2026}", "dots": "\u{2026}",
        "langle": "\u{27E8}", "rangle": "\u{27E9}",
        "mid": "|", "colon": ":",
        "lbrace": "{", "rbrace": "}", "vert": "|", "Vert": "\u{2016}",
        "lfloor": "\u{230A}", "rfloor": "\u{230B}", "lceil": "\u{2308}", "rceil": "\u{2309}",
        "quad": "\u{2003}", "qquad": "\u{2003}\u{2003}",
    ]

    static let operatorCommands: Set<String> = ["int", "iint", "oint", "sum", "prod"]

    /// ASCII → Mathematical Double-Struck codepoints (what \mathbb usually
    /// means). C, H, N, P, Q, R and Z live in the letterlike symbols block.
    static func blackboardVariant(_ text: String) -> String {
        var output = ""
        for scalar in text.unicodeScalars {
            output.unicodeScalars.append(blackboardScalar(scalar))
        }
        return output
    }

    private static func blackboardScalar(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        switch scalar.value {
        case 0x43: return "\u{2102}"   // C
        case 0x48: return "\u{210D}"   // H
        case 0x4E: return "\u{2115}"   // N
        case 0x50: return "\u{2119}"   // P
        case 0x51: return "\u{211A}"   // Q
        case 0x52: return "\u{211D}"   // R
        case 0x5A: return "\u{2124}"   // Z
        default: break
        }
        if (0x41...0x5A).contains(scalar.value) {
            return Unicode.Scalar(0x1D538 + (scalar.value - 0x41)) ?? scalar
        }
        if (0x61...0x7A).contains(scalar.value) {
            return Unicode.Scalar(0x1D552 + (scalar.value - 0x61)) ?? scalar
        }
        if (0x30...0x39).contains(scalar.value) {
            return Unicode.Scalar(0x1D7D8 + (scalar.value - 0x30)) ?? scalar
        }
        return scalar
    }

    /// ASCII -> Mathematical Script codepoints (what \mathcal usually means).
    static func scriptVariant(_ text: String) -> String {
        var output = ""
        for scalar in text.unicodeScalars {
            output.unicodeScalars.append(scriptScalar(scalar))
        }
        return output
    }

    private static func scriptScalar(_ scalar: Unicode.Scalar) -> Unicode.Scalar {        let value = scalar.value
        // rarer letters live in the letterlike symbols block
        switch value {
        case 0x42: return "\u{212C}"   // B
        case 0x45: return "\u{2130}"   // E
        case 0x46: return "\u{2131}"   // F
        case 0x48: return "\u{210B}"   // H
        case 0x49: return "\u{2110}"   // I
        case 0x4C: return "\u{2112}"   // L
        case 0x4D: return "\u{2133}"   // M
        case 0x52: return "\u{211B}"   // R
        default: break
        }
        if (0x41...0x5A).contains(value) {          // A-Z
            return Unicode.Scalar(0x1D49C + (value - 0x41)) ?? scalar
        }
        if (0x61...0x7A).contains(value) {          // a-z
            if value == 0x65 { return "\u{212F}" }   // e
            if value == 0x67 { return "\u{210A}" }   // g
            if value == 0x6F { return "\u{2134}" }   // o
            return Unicode.Scalar(0x1D4B6 + (value - 0x61)) ?? scalar
        }
        return scalar
    }

    public static func parse(_ source: String) -> LatexParseResult {        var parser = Parser(source: source)
        let root = parser.parseRow()
        return LatexParseResult(root: root, unknownCommands: parser.unknown)
    }

    struct Parser {
        private let characters: [Character]
        private var index = 0
        private(set) var unknown: [String] = []

        init(source: String) {
            var prepared = source
            prepared = prepared.replacingOccurrences(of: "\r\n", with: " ")
            prepared = prepared.replacingOccurrences(of: "\n", with: " ")
            characters = Array(prepared)
        }

        private var isAtEnd: Bool { index >= characters.count }

        private func peek(_ offset: Int = 0) -> Character? {
            let position = index + offset
            return position < characters.count ? characters[position] : nil
        }

        private mutating func readCommand() -> String {
            var name = ""
            while let character = peek(), character.isLetter {
                name.append(character)
                index += 1
            }
            return name
        }

        private mutating func skipSpaces() {
            while let character = peek(), character == " " { index += 1 }
        }

        private func upcomingCommandName() -> String {
            guard peek() == "\\" else { return "" }
            var position = index + 1
            var name = ""
            while position < characters.count, characters[position].isLetter {
                name.append(characters[position])
                position += 1
            }
            return name
        }

        mutating func parseRow(stopAtEnvironmentDelimiter: Bool = false, stopAtRight: Bool = false) -> LatexNode {
            var nodes: [LatexNode] = []
            while !isAtEnd {
                let character = characters[index]
                if character == "}" { break }
                if stopAtEnvironmentDelimiter {
                    if character == "&" { break }
                    if character == "\\", peek(1) == "\\" { break }
                    if character == "\\", upcomingCommandName() == "end" { break }
                }
                if stopAtRight, character == "\\", upcomingCommandName() == "right" { break }

                switch character {
                case "\\":
                    index += 1
                    if peek() == "\\" {
                        index += 1
                        nodes.append(.space(6))
                        continue
                    }
                    let name = readCommand()
                    nodes.append(parseCommand(name))
                case "{":
                    index += 1
                    let body = parseRow()
                    if peek() == "}" { index += 1 }
                    nodes.append(body)
                case "^", "_":
                    index += 1
                    let argument = parseArgument()
                    let base: LatexNode = nodes.popLast() ?? .glyphs("")
                    nodes.append(attachScript(base: base, isSuperscript: character == "^", argument: argument))
                case "&", "}":
                    index += 1
                default:
                    var text = ""
                    while let character = peek(), !"\\{}^_&".contains(character) {
                        text.append(character)
                        index += 1
                    }
                    nodes.append(.glyphs(text))
                }
            }
            if nodes.count == 1, let single = nodes.first { return single }
            return .row(nodes)
        }

        private mutating func attachScript(base: LatexNode, isSuperscript: Bool, argument: LatexNode) -> LatexNode {
            if case .script(let existingBase, let sup, let sub) = base {
                return .script(existingBase,
                               sup: isSuperscript ? argument : sup,
                               sub: isSuperscript ? sub : argument)
            }
            return .script(base, sup: isSuperscript ? argument : nil, sub: isSuperscript ? nil : argument)
        }

        private mutating func parseArgument() -> LatexNode {
            skipSpaces()
            guard let character = peek() else { return .glyphs("") }
            if character == "{" {
                index += 1
                let body = parseRow()
                if peek() == "}" { index += 1 }
                return body
            }
            if character == "\\" {
                index += 1
                let name = readCommand()
                return parseCommand(name)
            }
            index += 1
            return .glyphs(String(character))
        }

        private mutating func parseDelimiter() -> LatexNode {
            skipSpaces()
            guard let character = peek() else { return .glyphs("") }
            if character == "\\" {
                index += 1
                if let next = peek(), !next.isLetter {
                    // escaped delimiters such as \{ \} \| \langle
                    index += 1
                    switch next {
                    case "{": return .glyphs("{")
                    case "}": return .glyphs("}")
                    default: return .glyphs(String(next))
                    }
                }
                let name = readCommand()
                if let glyph = MiniLatex.symbolMap[name] { return .glyphs(glyph) }
                switch name {
                case "left", "right": return parseDelimiter()
                default: return .glyphs("")
                }
            }
            index += 1
            switch character {
            case ".": return .glyphs("")
            case "(": return .glyphs("(")
            case ")": return .glyphs(")")
            case "[": return .glyphs("[")
            case "]": return .glyphs("]")
            case "|": return .glyphs("|")
            default: return .glyphs(String(character))
            }
        }

        private mutating func parseCommand(_ name: String) -> LatexNode {
            if name.isEmpty {
                // spacing commands: \, \; \: \! and "\ "
                guard let character = peek() else { return .glyphs("") }
                index += 1
                switch character {
                case ",", ":": return .space(4)
                case ";": return .space(7)
                case "!": return .space(0)
                case " ": return .space(7)
                default: return .glyphs(String(character))
                }
            }
            switch name {
            case "frac", "dfrac", "tfrac":
                let numerator = parseArgument()
                let denominator = parseArgument()
                return .frac(numerator, denominator)
            case "sqrt":
                // ignore the optional index: \sqrt[3]{x} renders as a plain root
                skipSpaces()
                if peek() == "[" {
                    while let character = peek(), character != "]" { index += 1 }
                    if peek() == "]" { index += 1 }
                }
                return .sqrt(parseArgument())
            case "mathbf":
                return .style(.bold, parseArgument())
            case "boldsymbol", "bm":
                return .style(.boldItalic, parseArgument())
            case "mathcal", "mathscr":
                return .style(.script, parseArgument())
            case "mathbb", "mathbfit", "mathbbm":
                return .style(.blackboard, parseArgument())
            case "mathit":
                return .style(.italic, parseArgument())
            case "text", "mathrm", "operatorname", "operatorname*", "textnormal":
                return .style(.roman, parseArgument())
            case "hat", "widehat":
                return .accent(.hat, parseArgument())
            case "bar":
                return .accent(.bar, parseArgument())
            case "tilde", "widetilde":
                return .accent(.tilde, parseArgument())
            case "vec":
                return .accent(.vec, parseArgument())
            case "dot":
                return .accent(.dot, parseArgument())
            case "overline":
                return .accent(.overline, parseArgument())
            case "underline", "boxed", "displaystyle", "textstyle", "limits", "nolimits":
                return parseArgument()
            case "left":
                let open = parseDelimiter()
                let body = parseRow(stopAtRight: true)
                if upcomingCommandName() == "right" {
                    index += 1
                    _ = readCommand()
                    let close = parseDelimiter()
                    return .delimited(open, trimEdges(body), close)
                }
                return .delimited(open, trimEdges(body), .glyphs(""))
            case "begin":
                return parseEnvironment()
            case "end":
                _ = parseArgument()
                return .glyphs("")
            case "det":
                return .glyphs("det")
            case "exp", "log", "ln", "sin", "cos", "tan", "lim", "max", "min", "sup", "inf", "arg":
                return .glyphs(name)
            default:
                if let glyph = MiniLatex.symbolMap[name] {
                    return .glyphs(glyph)
                }
                unknown.append(name)
                return .unknown(name)
            }
        }

        private mutating func parseEnvironment() -> LatexNode {
            let nameNode = parseArgument()
            var environment = "array"
            if case .glyphs(let text) = nameNode { environment = text.trimmingCharacters(in: .whitespaces) }
            // array/matrix take a column specification such as {ll}
            if environment == "array" { _ = parseArgument() }

            var rows: [[LatexNode]] = []
            var currentRow: [LatexNode] = []
            var currentCell: [LatexNode] = []

            while !isAtEnd {
                if peek() == "&" {
                    index += 1
                    currentRow.append(combine(currentCell))
                    currentCell = []
                    continue
                }
                if peek() == "\\" {
                    index += 1
                    if peek() == "\\" {
                        index += 1
                        currentRow.append(combine(currentCell))
                        rows.append(currentRow)
                        currentRow = []
                        currentCell = []
                        continue
                    }
                    let command = readCommand()
                    if command == "end" {
                        _ = parseArgument()
                        break
                    }
                    currentCell.append(parseCommand(command))
                    continue
                }
                let node = parseRow(stopAtEnvironmentDelimiter: true)
                currentCell.append(node)
            }
            currentRow.append(combine(currentCell))
            if !(currentRow.count == 1 && isBlank(currentRow[0])) {
                rows.append(currentRow)
            }
            let content = LatexNode.matrix(rows)
            // pmatrix/bmatrix/vmatrix carry their own delimiters; plain array
            // and matrix do not (\left...\right supplies them if present).
            switch environment {
            case "pmatrix": return .delimited(.glyphs("("), content, .glyphs(")"))
            case "bmatrix": return .delimited(.glyphs("["), content, .glyphs("]"))
            case "vmatrix": return .delimited(.glyphs("|"), content, .glyphs("|"))
            case "Bmatrix": return .delimited(.glyphs("{"), content, .glyphs("}"))
            default: return content
            }
        }

        private func trimEdges(_ node: LatexNode) -> LatexNode {
            switch node {
            case .glyphs(let text):
                return .glyphs(text.trimmingCharacters(in: .whitespaces))
            case .row(let nodes):
                var trimmed = nodes
                if let first = trimmed.first { trimmed[0] = trimEdges(first) }
                if let last = trimmed.last { trimmed[trimmed.count - 1] = trimEdges(last) }
                return .row(trimmed)
            default:
                return node
            }
        }

        private func combine(_ nodes: [LatexNode]) -> LatexNode {
            if nodes.isEmpty { return .glyphs("") }
            if nodes.count == 1 { return trimEdges(nodes[0]) }
            return trimEdges(.row(nodes))
        }

        private func isBlank(_ node: LatexNode) -> Bool {
            switch node {
            case .glyphs(let text): return text.trimmingCharacters(in: .whitespaces).isEmpty
            case .row(let nodes): return nodes.allSatisfy { isBlank($0) }
            default: return false
            }
        }
    }
}
