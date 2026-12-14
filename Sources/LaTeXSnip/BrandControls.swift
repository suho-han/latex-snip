import AppKit

// MARK: - Switch

/// A switch row: title (and optional subtitle) on the left, a drawn toggle on
/// the right. It is an `NSButton` on purpose — accessibility, keyboard and the
/// existing tests all keep working — but it draws itself instead of using the
/// stock checkbox.
public final class BrandSwitch: NSButton {

    public var subtitleText: String = "" {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    private var hover = false

    private let trackSize = NSSize(width: 38, height: 22)

    public init(title: String, subtitle: String = "", target: AnyObject? = nil, action: Selector? = nil) {
        super.init(frame: .zero)
        self.title = title
        self.subtitleText = subtitle
        self.target = target
        self.action = action
        setButtonType(.toggle)
        isBordered = false
        focusRingType = .none
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: subtitleText.isEmpty ? 30 : 40)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    public override func mouseEntered(with event: NSEvent) {
        hover = true
        needsDisplay = true
    }

    public override func mouseExited(with event: NSEvent) {
        hover = false
        needsDisplay = true
    }

    public override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        let labelWidth = bounds.width - trackSize.width - 14
        let titleFont = Brand.Font.strong(13)
        let hasSubtitle = !subtitleText.isEmpty
        if hasSubtitle {
            Brand.draw(title, font: titleFont, color: Brand.text,
                       in: NSRect(x: 0, y: 4, width: labelWidth, height: 18))
            Brand.draw(subtitleText, font: Brand.Font.caption(11), color: Brand.textFaint,
                       in: NSRect(x: 0, y: 23, width: labelWidth, height: 15))
        } else {
            Brand.draw(title, font: titleFont, color: Brand.text,
                       in: NSRect(x: 0, y: 0, width: labelWidth, height: bounds.height))
        }

        let on = state == .on
        let track = NSRect(x: bounds.width - trackSize.width,
                           y: (bounds.height - trackSize.height) / 2,
                           width: trackSize.width,
                           height: trackSize.height)
        let trackPath = Brand.rounded(track, track.height / 2)
        if on {
            Brand.accent.withAlphaComponent(hover ? 1 : 0.92).setFill()
        } else {
            (hover ? Brand.surfaceHover : Brand.surfaceHigh).setFill()
        }
        trackPath.fill()
        if !on {
            Brand.strokeStrong.setStroke()
            trackPath.lineWidth = 1
            trackPath.stroke()
        }

        let inset: CGFloat = 3
        let knobDiameter = track.height - inset * 2
        let knobX = on ? track.maxX - inset - knobDiameter : track.minX + inset
        let knobRect = NSRect(x: knobX, y: track.minY + inset, width: knobDiameter, height: knobDiameter)
        (on ? Brand.accentInk : Brand.textMuted).setFill()
        NSBezierPath(ovalIn: knobRect).fill()
    }
}

// MARK: - Buttons

/// Pill button in three weights: primary (mint), secondary (surface), ghost.
public final class BrandButton: NSButton {

    public enum Weight {
        case primary
        case secondary
        case ghost
    }

    public var weight: Weight = .secondary {
        didSet { needsDisplay = true }
    }

    private var hover = false
    private var pressed = false

    public init(title: String, weight: Weight = .secondary, target: AnyObject? = nil, action: Selector? = nil) {
        super.init(frame: .zero)
        self.title = title
        self.weight = weight
        self.target = target
        self.action = action
        isBordered = false
        focusRingType = .none
        font = Brand.Font.strong(12)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }

    public override var intrinsicContentSize: NSSize {
        let width = (title as NSString).size(withAttributes: [.font: Brand.Font.strong(12)]).width
        return NSSize(width: ceil(width) + 24, height: 30)
    }

    public override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    public override func mouseEntered(with event: NSEvent) {
        hover = true
        needsDisplay = true
    }

    public override func mouseExited(with event: NSEvent) {
        hover = false
        needsDisplay = true
    }

    public override func mouseDown(with event: NSEvent) {
        pressed = true
        needsDisplay = true
        super.mouseDown(with: event)
        pressed = false
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        let path = Brand.rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 8)
        let dimmed = !isEnabled
        switch weight {
        case .primary:
            let base = dimmed ? Brand.accent.withAlphaComponent(0.35)
                              : Brand.accent.withAlphaComponent(pressed ? 0.78 : (hover ? 1 : 0.94))
            base.setFill()
            path.fill()
        case .secondary:
            (pressed ? Brand.surfaceHover : (hover ? Brand.surfaceHigh : Brand.surface)).setFill()
            path.fill()
            Brand.strokeStrong.setStroke()
            path.lineWidth = 1
            path.stroke()
        case .ghost:
            if hover {
                Brand.surfaceHigh.withAlphaComponent(0.7).setFill()
                path.fill()
            }
        }

