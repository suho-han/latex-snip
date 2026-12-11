import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import ScreenCaptureKit
import AppKit

public enum CaptureError: LocalizedError {
    case permissionDenied
    case displayNotFound(CGDirectDisplayID)
    case underlying(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "화면 기록 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록에서 LaTeXSnip을 켜고 앱을 다시 실행하세요."
        case .displayNotFound(let id):
            return "디스플레이 \(id)를 찾을 수 없습니다."
        case .underlying(let message):
            return message
        }
    }
}

public enum ScreenCapture {

    public static var isTrusted: Bool { CGPreflightScreenCaptureAccess() }

    @discardableResult
    public static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    /// Native-resolution screenshot of one display, through ScreenCaptureKit.
    public static func captureDisplay(id: CGDirectDisplayID) async throws -> CGImage {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            let detail = "\(error)"
            if detail.lowercased().contains("permission") || detail.contains("-3801") {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.underlying("SCShareableContent 실패: \(detail)")
        }

        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw CaptureError.displayNotFound(id)
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        let pixelWidth = CGDisplayPixelsWide(id)
        let pixelHeight = CGDisplayPixelsHigh(id)
        config.width = pixelWidth > 0 ? pixelWidth : display.width
        config.height = pixelHeight > 0 ? pixelHeight : display.height
        config.showsCursor = false
        config.captureResolution = .best

        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw CaptureError.underlying("스크린샷 캡처 실패: \(error)")
        }
    }

    /// Every online display, keyed by CGDirectDisplayID.
    public static func captureAllDisplays() async -> [CGDirectDisplayID: CGImage] {
        var result: [CGDirectDisplayID: CGImage] = [:]
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let id = CGDirectDisplayID(number.uint32Value)
            if let image = try? await captureDisplay(id: id) {
                result[id] = image
            }
        }
        return result
    }
}

public enum ImageTools {

