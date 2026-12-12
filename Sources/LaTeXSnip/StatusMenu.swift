import AppKit

/// One row of the status menu. Built fresh every time the panel opens, so the
/// menu reflects the last result, a pending update or a missing permission
/// without any KVO plumbing.
struct StatusMenuRow {
    enum Style {
        case normal
        case accent
        case muted
        case danger
    }

    var title: String
    var subtitle: String?
    var trailing: String?
    var badge: String?
    /// 있으면 제목 대신 이 LaTeX를 미니 렌더러로 그린 이미지를 보여준다.
    /// 렌더링에 실패하면 title 텍스트로 되돌아간다.
    var formula: String?
    var style: Style = .normal
    var isEnabled = true
    var submenu: [StatusMenuRow]?
    var onActivate: (() -> Void)?

    init(title: String,
         subtitle: String? = nil,
         trailing: String? = nil,
         badge: String? = nil,
         formula: String? = nil,
         style: Style = .normal,
         isEnabled: Bool = true,
         submenu: [StatusMenuRow]? = nil,
         onActivate: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
        self.badge = badge
        self.formula = formula
        self.style = style
        self.isEnabled = isEnabled
        self.submenu = submenu
        self.onActivate = onActivate
    }
}

extension StatusMenuRow {
    /// 메뉴 맨 아래 그룹: 앱을 다시 띄우는 「재시작」과 「종료」. 순서·모양을 한
    /// 곳에서 만들고, 데모 렌더(--demo-menu)도 같은 행을 쓰므로 실제 메뉴와
    /// 스크린샷이 갈라지지 않는다.
    static func appLifecycle(restart: @escaping () -> Void,
                             quit: @escaping () -> Void) -> [StatusMenuRow] {
        [
            StatusMenuRow(title: "재시작", style: .muted, onActivate: restart),
            StatusMenuRow(title: "종료", trailing: "\u{2318}Q", style: .muted, onActivate: quit),
        ]
    }
}

/// Header of the panel: what the app does and the shortcut that does it.
struct StatusMenuHeader {
    var title: String
    var subtitle: String
    var keys: [String]
}

// MARK: - Rendered formula

/// 한 행에 들어갈 크기로 렌더한 수식 이미지. 패널이 열릴 때마다 행이 다시 만들어지므로
/// LaTeX 문자열을 키로 캐시해 두어 반복 렌더링을 피한다.
enum FormulaGlyph {

    final class Entry {
        let image: CGImage
        /// 레티나 2배로 렌더했으므로 화면 크기는 절반.
        let displaySize: NSSize

        init(image: CGImage, displaySize: NSSize) {
            self.image = image
            self.displaySize = displaySize
        }
    }

    static let cache = NSCache<NSString, Entry>()

    /// 투명 배경에 렌더한 뒤 패널 글자색으로 칠해 다크 패널 위에서 읽히게 한다.
    static func prepared(_ latex: String) -> Entry? {
        let key = latex as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let output = MiniLatexRenderer.render(latex,
                                              baseSize: 15,
                                              maxWidth: 240,
                                              scale: 2,
                                              background: nil)
        guard var image = output.image, image.width > 0, image.height > 0 else { return nil }
        if let tinted = tinted(image, color: Brand.text.cgColor) { image = tinted }
        let entry = Entry(image: image,
                          displaySize: NSSize(width: CGFloat(image.width) / 2,
                                              height: CGFloat(image.height) / 2))
        cache.setObject(entry, forKey: key)
        return entry
    }

    /// 글리프 알파를 마스크 삼아 색을 덧칠한다. 배경은 투명한 채 유지된다.
    static func tinted(_ image: CGImage, color: CGColor) -> CGImage? {
        guard let context = CGContext(data: nil,
                                      width: image.width,
                                      height: image.height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.draw(image, in: rect)
        context.setBlendMode(.sourceAtop)
        context.setFillColor(color)
        context.fill(rect)
        return context.makeImage()
    }
}

// MARK: - Row

final class StatusMenuRowView: NSView {

