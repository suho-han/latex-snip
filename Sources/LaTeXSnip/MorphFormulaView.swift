import AppKit

/// Draws one formula that can morph between two LaTeX strings **in place**:
/// every part that is identical stays put and is drawn once, and only the parts
/// that differ cross over at their own position (a missing `\forall` appears
/// where the subscript is, `x` turns bold where the `x` stands, …). Widths are
/// interpolated as well, so the characters after a changed run slide to the
/// place they occupy in the new formula instead of the whole line jumping.
final class MorphFormulaView: NSView {

    private struct Item {
        var off: MiniLatexRenderer.Laid?
        var on: MiniLatexRenderer.Laid?
        var xOff: CGFloat = 0
        var xOn: CGFloat = 0
        /// Vertical offset from the baseline (script rise / drop); 0 for a row.
        var dyOff: CGFloat = 0
        var dyOn: CGFloat = 0
        /// True when the two sides differ and must cross over.
        var dynamic = false
    }

    private let items: [Item]
    private let ascent: CGFloat
    private let descent: CGFloat
    private let widthOff: CGFloat
    private let widthOn: CGFloat

    /// 0 = OFF formula, 1 = ON formula.
    var progress: CGFloat = 1 {
        didSet {
            guard progress != oldValue else { return }
            needsDisplay = true
            needsLayout = true
        }
    }

