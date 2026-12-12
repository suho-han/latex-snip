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
        let limit = max(4, main / 3)
        var lines = ["main=\(main) limit=\(limit)"]
        for candidate in components where candidate.height <= limit && candidate.width <= main {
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
        let limit = max(4, main / 3)
        var found: [(Component, Mark)] = []
        for candidate in components where candidate.height <= limit
            && candidate.width <= main && candidate.width >= 5 && candidate.height >= 2 {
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
            guard let kind = shape(of: candidate) else { return nil }
            found.append((candidate, kind))
        }
        return found
    }

    /// 표시의 모양: 1픽셀 막대 / 물결 / 화살표 / 꺾쇠. 그 밖은 nil(모르는 모양).
    ///
    /// 막대와 화살표는 채워진 행의 유무로 갈린다. 2~4행짜리 표시는 잉크가 위아래로
    /// 몇 픽셀뿐이라 윤곽이 거의 평평하다. 그래서 **양 끝 높이가 다르면 물결**(물결은
    /// 쪽이 올라가고 다른 쪽이 내려간다)`, **가운데가 가장 높으면 꺾쇠**로 본다.
    static func shape(of component: Component) -> Mark? {
        let height = component.height
        let width = component.width
        guard width >= 5, height <= 5 else { return nil }
        var filledRows = 0
        for y in component.y0...component.y1 {
            var rowInk = 0
            for x in component.x0...component.x1 where component.mask[y * component.strideX + x] {
                rowInk += 1
            }
            if rowInk == width { filledRows += 1 }
        }
        if height == 1 && width >= 6 { return .bar }
        if filledRows >= 1 && width >= 8 { return .vec }
        guard height >= 2 else { return nil }
        var tops: [Int] = []
        for x in component.x0...component.x1 {
            tops.append(firstInkRow(component, column: x))
        }
        guard let leftTop = tops.first, let rightTop = tops.last, leftTop >= 0, rightTop >= 0 else {
            return nil
        }
        let middle = tops[tops.count / 2]
        guard middle >= 0 else { return nil }
        if leftTop != rightTop { return .tilde }
        if middle < min(leftTop, rightTop) && height >= 3 && component.density <= 0.55 {
            return .hat
        }
        return nil
    }

    static func firstInkRow(_ component: Component, column: Int) -> Int {
        for y in component.y0...component.y1 where component.mask[y * component.strideX + column] {
            return y
        }
        return -1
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