    let row: StatusMenuRow
    var onHover: (() -> Void)?
    var onChoose: ((StatusMenuRow, NSView) -> Void)?
    var isSelected = false { didSet { needsDisplay = true } }

    private var hovered = false

    init(row: StatusMenuRow) {
        self.row = row
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        Brand.enforceDark(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.rowHeight(row))
    }

    private static func rowHeight(_ row: StatusMenuRow) -> CGFloat {
        if row.formula != nil { return 36 }
        return row.subtitle == nil ? 32 : 42
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        guard row.isEnabled else { return }
        hovered = true
        needsDisplay = true
        onHover?()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard row.isEnabled else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onChoose?(row, self)
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 6, dy: 1)
        if (hovered || isSelected) && row.isEnabled {
            let path = Brand.rounded(inset, 8)
            (isSelected && !hovered ? Brand.accentAlpha(0.13) : Brand.surfaceHigh).setFill()
            path.fill()
            (isSelected ? Brand.accentAlpha(0.45) : Brand.stroke).setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        let titleColor: NSColor
        switch row.style {
        case .normal: titleColor = row.isEnabled ? Brand.text : Brand.textFaint
        case .accent: titleColor = Brand.accent
        case .muted: titleColor = Brand.textMuted
        case .danger: titleColor = Brand.danger
        }

        // Accessories stack from the right edge: chevron, badge, key chip.
        var cursor = bounds.width - 14
        if row.submenu != nil {
            let chevron = NSBezierPath()
            chevron.lineWidth = 1.6
            chevron.lineCapStyle = .round
            chevron.lineJoinStyle = .round
            let x = cursor - 4
            let y = bounds.midY
            chevron.move(to: NSPoint(x: x - 4, y: y - 4.5))
            chevron.line(to: NSPoint(x: x + 0.5, y: y))
            chevron.line(to: NSPoint(x: x - 4, y: y + 4.5))
            (row.isEnabled ? Brand.textMuted : Brand.textFaint).setStroke()
            chevron.stroke()
            cursor -= 18
        }
        if let badge = row.badge {
            let width = Brand.keycapWidth(badge, font: Brand.Font.mono(10))
            let rect = NSRect(x: cursor - width, y: (bounds.height - 18) / 2, width: width, height: 18)
            Brand.drawKeycap(badge, in: rect, font: Brand.Font.mono(10),
                             fill: Brand.accentAlpha(0.16), textColor: Brand.accent,
                             strokeColor: Brand.accentAlpha(0.4))
            cursor -= width + 6
        }
        if let trailing = row.trailing {
            let width = Brand.keycapWidth(trailing, font: Brand.Font.mono(10.5))
            let rect = NSRect(x: cursor - width, y: (bounds.height - 20) / 2, width: width, height: 20)
            Brand.drawKeycap(trailing, in: rect, font: Brand.Font.mono(10.5),
                             fill: Brand.surface, textColor: Brand.textMuted)
            cursor -= width + 6
        }

        let textX: CGFloat = 12
        let textWidth = max(20, cursor - textX - 8)
        if let formula = row.formula, let entry = FormulaGlyph.prepared(formula) {
            // 렌더된 수식을 행 높이에 맞춰 왼쪽에 그린다. 렌더 실패 시 아래 텍스트로 되돌아간다.
            var size = entry.displaySize
            let maxHeight: CGFloat = 26
            if size.height > maxHeight {
                size = NSSize(width: size.width * maxHeight / size.height, height: maxHeight)
            }
            if size.width > textWidth {
                size = NSSize(width: textWidth, height: size.height * textWidth / size.width)
            }
            let rect = NSRect(x: textX,
                              y: (bounds.height - size.height) / 2,
                              width: size.width,
                              height: size.height)
            let context = NSGraphicsContext.current?.cgContext
            context?.draw(entry.image, in: rect)
        } else if let subtitle = row.subtitle {
            Brand.draw(row.title, font: Brand.Font.strong(12.5), color: titleColor,
                       in: NSRect(x: textX, y: 4, width: textWidth, height: 17))
            Brand.draw(subtitle, font: Brand.Font.caption(10.5), color: Brand.textFaint,
                       in: NSRect(x: textX, y: 21, width: textWidth, height: 15))
        } else {
            Brand.draw(row.title, font: Brand.Font.strong(12.5), color: titleColor,
                       in: NSRect(x: textX, y: 0, width: textWidth, height: bounds.height))
        }
    }
}

// MARK: - Header card

final class StatusMenuHeaderView: NSView {

