import CoreGraphics
import Foundation

/// 읽기가 통째로 잃은 악센트(`\tilde` · `\hat` · `\vec` · `\bar`)를 그림에서 되살린다.
///
/// 모델은 작은 표시를 자주 빠뜨린다(`\tilde{x}` → `x`, 8pt·어두운 화면에서 0/5).
/// 표시는 그림에 그대로 있으므로 모양으로 종류를 가른 뒤, 그 자리에 대응하는 글자에만
/// 악센트를 씌운다. 오탐이 곧 잘못된 수식이므로 조건을 좁게 잡는다:
///
/// - 읽기에 악센트 주장이 **하나라도** 있으면 손대지 않는다(제거 단계가 담당)
/// - 읽기 토큰 수와 그림의 글리프 덩어리 수가 정확히 같아야 한다
/// - 주 밴드 위의 표시는 **모두** 모양이 분명해야 한다(하나라도 모르면 전부 취소)
/// - 표시 아래 글자가 읽기의 같은 순번 글자와 맞고, 그 글자에 첨자가 붙지 않아야 한다
///
/// 점(`\dot`)은 넣지 않는다: 프라임(`f'`)과 구분할 수 없고, 잘못 넣으면 함수가 바뀐다.
public enum AccentAdd {
    public enum Mark: String {
        case tilde, hat, vec, bar
    }

    public struct Component {
        public let mask: [Bool]          // 이미지 전체 크기의 찍힘 맵
        public let x0: Int, x1: Int, y0: Int, y1: Int
        public let strideX: Int
        public let ink: Int

        public var width: Int { x1 - x0 + 1 }
        public var height: Int { y1 - y0 + 1 }
        public var density: Double { Double(ink) / Double(max(1, width * height)) }
    }

    /// 읽기가 이미 주장하는 악센트 — 하나라도 있으면 추가하지 않는다.
    static let claims = ["\\hat", "\\tilde", "\\vec", "\\bar", "\\overline", "\\widehat",
                         "\\widetilde", "\\dot", "\\ddot", "\\check", "\\breve", "\\acute",
                         "\\grave", "\\overrightarrow"]

