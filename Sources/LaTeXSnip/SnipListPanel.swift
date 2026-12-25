import AppKit

/// The results of several captures made close together, one row each: waiting,
/// converting, the rendered formula, or why it failed. A click on a formula
/// copies it. A single capture keeps using `PreviewPanel`.
final class SnipListPanel {

    static let maxRows = 8
    static let width: CGFloat = 340

    var onPick: ((Int) -> Void)?
    var onPickAll: (() -> Void)?
    /// The user closed the list; the queue keeps converting.
    var onClose: (() -> Void)?

    private var panel: NSPanel?
    private let content = SnipListContentView()
    private var hideWorkItem: DispatchWorkItem?
    private var hideDelay: TimeInterval?

    var isVisible: Bool { panel?.isVisible == true }
    var windowNumber: Int? { panel?.windowNumber }
    var contentView: NSView { content }

    init() {
        content.onPick = { [weak self] in self?.onPick?($0) }
        content.onPickAll = { [weak self] in self?.onPickAll?() }
        content.onClose = { [weak self] in
            self?.hide()
            self?.onClose?()
        }
        content.onHover = { [weak self] in self?.scheduleHide() }
    }

    /// `autoHideAfter` nil keeps the list open, for as long as something converts.
    func show(items: [SnipQueue.Item], copied: SnipQueue.Copied, on screen: CGRect, autoHideAfter: TimeInterval?) {
        content.update(items: items, copied: copied)
        let size = content.fittingSize
        // A corner, not the selection: the next formula is usually right beside
        // the last one, and the list stays open while it is being selected.
        let visible = NSScreen.screens.first { $0.frame == screen }?.visibleFrame ?? screen
        let panel = ensurePanel()
        panel.setFrame(CGRect(x: visible.maxX - size.width - 12, y: visible.maxY - size.height - 12,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        hideDelay = autoHideAfter
        scheduleHide()
    }

    func hide() {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)
    }

    private func scheduleHide() {
        hideWorkItem?.cancel()
        // 포인터가 목록 위에 있으면 고르는 중이므로 숨기지 않는다.
        guard let hideDelay, !content.isHovered else { return }
        let item = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + hideDelay, execute: item)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 100),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        Brand.enforceDark(panel)
        panel.contentView = content
        self.panel = panel
        return panel
    }
}

/// Header, one row per item, and a line for the rows that do not fit.
final class SnipListContentView: NSView {

    var onPick: ((Int) -> Void)?
    var onPickAll: (() -> Void)?
    var onClose: (() -> Void)?
    var onHover: (() -> Void)?
    private(set) var isHovered = false
    private(set) var rows: [SnipListRowView] = []

    private let titleLabel = NSTextField(labelWithString: "")
    private let moreLabel = NSTextField(labelWithString: "")
    private let copyAll = SnipListButton("모두 복사")
    private let close = SnipListButton("✕")
    private let rowStack = NSStackView()

    var title: String { titleLabel.stringValue }

    init() {
        super.init(frame: .zero)
        Brand.enforceDark(self)

        titleLabel.font = Brand.Font.strong(12.5)
        titleLabel.textColor = Brand.text
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        moreLabel.font = Brand.Font.caption(10.5)
        moreLabel.textColor = Brand.textFaint
        copyAll.toolTip = "변환이 끝난 수식을 한 줄에 하나씩 모두 복사합니다"
        copyAll.onClick = { [weak self] in self?.onPickAll?() }
        close.setAccessibilityLabel("목록 닫기")
        close.onClick = { [weak self] in self?.onClose?() }

        let header = NSStackView(views: [titleLabel, copyAll, close])
        header.spacing = 6
        header.distribution = .fill
        header.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 10)
        rowStack.orientation = .vertical
        rowStack.spacing = 0

        let more = NSStackView(views: [moreLabel])
        more.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)

        let stack = NSStackView(views: [header, more, rowStack])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.detachesHiddenViews = true
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 0, bottom: 8, right: 0)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: SnipListPanel.width),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            rowStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func update(items: [SnipQueue.Item], copied: SnipQueue.Copied) {
        let unfinished = items.filter { !$0.state.isFinished }.count
        if unfinished > 0 {
            titleLabel.stringValue = "변환 중 · \(items.count)개 중 \(items.count - unfinished)개 완료"
        } else if copied == .all {
            titleLabel.stringValue = "수식 \(items.count)개 · 모두 복사됨"
        } else {
            titleLabel.stringValue = "수식 \(items.count)개 · 눌러서 복사"
        }
        copyAll.isHidden = items.filter { $0.latex != nil }.count < 2

        let shown = items.suffix(SnipListPanel.maxRows)
        let hiddenCount = items.count - shown.count
        moreLabel.superview?.isHidden = hiddenCount == 0
        moreLabel.stringValue = "먼저 캡처한 \(hiddenCount)개는 여기 보이지 않습니다"

        rows.forEach { $0.removeFromSuperview() }
        rows = shown.map { item in
            let isCopied = copied == .item(item.id) || (copied == .all && item.latex != nil)
            let row = SnipListRowView(item: item, isCopied: isCopied)
            row.onClick = { [weak self] in self?.onPick?(item.id) }
            return row
        }
        for row in rows {
            rowStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rowStack.widthAnchor).isActive = true
        }
        layoutSubtreeIfNeeded()
    }

    override func draw(_ dirtyRect: NSRect) {
        Brand.drawPanel(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 14)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        onHover?()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        onHover?()
    }
}

