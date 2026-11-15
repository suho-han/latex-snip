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

    public static func render(_ latex: String,
                              baseSize: CGFloat = 26,
                              maxWidth: CGFloat = 1200,
                              scale: CGFloat = 2) -> Output {
        let parsed = MiniLatex.parse(latex)
        var laid = layout(parsed.root, size: baseSize)
        if laid.size.width > maxWidth {
            let factor = maxWidth / laid.size.width
            laid = layout(parsed.root, size: baseSize * factor)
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

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(CGColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))
        laid.draw(context, CGPoint(x: padding, y: height - padding - laid.size.height))

        return Output(image: context.makeImage(), unknownCommands: parsed.unknownCommands)
    }

    // MARK: - Layout primitives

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

    static func font(size: CGFloat) -> CTFont {
        CTFontCreateWithName(mathFontName as CFString, size, nil)
    }

    static func attributed(_ text: String, size: CGFloat, color: CGColor) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: font(size: size),
            kCTForegroundColorAttributeName as NSAttributedString.Key: color,
        ]
        return NSAttributedString(string: text, attributes: attributes)
    }

    static func glyphBox(_ text: String, size: CGFloat, color: CGColor = CGColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1)) -> Laid {
        guard !text.isEmpty else {
            return Laid(width: 0, ascent: 0, descent: 0, draw: { _, _ in })
        }
        let line = CTLineCreateWithAttributedString(attributed(text, size: size, color: color))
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

    static func layout(_ node: LatexNode, size: CGFloat) -> Laid {
        switch node {
        case .glyphs(let text):
            let trimmed = text.replacingOccurrences(of: "\u{2003}", with: " ")
            return glyphBox(trimmed, size: size)

        case .space(let amount):
            return Laid(width: amount, ascent: 0, descent: 0, draw: { _, _ in })

        case .row(let nodes):
            let boxes = nodes.map { layout($0, size: size) }
            return rowLayout(boxes, spacing: size * 0.02)

        case .frac(let numerator, let denominator):
            let num = layout(numerator, size: size * 0.92)
            let den = layout(denominator, size: size * 0.92)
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
            let inner = layout(body, size: size)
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
            let baseBox = layout(base, size: size)
            let scriptSize = size * 0.68
            let supBox = sup.map { layout($0, size: scriptSize) }
            let subBox = sub.map { layout($0, size: scriptSize) }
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
            let laidRows: [[Laid]] = rows.map { $0.map { layout($0, size: size * 0.95) } }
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
            let parenWidth = size * 0.42
            let width = contentWidth + parenWidth * 2
            let ascent = contentHeight
            let descent: CGFloat = size * 0.1

            return Laid(width: width, ascent: ascent, descent: descent) { context, origin in
                let parenSize = max(size, contentHeight * 1.25)
                let open = glyphBox("(", size: parenSize)
                let close = glyphBox(")", size: parenSize)
                open.draw(context, CGPoint(x: origin.x,
                                           y: origin.y + descent + (contentHeight - open.size.height) / 2))
                close.draw(context, CGPoint(x: origin.x + width - parenWidth,
                                            y: origin.y + descent + (contentHeight - close.size.height) / 2))

                var y = origin.y + descent + contentHeight
                for (rowIndex, row) in laidRows.enumerated() {
                    y -= rowHeights[rowIndex]
                    var x = origin.x + parenWidth
                    for (column, cell) in row.enumerated() {
                        let offset = (columnWidths[column] - cell.width) / 2
                        let vertical = (rowHeights[rowIndex] - cell.size.height) / 2
                        cell.draw(context, CGPoint(x: x + offset, y: y + vertical))
                        x += columnWidths[column] + cellGap
                    }
                    y -= rowGap
                }
            }

        case .unknown(let name):
            let box = glyphBox("\u{FFFD}" + name, size: size * 0.8,
                               color: CGColor(red: 0.78, green: 0.22, blue: 0.18, alpha: 1))
            return box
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
