import Foundation
import CoreGraphics

/// A formula whose fraction bar carries another fraction inside it is the one
/// shape where the on-device model invents content: the picture
/// `\frac{\frac{a}{b}}{\frac{c}{d}}` came back as
/// `\frac{a}{\frac{b}{c}} = \frac{d}{c}`, a clause that does not exist. The bar
/// geometry is unambiguous, so the numerator and the denominator are read on
/// their own and the fraction is rebuilt from them.
public enum FractionRemedy {

    public struct Bar: Equatable {
        public let x0: Int
        public let x1: Int
        public let y: Int
        public var length: Int { x1 - x0 + 1 }
    }

    static let darkThreshold: UInt8 = 140
    static let minimumLength = 10
    static let maximumThickness = 3

    /// Horizontal rules with content above and below them: fraction bars.
    public static func bars(in image: CGImage) -> [Bar] {
        let width = image.width
        let height = image.height
        guard width > 8, height > 8 else { return [] }
        // polarity: dark-mode ink is normalized to dark-on-light here
        guard let buffer = ImageInk.inkOnLight(image) else { return [] }
        let pixels = buffer.pixels
        func dark(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && x < width && y >= 0 && y < height && pixels[y * width + x] < darkThreshold
        }
        var found: [Bar] = []
        for y in 0..<height {
            var x = 0
            while x < width {
                guard dark(x, y) else { x += 1; continue }
                let start = x
                while x < width, dark(x, y) { x += 1 }
                let end = x - 1
                guard end - start + 1 >= minimumLength else { continue }
                // a bar is a single thin stroke: the row above and below are clear
                var thickness = 1
                var probe = y + 1
                while probe < height, dark(start, probe), dark(end, probe) { thickness += 1; probe += 1 }
                guard thickness <= maximumThickness else { continue }
                let above = inkCount(dark, x0: start, x1: end, y0: max(0, y - 30), y1: y - 3)
                let below = inkCount(dark, x0: start, x1: end, y0: y + 3, y1: min(height - 1, y + 30))
                guard above > (end - start) / 3, below > (end - start) / 3 else { continue }
                found.append(Bar(x0: start, x1: end, y: y))
            }
        }
        return found
    }

    static func inkCount(_ dark: (Int, Int) -> Bool, x0: Int, x1: Int, y0: Int, y1: Int) -> Int {
        guard y0 <= y1, x0 <= x1 else { return 0 }
        var count = 0
        for y in y0...y1 { for x in x0...x1 where dark(x, y) { count += 1 } }
        return count
    }

    /// The outer bar of a nested fraction.
    ///
    /// A three-level fraction draws three rules whose spans overlap, so "the
    /// widest rule that has another rule inside it" picks between the two inner
    /// bars as often as the outer one (measured: the smaller render rebuilt
    /// `\frac{a}{\overline{d}}` in 2 of 5 runs because the half it cut was the
    /// wrong one). The outer bar is the one at the **vertical middle of the ink**,
    /// which is where a fraction's main rule always sits.
    public static func outerBar(of bars: [Bar], middle: Int? = nil) -> Bar? {
        let long = bars.filter { $0.length >= minimumLength }
        let nested = long.filter { candidate in
            long.contains { other in
                other != candidate
                    && other.x0 >= candidate.x0 && other.x1 <= candidate.x1
                    && abs(other.y - candidate.y) > 1
            }
        }
        guard !nested.isEmpty else { return nil }
        if let middle {
            return nested.min { abs($0.y - middle) < abs($1.y - middle) }
        }
        return nested.sorted { $0.length > $1.length }.first
    }

    /// Vertical middle of the ink, i.e. where the main rule of a fraction sits.
    public static func inkMiddle(in image: CGImage) -> Int? {
        guard let buffer = ImageInk.inkOnLight(image) else { return nil }
        let width = buffer.width
        let height = buffer.height
        var top = -1
        var bottom = -1
        for y in 0..<height {
            for x in 0..<width where buffer.pixels[y * width + x] < darkThreshold {
                if top < 0 { top = y }
                bottom = y
                break
            }
        }
        guard top >= 0, bottom > top else { return nil }
        return (top + bottom) / 2
    }

