import AppKit

/// Small floating bar shown right under a finished selection:
/// Proceed (convert), Retake (select again), Cancel.
public final class SelectionActionBar {

    public enum Action {
        case proceed
        case retake
        case cancel
    }

    private var panel: ActionBarWindow?
    private var handler: ((Action) -> Void)?

    public init() {}

    public func show(near rect: CGRect, on screen: CGRect, handler: @escaping (Action) -> Void) {
        self.handler = handler
        let panel = ensurePanel()
        panel.layoutIfNeeded()
        let size = panel.contentView?.fittingSize ?? CGSize(width: 300, height: 44)

        var origin = CGPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 12)
        if origin.y < screen.minY + 8 {
            origin.y = min(rect.maxY + 12, screen.maxY - size.height - 8)
        }
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - size.width - 8)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Log.shared.write("actionbar: shown at \(Int(origin.x)),\(Int(origin.y))")
    }

    public func hide() {
        panel?.orderOut(nil)
        handler = nil
    }

    private func emit(_ action: Action) {
        let block = handler
        hide()
        block?(action)
    }

    private func ensurePanel() -> ActionBarWindow {
        if let panel { return panel }

        let panel = ActionBarWindow()
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)

        let container = NSVisualEffectView()
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 12
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor

        let proceed = pill("✅ Proceed", tint: .systemGreen)
        proceed.keyEquivalent = "\r"
        proceed.target = self
        proceed.action = #selector(proceedTapped)

        let retake = pill("🔄 Retake", tint: .systemBlue)
        retake.keyEquivalent = "r"
        retake.target = self
        retake.action = #selector(retakeTapped)

        let cancel = pill("❌ Cancel", tint: .systemRed)
        cancel.keyEquivalent = "\u{1b}"
        cancel.target = self
        cancel.action = #selector(cancelTapped)

        let stack = NSStackView(views: [proceed, retake, cancel])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 9, left: 10, bottom: 9, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        panel.contentView = container
        panel.onEscape = { [weak self] in self?.emit(.cancel) }
        self.panel = panel
        return panel
    }

    private func pill(_ title: String, tint: NSColor) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .rounded
        button.font = .systemFont(ofSize: 13, weight: .medium)
        button.contentTintColor = tint
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    @objc private func proceedTapped() { emit(.proceed) }
    @objc private func retakeTapped() { emit(.retake) }
    @objc private func cancelTapped() { emit(.cancel) }
}

final class ActionBarWindow: NSWindow {
    var onEscape: (() -> Void)?

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 320, height: 44),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
