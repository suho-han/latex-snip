import CoreGraphics
import Foundation

/// 읽기에서 잃은 스타일(`\mathcal` · `\mathbb`)을 그림으로 되돌린다.
///
/// 모델은 필기체·칠판체 대문자를 스타일 없이 쓰거나 `\mathbb` 로 잘못 쓴다. 글자 모양은
/// 그림에 남아 있으므로, **수식이 한 줄로 단순하게 정렬될 때만** 글리프를 잘라
/// `GlyphStyle` 로 스타일을 판정하고 그 자리만 다시 쓴다.
///
/// 정렬은 보수적이다: 읽기를 시각 토큰(글자·숫자·기호·한 글자를 그리는 명령)으로 나눈
/// 개수가 그림의 글리프 덩어리 개수와 **정확히 같아야** 하고, 대문자가 하나뿐이어야 하며,
/// 첨자·분수·근호처럼 여러 층으로 쌓이는 구조가 하나라도 있으면 손대지 않는다.
public enum StyleRepair {
    public struct Outcome {
        public let latex: String
        public let applied: Bool
        public let detail: String
    }

    /// § 판정에 쓰는 두 여유의 문턱 (측정: 맞는 경우 styleMargin 26 이상, letterMargin 8 이상)
    static let minimumStyleMargin = 25.0
    static let minimumLetterMargin = 20.0

    enum Wrapping: String {
        case none, cal, bb, upright, bold

        var command: String? {
            switch self {
            case .cal: return "mathcal"
            case .bb: return "mathbb"
            case .upright: return "mathrm"
            case .bold: return "mathbf"
            case .none: return nil
            }
        }
    }

    struct Token {
        /// 문자 오프셋 범위 (그대로 잘라 바꿔 끼운다)
        let range: Range<Int>
        let letter: Character?
        let wrapping: Wrapping
    }

    static let wrappers: [String: Wrapping] = ["mathcal": .cal, "mathbb": .bb,
                                               "mathrm": .upright, "mathbf": .bold]

    /// 한 글리프로 그려지는 명령만 통과시킨다. 나머지는 정렬을 믿을 수 없어 건너뛴다.
    static let singleGlyphCommands: Set<String> = [
        "in", "notin", "pi", "theta", "alpha", "beta", "gamma", "delta", "Delta", "epsilon",
        "varepsilon", "lambda", "Lambda", "mu", "sigma", "Sigma", "phi", "varphi", "omega",
        "Omega", "tau", "eta", "rho", "kappa", "nu", "xi", "zeta", "psi", "chi", "Gamma", "Pi",
        "Theta", "Phi", "Psi", "Upsilon", "le", "leq", "ge", "geq", "ne", "neq", "pm", "mp",
        "times", "div", "cdot", "to", "rightarrow", "leftarrow", "infty", "mid", "cup", "cap",
        "subset", "subseteq", "supset", "supseteq", "emptyset", "forall", "exists", "partial",
        "nabla", "approx", "equiv", "sim", "propto", "angle", "circ", "ast", "oplus", "otimes",
        "prime", "ldots", "dots", "quad", "qquad", "ell", "hbar",
    ]

    static let simpleSymbols: Set<Character> = ["=", "+", "-", "<", ">", ":", ",", ".", ";",
                                                "|", "/", "!", "(", ")", "[", "]", "'", "*"]

    public static func apply(latex: String, around image: CGImage) -> Outcome? {
        guard let tokens = visualTokens(latex) else { return nil }
        let runs = ImageTools.columnRuns(image)
        guard tokens.count == runs.count, !tokens.isEmpty else {
            Log.shared.write("style: \(tokens.count) tokens vs \(runs.count) glyph blocks — skipped")
            return nil
        }
        let capitals = tokens.indices.filter { tokens[$0].letter?.isUppercase ?? false }
        guard capitals.count == 1, let index = capitals.first, let letter = tokens[index].letter else {
            Log.shared.write("style: \(capitals.count) capital letters — skipped")
            return nil
        }
        guard let cells = ImageTools.glyphCells(image, box: runs[index]),
              let verdict = GlyphStyle.verdict(cells, letter: letter) else {
            Log.shared.write("style: no glyph for \(letter) at block \(index) — skipped")
            return nil
        }
        guard verdict.letterMargin >= minimumLetterMargin,
              verdict.styleMargin >= minimumStyleMargin else {
            Log.shared.write("style: \(letter) too close to call (styleMargin \(Int(verdict.styleMargin)), "
                             + "letterMargin \(Int(verdict.letterMargin))) — skipped")
            return nil
        }
        let target: Wrapping
        switch verdict.style {
        case .cal: target = .cal
        case .bb: target = .bb
        case .roman: target = .none
        case .upright, .bold:
            // 직립·굵게는 스타일을 바꿔 넣을 근거가 아니라 "그대로 두라"는 신호다
            Log.shared.write("style: \(letter) looks \(verdict.style.rawValue), left alone")
            return nil
        }
        guard target != tokens[index].wrapping else { return nil }
        let characters = Array(latex)
        let range = tokens[index].range
        let replacement: String
        if let command = target.command {
            replacement = "\\" + command + "{" + String(letter) + "}"
        } else {
            replacement = String(letter)
        }
        let rebuilt = String(characters[0..<range.lowerBound]) + replacement
            + String(characters[range.upperBound...])
        let detail = "\(letter): \(tokens[index].wrapping.rawValue) -> \(target.rawValue) "
            + "(styleMargin \(Int(verdict.styleMargin)), letterMargin \(Int(verdict.letterMargin)))"
        Log.shared.write("style: " + detail)
        return Outcome(latex: rebuilt, applied: true, detail: detail)
    }

    /// 읽기를 "그림에서 한 덩어리로 보이는" 토큰으로 나눈다. 쌓인 구조가 보이면 nil.
    static func visualTokens(_ latex: String) -> [Token]? {
        let characters = Array(latex)
        var tokens: [Token] = []
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace {
                index += 1
                continue
            }
            if character == "\\" {
                guard index + 1 < characters.count else { return nil }
                if characters[index + 1].isLetter {
                    var end = index + 1
                    var name = ""
                    while end < characters.count, characters[end].isLetter {
                        name.append(characters[end])
                        end += 1
                    }
                    if let wrapping = wrappers[name] {
                        // \mathcal{C} — 한 글자만 감싼 경우에만 정렬할 수 있다
                        guard end + 2 < characters.count,
                              characters[end] == "{",
                              characters[end + 2] == "}",
                              characters[end + 1].isLetter else { return nil }
                        tokens.append(Token(range: index..<(end + 3),
                                            letter: characters[end + 1], wrapping: wrapping))
                        index = end + 3
                        continue
                    }
                    guard singleGlyphCommands.contains(name) else { return nil }
                    tokens.append(Token(range: index..<end, letter: nil, wrapping: .none))
                    index = end
                    continue
                }
                if characters[index + 1] == "{" || characters[index + 1] == "}" {
                    tokens.append(Token(range: index..<(index + 2), letter: nil, wrapping: .none))
                    index += 2
                    continue
                }
                return nil
            }
            if character.isLetter || character.isNumber {
                tokens.append(Token(range: index..<(index + 1), letter: character, wrapping: .none))
                index += 1
                continue
            }
            if simpleSymbols.contains(character) {
                tokens.append(Token(range: index..<(index + 1), letter: nil, wrapping: .none))
                index += 1
                continue
            }
            return nil
        }
        return tokens
    }
}