    /// Regions above and below the bar, cut at the neighbouring bars so the
    /// numerator never swallows the denominator.
    public static func regions(for bar: Bar, in image: CGImage) -> (numerator: CGRect, denominator: CGRect)? {
        let height = image.height
        let width = image.width
        let room = max(4, bar.length / 4)
        let y0 = 0
        // the halves run right up to the bar: cutting them short clips the
        // bottom of the glyph next to it (`b` was read as `h`)
        let numeratorHeight = max(6, bar.y - 2)
        let denominatorTop = min(height - 6, bar.y + 3)
        guard denominatorTop > numeratorHeight else { return nil }
        let x0 = max(0, bar.x0 - room)
        let x1 = min(width, bar.x1 + 1 + room)
        let numerator = CGRect(x: x0, y: y0, width: x1 - x0, height: numeratorHeight - y0)
        let denominator = CGRect(x: x0, y: denominatorTop, width: x1 - x0, height: height - denominatorTop)
        guard numerator.height >= 4, denominator.height >= 4 else { return nil }
        return (numerator, denominator)
    }

    /// Characters the formula is made of, ignoring layout. Used to make sure the
    /// rebuilt fraction only drops the invented clause and adds nothing.
    public static func tokens(_ latex: String) -> [Character] {
        latex.filter { !$0.isWhitespace && $0 != "{" && $0 != "}" }
    }

    /// 구조만 만드는 명령: 다시 세운 분수는 `\frac`·`\sqrt` 를 더 많이 가질 수 있다
    /// (절반을 따로 읽으면 `\sqrt{2\pi}` 가 `\sqrt{2 \pi}` 로 풀려 내려온다).
    /// 이런 명령은 내용 비교에서 빼고, 글자·숫자·연산자·그리스 이름만 센다.
    static let structuralCommands: Set<String> = ["frac", "sqrt", "left", "right", "big",
                                                 "Big", "bigl", "bigr", "Bigl", "Bigr",
                                                 "quad", "qquad", "middle", "displaystyle"]

    /// 내용 토큰: 명령은 이름으로, 구조 명령은 뺀다.
    public static func content(_ latex: String) -> [String] {
        let characters = Array(latex)
        var found: [String] = []
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\\" {
                var end = index + 1
                var name = ""
                while end < characters.count, characters[end].isLetter {
                    name.append(characters[end])
                    end += 1
                }
                if end == index + 1, end < characters.count {
                    // `\,` `\;` 같은 한 글자 명령
                    name = String(characters[end])
                    end += 1
                }
                if !structuralCommands.contains(name), ![",", ";", "!", " ", "quad"].contains(name) {
                    found.append("\\" + name)
                }
                index = end
                continue
            }
            if !character.isWhitespace && character != "{" && character != "}" {
                found.append(String(character))
            }
            index += 1
        }
        return found
    }

    /// Adopt the rebuilt fraction only when everything it contains is already
    /// in the whole-line reading, and the whole-line reading has more (the
    /// invented clause) or the same amount.
    public static func shouldAdopt(rebuilt: String, whole: String) -> Bool {
        guard rebuilt.contains("\\frac"), !tokens(rebuilt).isEmpty else { return false }
        let rebuiltTokens = tokens(rebuilt)
        let wholeTokens = tokens(whole)
        // the rebuilt fraction has to be most of the formula. A bar also sits
        // inside `\frac{1}{\sqrt{2\pi}}e^{-...}` and inside a cases block; there
        // the rebuild throws away everything around it (measured: 12 tokens
        // kept out of 40).
        guard Double(rebuiltTokens.count) >= 0.7 * Double(wholeTokens.count) else { return false }
        // 빈 칸을 남기는 재구성은 버린다(큰 렌더에서 `\frac{\frac{a}{}}{\frac{\frac{b}{}}{c}}` 처럼
        // 반쪽 읽기가 빈 numerator 를 돌려준 적이 있다)
        guard !rebuilt.contains("{}"), !rebuilt.contains("{ }") else { return false }
        // 내용만 비교한다: 구조 명령(`\frac`·`\sqrt`)은 다시 세우면 개수가 늘 수 있다
        let rebuiltContent = content(rebuilt)
        let wholeContent = content(whole)
        var available = wholeContent
        for token in rebuiltContent {
            guard let index = available.firstIndex(of: token) else { return false }
            available.remove(at: index)
        }
        // 그림에 있는 글자는 하나도 잃으면 안 된다: 재구성이 지우는 것은
        // 지어낸 절뿐이므로, 전체 읽기에 있던 서로 다른 **글자**는 모두 남아야 한다
        // (연산자·괄호는 다시 세우면 위치·표기가 달라질 수 있어 빼고 본다)
        func isLetter(_ token: String) -> Bool {
            if token.hasPrefix("\\") {
                return token.dropFirst().allSatisfy { $0.isLetter }
                    && token.count > 2  // `\,` 같은 한 글자 명령은 글자가 아니다
            }
            return token.count == 1 && (token.first?.isLetter ?? false)
        }
        for token in Set(wholeContent) where isLetter(token) && !rebuiltContent.contains(token) {
            return false
        }
        return rebuiltContent.count <= wholeContent.count
    }
}