        let color: NSColor
        switch weight {
        case .primary: color = Brand.accentInk.withAlphaComponent(dimmed ? 0.5 : 1)
        case .secondary: color = dimmed ? Brand.textFaint : (hover ? Brand.text : Brand.textMuted)
        case .ghost: color = dimmed ? Brand.textFaint : Brand.textMuted
        }
        Brand.draw(title, font: Brand.Font.strong(12), color: color, in: bounds, alignment: .center)
    }
}

// MARK: - Popup

/// Popup button drawn as a brand field with a chevron. The menu itself is a
/// native menu (a list box of its own would lose keyboard type-select and
/// accessibility), but nothing stock is visible on the closed control.
public final class BrandPopUp: NSPopUpButton {

    private var hover = false

    public override var isFlipped: Bool { true }

    public override var intrinsicContentSize: NSSize {
        let widest = itemArray
            .map { ($0.title as NSString).size(withAttributes: [.font: Brand.Font.strong(12)]).width }
            .max() ?? 80
        return NSSize(width: ceil(widest) + 52, height: Brand.Metric.controlHeight)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    public override func mouseEntered(with event: NSEvent) {
        hover = true
        needsDisplay = true
    }

    public override func mouseExited(with event: NSEvent) {
        hover = false
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = Brand.rounded(rect, Brand.Metric.controlRadius)
        (hover && isEnabled ? Brand.surfaceHigh : Brand.surface).setFill()
        path.fill()
        Brand.stroke.setStroke()
        path.lineWidth = 1
        path.stroke()

        let textColor = isEnabled ? Brand.text : Brand.textFaint
        let title_ = titleOfSelectedItem ?? ""
        Brand.draw(title_, font: Brand.Font.strong(12), color: textColor,
                   in: NSRect(x: 12, y: 0, width: bounds.width - 40, height: bounds.height))

        // Chevron.
        let chevron = NSBezierPath()
        chevron.lineWidth = 1.6
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        let cx = bounds.width - 18
        let cy = bounds.midY - 1
        chevron.move(to: NSPoint(x: cx - 4, y: cy - 2))
        chevron.line(to: NSPoint(x: cx, y: cy + 2.5))
        chevron.line(to: NSPoint(x: cx + 4, y: cy - 2))
        (isEnabled ? Brand.textMuted : Brand.textFaint).setStroke()
        chevron.stroke()
    }
}

// MARK: - Segmented control

/// Segmented choice drawn as a track with a sliding mint-bordered pill.
public final class BrandSegmented: NSView {

    public private(set) var items: [String]
    public var selectedIndex: Int = 0 {
        didSet {
            needsDisplay = true
            onSelectionChanged?(selectedIndex)
        }
    }
    public var onSelectionChanged: ((Int) -> Void)?

    private var hoverIndex: Int?

    public init(items: [String], selected: Int = 0) {
        self.items = items
        self.selectedIndex = selected
        super.init(frame: .zero)
        Brand.enforceDark(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }
    public override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(items.count) * 108, height: 32)
    }

    private func segmentWidth() -> CGFloat {
        items.isEmpty ? bounds.width : bounds.width / CGFloat(items.count)
    }

    public override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 0.5, dy: 0.5)
        let trackPath = Brand.rounded(track, 9)
        Brand.navyBottom.withAlphaComponent(0.55).setFill()
        trackPath.fill()
        Brand.stroke.setStroke()
        trackPath.lineWidth = 1
        trackPath.stroke()

        let width = segmentWidth()
        let pill = NSRect(x: 3 + CGFloat(selectedIndex) * (width - 6 / CGFloat(max(items.count, 1)) * 0),
                          y: 3, width: width - 6, height: bounds.height - 6)
        let pillPath = Brand.rounded(pill, 7)
        Brand.accentAlpha(0.16).setFill()
        pillPath.fill()
        Brand.accentAlpha(0.55).setStroke()
        pillPath.lineWidth = 1
        pillPath.stroke()

        for (index, label) in items.enumerated() {
            let rect = NSRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
            let selected = index == selectedIndex
            let color = selected ? Brand.accent : (hoverIndex == index ? Brand.text : Brand.textMuted)
            Brand.draw(label, font: Brand.Font.strong(12), color: color, in: rect, alignment: .center)
        }
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    private func index(at point: NSPoint) -> Int? {
        guard !items.isEmpty, bounds.width > 0 else { return nil }
        let width = segmentWidth()
        let index = Int(point.x / width)
        return (0..<items.count).contains(index) ? index : nil
    }

    public override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if index(at: point) != hoverIndex {
            hoverIndex = index(at: point)
            needsDisplay = true
        }
    }

    public override func mouseExited(with event: NSEvent) {
        hoverIndex = nil
        needsDisplay = true
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = index(at: point) else { return }
        selectedIndex = index
    }
}