/// Clickable even though the panel never becomes key.
class SnipListControl: NSView {
    var onClick: (() -> Void)?
    var isEnabled: Bool { true }
    private(set) var hovered = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    /// Keeps the click here: the default passes it up the responder chain.
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        _ = accessibilityPerformPress()
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onClick?()
        return true
    }
}

final class SnipListButton: SnipListControl {
    private let title: String

    init(_ title: String) {
        self.title = title
        super.init(frame: .zero)
        setAccessibilityLabel(title)
        setContentHuggingPriority(.required, for: .horizontal)
    }

    override var intrinsicContentSize: NSSize {
        let width = (title as NSString).size(withAttributes: [.font: Brand.Font.strong(11)]).width
        return NSSize(width: ceil(width) + 16, height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovered {
            Brand.surfaceHover.setFill()
            Brand.rounded(bounds, 6).fill()
        }
        Brand.draw(title, font: Brand.Font.strong(11), color: hovered ? Brand.text : Brand.textMuted,
                   in: bounds, alignment: .center)
    }
}

final class SnipListRowView: SnipListControl {
    let item: SnipQueue.Item
    let isCopied: Bool
    /// `FormulaGlyph` keeps a blank edge around the ink; shifted out so formulas
    /// line up with the text of the other rows.
    private static let glyphPadding: CGFloat = 6
    private static let maxFormulaHeight: CGFloat = 46
    private let formula: FormulaGlyph.Entry?
    /// Height of the row without the second line.
    private let bodyHeight: CGFloat

    init(item: SnipQueue.Item, isCopied: Bool) {
        self.item = item
        self.isCopied = isCopied
        formula = item.latex.flatMap { FormulaGlyph.prepared($0) }
        bodyHeight = max(40, min(Self.maxFormulaHeight, formula?.displaySize.height ?? 0) + 10)
        super.init(frame: .zero)
        setAccessibilityLabel([item.latex, status, detail].compactMap { $0 }.joined(separator: ", "))
        toolTip = tip
    }

    override var isEnabled: Bool { item.latex != nil }

    /// The right-hand word: what is happening to this item.
    var status: String? {
        switch item.state {
        case .waiting: return "대기 중"
        case .converting: return "변환 중…"
        case .failed: return "실패"
        case .done:
            if item.copyFailed { return "복사 실패" }
            return isCopied ? "✓ 복사됨" : nil
        }
    }

    /// A second line: why it failed, or why the reading needs a look.
    var detail: String? {
        switch item.state {
        case .waiting, .converting: return nil
        case .failed(let message): return message
        case .done(let reading): return reading.note
        }
    }

    private var tip: String? {
        switch item.state {
        case .waiting, .converting: return nil
        case .failed(let message): return message
        case .done(let reading):
            var lines = [reading.latex]
            if let note = reading.note { lines.append(note) }
            if let alternative = reading.alternative, alternative != reading.latex {
                lines.append("두 번째 읽기: " + alternative)
            }
            return lines.joined(separator: "\n")
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: item.latex != nil && detail != nil ? bodyHeight + 16 : bodyHeight)
    }

    /// Up to two lines: a failure says what to do next, so it should not be cut.
    private func drawMessage(_ message: String, width: CGFloat) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        let text = NSAttributedString(string: message, attributes: [
            .font: Brand.Font.caption(11), .foregroundColor: Brand.textMuted, .paragraphStyle: style,
        ])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let height = min(30, ceil(text.boundingRect(with: NSSize(width: width, height: 30), options: options).height))
        text.draw(with: NSRect(x: 14, y: (bodyHeight - height) / 2, width: width, height: height), options: options)
    }

    private var statusColor: NSColor {
        switch item.state {
        case .waiting: return Brand.textFaint
        case .converting: return Brand.accent
        case .failed: return Brand.danger
        case .done: return item.copyFailed ? Brand.warn : Brand.accent
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isEnabled, hovered || isCopied {
            let path = Brand.rounded(bounds.insetBy(dx: 6, dy: 1), 8)
            (hovered ? Brand.surfaceHigh : Brand.accentAlpha(0.10)).setFill()
            path.fill()
        }
        var right = bounds.width - 14
        if let status {
            let font = Brand.Font.caption(11)
            let width = ceil((status as NSString).size(withAttributes: [.font: font]).width) + 2
            Brand.draw(status, font: font, color: statusColor,
                       in: NSRect(x: right - width, y: 0, width: width, height: bodyHeight), alignment: .right)
            right -= width + 10
        }
        let textWidth = max(20, right - 14)

        guard let latex = item.latex else {
            if let detail {
                drawMessage(detail, width: textWidth)
            } else {
                // 아직 읽지 않은 수식 자리
                Brand.surfaceHigh.setFill()
                Brand.rounded(NSRect(x: 14, y: 15, width: min(120, textWidth), height: 10), 5).fill()
            }
            return
        }
        if let entry = formula {
            let natural = entry.displaySize
            let scale = min(1, Self.maxFormulaHeight / natural.height, textWidth / natural.width)
            let size = NSSize(width: natural.width * scale, height: natural.height * scale)
            let rect = NSRect(x: 14 - Self.glyphPadding * scale, y: (bodyHeight - size.height) / 2, width: size.width, height: size.height)
            // respectFlipped keeps the picture upright in this flipped view
            NSImage(cgImage: entry.image, size: size)
                .draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            Brand.draw(latex, font: Brand.Font.mono(11), color: Brand.text,
                       in: NSRect(x: 14, y: 0, width: textWidth, height: bodyHeight))
        }
        if let detail {
            Brand.draw(detail, font: Brand.Font.caption(10.5), color: Brand.warn,
                       in: NSRect(x: 14, y: bodyHeight - 3, width: bounds.width - 28, height: 15))
        }
    }
}