    public static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CaptureError.underlying("PNG 인코더를 만들 수 없습니다.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CaptureError.underlying("PNG 인코딩에 실패했습니다.")
        }
        return data as Data
    }

    /// Reverses the picture so a second read sees the same ink with a different
    /// drawing bias. Returns nil when the bitmap cannot be described.
    public static func inverted(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for index in 0..<(width * height) {
            pixels[index] = 255 - pixels[index]
        }
        guard let outContext = CGContext(data: &pixels, width: width, height: height,
                                         bitsPerComponent: 8, bytesPerRow: width,
                                         space: CGColorSpaceCreateDeviceGray(),
                                         bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        return outContext.makeImage()
    }

    /// Splits a single-line crop at vertical strips that contain no ink at all.
    /// A fraction bar or a matrix rule would block such a strip, so the cuts
    /// only ever fall between separate sub-expressions.
    public static func verticalSegments(_ image: CGImage, minGap: Int = 8) -> [CGRect] {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return [] }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var inkInColumn = [Bool](repeating: false, count: width)
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] < 140 {
                inkInColumn[x] = true
            }
        }
        var segments: [CGRect] = []
        var start = 0
        var x = 0
        var gap = 0
        while x < width {
            if inkInColumn[x] {
                if gap >= minGap, start < x - gap {
                    segments.append(CGRect(x: start, y: 0, width: (x - gap) - start, height: height))
                    start = x
                }
                gap = 0
            } else {
                gap += 1
            }
            x += 1
        }
        if start < width {
            segments.append(CGRect(x: start, y: 0, width: width - start, height: height))
        }
        return segments.filter { $0.width >= 4 }
    }

    /// How far the ink under the scripts steps down from the first script to the
    /// last, in pixels, together with the height of the base glyph.
    ///
    /// `p_{i_{j_{k}}}` puts i, then j below it, then k below that, so the bottom
    /// of the ink keeps descending (measured 22 -> 27 -> 32). A flat `p_{i j k}`
    /// shares one baseline and its bottom comes back up after the descender of a
    /// `j` (22 -> 27 -> 26). Reading the *last* bottom against the *first* one is
    /// what separates the two without having to cut the ink into letters, which
    /// the multi-stroke pieces of an italic `W` or `p` defeat.
    public static func tailDescent(_ image: CGImage) -> (baseHeight: Int, descent: Int)? {
        let width = image.width
        let height = image.height
        guard width > 8, height > 8 else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func dark(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && x < width && y >= 0 && y < height && pixels[y * width + x] < 140
        }
        var columnTop = [Int](repeating: height, count: width)
        var columnBottom = [Int](repeating: -1, count: width)
        var columnHeight = [Int](repeating: 0, count: width)
        for x in 0..<width {
            for y in 0..<height where dark(x, y) {
                columnHeight[x] += 1
                columnTop[x] = min(columnTop[x], y)
                columnBottom[x] = max(columnBottom[x], y)
            }
        }
        guard let tallest = columnHeight.max(), tallest > 0 else { return nil }
        // the base glyph: the first run of columns as tall as its own height
        guard let baseStart = (0..<width).first(where: { columnHeight[$0] >= tallest * 3 / 4 }) else { return nil }
        var baseEnd = baseStart
        while baseEnd + 1 < width, columnHeight[baseEnd + 1] >= tallest * 3 / 4 { baseEnd += 1 }
        let baseHeight = columnTop[baseStart...baseEnd].map { _ in 0 }.count > 0
            ? (0..<height).filter { y in (baseStart...baseEnd).contains { x in dark(x, y) } }.count
            : 0
        guard baseHeight > 0 else { return nil }
        // per column bottom under the scripts, ignoring columns with no ink
        let tail = (baseEnd + 1..<width).filter { columnBottom[$0] >= 0 }
        guard tail.count >= 4 else { return nil }
        let first = tail.prefix(2).map { columnBottom[$0] }.max() ?? 0
        let last = tail.suffix(2).map { columnBottom[$0] }.max() ?? 0
        return (baseHeight, last - first)
    }

    /// The first and last column that carry ink: a radical bar that spans them
    /// covers the whole formula, so the root is the formula.
    /// One block per glyph, in reading order: columns of ink split where at least
    /// `gap + 1` empty columns separate them. Each run carries the ink bounds of
    /// its own columns, which is the box a glyph classifier needs.
    public static func columnRuns(_ image: CGImage, gap: Int = 1, threshold: UInt8 = 140)
        -> [(x0: Int, x1: Int, y0: Int, y1: Int)] {
        guard let pixels = RadicalDetector.grayscale(of: image) else { return [] }
        let width = image.width
        let height = image.height
        guard width > 2, height > 2 else { return [] }
        var inked = [Bool](repeating: false, count: width)
        for x in 0..<width {
            for y in 0..<height where pixels[y * width + x] < threshold {
                inked[x] = true
                break
            }
        }
        var runs: [(x0: Int, x1: Int, y0: Int, y1: Int)] = []
        var index = 0
        while index < width {
            guard inked[index] else {
                index += 1
                continue
            }
            var last = index
            var empty = 0
            var probe = index + 1
            while probe < width {
                if inked[probe] {
                    last = probe
                    empty = 0
                } else {
                    empty += 1
                    if empty > gap { break }
                }
                probe += 1
            }
            var top = height
            var bottom = -1
            for x in index...last {
                for y in 0..<height where pixels[y * width + x] < threshold {
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
            if bottom >= top {
                runs.append((index, last, top, bottom))
            }
            index = last + 1
        }
        return runs
    }

    /// The glyph in `box` as a `grid`×`grid` ink-coverage grid, quantized to
    /// 0·1·2 (2 bits). The glyph keeps its aspect ratio inside a centred square,
    /// and every cell is the average ink of the pixels it covers, so a blurry or
    /// rescaled capture lands in the same place as a crisp render.
    public static func glyphCells(_ image: CGImage, box: (x0: Int, x1: Int, y0: Int, y1: Int),
                                  grid: Int = GlyphStyle.grid) -> [UInt8]? {
        guard let pixels = RadicalDetector.grayscale(of: image) else { return nil }
        let width = image.width
        let row0 = max(0, box.y0)
        let row1 = min(image.height - 1, box.y1)
        let col0 = max(0, box.x0)
        let col1 = min(width - 1, box.x1)
        guard row1 > row0, col1 > col0 else { return nil }
        let glyphWidth = col1 - col0 + 1
        let glyphHeight = row1 - row0 + 1
        let side = max(glyphWidth, glyphHeight)
        let offsetX = (side - glyphWidth) / 2
        let offsetY = (side - glyphHeight) / 2
        var cells = [UInt8](repeating: 0, count: grid * grid)
        for cellY in 0..<grid {
            let y0 = cellY * side / grid
            let y1 = max(y0 + 1, (cellY + 1) * side / grid)
            for cellX in 0..<grid {
                let x0 = cellX * side / grid
                let x1 = max(x0 + 1, (cellX + 1) * side / grid)
                var sum = 0
                var count = 0
                for squareY in y0..<y1 {
                    let row = squareY - offsetY + row0
                    guard row >= row0, row <= row1 else { continue }
                    for squareX in x0..<x1 {
                        let column = squareX - offsetX + col0
                        guard column >= col0, column <= col1 else { continue }
                        sum += 255 - Int(pixels[row * width + column])
                        count += 1
                    }
                }
                guard count > 0 else { continue }
                let coverage = Double(sum) / Double(count * 255)
                cells[cellY * grid + cellX] = UInt8((coverage * 2).rounded())
            }
        }
        return cells
    }

    /// Contiguous blocks of inked columns below `belowRow` (gaps up to 2 px are
    /// bridged). The radical's own tail is one block to the left of the bar; a
    /// term standing beside the root is another one.
    public static func inkRuns(_ image: CGImage, belowRow: Int) -> [(first: Int, last: Int)] {
        let width = image.width
        let height = image.height
        guard width > 2, height > 2 else { return [] }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let top = max(0, min(height - 1, belowRow + 1))
        var inked = [Bool](repeating: false, count: width)
        for x in 0..<width {
            for y in top..<height where pixels[y * width + x] < 140 {
                inked[x] = true
                break
            }
        }
        var runs: [(first: Int, last: Int)] = []
        var index = 0
        while index < width {
            guard inked[index] else {
                index += 1
                continue
            }
            var last = index
            var gap = 0
            var probe = index + 1
            while probe < width {
                if inked[probe] {
                    last = probe
                    gap = 0
                } else {
                    gap += 1
                    if gap > 2 { break }
                }
                probe += 1
            }
            runs.append((index, last))
            index = last + 1
        }
        return runs
    }

    /// The right-most block of ink that sits above the main text band: that is
    /// where a superscript (and anything nested inside it) lives.
    public static func superscriptRegion(_ image: CGImage) -> CGRect? {
        let width = image.width
        let height = image.height
        guard width > 4, height > 4 else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func dark(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && x < width && y >= 0 && y < height && pixels[y * width + x] < 140
        }
        var rowInk = [Int](repeating: 0, count: height)
        for y in 0..<height {
            for x in 0..<width where dark(x, y) { rowInk[y] += 1 }
        }
        guard let peak = rowInk.max(), peak > 0 else { return nil }
        // the main band is where most of the glyph pixels are
        guard let bandTop = (0..<height).first(where: { rowInk[$0] >= peak / 2 }) else { return nil }
        guard bandTop > 2 else { return nil }
        // A nested script leaves a gap between its base and its own script
        // (`k` at 34..36, `l` at 45..47), so the block is grown leftwards across
        // small gaps instead of stopping at the first one.
        let allowedGap = max(10, bandTop / 2)
        var lastColumn = -1
        var firstColumn = -1
        var gap = 0
        for x in stride(from: width - 1, through: 0, by: -1) {
            let hasInk = (0..<bandTop).contains { y in dark(x, y) }
            if hasInk {
                if lastColumn < 0 { lastColumn = x }
                firstColumn = x
                gap = 0
            } else if lastColumn >= 0 {
                gap += 1
                if gap > allowedGap { break }
            }
        }
        guard lastColumn > 0, firstColumn > 0, lastColumn - firstColumn >= 3 else { return nil }
        // the crop needs room around the glyphs: a tight box around the ink
        // makes the model read `k` and `l` as two loose letters instead of a
        // nested script (measured: `k^{l}` with room, `k, l` without)
        let room = max(6, bandTop / 3)
        let inkTop = (0..<bandTop).first { y in (firstColumn...lastColumn).contains { dark($0, y) } } ?? 0
        let top = max(0, inkTop - room)
        let bottom = min(height, bandTop + room)
        let x0 = max(0, firstColumn - room)
        let x1 = min(width, lastColumn + 1 + room)
        return CGRect(x: x0, y: top, width: x1 - x0, height: bottom - max(0, top))
    }

    /// Enlarges the crop so tiny sub-subscripts occupy more pixels. Bicubic
    /// resampling of a crisp TeX render stays readable; nearest-neighbour turns
    /// the strokes into blocks the model misreads.
    public static func upscaled(_ image: CGImage, factor: Int) -> CGImage? {
        guard factor > 1 else { return image }
        let width = image.width * factor
        let height = image.height * factor
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    public static func writePNG(_ image: CGImage, to url: URL) throws {
        let data = try png(image)
        try data.write(to: url)
    }

    public static func loadImage(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CaptureError.underlying("이미지를 열 수 없습니다: \(url.path)")
        }
        return image
    }

    public static func crop(_ image: CGImage, to rect: CGRect) throws -> CGImage {
        let integral = CGRect(x: rect.origin.x.rounded(), y: rect.origin.y.rounded(),
                              width: rect.size.width.rounded(), height: rect.size.height.rounded())
        guard let cropped = image.cropping(to: integral) else {
            throw CaptureError.underlying("크롭 실패: \(integral) (이미지 \(image.width)x\(image.height))")
        }
        return cropped
    }
}