    private let header: StatusMenuHeader
    private var hovered = false
    var onChoose: (() -> Void)?

    init(header: StatusMenuHeader) {
        self.header = header
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        Brand.enforceDark(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 62) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self,
                                       userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        onChoose?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 6, dy: 2)
        let path = Brand.rounded(rect, 11)
        Brand.accentAlpha(hovered ? 0.20 : 0.12).setFill()
        path.fill()
        Brand.accentAlpha(hovered ? 0.55 : 0.32).setStroke()
        path.lineWidth = 1
        path.stroke()

        Brand.draw(header.title, font: Brand.Font.title(13.5), color: Brand.text,
                   in: NSRect(x: 14, y: 9, width: rect.width - 110, height: 20))

        let font = Brand.Font.mono(10.5)
        let widths = header.keys.map { Brand.keycapWidth($0, font: font) }
        var x = rect.maxX - 12 - widths.reduce(0, +) - CGFloat(max(0, header.keys.count - 1)) * 4
        for (index, key) in header.keys.enumerated() {
            let chip = NSRect(x: x, y: 10, width: widths[index], height: 20)
            Brand.drawKeycap(key, in: chip, font: font,
                             fill: Brand.accentAlpha(0.16), textColor: Brand.accent,
                             strokeColor: Brand.accentAlpha(0.4))
            x += widths[index] + 4
        }

        if !header.subtitle.isEmpty {
            Brand.draw(header.subtitle, font: Brand.Font.caption(10.5), color: Brand.textMuted,
                       in: NSRect(x: 14, y: 32, width: rect.width - 28, height: 16))
        }
    }
}

// MARK: - Content

/// The whole dropdown surface. It is a plain view so the demo mode can render
/// it to a PNG without opening a window.
final class StatusMenuContent: NSView {

    var onCapture: (() -> Void)?
    /// Pointer moved onto a row: opening a submenu is the only side effect a
    /// hover may have. Running the row's action is reserved for a click.
    var onHover: ((StatusMenuRow, NSView) -> Void)?
    var onChoose: ((StatusMenuRow, NSView) -> Void)?
    private(set) var interactiveRows: [StatusMenuRowView] = []

    private let root = NSStackView()

