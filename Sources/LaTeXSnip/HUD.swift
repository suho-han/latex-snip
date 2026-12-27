import AppKit

/// Small always-on-top status bubble ("인식 중…", "복사됨").
public final class HUD {
    public static let shared = HUD()

    private var panel: NSPanel?
    private var label: NSTextField?
    private var spinner: NSProgressIndicator?
    private var hideWorkItem: DispatchWorkItem?

    private init() {}

    var windowNumber: Int? { panel?.windowNumber }

    public func show(_ text: String, spinning: Bool, near rect: CGRect?, duration: TimeInterval? = nil) {
        hideWorkItem?.cancel()
        let panel = ensurePanel()
        label?.stringValue = text
        if spinning {
            spinner?.startAnimation(nil)
            spinner?.isHidden = false
        } else {
            spinner?.stopAnimation(nil)
            spinner?.isHidden = true
        }

        panel.layoutIfNeeded()
        let size = panel.contentView?.fittingSize ?? CGSize(width: 160, height: 36)
        var origin = CGPoint(x: (NSScreen.main?.frame.midX ?? 0) - size.width / 2,
                             y: (NSScreen.main?.frame.midY ?? 0) - size.height / 2)
        if let rect {
            origin = CGPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 10)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }) {
                origin.x = min(max(origin.x, screen.frame.minX + 8), screen.frame.maxX - size.width - 8)
                if origin.y < screen.frame.minY + 8 {
                    origin.y = rect.maxY + 10
                }
            }
        }
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()

        if let duration {
            let item = DispatchWorkItem { [weak self] in self?.hide() }
            hideWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
        }
    }

    public func update(_ text: String) {
        label?.stringValue = text
    }

    public func hide() {
        hideWorkItem?.cancel()
        spinner?.stopAnimation(nil)
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let container = NSVisualEffectView()
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.masksToBounds = true

        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail

        let stack = NSStackView(views: [spinner, label])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        panel.contentView = container

        self.panel = panel
        self.label = label
        self.spinner = spinner
        return panel
    }
}