    init?(off: String?, on: String?, baseSize: CGFloat, maxWidth: CGFloat) {
        guard let off, let on else { return nil }
        let offRoot = MiniLatex.parse(off).root
        let onRoot = MiniLatex.parse(on).root

        var parsedItems: [Item] = []
        var xOff: CGFloat = 0
        var xOn: CGFloat = 0
        MorphFormulaView.walk(off: offRoot, on: onRoot, size: baseSize, style: .plain,
                              xOff: &xOff, xOn: &xOn, items: &parsedItems)
        guard !parsedItems.isEmpty else { return nil }

        let offLaid = MiniLatexRenderer.layout(offRoot, size: baseSize)
        let onLaid = MiniLatexRenderer.layout(onRoot, size: baseSize)
        // Shrink both states by the same factor when the wider one overflows, so
        // the two never render at different sizes.
        let widest = max(offLaid.width, onLaid.width)
        let items = parsedItems
        var factor: CGFloat = 1
        if widest > maxWidth, widest > 0 { factor = maxWidth / widest }

        self.items = factor == 1 ? items : MorphFormulaView.scaled(items, by: factor)
        self.ascent = max(offLaid.ascent, onLaid.ascent) * factor
        self.descent = max(offLaid.descent, onLaid.descent) * factor
        self.widthOff = offLaid.width * factor
        self.widthOn = onLaid.width * factor
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var isOpaqueContent: Bool { false }

    override var isFlipped: Bool { false }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // The bitmap goes in as layer contents: layers show it the right way
        // up, while a drawing context here is flipped and mirrors it.
        guard bounds.width > 1, bounds.height > 1,
              let image = renderedImage(),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            layer?.contents = nil
            return
        }
        layer?.contentsGravity = .resize
        layer?.contents = cgImage
    }

    private var cachedImage: (key: String, image: NSImage)?

    private func renderedImage() -> NSImage? {
        let scale = window?.backingScaleFactor ?? 2
        let key = "\(bounds.width)x\(bounds.height)@\(scale)#\(Int(progress * 1000))"
        if let cachedImage, cachedImage.key == key { return cachedImage.image }
        let pixelWidth = Int(bounds.width * scale)
        let pixelHeight = Int(bounds.height * scale)
        guard pixelWidth > 0, pixelHeight > 0,
              let first = draw(offset: .zero, scale: scale, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
        else { return nil }

        // The layout box is already centred, and an ink-rectangle correction
        // made it worse (the measured rectangle does not match what the layer
        // shows), so the typographic centre is what we keep.
        let cgImage = first
        let image = NSImage(cgImage: cgImage, size: bounds.size)
        cachedImage = (key, image)
        return image
    }

    private func draw(offset: CGPoint, scale: CGFloat, pixelWidth: Int, pixelHeight: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: offset.x, y: offset.y)

        let p = min(1, max(0, progress))
        let width = widthOff + (widthOn - widthOff) * p
        let boxHeight = ascent + descent
        let originX = (bounds.width - width) / 2
        let boxBottom = (bounds.height - boxHeight) / 2

        for item in items {
            let x = originX + item.xOff + (item.xOn - item.xOff) * p
            let ladder = boxBottom + ascent
            if item.dynamic {
                if let off = item.off, p < 1 {
                    context.saveGState()
                    context.setAlpha(1 - p)
                    off.draw(context, CGPoint(x: x, y: ladder + item.dyOff - off.descent))
                    context.restoreGState()
                }
                if let on = item.on, p > 0 {
                    context.saveGState()
                    context.setAlpha(p)
                    on.draw(context, CGPoint(x: x, y: ladder + item.dyOn - on.descent))
                    context.restoreGState()
                }
            } else if let laid = item.on ?? item.off {
                laid.draw(context, CGPoint(x: x, y: ladder + item.dyOff - laid.descent))
            }
        }
        return context.makeImage()
    }

    /// Ink bounds of a rendered bitmap, in view points (y up).
    private func inkBounds(of image: CGImage, scale: CGFloat) -> CGRect {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return .zero }
        let bytesPerRow = image.bytesPerRow
        let width = image.width
        let height = image.height
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            let row = y * bytesPerRow
            for x in 0..<width {
                // premultiplied RGBA: the alpha byte is enough to find the ink
                guard bytes[row + x * 4 + 3] > 40 else { continue }
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return .zero }
        return CGRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale,
                      width: CGFloat(maxX - minX + 1) / scale,
                      height: CGFloat(maxY - minY + 1) / scale)
    }

    // MARK: - Plan

    private static func scaled(_ items: [Item], by factor: CGFloat) -> [Item] {
        // Layout boxes cannot be scaled after the fact, so a formula that needs
        // to be shrunk is laid out again at the smaller size.
        var scaled = items
        for index in scaled.indices {
            scaled[index].xOff *= factor
            scaled[index].xOn *= factor
            scaled[index].dyOff *= factor
            scaled[index].dyOn *= factor
        }
        return scaled
    }

    private static func walk(off: LatexNode?,
                             on: LatexNode?,
                             size: CGFloat,
                             style: MiniLatexRenderer.TextStyle,
                             xOff: inout CGFloat,
                             xOn: inout CGFloat,
                             items: inout [Item]) {
        let gap = size * 0.02

        if off == nil, on == nil { return }

        if let off, let on, off == on {
            let laid = MiniLatexRenderer.layout(off, size: size, style: style)
            items.append(Item(off: laid, on: laid, xOff: xOff, xOn: xOn, dynamic: false))
            xOff += laid.width + gap
            xOn += laid.width + gap
            return
        }

        // Same shape on both sides: recurse so only the real difference moves.
        if case let .row(offChildren) = off, case let .row(onChildren) = on {
            // Longest common subsequence first: the parts both readings share
            // stay where they are, and only the differing runs cross over.
            for (offChild, onChild) in align(offChildren, onChildren) {
                walk(off: offChild, on: onChild, size: size, style: style,
                     xOff: &xOff, xOn: &xOn, items: &items)
            }
            return
        }

        if case let .script(offBase, offSup, offSub) = off,
           case let .script(onBase, onSup, onSub) = on,
           unbox(offBase) == unbox(onBase) {
            walk(off: offBase, on: onBase, size: size, style: style,
                 xOff: &xOff, xOn: &xOn, items: &items)
            let baseWidth = MiniLatexRenderer.layout(offBase, size: size, style: style).width
            let scriptSize = size * 0.68
            let supRise = size * 0.42
            let subDrop = size * 0.24
            let startOff = xOff - gap + size * 0.02
            let startOn = xOn - gap + size * 0.02
            // Superscript and subscript share one column.
            var supOffX = startOff
            var supOnX = startOn
            walk(off: offSup, on: onSup, size: scriptSize, style: style,
                 xOff: &supOffX, xOn: &supOnX, items: &items, dyOff: supRise, dyOn: supRise)
            var subOffX = startOff
            var subOnX = startOn
            walk(off: offSub, on: onSub, size: scriptSize, style: style,
                 xOff: &subOffX, xOn: &subOnX, items: &items, dyOff: -subDrop, dyOn: -subDrop)
            let columnOff = max(supOffX, subOffX) - startOff
            let columnOn = max(supOnX, subOnX) - startOn
            xOff += baseWidth + columnOff + size * 0.03
            xOn += baseWidth + columnOn + size * 0.03
            return
        }

        if case let .accent(offKind, offBody) = off,
           case let .accent(onKind, onBody) = on,
           offKind == onKind {
            walk(off: offBody, on: onBody, size: size, style: style,
                 xOff: &xOff, xOn: &xOn, items: &items)
            return
        }

        if case let .style(offKind, offBody) = off,
           case let .style(onKind, onBody) = on,
           offKind == onKind {
            walk(off: offBody, on: onBody, size: size, style: style,
                 xOff: &xOff, xOn: &xOn, items: &items)
            return
        }

        // Different content at this spot: cross over where it stands.
        let offLaid = off.map { MiniLatexRenderer.layout($0, size: size, style: style) }
        let onLaid = on.map { MiniLatexRenderer.layout($0, size: size, style: style) }
        items.append(Item(off: offLaid, on: onLaid, xOff: xOff, xOn: xOn, dynamic: true))
        xOff += (offLaid?.width ?? 0) + gap
        xOn += (onLaid?.width ?? 0) + gap
    }

    private static func walk(off: LatexNode?,
                             on: LatexNode?,
                             size: CGFloat,
                             style: MiniLatexRenderer.TextStyle,
                             xOff: inout CGFloat,
                             xOn: inout CGFloat,
                             items: inout [Item],
                             dyOff: CGFloat,
                             dyOn: CGFloat) {
        let before = items.count
        walk(off: off, on: on, size: size, style: style,
             xOff: &xOff, xOn: &xOn, items: &items)
        for index in before..<items.count {
            items[index].dyOff += dyOff
            items[index].dyOn += dyOn
        }
    }

    /// Pairs up the children of two rows so that equal ones meet each other.
    private static func align(_ off: [LatexNode], _ on: [LatexNode]) -> [(LatexNode?, LatexNode?)] {
        let n = off.count, m = on.count
        var table = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0, m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    table[i][j] = off[i] == on[j]
                        ? table[i + 1][j + 1] + 1
                        : max(table[i + 1][j], table[i][j + 1])
                }
            }
        }
        var pairs: [(LatexNode?, LatexNode?)] = []
        var i = 0
        var j = 0
        while i < n, j < m {
            if off[i] == on[j] {
                pairs.append((off[i], on[j]))
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                pairs.append((off[i], nil))
                i += 1
            } else {
                pairs.append((nil, on[j]))
                j += 1
            }
        }
        while i < n { pairs.append((off[i], nil)); i += 1 }
        while j < m { pairs.append((nil, on[j])); j += 1 }

        // A delete followed by an insert at the same spot is one change, so the
        // two sides cross over together instead of fading out and in.
        var merged: [(LatexNode?, LatexNode?)] = []
        var pending: [LatexNode] = []
        for pair in pairs {
            switch (pair.0, pair.1) {
            case let (offNode?, nil):
                pending.append(offNode)
            case let (nil, onNode?):
                if pending.isEmpty {
                    merged.append((nil, onNode))
                } else {
                    merged.append((pending.removeFirst(), onNode))
                }
            case let (offNode?, onNode?):
                for leftover in pending { merged.append((leftover, nil)) }
                pending.removeAll()
                merged.append((offNode, onNode))
            case (nil, nil):
                break
            }
        }
        for leftover in pending { merged.append((leftover, nil)) }
        return merged
    }

    /// A row of one node is the same as that node, so `{\bf x}` and `\bf x`
    /// still compare equal.
    private static func unbox(_ node: LatexNode) -> LatexNode {
        if case let .row(children) = node, children.count == 1 { return unbox(children[0]) }
        return node
    }
}
