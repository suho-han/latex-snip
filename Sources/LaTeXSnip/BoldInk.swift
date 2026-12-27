import Foundation
import CoreGraphics

/// Measures how thick the ink is for each glyph in a crop.
///
/// The on-device model drops `\mathbf` often enough to matter: on the ten-case
/// bold corpus it was missing in 36 of 100 reads, and the leading letter was
/// lost in every single read. The stroke is in the picture, so the plan is to
/// decide boldness from the ink and only then touch the LaTeX.
public enum BoldInk {

    public struct Glyph {
        public let minX: Int, maxX: Int, minY: Int, maxY: Int
        public let ink: Int
        public var width: Int { maxX - minX + 1 }
        public var height: Int { maxY - minY + 1 }
        /// Ink divided by bounding box: a bold glyph fills more of its box.
        public var density: Double { Double(ink) / Double(max(1, width * height)) }
        /// Widest run of ink in any row: bold strokes are simply wider.
        public let maxRun: Int
        /// Median horizontal run length over the rows that contain ink.
        public let medianRun: Double
        /// Stroke width estimate: twice the mean distance from an ink pixel to
        /// the nearest background pixel. Shape-independent, unlike run lengths
        /// (a bold italic beta has short horizontal runs but a thick stroke).
        public let stroke: Double
        /// Twice the largest such distance: the widest part of the stroke.
        public let strokeMax: Double
        /// Share of the glyph's ink that sits at least 1.5 px from the
        /// background, i.e. inside a stroke 3 px wide or more. A bold glyph is
        /// thick over most of its body; a thin glyph has a few such pixels only
        /// where a diagonal is antialiased, which is what separates the two
        /// without depending on the glyph's shape.
        public let thickFraction: Double
        /// 75th percentile of the horizontal *and* vertical ink runs: a bold
        /// glyph is thick in both directions, and the percentile survives a
        /// curved italic stroke that has short horizontal runs.
        public let runP75: Double
        /// Horizontal drift of the ink's centre line per row (dx/dy). Math
        /// italics lean right (~+0.2); an upright letter, `\mathrm` or an
        /// operator name, stands straight (~0). That is the only signal that
        /// separates `d` from `d` in a picture.
        public let lean: Double
        /// Leftmost ink per row drifts the same way; a letter whose centre line
        /// is symmetric (o, v) still has a slanted stem on one side.
        public let edgeLean: Double
    }

    struct Ink {
        let width: Int, height: Int
        let dark: [Bool]

        func at(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y >= 0, x < width, y < height else { return false }
            return dark[y * width + x]
        }
    }

    static func ink(from image: CGImage, darkerThan threshold: UInt8 = 128) -> Ink? {
        // polarity: a dark-mode capture is inverted here, so "dark = ink" holds
        guard let buffer = ImageInk.inkOnLight(image) else { return nil }
        let dark = buffer.pixels.map { $0 < threshold }
        return Ink(width: buffer.width, height: buffer.height, dark: dark)
    }

    /// Two-pass chamfer distance from every ink pixel to the nearest background
    /// pixel: 2 for a pixel in the middle of a 4 px stroke, 1 for a pixel of a
    /// 2 px stroke. That factor of two is the whole bold signal.
    static func distances(labels: [Int], label: Int, ink: Ink,
                          minX: Int, maxX: Int, minY: Int, maxY: Int) -> [Double] {
        let w = maxX - minX + 3
        let h = maxY - minY + 3
        var d = [Double](repeating: 0, count: w * h)
        let far = 1e9
        func index(_ x: Int, _ y: Int) -> Int { (y - minY + 1) * w + (x - minX + 1) }
        for y in 0..<h {
            for x in 0..<w {
                let px = x + minX - 1
                let py = y + minY - 1
                let inside = px >= 0 && py >= 0 && px < ink.width && py < ink.height
                    && labels[py * ink.width + px] == label
                d[y * w + x] = inside ? far : 0
            }
        }
        let diagonal = 1.41421356
        for y in 0..<h {
            for x in 0..<w {
                let here = y * w + x
                guard d[here] > 0 else { continue }
                var best = d[here]
                if x > 0 { best = min(best, d[here - 1] + 1) }
                if y > 0 { best = min(best, d[here - w] + 1) }
                if x > 0 && y > 0 { best = min(best, d[here - w - 1] + diagonal) }
                if x + 1 < w && y > 0 { best = min(best, d[here - w + 1] + diagonal) }
                d[here] = best
            }
        }
        for y in stride(from: h - 1, through: 0, by: -1) {
            for x in stride(from: w - 1, through: 0, by: -1) {
                let here = y * w + x
                guard d[here] > 0 else { continue }
                var best = d[here]
                if x + 1 < w { best = min(best, d[here + 1] + 1) }
                if y + 1 < h { best = min(best, d[here + w] + 1) }
                if x + 1 < w && y + 1 < h { best = min(best, d[here + w + 1] + diagonal) }
                if x > 0 && y + 1 < h { best = min(best, d[here + w - 1] + diagonal) }
                d[here] = best
            }
        }
        return d
    }