    public static func apply(latex: String, around image: CGImage) -> String? {
        guard !claims.contains(where: { latex.contains($0) }) else { return nil }
        guard let tokens = StyleRepair.visualTokens(latex) else { return nil }
        guard let components = components(of: image) else { return nil }
        guard let markShapes = marks(in: components), !markShapes.isEmpty else { return nil }
        // the mark has its own ink columns (it can sit slightly left of the letter,
        // as in an italic `x`), so its blocks are removed before counting letters
        let allRuns = ImageTools.columnRuns(image)
        let runs = allRuns.filter { run in
            !markShapes.contains { mark, _ in
                run.y1 <= mark.y1 + 1 && run.x0 <= mark.x1 && run.x1 >= mark.x0
            }
        }
        guard tokens.count == runs.count, !runs.isEmpty else { return nil }

        let characters = Array(latex)
        var replacements: [(Range<Int>, String)] = []
        var usedRuns = Set<Int>()
        for (mark, kind) in markShapes {
            // 표시와 x 범위가 가장 많이 겹치는 덩어리가 그 글자다
            var best: (index: Int, overlap: Int)?
            for (index, run) in runs.enumerated() {
                let overlap = min(run.x1, mark.x1) - max(run.x0, mark.x0) + 1
                if overlap <= 0 { continue }
                if best == nil || overlap > best!.overlap {
                    best = (index, overlap)
                }
            }
            guard let found = best, found.overlap * 2 >= mark.width else { return nil }
            guard !usedRuns.contains(found.index) else { return nil }
            usedRuns.insert(found.index)
            let token = tokens[found.index]
            guard token.wrapping == .none, let letter = token.letter, letter.isLetter,
                  letter.isASCII else { return nil }
            guard !hasScript(after: token.range.upperBound, in: characters) else { return nil }
            replacements.append((token.range, "\\" + kind.rawValue + "{" + String(letter) + "}"))
        }
        var updated = characters
        for (range, text) in replacements.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
            updated.replaceSubrange(range, with: Array(text))
        }
        let rebuilt = String(updated)
        Log.shared.write("accent: the picture shows \(replacements.count) mark(s) the reading dropped — added them")
        return rebuilt
    }

    /// 글자 바로 뒤에 `^`/`_`/`'` 가 붙어 있으면 첨자 문맥이라 악센트를 넣지 않는다.
    static func hasScript(after index: Int, in characters: [Character]) -> Bool {
        var probe = index
        while probe < characters.count, characters[probe] == " " { probe += 1 }
        guard probe < characters.count else { return false }
        return characters[probe] == "^" || characters[probe] == "_" || characters[probe] == "'"
    }

    /// 진단용: 후보마다 왜 통과/탈락했는지
    static func markTrace(_ components: [Component]) -> [String] {
        let letters = components.filter { $0.height >= 6 }
        guard !letters.isEmpty else { return ["no letters"] }
        let heights = letters.map { $0.height }.sorted()
        let main = heights[min(heights.count - 1, (heights.count * 3) / 4)]
        let limit = markHeightLimit(main)
        var lines = ["main=\(main) limit=\(limit)"]
        for candidate in components where candidate.height <= limit && candidate.width <= main * 3 / 2 {
            let inside = letters.contains { $0.x0 <= candidate.x0 && $0.x1 >= candidate.x1
                && $0.y0 <= candidate.y0 && $0.y1 >= candidate.y1 && $0.height > candidate.height }
            let above = letters.contains { letter in
                candidate.y1 < letter.y0
                    && candidate.x0 <= letter.x1 && candidate.x1 >= letter.x0
                    && letter.height >= candidate.height * 2
            }
            lines.append("  \(candidate.x0)...\(candidate.x1) y\(candidate.y0)...\(candidate.y1) "
                         + "inside=\(inside) above=\(above) shape=\(shape(of: candidate)?.rawValue ?? "-")")
        }
        return lines
    }

    /// 주 밴드 위의 작은 덩어리 = 악센트 표시. 하나라도 모양을 모르면 nil.
    ///
    /// 밴드를 높이 구간으로 잡지 않는다: 작은 수식은 `x`(x-height 10px)와
    /// `\mathcal{N}`(21px)이 한 줄에 섞여 있어서, 높이 구간으로 자르면 정작
    /// 악센트가 앉은 글자가 밴드 밖으로 나간다. 대신 "바로 아래에 나보다 두 배
    /// 큰 글자가 있고 x 범위가 겹친다"로 판정한다.
    static func marks(in components: [Component]) -> [(Component, Mark)]? {
        let letters = components.filter { $0.height >= 6 }
        guard !letters.isEmpty else { return nil }
        let heights = letters.map { $0.height }.sorted()
        let main = heights[min(heights.count - 1, (heights.count * 3) / 4)]
        let limit = markHeightLimit(main)
        var found: [(Component, Mark)] = []
        for candidate in components where candidate.height <= limit
            && candidate.width <= main * 3 / 2 && candidate.width >= 5 {
            // strictly above: a speck *inside* a letter's box is not a mark, and
            // neither is a fragment that some larger component already covers
            let inside = letters.contains { $0.x0 <= candidate.x0 && $0.x1 >= candidate.x1
                && $0.y0 <= candidate.y0 && $0.y1 >= candidate.y1 && $0.height > candidate.height }
            guard !inside else { continue }
            let above = letters.contains { letter in
                candidate.y1 < letter.y0
                    && candidate.x0 <= letter.x1 && candidate.x1 >= letter.x0
                    && letter.height >= candidate.height * 2
            }
            guard above else { continue }
            // the dot of an `i` grows past 5 px on large text; it is not a mark
            // this step restores, whatever its size
            if candidate.width * 2 < candidate.height * 3 && candidate.density >= 0.6 { continue }
            // ink above the candidate: a fraction bar or the lower of two stacked
            // accents, neither of which can be put back as a single mark
            let covered = components.contains { other in
                other.y1 < candidate.y0 && other.x0 <= candidate.x1 && other.x1 >= candidate.x0
            }
            guard !covered else { return nil }
            guard let kind = shape(of: candidate) else { return nil }
            // only an arrow is wider than the letter it sits on; a wider bar is
            // an `\overline` over several letters
            guard kind == .vec || candidate.width <= main else { return nil }
            found.append((candidate, kind))
        }
        return found
    }

    /// 표시로 볼 최대 높이. `\vec` 의 화살촉은 글자 높이의 절반 가까이 된다(18pt 에서
    /// 글자 20px 에 화살표 9px).
    static func markHeightLimit(_ main: Int) -> Int { max(4, main / 2) }

    /// 표시의 모양: 막대 / 화살표 / 꺾쇠 / 물결. 그 밖은 nil(모르는 모양).
    ///
    /// 픽셀 수로 자르지 않는다. 같은 `\bar` 가 10pt 에서는 1행, 18pt 에서는 2행이고
    /// `\vec` 는 4행에서 14행까지 커진다. 그래서 크기와 무관한 비율로만 가른다:
    ///
    /// - 막대: 모든 행이 채워져 있고 너비가 높이의 5배 이상
    /// - 화살표: 채워진 행(축)이 이어져 있고 나머지 잉크(화살촉)는 오른쪽 절반에 몰려 있음
    /// - 꺾쇠·물결: 열마다 잉크의 중심 높이를 재서 `∧`·`~` 곡선과의 상관을 본다
    ///
    /// 실측(TeX, 8~30pt): 꺾쇠는 자기 곡선과 0.85 이상, `\check`·`\breve` 는 음수,
    /// `\acute`·`\grave` 는 0.26 이하. 물결은 0.54 이상이고 나머지는 0.33 이하.
    static func shape(of component: Component) -> Mark? {
        let height = component.height
        let width = component.width
        guard width >= 5 else { return nil }
        func inked(_ x: Int, _ y: Int) -> Bool {
            component.mask[(component.y0 + y) * component.strideX + component.x0 + x]
        }
        let shaft = (0..<height).filter { y in
            (0..<width).filter { inked($0, y) }.count * 10 >= width * 9
        }
        if shaft.count == height { return width >= height * 5 ? .bar : nil }
        guard width * 2 >= height * 3 else { return nil }

        if let first = shaft.first, let last = shaft.last {
            guard height >= 3, width >= 8, last - first == shaft.count - 1,
                  shaft.count * 2 <= height + 1 else { return nil }
            var head = 0, headOnTheRight = 0
            for y in 0..<height where y < first || y > last {
                for x in 0..<width where inked(x, y) {
                    head += 1
                    if x >= width / 2 { headOnTheRight += 1 }
                }
            }
            return headOnTheRight * 10 >= head * 9 ? .vec : nil
        }

        var profile: [Double] = []      // 열마다 잉크 중심의 높이(위가 크다)
        for x in 0..<width {
            let rows = (0..<height).filter { inked(x, $0) }
            guard !rows.isEmpty else { return nil }
            profile.append(-Double(rows.reduce(0, +)) / Double(rows.count))
        }
        let positions = (0..<width).map { (Double($0) + 0.5) / Double(width) }
        let hat = correlation(profile, positions.map { 1 - abs(2 * $0 - 1) })
        if hat >= 0.8, height >= 3, width <= height * 3 { return .hat }
        let tilde = correlation(profile, positions.map { -cos(3 * Double.pi * $0) })
        if tilde >= 0.5, width * 2 >= height * 5 { return .tilde }
        return nil
    }

    static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let meanA = a.reduce(0, +) / Double(a.count)
        let meanB = b.reduce(0, +) / Double(b.count)
        var product = 0.0, squareA = 0.0, squareB = 0.0
        for (x, y) in zip(a, b) {
            product += (x - meanA) * (y - meanB)
            squareA += (x - meanA) * (x - meanA)
            squareB += (y - meanB) * (y - meanB)
        }
        let scale = (squareA * squareB).squareRoot()
        return scale > 0 ? product / scale : 0
    }

    /// 8연결 성분. 악센트 판정에만 쓰는 작은 이미지라 단순 스캔으로 충분하다.
    public static func components(of image: CGImage) -> [Component]? {
        guard let buffer = ImageInk.inkOnLight(image) else { return nil }
        let width = buffer.width
        let height = buffer.height
        let pixels = buffer.pixels
        var seen = [Bool](repeating: false, count: width * height)
        var result: [Component] = []
        for start in 0..<(width * height) {
            guard pixels[start] < 128, !seen[start] else { continue }
            var stack = [start]
            seen[start] = true
            var mask = [Bool](repeating: false, count: width * height)
            var minX = width, maxX = -1, minY = height, maxY = -1
            var count = 0
            while let index = stack.popLast() {
                mask[index] = true
                count += 1
                let x = index % width
                let y = index / width
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                for dy in -1...1 {
                    for dx in -1...1 {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                        let next = ny * width + nx
                        guard pixels[next] < 128, !seen[next] else { continue }
                        seen[next] = true
                        stack.append(next)
                    }
                }
            }
            result.append(Component(mask: mask, x0: minX, x1: maxX, y0: minY, y1: maxY,
                                    strideX: width, ink: count))
        }
        return result
    }
}
