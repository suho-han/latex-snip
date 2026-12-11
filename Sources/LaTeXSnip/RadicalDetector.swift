import Foundation
import CoreGraphics

/// A horizontal rule in a formula crop that looks like the bar of a square
/// root: thin, long, nothing above it, and a radicand below.
public struct RadicalBar: Equatable {
    public let x0: Int
    public let x1: Int
    public let y0: Int
    public let y1: Int

    public var length: Int { x1 - x0 + 1 }
    public var thickness: Int { y1 - y0 + 1 }
}

/// Finds radical bars so the caller can read the radicand on its own: the
/// on-device model cannot judge where the bar stops, but it reads the region
/// under the bar correctly when the rest of the line is removed.
public enum RadicalDetector {

    struct Run: Equatable {
        let x0: Int
        let x1: Int
        var length: Int { x1 - x0 + 1 }
    }

    static let darkThreshold: UInt8 = 140
    /// A root over a single letter (`\sqrt{a}`) draws a bar only ~10 px long at
    /// 200 dpi, and the 18 px floor made every such root invisible — the fix
    /// simply never ran (measured: `\sqrt{a} + \sqrt{b}` found no bar at all).
    /// The guards below are what reject a minus sign and an equals sign, not the
    /// length: neither has the hook that the radical's diagonal leaves below the
    /// left end of the bar.
    static let minimumLength = 9

    /// `\sqrt{1+\sqrt{x}}` draws two bars, but the reading has one outer root
    /// (`sqrtSpans` does not descend into a root either). Dropping the bars that
    /// sit inside another one keeps the pairing one-to-one and stops a correct
    /// formula from getting a "several roots" note.
    public static func outerBars(_ bars: [RadicalBar]) -> [RadicalBar] {
        bars.filter { bar in
            !bars.contains { other in
                other != bar && other.x0 < bar.x0 && bar.x1 <= other.x1 + 2
            }
        }
    }

    /// A horizontal rule inside the bar's span, a fraction rule under a root.
    /// Narrower than the bar and indented past its left end, which is what a
    /// fraction inside a radical looks like; an operator like `\sum` has no rule.
    static func hasInnerRule(rows: [[Run]], x0: Int, x1: Int, from: Int, height: Int) -> Bool {
        guard from <= height - 1 else { return false }
        let barLength = x1 - x0 + 1
        for y in from..<height {
            for run in rows[y] {
                let length = run.x1 - run.x0 + 1
                if run.x0 >= x0 + 2, run.x1 <= x1, length >= max(6, barLength / 2) {
                    return true
                }
            }
        }
        return false
    }

    /// A longer horizontal rule that reaches outside the bar: the fraction line of
    /// a bigger fraction the root sits inside. `\frac{\sqrt{a}}{b}` has one, a
    /// root drawn over a whole formula (`\sqrt{\frac{a+b}{c}}`) does not.
    public static func hasWiderRuleBelow(_ image: CGImage, bar: RadicalBar) -> Bool {
        guard let pixels = grayscale(of: image) else { return false }
        let width = image.width
        let height = image.height
        let barLength = bar.x1 - bar.x0 + 1
        for y in (bar.y1 + 3)..<height {
            var x = 0
            while x < width {
                guard pixels[y * width + x] < darkThreshold else {
                    x += 1
                    continue
                }
                let start = x
                while x < width, pixels[y * width + x] < darkThreshold { x += 1 }
                let length = x - start
                if length > barLength, start < bar.x0 - 1 || x - 1 > bar.x1 + 1 {
                    return true
                }
            }
        }
        return false
    }