    init(header: StatusMenuHeader?, groups: [[StatusMenuRow]], footer: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: Brand.Metric.menuWidth, height: 200))
        Brand.enforceDark(self)
        translatesAutoresizingMaskIntoConstraints = false
        build(header: header, groups: groups, footer: footer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    private func build(header: StatusMenuHeader?, groups: [[StatusMenuRow]], footer: String) {
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 2
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)

        if let header {
            let headerView = StatusMenuHeaderView(header: header)
            headerView.onChoose = { [weak self] in self?.onCapture?() }
            root.addArrangedSubview(headerView)
            headerView.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        }

        for (groupIndex, rows) in groups.enumerated() {
            if groupIndex > 0 {
                root.addArrangedSubview(spacer(height: 4))
                let line = divider()
                root.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
            }
            for row in rows {
                if row.title.isEmpty {
                    let line = divider()
                    root.addArrangedSubview(line)
                    line.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
                    continue
                }
                let view = StatusMenuRowView(row: row)
                view.onChoose = { [weak self] chosen, anchor in self?.onChoose?(chosen, anchor) }
                view.onHover = { [weak self, weak view] in
                    guard let self, let view else { return }
                    self.onHover?(view.row, view)
                }
                root.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
                interactiveRows.append(view)
            }
        }

        if !footer.isEmpty {
            let footerLabel = NSTextField(labelWithString: footer)
            footerLabel.font = Brand.Font.caption(10)
            footerLabel.textColor = Brand.textFaint
            footerLabel.translatesAutoresizingMaskIntoConstraints = false
            let container = NSView()
            container.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(footerLabel)
            NSLayoutConstraint.activate([
                footerLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
                footerLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
                footerLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
            ])
            root.addArrangedSubview(container)
            container.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        }

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    private func spacer(height: CGFloat) -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }

    private func divider() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        let line = BrandHairline()
        line.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            line.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            container.heightAnchor.constraint(equalToConstant: 9),
        ])
        return container
    }

    override func draw(_ dirtyRect: NSRect) {
        Brand.drawPanel(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: Brand.Metric.panelRadius)
    }

    /// Height the content needs at the menu width.
    func fittingHeight() -> CGFloat {
        layoutSubtreeIfNeeded()
        return max(80, root.fittingSize.height + 14)
    }
}

// MARK: - Window

/// Borderless panel that can take keyboard focus for Esc/arrow navigation.
final class StatusMenuWindow: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) == true { return }
        super.keyDown(with: event)
    }
}

// MARK: - Controller

/// Replaces NSMenu for the status item: a navy panel with drawn rows, hover
/// feedback, a hovered submenu and Esc/arrow/return navigation.
final class StatusMenuPanelController: NSObject, NSWindowDelegate {

    private var panel: StatusMenuWindow?
    private var submenu: StatusMenuWindow?
    private var globalMonitor: Any?
    private var openSubmenuFor: NSView?
    private var selection: Int = -1

    var isVisible: Bool { panel?.isVisible ?? false }

