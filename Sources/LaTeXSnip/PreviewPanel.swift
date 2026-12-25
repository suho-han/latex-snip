import AppKit

/// Shows the rendered LaTeX of the last conversion right after it was copied.
/// The renderer is the mini LaTeX layout engine, not TeX, so it is labelled as
/// an approximation when unsupported commands were dropped.
public final class PreviewPanel {

    /// What actually happened to the clipboard. The panel used to claim
    /// "복사됨" even when nothing was written, which is how a stale clipboard
    /// looked like a wrong formula.
    public enum CopyState {
        case copied
        case failed
    }

    private var panel: PreviewWindow?
    private var hideWorkItem: DispatchWorkItem?
    private var latex = ""
    private var hovered = false

    public init() {}

    public func show(latex: String,
                     near rect: CGRect?,
                     on screen: CGRect?,
                     note: String? = nil,
                     alternative: String? = nil,
                     copyState: CopyState = .copied,
                     autoHideAfter: TimeInterval = 10) {
        hideWorkItem?.cancel()
        self.latex = latex
        let panel = ensurePanel()
        latexLabel.stringValue = latex
        applyCopyState(copyState)

        let rendered = MiniLatexRenderer.render(latex, baseSize: 28, maxWidth: 520, scale: 2)
        if let image = rendered.image {
            imageView.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            imageView.isHidden = false
            let aspect = CGFloat(image.width) / max(CGFloat(image.height), 1)
            let maxWidth: CGFloat = 420
            let maxHeight: CGFloat = 190
            var width = maxWidth
            var height = width / aspect
            if height > maxHeight {
                height = maxHeight
                width = height * aspect
            }
            imageWidth?.constant = max(60, width)
            imageHeight?.constant = max(30, height)
        } else {
            imageView.isHidden = true
            imageWidth?.constant = 200
            imageHeight?.constant = 40
        }

        var notes: [String] = []
        if let note, !note.isEmpty { notes.append(note) }
        if let alternative, !alternative.isEmpty {
            notes.append("두 번째 읽기: " + alternative)
        }
        if !rendered.unknownCommands.isEmpty {
            notes.append("미리보기 근사 — 지원하지 않는 명령: " + rendered.unknownCommands.prefix(6).joined(separator: ", "))
        }
        if notes.isEmpty {
            noteLabel.stringValue = ""
            noteLabel.isHidden = true
        } else {
            noteLabel.stringValue = notes.joined(separator: " · ")
            noteLabel.isHidden = false
        }
        panel.layoutIfNeeded()
        let size = panel.contentView?.fittingSize ?? CGSize(width: 440, height: 260)
        var origin = CGPoint(x: (screen?.midX ?? 0) - size.width / 2, y: (screen?.midY ?? 0) - size.height / 2)
        if let rect {
            origin = CGPoint(x: rect.midX - size.width / 2, y: rect.maxY + 14)
            if let screen {
                origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - size.width - 8)
                if origin.y + size.height > screen.maxY - 8 {
                    origin.y = rect.minY - size.height - 14
                }
            }
        }
        Log.shared.write("preview: shown size=\(Int(size.width))x\(Int(size.height)) image=\(rendered.image.map { "\($0.width)x\($0.height)" } ?? "none") unknown=\(rendered.unknownCommands)")
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        scheduleHide(after: autoHideAfter)
    }

    private func scheduleHide(after seconds: TimeInterval) {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // 포인터가 미리보기 위에 있으면 읽는 중이므로 숨기지 않는다.
            if self.hovered { return }
            self.hide()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func applyCopyState(_ state: CopyState) {
        switch state {
        case .copied:
            copyBadge.stringValue = "✅ 클립보드에 복사됨"
            copyBadge.textColor = .labelColor
        case .failed:
            copyBadge.stringValue = "⚠️ 복사하지 못했습니다 — ‘다시 복사’를 누르세요"
            copyBadge.textColor = .systemOrange
        }
    }

    /// 다시 복사: 버튼·미리보기 클릭·⌘C 어느 쪽으로도.
    @objc func recopy() {
        guard !latex.isEmpty else { return }
        let ok = Clipboard.copy(latex)
        applyCopyState(ok ? .copied : .failed)
        Log.shared.write("preview: recopy=\(ok)")
        if ok { scheduleHide(after: 3) }
    }

    @objc private func recopyTapped() { recopy() }

    func pointerEntered() {
        hovered = true
        hideWorkItem?.cancel()
    }

    func pointerExited() {
        hovered = false
        scheduleHide(after: 4)
    }

    public func hide() {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)
    }

    public func hideIfVisible() {
        if panel?.isVisible == true { hide() }
    }

    /// The panel's content view, used by --demo-ui to snapshot what a person sees.
    var contentView: NSView? { panel?.contentView }
    var windowNumber: Int? { panel?.windowNumber }

    private var imageView = NSImageView()
    private let copyBadge = NSTextField(labelWithString: "")
    private let latexLabel = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(labelWithString: "")
    private var imageWidth: NSLayoutConstraint?
    private var imageHeight: NSLayoutConstraint?

    private func ensurePanel() -> PreviewWindow {
        if let panel { return panel }

        let panel = PreviewWindow()
        panel.level = .floating

        let container = NSVisualEffectView()
        container.material = .popover
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 14
        container.layer?.masksToBounds = true

        copyBadge.font = .systemFont(ofSize: 12, weight: .semibold)
        copyBadge.textColor = .labelColor

        let recopyButton = NSButton(title: "다시 복사", target: self, action: #selector(recopyTapped))
        recopyButton.bezelStyle = .rounded
        recopyButton.controlSize = .small
        recopyButton.font = .systemFont(ofSize: 11, weight: .medium)
        recopyButton.toolTip = "지금 보이는 LaTeX를 클립보드에 다시 씁니다 (⌘C)"

        let close = NSButton(title: "✕", target: self, action: #selector(closeTapped))
        close.isBordered = false
        close.font = .systemFont(ofSize: 12, weight: .semibold)
        close.contentTintColor = .secondaryLabelColor

        let spacer = NSView()
        let header = NSStackView(views: [copyBadge, spacer, recopyButton, close])
        header.orientation = .horizontal
        header.spacing = 8

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 8
        imageView.layer?.backgroundColor = NSColor.white.cgColor

        latexLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        latexLabel.textColor = .secondaryLabelColor
        latexLabel.lineBreakMode = .byTruncatingMiddle
        latexLabel.maximumNumberOfLines = 2
        latexLabel.preferredMaxLayoutWidth = 400

        noteLabel.font = .systemFont(ofSize: 10)
        noteLabel.textColor = .tertiaryLabelColor
        noteLabel.lineBreakMode = .byWordWrapping
        noteLabel.maximumNumberOfLines = 2
        noteLabel.preferredMaxLayoutWidth = 400
        noteLabel.isHidden = true

        let stack = NSStackView(views: [header, imageView, latexLabel, noteLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false

        imageView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        let width = imageView.widthAnchor.constraint(equalToConstant: 300)
        let height = imageView.heightAnchor.constraint(equalToConstant: 100)
        width.isActive = true
        height.isActive = true
        imageWidth = width
        imageHeight = height
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
        ])
        panel.contentView = container
        panel.isMovableByWindowBackground = true
        panel.onCopy = { [weak self] in self?.recopy() }
        panel.onEnter = { [weak self] in self?.pointerEntered() }
        panel.onExit = { [weak self] in self?.pointerExited() }
        self.panel = panel
        return panel
    }

    @objc private func closeTapped() { hide() }
}

/// Borderless preview that can take key focus so ⌘C re-copies, and tells the
/// owner when the pointer rests on it (the auto-hide pauses then).
final class PreviewWindow: NSWindow {
    var onCopy: (() -> Void)?
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    private var tracking: NSTrackingArea?

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 440, height: 260),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        // ⌘C on the preview re-copies: a visible way to fix a wrong copy without
        // re-running the whole snip.
        if event.type == .keyDown, event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "c" {
            onCopy?()
            return
        }
        super.sendEvent(event)
    }

    override func mouseDown(with event: NSEvent) {
        // A click on the panel is "I saw it": keep it on screen while the user
        // reads, but do not swallow the event — dragging the panel by its
        // background must still move it.
        onEnter?()
        super.mouseDown(with: event)
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        installTracking()
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        installTracking()
    }

    /// Tracking lives on the content view, so it is installed once the view is
    /// there (the panel is created before its content is built).
    private func installTracking() {
        guard let view = contentView, tracking == nil else { return }
        let area = NSTrackingArea(rect: view.bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        view.addTrackingArea(area)
        tracking = area
    }
}
