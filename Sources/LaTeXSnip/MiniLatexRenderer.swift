import Foundation
import CoreGraphics
import CoreText
import AppKit

/// Lays out and rasterises the small LaTeX subset parsed by MiniLatex.
/// This is a preview renderer, not TeX: unknown commands are marked instead of
/// typeset, and fine spacing/kern details are approximations.
public enum MiniLatexRenderer {

    public struct Output {
        public let image: CGImage?
        public let unknownCommands: [String]
    }

    /// - Parameter background: 배경색. nil이면 투명 배경(알파 채널만 있는 글리프)으로 렌더한다.
    public static func render(_ latex: String,
                              baseSize: CGFloat = 26,
                              maxWidth: CGFloat = 1200,
                              scale: CGFloat = 2,
                              background: CGColor? = CGColor(red: 1, green: 1, blue: 1, alpha: 1)) -> Output {
        let parsed = MiniLatex.parse(latex)
        var laid = layout(parsed.root, size: baseSize, style: .plain)
        if laid.size.width > maxWidth {
            let factor = maxWidth / laid.size.width
            laid = layout(parsed.root, size: baseSize * factor, style: .plain)
        }

        let padding: CGFloat = baseSize * 0.45
        let width = max(1, ceil(laid.size.width + padding * 2))
        let height = max(1, ceil(laid.size.height + padding * 2))

        let pixelWidth = Int(width * scale)
        let pixelHeight = Int(height * scale)
        guard pixelWidth > 0, pixelHeight > 0,
              let context = CGContext(data: nil,
                                      width: pixelWidth,
                                      height: pixelHeight,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return Output(image: nil, unknownCommands: parsed.unknownCommands)
        }

        if let background {
            context.setFillColor(background)
            context.fill(CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))
        }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(CGColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))
        laid.draw(context, CGPoint(x: padding, y: height - padding - laid.size.height))

        return Output(image: context.makeImage(), unknownCommands: parsed.unknownCommands)
    }

    // MARK: - Layout primitives

    static let ink = CGColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1)

    struct TextStyle: Equatable {
        var bold = false
        /// Math variables are italic, `\mathrm`/`\operatorname`/`\text` are not.
        /// Until now every letter came out upright, so a preview could not show
        /// the difference a read makes between `dy` and `\mathrm{d}y`.
        var italic = true
        var script = false
        /// \mathbb — mapped to the double-struck Unicode block at draw time.
        var blackboard = false
        static let plain = TextStyle()
    }

    struct Laid {
        var width: CGFloat
        var ascent: CGFloat
        var descent: CGFloat
        var draw: (CGContext, CGPoint) -> Void

        var size: CGSize { CGSize(width: width, height: ascent + descent) }
    }

    static let mathFontName: String = {
        let url = URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/STIXTwoMath.otf")
        if FileManager.default.fileExists(atPath: url.path) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            return "STIXTwoMath-Regular"
        }
        return "TimesNewRomanPSMT"
    }()

    /// The same family's italic face. STIX Two Math carries no italic letters
    /// (its Mathematical Alphanumeric block is not populated), so italic text
    /// comes from STIX Two Text Italic — one family, so the letters still match.
    static let italicFontName: String = {
        let url = URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/STIXTwoText-Italic.ttf")
        if FileManager.default.fileExists(atPath: url.path) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            let probe = CTFontCreateWithName("STIXTwoText-Italic" as CFString, 12, nil)
            if (CTFontCopyPostScriptName(probe) as String) == "STIXTwoText-Italic" {
                return "STIXTwoText-Italic"
            }
        }
        return "TimesNewRomanPS-ItalicMT"
    }()

    static func font(size: CGFloat, italic: Bool = false) -> CTFont {
        CTFontCreateWithName((italic ? italicFontName : mathFontName) as CFString, size, nil)
    }

    static func attributed(_ text: String, size: CGFloat, color: CGColor, style: TextStyle = .plain) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: font(size: size, italic: style.italic),
            kCTForegroundColorAttributeName as NSAttributedString.Key: color,
        ]
        if style.bold {
            // STIX ships a single weight, so emulate \mathbf with fill+stroke.
            attributes[kCTStrokeWidthAttributeName as NSAttributedString.Key] = -2.2
            attributes[kCTStrokeColorAttributeName as NSAttributedString.Key] = color
        }
        return NSAttributedString(string: text, attributes: attributes)
    }

    static func glyphBox(_ text: String,
                         size: CGFloat,
                         color: CGColor = MiniLatexRenderer.ink,
                         style: TextStyle = .plain) -> Laid {
        var text = text
        if style.script { text = MiniLatex.scriptVariant(text) }
        if style.blackboard { text = MiniLatex.blackboardVariant(text) }
        guard !text.isEmpty else {
            return Laid(width: 0, ascent: 0, descent: 0, draw: { _, _ in })
        }
        let line = CTLineCreateWithAttributedString(attributed(text, size: size, color: color, style: style))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        return Laid(width: max(width, 0), ascent: ascent, descent: descent) { context, origin in
            context.saveGState()
            context.textPosition = CGPoint(x: origin.x, y: origin.y + descent)
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }

    static func layout(_ node: LatexNode, size: CGFloat, style: TextStyle = .plain) -> Laid {
        switch node {
        case .glyphs(let text):
            let trimmed = text.replacingOccurrences(of: "\u{2003}", with: " ")
            return glyphBox(trimmed, size: size, style: style)

        case .space(let amount):
            return Laid(width: amount, ascent: 0, descent: 0, draw: { _, _ in })

        case .row(let nodes):
            let boxes = nodes.map { layout($0, size: size, style: style) }
            return rowLayout(boxes, spacing: size * 0.02)

        case .frac(let numerator, let denominator):
            let num = layout(numerator, size: size * 0.92, style: style)
            let den = layout(denominator, size: size * 0.92, style: style)
            let barThickness = max(1, size * 0.055)
            let gap = size * 0.16
            let width = max(num.width, den.width) + size * 0.24
            let ascent = num.size.height + gap + barThickness / 2
            let descent = den.size.height + gap + barThickness / 2
            return Laid(width: width, ascent: ascent, descent: descent) { context, origin in
                let barY = origin.y + descent - barThickness / 2
                context.saveGState()
                context.setFillColor(CGColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))
                context.fill(CGRect(x: origin.x + size * 0.06, y: barY - barThickness / 2,
                                    width: width - size * 0.12, height: barThickness))
                context.restoreGState()
                num.draw(context, CGPoint(x: origin.x + (width - num.width) / 2,
                                          y: barY + gap))
                den.draw(context, CGPoint(x: origin.x + (width - den.width) / 2,
                                          y: origin.y))
            }

        case .sqrt(let body):
            let inner = layout(body, size: size, style: style)
            let radical = glyphBox("\u{221A}", size: size * 1.05)
            let overline: CGFloat = max(1, size * 0.05)
            let width = radical.width * 0.85 + inner.width + size * 0.12
            let ascent = inner.size.height + overline + size * 0.06
            let descent = max(inner.descent, radical.descent * 0.5)
            return Laid(width: width, ascent: ascent, descent: descent) { context, origin in
                let bodyX = origin.x + radical.width * 0.85
                inner.draw(context, CGPoint(x: bodyX, y: origin.y + descent - inner.descent))
                context.saveGState()
                context.setFillColor(CGColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))
                context.fill(CGRect(x: bodyX, y: origin.y + descent + inner.size.height - overline,
                                    width: inner.width + size * 0.12, height: overline))
                context.restoreGState()
                radical.draw(context, CGPoint(x: origin.x,
                                              y: origin.y + descent - radical.descent))
            }

        case .script(let base, let sup, let sub):
            let baseBox = layout(base, size: size, style: style)
            let scriptSize = size * 0.68
            let supBox = sup.map { layout($0, size: scriptSize, style: style) }
            let subBox = sub.map { layout($0, size: scriptSize, style: style) }
            let supRise = size * 0.42
            let subDrop = size * 0.24
            let scriptWidth = max(supBox?.width ?? 0, subBox?.width ?? 0)

            let ascent = max(baseBox.ascent, (supBox.map { supRise + $0.ascent } ?? 0))
            let descent = max(baseBox.descent, (subBox.map { subDrop + $0.descent } ?? 0) + 0)
            let width = baseBox.width + scriptWidth + size * 0.05
            return Laid(width: width, ascent: ascent, descent: descent) { context, origin in
                let baselineY = origin.y + descent
                baseBox.draw(context, CGPoint(x: origin.x, y: baselineY - baseBox.descent))
                if let supBox {
                    supBox.draw(context, CGPoint(x: origin.x + baseBox.width + size * 0.02,
                                                 y: baselineY + supRise - supBox.descent))
                }
                if let subBox {
                    subBox.draw(context, CGPoint(x: origin.x + baseBox.width + size * 0.02,
                                                 y: baselineY - subDrop - subBox.descent))
                }
            }

        case .matrix(let rows):
            let cellGap = size * 0.55
            let rowGap = size * 0.62
            let laidRows: [[Laid]] = rows.map { $0.map { layout($0, size: size * 0.95, style: style) } }
            let columnCount = laidRows.map { $0.count }.max() ?? 0
            guard columnCount > 0 else { return glyphBox("", size: size) }

            var columnWidths = [CGFloat](repeating: 0, count: columnCount)
            for row in laidRows {
                for (column, cell) in row.enumerated() where column < columnCount {
                    columnWidths[column] = max(columnWidths[column], cell.width)
                }
            }
            let rowHeights = laidRows.map { $0.map { $0.size.height }.max() ?? 0 }
            let contentWidth = columnWidths.reduce(0, +) + cellGap * CGFloat(max(0, columnCount - 1))
            let contentHeight = rowHeights.reduce(0, +) + rowGap * CGFloat(max(0, laidRows.count - 1))
            let width = contentWidth
            let ascent = contentHeight
            let descent: CGFloat = size * 0.1

            return Laid(width: width, ascent: ascent, descent: descent) { context, origin in
                var y = origin.y + descent + contentHeight
                for (rowIndex, row) in laidRows.enumerated() {
                    y -= rowHeights[rowIndex]
                    var x = origin.x
                    for (column, cell) in row.enumerated() {
                        let offset = (columnWidths[column] - cell.width) / 2
                        let vertical = (rowHeights[rowIndex] - cell.size.height) / 2
                        cell.draw(context, CGPoint(x: x + offset, y: y + vertical))
                        x += columnWidths[column] + cellGap
                    }
                    y -= rowGap
                }
            }

        case .delimited(let open, let body, let close):
            let inner = layout(body, size: size, style: style)
            func scaledDelimiter(_ node: LatexNode) -> Laid {
                let probe = layout(node, size: size, style: style)
                guard probe.width > 0.01 else { return probe }
                let factor = min(3.6, max(1, (inner.size.height * 1.08) / max(probe.size.height, 1)))
                return factor > 1.03 ? layout(node, size: size * factor, style: style) : probe
            }
            let openBox = scaledDelimiter(open)
            let closeBox = scaledDelimiter(close)
            let hasOpen = openBox.width > 0.01
            let hasClose = closeBox.width > 0.01
            let gap = size * 0.06
            let width = inner.width
                + (hasOpen ? openBox.width + gap : 0)
                + (hasClose ? closeBox.width + gap : 0)
            let ascent = max(inner.ascent, max(openBox.ascent, closeBox.ascent))
            let descent = max(inner.descent, max(openBox.descent, closeBox.descent))
            return Laid(width: width, ascent: ascent, descent: descent) { context, origin in
                let contentCenter = origin.y + descent - inner.descent + inner.size.height / 2
                var x = origin.x
                if hasOpen {
                    openBox.draw(context, CGPoint(x: x, y: contentCenter - openBox.size.height / 2))
                    x += openBox.width + gap
                }
                inner.draw(context, CGPoint(x: x, y: origin.y + descent - inner.descent))
                x += inner.width + gap
                if hasClose {
                    closeBox.draw(context, CGPoint(x: x, y: contentCenter - closeBox.size.height / 2))
                }
            }

        case .style(let kind, let body):
            var inner = style
            switch kind {
            case .bold:
                inner.bold = true
                inner.italic = false
            case .boldItalic:
                inner.bold = true
                inner.italic = true
            case .script:
                inner.script = true
                inner.italic = false
            case .roman:
                inner.script = false
                inner.italic = false
            case .italic:
                inner.italic = true
            case .blackboard:
                inner.blackboard = true
                inner.script = false
                inner.italic = false
            }
            return layout(body, size: size, style: inner)

        case .accent(let kind, let body):
            let inner = layout(body, size: size, style: style)
            if kind == .overline {
                let thickness = max(1, size * 0.05)
                let lift = size * 0.02
                let width = inner.width
                return Laid(width: width, ascent: inner.ascent + lift + thickness, descent: inner.descent) { context, origin in
                    inner.draw(context, origin)
                    context.saveGState()
                    context.setFillColor(MiniLatexRenderer.ink)
                    context.fill(CGRect(x: origin.x,
                                        y: origin.y + inner.size.height + lift,
                                        width: width,
                                        height: thickness))
                    context.restoreGState()
                }
            }
            let markSize = size * (kind == .vec ? 0.7 : 0.82)
            let mark = glyphBox(Self.accentMark(kind), size: markSize, style: style)
            let ink = inkBounds(Self.accentMark(kind), size: markSize)
            let width = max(inner.width, mark.width)
            // sit the accent ink just above the body, ignoring the font's padding
            let gap = size * 0.04
            let markY = inner.size.height + gap - ink.minY - mark.descent
            let top = markY + mark.descent + max(ink.maxY, 0)
            return Laid(width: width, ascent: top, descent: inner.descent) { context, origin in
                inner.draw(context, origin)
                mark.draw(context, CGPoint(x: origin.x + (width - mark.width) / 2, y: origin.y + markY))
            }

        case .unknown(let name):
            let box = glyphBox("\u{FFFD}" + name, size: size * 0.8,
                               color: CGColor(red: 0.78, green: 0.22, blue: 0.18, alpha: 1),
                               style: style)
            return box
        }
    }

    /// Ink box of a single glyph relative to its baseline (y up).
    static func inkBounds(_ text: String, size: CGFloat) -> CGRect {
        let line = CTLineCreateWithAttributedString(attributed(text, size: size, color: ink))
        guard let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
                                      bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return .zero
        }
        return CTLineGetImageBounds(line, context)
    }

    static func accentMark(_ kind: LatexAccent) -> String {
        switch kind {
        case .hat: return "\u{02C6}"
        case .bar: return "\u{00AF}"
        case .tilde: return "\u{02DC}"
        case .dot: return "\u{02D9}"
        case .vec: return "\u{2192}"
        case .overline: return ""
        }
    }

    static func rowLayout(_ boxes: [Laid], spacing: CGFloat) -> Laid {
        let boxes = boxes.filter { $0.width > 0 || $0.ascent > 0 || $0.descent > 0 }
        guard !boxes.isEmpty else { return Laid(width: 0, ascent: 0, descent: 0, draw: { _, _ in }) }
        let ascent = boxes.map { $0.ascent }.max() ?? 0
        let descent = boxes.map { $0.descent }.max() ?? 0
        let totalWidth = boxes.map { $0.width }.reduce(0, +) + spacing * CGFloat(max(0, boxes.count - 1))
        return Laid(width: totalWidth, ascent: ascent, descent: descent) { context, origin in
            var x = origin.x
            for box in boxes {
                box.draw(context, CGPoint(x: x, y: origin.y + descent - box.descent))
                x += box.width + spacing
            }
        }
    }
}