    func present(relativeTo button: NSButton,
                 header: StatusMenuHeader,
                 groups: [[StatusMenuRow]],
                 footer: String,
                 onCapture: @escaping () -> Void) {
        dismiss()

        let content = StatusMenuContent(header: header, groups: groups, footer: footer)
        let size = NSSize(width: Brand.Metric.menuWidth, height: content.fittingHeight())
        content.translatesAutoresizingMaskIntoConstraints = true
        content.frame = NSRect(origin: .zero, size: size)
        content.autoresizingMask = [.width, .height]
        content.onCapture = { [weak self] in
            self?.dismiss()
            onCapture()
        }
        content.onHover = { [weak self] row, anchor in
            guard let self else { return }
            if let children = row.submenu {
                self.showSubmenu(children, anchor: anchor)
            } else {
                self.hideSubmenu()
            }
        }
        content.onChoose = { [weak self] row, anchor in
            guard let self else { return }
            if let children = row.submenu {
                self.showSubmenu(children, anchor: anchor)
            } else if let activate = row.onActivate {
                self.dismiss()
                activate()
            }
        }

        let panel = StatusMenuWindow(contentRect: NSRect(origin: .zero, size: size),
                                     styleMask: [.borderless],
                                     backing: .buffered,
                                     defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = content
        content.frame = NSRect(origin: .zero, size: size)
        panel.delegate = self
        Brand.enforceDark(panel)
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        self.panel = panel

        guard let buttonWindow = button.window else { return }
        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var origin = NSPoint(x: buttonRect.maxX - size.width, y: buttonRect.minY - size.height - 6)
        if let screen = buttonWindow.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            if origin.y < visible.minY + 8 { origin.y = buttonRect.maxY + 6 }
        }
        panel.setFrameOrigin(origin)
        Log.shared.write("menu: open at \(Int(origin.x)),\(Int(origin.y)) \(Int(size.width))x\(Int(size.height))")
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        Log.shared.write("menu: state visible=\(panel.isVisible) activeSpace=\(panel.isOnActiveSpace) active=\(NSApp.isActive)")

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appResignedActive),
                                               name: NSApplication.didResignActiveNotification,
                                               object: nil)
    }

    private func hideSubmenu() {
        openSubmenuFor = nil
        submenu?.orderOut(nil)
        submenu = nil
    }

    private func showSubmenu(_ rows: [StatusMenuRow], anchor: NSView) {
        if openSubmenuFor === anchor, let submenu, submenu.isVisible { return }
        openSubmenuFor = anchor

        let content = StatusMenuContent(header: nil, groups: [rows], footer: "")
        content.onChoose = { [weak self] row, _ in
            guard let self else { return }
            self.dismiss()
            row.onActivate?()
        }
        let height = content.fittingHeight()
        let size = NSSize(width: 300, height: height)
        content.frame = NSRect(origin: .zero, size: size)

        let window = submenu ?? StatusMenuWindow(contentRect: NSRect(origin: .zero, size: size),
                                                 styleMask: [.borderless],
                                                 backing: .buffered,
                                                 defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = content
        Brand.enforceDark(window)

        submenu = window

        guard let base = panel?.frame else { return }
        let anchorFrame = anchor.convert(anchor.bounds, to: nil)
        var origin = NSPoint(x: base.maxX - 6, y: base.maxY - anchorFrame.maxY - 6)
        if let screen = NSScreen.screens.first(where: { $0.frame.intersects(base) }) {
            let visible = screen.visibleFrame
            if origin.x + size.width > visible.maxX - 8 {
                origin.x = base.minX + 6 - size.width + 6
            }
            origin.y = max(visible.minY + 8, min(origin.y, visible.maxY - size.height - 8))
        }
        window.setFrameOrigin(origin)
        window.orderFront(nil)
    }

    func dismiss() {
        Log.shared.write("menu: dismiss")
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        globalMonitor = nil
        submenu?.orderOut(nil)
        submenu = nil
        openSubmenuFor = nil
        selection = -1
        panel?.orderOut(nil)
        panel = nil
    }

    @objc private func appResignedActive() {
        Log.shared.write("menu: dismiss reason=app-resigned-active")
        dismiss()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) === panel else { return }
        Log.shared.write("menu: dismiss reason=resigned-key")
        dismiss()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53:
            dismiss()
            return true
        case 36, 76:
            activateSelection()
            return true
        case 125:
            moveSelection(1)
            return true
        case 126:
            moveSelection(-1)
            return true
        default:
            break
        }
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers == "," {
            dismiss()
            return true
        }
        if event.keyCode == 12, event.modifierFlags.contains(.command) { // ⌘Q
            dismiss()
            return true
        }
        return false
    }

    /// The rows keyboard navigation walks. The submenu — 최근 변환 — holds the
    /// copy actions, so once it is open the arrows and Enter act on its rows.
    private var activeRows: [StatusMenuRowView] {
        if let submenu, submenu.isVisible,
           let content = submenu.contentView as? StatusMenuContent {
            return content.interactiveRows.filter { $0.row.isEnabled }
        }
        return (panel?.contentView as? StatusMenuContent)?.interactiveRows.filter { $0.row.isEnabled } ?? []
    }

    private func moveSelection(_ delta: Int) {
        let views = activeRows
        guard !views.isEmpty else { return }
        for view in views { view.isSelected = false }
        selection = (selection + delta + views.count) % views.count
        let view = views[selection]
        view.isSelected = true
        if let children = view.row.submenu {
            showSubmenu(children, anchor: view)
        }
    }

    private func activateSelection() {
        let views = activeRows
        guard selection >= 0, selection < views.count else {
            dismiss()
            return
        }
        let view = views[selection]
        if let children = view.row.submenu {
            showSubmenu(children, anchor: view)
            return
        }
        let activate = view.row.onActivate
        dismiss()
        activate?()
    }
}