// MARK: - Text field

/// Brand field: the rounded surface is drawn by a box, the `NSTextField` inside
/// keeps native editing, selection and accessibility.
public final class BrandFieldBox: NSView, NSTextFieldDelegate {

    public let field: NSTextField
    private var focused = false
    private var hover = false

    public init(field: NSTextField, height: CGFloat = Brand.Metric.controlHeight) {
        self.field = field
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
        Brand.enforceDark(self)

        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Brand.Font.body(12.5)
        field.textColor = Brand.text
        field.translatesAutoresizingMaskIntoConstraints = false
        field.delegate = self
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }

    /// Kept in sync with the inner field so callers can dim a whole row.
    public var isEnabled: Bool = true {
        didSet {
            field.isEnabled = isEnabled
            needsDisplay = true
        }
    }

    public var placeholder: String? {
        get { field.placeholderString }
        set {
            guard let newValue else {
                field.placeholderAttributedString = nil
                return
            }
            field.placeholderAttributedString = NSAttributedString(
                string: newValue,
                attributes: [.font: Brand.Font.body(12.5), .foregroundColor: Brand.textFaint])
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = Brand.rounded(rect, Brand.Metric.controlRadius)
        if isEnabled {
            (hover ? Brand.surfaceHigh : Brand.surface).setFill()
        } else {
            Brand.surface.withAlphaComponent(0.55).setFill()
        }
        path.fill()
        if focused {
            Brand.accentAlpha(0.75).setStroke()
            path.lineWidth = 1.5
        } else {
            (hover && isEnabled ? Brand.strokeStrong : Brand.stroke).setStroke()
            path.lineWidth = 1
        }
        path.stroke()
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    public override func mouseEntered(with event: NSEvent) {
        hover = true
        needsDisplay = true
    }

    public override func mouseExited(with event: NSEvent) {
        hover = false
        needsDisplay = true
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(field)
    }

    public func controlTextDidBeginEditing(_ notification: Notification) {
        focused = true
        needsDisplay = true
    }

    public func controlTextDidEndEditing(_ notification: Notification) {
        focused = false
        needsDisplay = true
    }
}

// MARK: - Text area

/// Rounded, brand-coloured multi-line editor (the recognition prompt).
public final class BrandTextArea: NSView {

    public let textView = NSTextView()
    private let scroll = NSScrollView()

    public init(height: CGFloat) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
        Brand.enforceDark(self)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])

        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = Brand.Font.mono(11.5)
        textView.textColor = Brand.text
        textView.insertionPointColor = Brand.accent
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 2, height: 6)
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }

    public var string: String {
        get { textView.string }
        set {
            textView.string = newValue
            textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = Brand.rounded(rect, Brand.Metric.controlRadius)
        Brand.surface.setFill()
        path.fill()
        Brand.stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

// MARK: - Read-only text

/// Read-only box for text the app shows but must not change (release notes).
/// The reader can select and copy it; editing, pasting and dragging text in are
/// all off, so what the window displays is always what the release published.
public final class BrandNotesView: NSView {

    public let textView = NSTextView()
    private let scroll = NSScrollView()
    private var notes = ""

    /// Shown while there is nothing to display yet.
    public var placeholder: String = "" {
        didSet { render() }
    }

    public init(height: CGFloat = 100) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
        Brand.enforceDark(self)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = Brand.Font.body(11.5)
        textView.textColor = Brand.textMuted
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 2, height: 6)
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }

    public var string: String {
        get { notes }
        set {
            notes = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            render()
        }
    }

    private func render() {
        let empty = notes.isEmpty
        textView.string = empty ? placeholder : notes
        textView.textColor = empty ? Brand.textFaint : Brand.textMuted
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = Brand.rounded(rect, Brand.Metric.controlRadius)
        Brand.surface.setFill()
        path.fill()
        Brand.stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// A value the app shows but does not let anyone type over (a fixed address).
public final class BrandValueLabel: NSTextField {
    public init(_ text: String = "") {
        super.init(frame: .zero)
        stringValue = text
        isEditable = false
        isSelectable = true
        isBezeled = false
        isBordered = false
        drawsBackground = false
        font = Brand.Font.mono(11)
        textColor = Brand.textFaint
        lineBreakMode = .byTruncatingMiddle
        maximumNumberOfLines = 2
        cell?.wraps = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}

// MARK: - Hot key recorder

/// Keycap-style recorder: click, press a modifier+key, the chips show the
/// combination. Same contract as the old recorder (`keyCode`, `modifiers`).
public final class BrandHotKeyRecorder: NSView {

    public var keyCode: UInt32 = 37 { didSet { needsDisplay = true } }
    public var modifiers: UInt32 = HotKeyNames.cmd | HotKeyNames.option | HotKeyNames.control {
        didSet { needsDisplay = true }
    }

    private var recording = false
    private var hover = false

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    public override var intrinsicContentSize: NSSize { NSSize(width: 220, height: 38) }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    public override func mouseEntered(with event: NSEvent) {
        hover = true
        needsDisplay = true
    }

    public override func mouseExited(with event: NSEvent) {
        hover = false
        needsDisplay = true
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        recording = true
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = Brand.rounded(rect, Brand.Metric.controlRadius)
        if recording {
            Brand.accentAlpha(0.14).setFill()
        } else if hover {
            Brand.surfaceHigh.setFill()
        } else {
            Brand.surface.setFill()
        }
        path.fill()
        (recording ? Brand.accentAlpha(0.8) : Brand.stroke).setStroke()
        path.lineWidth = recording ? 1.5 : 1
        path.stroke()

        if recording {
            Brand.draw("키를 누르세요 · Esc 취소", font: Brand.Font.body(12), color: Brand.accent,
                       in: rect, alignment: .center)
            return
        }

        var chips: [String] = []
        if modifiers & HotKeyNames.control != 0 { chips.append("\u{2303}") }
        if modifiers & HotKeyNames.option != 0 { chips.append("\u{2325}") }
        if modifiers & HotKeyNames.shift != 0 { chips.append("\u{21E7}") }
        if modifiers & HotKeyNames.cmd != 0 { chips.append("\u{2318}") }
        chips.append(HotKeyNames.name(forKeyCode: keyCode))

        let font = Brand.Font.mono(12)
        let chipHeight: CGFloat = 24
        let widths = chips.map { Brand.keycapWidth($0, font: font) }
        let spacing: CGFloat = 5
        let total = widths.reduce(0, +) + spacing * CGFloat(max(0, chips.count - 1))
        var x = (bounds.width - total) / 2
        for (index, chip) in chips.enumerated() {
            let chipRect = NSRect(x: x, y: (bounds.height - chipHeight) / 2, width: widths[index], height: chipHeight)
            Brand.drawKeycap(chip, in: chipRect, font: font)
            x += widths[index] + spacing
        }
    }

    public override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 {
            recording = false
            needsDisplay = true
            return
        }
        var mask: UInt32 = 0
        if event.modifierFlags.contains(.control) { mask |= HotKeyNames.control }
        if event.modifierFlags.contains(.option) { mask |= HotKeyNames.option }
        if event.modifierFlags.contains(.shift) { mask |= HotKeyNames.shift }
        if event.modifierFlags.contains(.command) { mask |= HotKeyNames.cmd }
        guard mask != 0 else {
            NSSound.beep()
            return
        }
        keyCode = UInt32(event.keyCode)
        modifiers = mask
        recording = false
        needsDisplay = true
    }

    public override func resignFirstResponder() -> Bool {
        recording = false
        needsDisplay = true
        return true
    }
}

// MARK: - Small pieces

/// One line of muted explanation under a control.
public final class BrandHintLabel: NSTextField {
    public init(_ text: String, width: CGFloat = 0) {
        super.init(frame: .zero)
        stringValue = text
        isEditable = false
        isSelectable = false
        isBezeled = false
        drawsBackground = false
        font = Brand.Font.caption(11)
        textColor = Brand.textFaint
        lineBreakMode = .byWordWrapping
        maximumNumberOfLines = 3
        if width > 0 { preferredMaxLayoutWidth = width }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}

/// Status pill: "허용됨" in mint, "꺼짐" in red.
public final class BrandPill: NSView {

    public var text: String = "" { didSet { needsDisplay = true } }
    public var color: NSColor = Brand.accent { didSet { needsDisplay = true } }

    public override var isFlipped: Bool { true }

    public override var intrinsicContentSize: NSSize {
        var width = (text as NSString).size(withAttributes: [.font: Brand.Font.strong(11)]).width
        width += 34
        return NSSize(width: ceil(width), height: 24)
    }

    public override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = Brand.rounded(rect, rect.height / 2)
        color.withAlphaComponent(0.14).setFill()
        path.fill()
        color.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 1
        path.stroke()

        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 10, y: rect.midY - 3, width: 6, height: 6)).fill()
        Brand.draw(text, font: Brand.Font.strong(11), color: color,
                   in: NSRect(x: 22, y: 0, width: bounds.width - 28, height: bounds.height))
    }
}
