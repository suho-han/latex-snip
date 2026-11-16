import AppKit

/// Shows the rendered LaTeX of the last conversion right after it was copied.
/// The renderer is the mini LaTeX layout engine, not TeX, so it is labelled as
/// an approximation when unsupported commands were dropped.
public final class PreviewPanel {

    private var panel: PreviewWindow?
    private var hideWorkItem: DispatchWorkItem?

    public init() {}

    public func show(latex: String,
                     near rect: CGRect?,
                     on screen: CGRect?,
                     note: String? = nil,
                     alternative: String? = nil,
                     autoHideAfter: TimeInterval = 8) {
        hideWorkItem?.cancel()
        let panel = ensurePanel()
        renderImage(latex: latex)
        latexLabel.stringValue = latex
        copyBadge.stringValue = "✅ 클립보드에 복사됨"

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

        let item = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + autoHideAfter, execute: item)
    }

    public func hide() {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)
    }

    public func hideIfVisible() {
        if panel?.isVisible == true { hide() }
    }

    private func renderImage(latex: String) {}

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

        let close = NSButton(title: "✕", target: self, action: #selector(closeTapped))
        close.isBordered = false
        close.font = .systemFont(ofSize: 12, weight: .semibold)
        close.contentTintColor = .secondaryLabelColor

        let spacer = NSView()
        let header = NSStackView(views: [copyBadge, spacer, close])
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
        self.panel = panel
        return panel
    }

    @objc private func closeTapped() { hide() }
}

final class PreviewWindow: NSWindow {
    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 440, height: 260),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}