    /// 8-connected components: one component per glyph (a letter with a hole is
    /// still one), which is what makes "one glyph, one LaTeX symbol" workable.
    static func glyphs(in image: CGImage, darkerThan threshold: UInt8 = 128) -> [Glyph] {
        guard let ink = ink(from: image, darkerThan: threshold) else { return [] }
        let source = ink
        var labels = [Int](repeating: -1, count: ink.width * ink.height)
        var found: [Glyph] = []
        var stack: [Int] = []

        for start in 0..<(ink.width * ink.height) {
            guard ink.dark[start], labels[start] < 0 else { continue }
            let label = found.count
            var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
            var count = 0
            labels[start] = label
            stack.append(start)
            while let index = stack.popLast() {
                let x = index % ink.width
                let y = index / ink.width
                count += 1
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, ny >= 0, nx < ink.width, ny < ink.height else { continue }
                        let neighbour = ny * ink.width + nx
                        if ink.dark[neighbour], labels[neighbour] < 0 {
                            labels[neighbour] = label
                            stack.append(neighbour)
                        }
                    }
                }
            }
            // the runs are measured inside the component's own box
            var runs: [Int] = []
            var widest = 0
            for y in minY...maxY {
                var run = 0
                for x in minX...maxX where labels[y * ink.width + x] == label {
                    run += 1
                    widest = max(widest, run)
                }
                var current = 0
                for x in minX...maxX {
                    if labels[y * ink.width + x] == label {
                        current += 1
                    } else if current > 0 {
                        runs.append(current)
                        current = 0
                    }
                }
                if current > 0 { runs.append(current) }
                run = 0
            }
            let sorted = runs.sorted()
            let median = sorted.isEmpty ? 0 : Double(sorted[sorted.count / 2])
            var verticalRuns: [Int] = []
            for x in minX...maxX {
                var current = 0
                for y in minY...maxY {
                    if labels[y * ink.width + x] == label {
                        current += 1
                    } else if current > 0 {
                        verticalRuns.append(current)
                        current = 0
                    }
                }
                if current > 0 { verticalRuns.append(current) }
            }
            let allRuns = (runs + verticalRuns).sorted()
            let p75 = allRuns.isEmpty ? 0 : Double(allRuns[min(allRuns.count - 1, (allRuns.count * 3) / 4)])
            let field = distances(labels: labels, label: label, ink: source,
                                  minX: minX, maxX: maxX, minY: minY, maxY: maxY)
            var sum = 0.0, peak = 0.0, pixels = 0, thick = 0
            let stride = maxX - minX + 3
            for y in minY...maxY {
                for x in minX...maxX where labels[y * ink.width + x] == label {
                    let value = field[(y - minY + 1) * stride + (x - minX + 1)]
                    if value > 1e8 { continue }
                    sum += value
                    peak = max(peak, value)
                    pixels += 1
                    if value >= 1.5 { thick += 1 }
                }
            }
            let stroke = pixels > 0 ? 2 * sum / Double(pixels) : 0
            let thickFraction = pixels > 0 ? Double(thick) / Double(pixels) : 0
            // 기울기: 행마다 잉크의 중심과 왼쪽 끝을 재서 직선을 맞춘다.
            var rows: [(y: Double, centre: Double, left: Double)] = []
            for y in minY...maxY {
                var total = 0.0, leftmost = Double(maxX + 1)
                var n = 0
                for x in minX...maxX where labels[y * ink.width + x] == label {
                    total += Double(x)
                    leftmost = min(leftmost, Double(x))
                    n += 1
                }
                if n > 0 { rows.append((Double(y), total / Double(n), leftmost)) }
            }
            var centreSlope = 0.0, edgeSlope = 0.0
            if rows.count >= 4 {
                let n = Double(rows.count)
                let meanY = rows.reduce(0.0) { $0 + $1.y } / n
                let meanC = rows.reduce(0.0) { $0 + $1.centre } / n
                let meanL = rows.reduce(0.0) { $0 + $1.left } / n
                var numC = 0.0, numL = 0.0, den = 0.0
                for row in rows {
                    let dy = row.y - meanY
                    numC += dy * (row.centre - meanC)
                    numL += dy * (row.left - meanL)
                    den += dy * dy
                }
                if den > 0 {
                    centreSlope = numC / den
                    edgeSlope = numL / den
                }
            }
            found.append(Glyph(minX: minX, maxX: maxX, minY: minY, maxY: maxY,
                               ink: count, maxRun: widest, medianRun: median,
                               stroke: stroke, strokeMax: 2 * peak,
                               thickFraction: thickFraction, runP75: p75,
                               lean: centreSlope, edgeLean: edgeSlope))
        }
        // left to right is the order the LaTeX is written in
        return found.sorted { $0.minX < $1.minX }
    }

    /// Glyphs in the main size band: the formula's own letters and symbols,
    /// without the scripts above and below and without the big operators.
    public static func mainBand(_ glyphs: [Glyph]) -> [Glyph] {
        let real = glyphs.filter { $0.height >= 6 }
        guard !real.isEmpty else { return [] }
        // The 75th percentile of the glyph heights is the line's main size: a
        // formula has a few big operators (taller) and many scripts (shorter),
        // and the median flips between cap height and x-height depending on how
        // many letters the line happens to have.
        let heights = real.map { $0.height }.sorted()
        let main = Double(heights[min(heights.count - 1, (heights.count * 3) / 4)])
        return glyphs.filter { g in
            let h = Double(g.height)
            return h >= main * 0.6 && h <= main * 1.45
        }.sorted { $0.minX < $1.minX }
    }

    /// Main-band glyphs that can stand for one LaTeX symbol: letters and
    /// commands, not the thin crosses and bars (`+`, `=`, brackets) whose ink
    /// fills almost none of their box.
    public static func letterBand(_ glyphs: [Glyph]) -> [Glyph] {
        mainBand(glyphs).filter { $0.density >= 0.18 }
    }

    /// Which main-band glyphs are bold, from two independent anchors.
    ///
    /// **Large letters.** `thickFraction` (share of ink sitting 3 px or more
    /// deep) finds an anchor: measured 0.00-0.04 on regular letters against
    /// 0.17-0.26 on bold capitals.
    ///
    /// **x-height letters.** A bold twelve-pixel `x` has only a few pixels that
    /// deep, so it never anchors on that measure; its stroke is however 4 px
    /// against a 12 px height, i.e. a third of the letter, where a regular
    /// letter sits at 0.15-0.21. That ratio, plus a real 3 px stroke and some
    /// thick coverage, is the second anchor — without the coverage requirement
    /// an antialiased spike on an ordinary letter can pass (measured on
    /// `x \text{ where } x > 0`).
    ///
    /// Either anchor then pulls in the rest of the bold run by stroke width
    /// (within 80% of the anchor's stroke), because bold arrives in runs rather
    /// than single letters. No anchor means no change, and that is what keeps
    /// `\mathbf` off ordinary formulas (0 of 50 corpus pictures).
    public static func boldFlags(_ glyphs: [Glyph]) -> [(glyph: Glyph, bold: Bool)] {
        let band = mainBand(glyphs)
        guard band.count >= 2 else { return band.map { ($0, false) } }
        var flagged = Set<Int>()

        // 절대 픽셀 기준은 렌더 크기에 따라 뒤집힌다: 18 pt 평범한 수식은 획이
        // 3~5 px 라 "3 px 넘으면 굵다"가 참이 되고, 10 pt 굵은 글씨는 4 px 라
        // 거짓이 된다. 그래서 두 조건을 **글자 높이에 견줘** 본다:
        //  · 획의 두꺼운 심지가 몸통에 넓게 깔려 있고(두꺼운 비율 ≥ 0.10)
        //  · 가장 두꺼운 획이 글자 높이의 16 % 를 넘는다
        // (18 pt 평범: 0.29 / 0.15 → 아님, 18 pt 굵음: 0.42 / 0.23 → 굵음,
        //  10 pt 굵음: 0.26 / 0.25 → 굵음, 10 pt 평범: 0.00 → 아님)
        let heights = band.map { $0.height }.sorted()
        let medianHeight = Double(heights[heights.count / 2])
        let thickP75 = band.map { $0.thickFraction }.sorted()[min(band.count - 1, (band.count * 3) / 4)]
        let widest = band.map { $0.strokeMax }.max() ?? 0
        let widestShare = medianHeight > 0 ? widest / medianHeight : 0
        if thickP75 >= 0.10, widestShare >= 0.20,
           let anchor = band.max(by: { $0.thickFraction < $1.thickFraction }) {
            let level = anchor.strokeMax * 0.8
            for glyph in band where glyph.strokeMax >= level { flagged.insert(glyph.minX) }
        }

        // 작은 렌더는 획이 2 px 라 두꺼운 심지가 생기지 않는다. 그때는 획/높이
        // 비율이 크고 획 자체도 3 px 이상인 경우를 두 번째 닻으로 본다.
        let ratio: (Glyph) -> Double = { Double($0.strokeMax) / Double(max($0.height, 1)) }
        if let small = band.max(by: { ratio($0) < ratio($1) }),
           ratio(small) >= 0.28, small.strokeMax >= 3.5, small.thickFraction >= 0.03 {
            let level = small.strokeMax * 0.8
            for glyph in band where glyph.strokeMax >= level { flagged.insert(glyph.minX) }
        }

        return band.map { ($0, flagged.contains($0.minX)) }
    }

    /// A short report used by `--ink-stats`: what the segmentation sees and how
    /// separable bold is, before any of it is wired into the pipeline.
    public static func report(_ image: CGImage) -> String {
        let all = glyphs(in: image)
        guard !all.isEmpty else { return "glyphs: none" }
        let heights = all.map { $0.height }.sorted()
        let medianHeight = heights[heights.count / 2]
        var lines = ["glyphs: \(all.count) medianHeight=\(medianHeight)"]
        let band = all.filter { $0.height >= Int(Double(medianHeight) * 0.75) && $0.height <= Int(Double(medianHeight) * 1.25) }
        let medianDensity = band.map { $0.density }.sorted()[max(0, band.count / 2)]
        lines.append("band: \(band.count) medianDensity=\(String(format: "%.3f", medianDensity))")
        for glyph in all {
            let ratio = medianDensity > 0 ? glyph.density / medianDensity : 0
            _ = ratio
            lines.append("  metric h=\(glyph.height) w=\(glyph.width) "
                         + "swMax=\(String(format: "%.1f", glyph.strokeMax)) "
                         + "sw=\(String(format: "%.1f", glyph.strokeMax / Double(max(1, glyph.height))))xH "
                         + "thick=\(String(format: "%.2f", glyph.thickFraction)) "
                         + "p75h=\(String(format: "%.2f", glyph.runP75 / Double(max(1, glyph.height))))xH "
                         + "dens=\(String(format: "%.2f", glyph.density))")
            lines.append("  y=\(glyph.minY)-\(glyph.maxY) x=\(glyph.minX)-\(glyph.maxX) h=\(glyph.height) w=\(glyph.width) "
                         + "density=\(String(format: "%.3f", glyph.density)) "
                         + "ratio=\(String(format: "%.2f", ratio)) "
                         + "run=\(String(format: "%.1f", glyph.medianRun)) "
                         + "stroke=\(String(format: "%.2f", glyph.stroke)) "
                         + "swMax=\(String(format: "%.1f", glyph.strokeMax)) "
                         + "p75=\(String(format: "%.1f", glyph.runP75)) "
                         + "thick=\(String(format: "%.2f", glyph.thickFraction)) "
                         + "r=\(String(format: "%.2f", Double(glyph.runP75) / Double(max(1, medianHeight)))) "
                         + "lean=\(String(format: "%+.3f", glyph.lean)) "
                         + "edge=\(String(format: "%+.3f", glyph.edgeLean))")
        }
        let flags = boldFlags(all)
        let flagged = flags.filter { $0.bold }.map { "x=\($0.glyph.minX)" }
        lines.append("bold candidates: \(flagged.isEmpty ? "none" : flagged.joined(separator: ", "))")
        return lines.joined(separator: "\n")
    }
}