    public static func bars(in image: CGImage) -> [RadicalBar] {
        guard let pixels = grayscale(of: image) else { return [] }
        let width = image.width
        let height = image.height

        func isDark(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, x < width, y >= 0, y < height else { return false }
            return pixels[y * width + x] < darkThreshold
        }
        func darkCount(row: Int, fromX: Int, toX: Int) -> Int {
            guard row >= 0, row < height else { return 0 }
            let lower = max(0, fromX)
            let upper = min(width - 1, toX)
            guard lower <= upper else { return 0 }
            var count = 0
            for x in lower...upper where isDark(x, row) { count += 1 }
            return count
        }

        var rows: [[Run]] = []
        rows.reserveCapacity(height)
        for y in 0..<height {
            var row: [Run] = []
            var x = 0
            while x < width {
                if isDark(x, y) {
                    let start = x
                    while x < width, isDark(x, y) { x += 1 }
                    row.append(Run(x0: start, x1: x - 1))
                } else {
                    x += 1
                }
            }
            rows.append(row)
        }

        var found: [RadicalBar] = []
        var consumed = Set<Int>()

        for y in 0..<height {
            for run in rows[y] {
                let key = y * 4096 + run.x0
                if consumed.contains(key) { continue }
                guard run.length >= minimumLength else { continue }

                var yEnd = y
                var probe = y + 1
                while probe < height,
                      rows[probe].contains(where: { abs($0.x0 - run.x0) <= 2 && abs($0.x1 - run.x1) <= 2 }) {
                    yEnd = probe
                    probe += 1
                }
                guard yEnd - y + 1 <= 4 else { continue }

                // nothing above (the radical's own hook sits at the left end)
                var aboveRows = 0
                if y >= 4 {
                    let firstColumn = min(run.x1, run.x0 + 12)
                    if firstColumn <= run.x1 {
                        for row in max(0, y - 26)...(y - 3)
                        where darkCount(row: row, fromX: firstColumn, toX: run.x1) > 0 {
                            aboveRows += 1
                        }
                    }
                }
                guard aboveRows <= 1 else { continue }

                // no twin stroke just below, aligned with this one: that is "="
                // and friends. A fraction bar *inside* the root is narrower and
                // indented past the radical's tail, so it must not count —
                // otherwise `\sqrt{\frac{a}{b}}` looked like an equals sign.
                var parallel = false
                if yEnd + 1 <= height - 1 {
                    for row in (yEnd + 1)...min(height - 1, yEnd + 4) {
                        if rows[row].contains(where: { abs($0.x0 - run.x0) <= 3 && $0.length >= run.length / 2 }) {
                            parallel = true
                            break
                        }
                    }
                }
                guard !parallel else { continue }

                // the radical's diagonal continues down-left of the bar — left of
                // the bar's own start, which is what tells it from the shaft of a
                // `\vec` arrow (its head sits inside the bar's x range)
                var hook = 0
                if y + 1 <= height - 1 {
                    for row in (y + 1)...min(height - 1, y + 20) {
                        hook += darkCount(row: row, fromX: run.x0 - 9, toX: run.x0 - 2)
                    }
                }
                guard hook >= 3 else { continue }
                // …and it has to *join* the bar: ink immediately below-left of
                // the start, not a letter that happens to sit below the line
                var joins = 0
                if y + 1 <= height - 1 {
                    for row in (y + 1)...min(height - 1, y + 4) {
                        joins += darkCount(row: row, fromX: run.x0 - 3, toX: run.x0 - 1)
                    }
                }
                guard joins >= 2 else { continue }

                // a solid shape right under the bar is a big operator, not a
                // radicand — unless the radicand is a fraction: then its own rule
                // sits a few rows below, narrower and inside the bar's span, and
                // the numerator is what touches the bar (`\sqrt{\frac{a}{b}}`
                // measured 4 dark pixels against a limit of 2).
                var nearCover = 0
                if yEnd + 1 <= height - 1 {
                    for row in (yEnd + 1)...min(height - 1, yEnd + 3) {
                        nearCover = max(nearCover, darkCount(row: row, fromX: run.x0, toX: run.x1))
                    }
                }
                let innerRule = nearCover > max(2, run.length / 8) && hasInnerRule(rows: rows, x0: run.x0, x1: run.x1,
                                                                                 from: yEnd + 6, height: height)
                guard nearCover <= max(2, run.length / 8) || innerRule else { continue }

                // the radicand itself
                var contentBelow = false
                if yEnd + 3 <= height - 1 {
                    for row in (yEnd + 3)...min(height - 1, yEnd + 40)
                    where darkCount(row: row, fromX: run.x0, toX: run.x1) > 2 {
                        contentBelow = true
                        break
                    }
                }
                guard contentBelow else { continue }

                found.append(RadicalBar(x0: run.x0, x1: run.x1, y0: y, y1: yEnd))
                for row in y...yEnd {
                    for candidate in rows[row]
                    where abs(candidate.x0 - run.x0) <= 2 && abs(candidate.x1 - run.x1) <= 2 {
                        consumed.insert(row * 4096 + candidate.x0)
                    }
                }
            }
        }

        var merged: [RadicalBar] = []
        for bar in found.sorted(by: { $0.x0 < $1.x0 }) {
            if let last = merged.last, abs(last.y0 - bar.y0) <= 2, bar.x0 <= last.x1 + 3 {
                merged[merged.count - 1] = RadicalBar(x0: last.x0, x1: max(last.x1, bar.x1),
                                                      y0: min(last.y0, bar.y0), y1: max(last.y1, bar.y1))
            } else {
                merged.append(bar)
            }
        }
        return merged
    }

    /// The part of the formula that the bar covers: as wide as the bar, from
    /// just below it down to the last inked row inside that band.
    public static func radicandRect(for bar: RadicalBar, in image: CGImage) -> CGRect? {
        guard let pixels = grayscale(of: image) else { return nil }
        let width = image.width
        let height = image.height
        let left = max(0, bar.x0 - 2)
        let right = min(width - 1, bar.x1 + 2)
        guard left < right else { return nil }

        var lastInk = min(height - 1, bar.y1 + 6)
        var row = min(height - 1, bar.y1 + 2)
        while row < height {
            var ink = 0
            for x in left...right where pixels[row * width + x] < darkThreshold {
                ink += 1
            }
            if ink > 0 { lastInk = row }
            row += 1
        }
        let top = min(height - 1, bar.y1 + 2)
        let bottom = min(height - 1, lastInk + 4)
        guard bottom > top else { return nil }
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

    static func grayscale(of image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress,
                                          width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
                return false
            }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? pixels : nil
    }
}
