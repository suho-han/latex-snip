import AppKit

/// 화면 기록 권한을 켜는 동안 시스템 설정 옆에 떠 있는 작은 도우미 창.
///
/// 다른 앱들이 하는 방식과 같다: 개인정보 보호 및 보안 창이 열리면 그 아래(또는
/// 옆)에 앱 아이콘을 띄워 두고, 사용자가 **아이콘을 목록으로 끌어다 놓으면** 그
/// 앱이 목록에 추가된다. 목록에 앱을 넣는 일은 시스템만 할 수 있어서, 앱이 할 수
/// 있는 일은 "끌 수 있는 아이콘을 손 닿는 곳에 두는 것"까지다.
///
/// - 모달이 아니고 `.nonactivatingPanel` 이라 시스템 설정의 포커스를 뺏지 않는다.
/// - 권한이 켜지면(0.5초 간격 확인) 스스로 닫힌다.
public final class PermissionDragPanel: NSPanel {

    public static let shared = PermissionDragPanel()

    /// 끌어다 놓을 때 넘기는 것: 이 앱 번들 자신.
    public static var dragFileURL: URL { Bundle.main.bundleURL }

    private var watcher: Timer?
    private var closeHandler: (() -> Void)?

    private init() {
        let size = NSSize(width: 268, height: 96)
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        Brand.enforceDark(self)

        let panel = BrandPanelView()
        panel.translatesAutoresizingMaskIntoConstraints = false
        let host = NSView(frame: NSRect(origin: .zero, size: size))
        host.autoresizingMask = [.width, .height]
        host.addSubview(panel)
        contentView = host
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            panel.topAnchor.constraint(equalTo: host.topAnchor),
            panel.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])

        let icon = AppDragIconView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 52).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 52).isActive = true

        let title = NSTextField(labelWithString: "LaTeXSnip")
        title.font = Brand.Font.title(14)
        title.textColor = Brand.text
        let hint = NSTextField(wrappingLabelWithString: "이 아이콘을 오른쪽 목록으로\n끌어다 놓으세요")
        hint.font = Brand.Font.caption(11)
        hint.textColor = Brand.textMuted
        hint.preferredMaxLayoutWidth = 168

        let texts = NSStackView(views: [title, hint])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2

        let row = NSStackView(views: [icon, texts])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12

        let close = BrandButton(title: "✕", weight: .ghost, target: self, action: #selector(closePressed))
        close.translatesAutoresizingMaskIntoConstraints = false

        panel.addSubview(row)
        panel.addSubview(close)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            row.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: close.leadingAnchor, constant: -8),
            close.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -10),
            close.topAnchor.constraint(equalTo: panel.topAnchor, constant: 8),
        ])
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    /// 시스템 설정(개인정보 보호 및 보안)이 열린 뒤에 부른다. 이미 권한이 있으면
    /// 아무 것도 하지 않는다.
    public static func present(onClosed: (() -> Void)? = nil) {
        guard !ScreenCapture.isTrusted else { return }
        let panel = shared
        panel.closeHandler = onClosed
        panel.positionNearSystemSettings()
        panel.orderFrontRegardless()
        panel.startWatching()
        Log.shared.write("permission-help: drag panel shown")
    }

    public static func dismiss() {
        shared.stopWatching()
        shared.orderOut(nil)
        let handler = shared.closeHandler
        shared.closeHandler = nil
        handler?()
    }

    @objc private func closePressed() {
        PermissionDragPanel.dismiss()
    }

    /// 시스템 설정 창이 보이면 그 바로 아래, 아니면 화면 가운데 위쪽에 둔다.
    private func positionNearSystemSettings() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(x: screen.midX - frame.width / 2, y: screen.maxY - frame.height - 60)
        if let settings = PermissionDragPanel.systemSettingsFrame() {
            origin = NSPoint(x: settings.minX + 24, y: settings.minY - frame.height - 12)
        }
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - frame.width - 8)
        origin.y = min(max(origin.y, screen.minY + 8), screen.maxY - frame.height - 8)
        setFrameOrigin(origin)
    }

    /// 다른 앱(System Settings)의 창 위치는 공개 API 가 없어 창 목록에서 찾는다.
    private static func systemSettingsFrame() -> NSRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in list {
            let owner = window[kCGWindowOwnerName as String] as? String ?? ""
            guard owner == "System Settings" else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let rect = NSRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
                              width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            // CGWindow 좌표는 화면 기준(top-left 원점)이라 AppKit 좌표로 뒤집는다.
            let screenHeight = NSScreen.screens.first?.frame.height ?? 0
            return NSRect(x: rect.minX, y: screenHeight - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    private func startWatching() {
        stopWatching()
        watcher = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if ScreenCapture.isTrusted {
                Log.shared.write("permission-help: permission granted, closing panel")
                PermissionDragPanel.dismiss()
            }
        }
    }

    private func stopWatching() {
        watcher?.invalidate()
        watcher = nil
    }
}

/// 창 안의 앱 아이콘. 끌면 앱 번들(파일 URL)을 들고 나가므로 시스템 설정의
/// 화면 기록 목록 위에 떨어뜨리면 그 앱이 목록에 추가된다.
final class AppDragIconView: NSImageView, NSDraggingSource {

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        image = NSApp.applicationIconImage ?? NSImage(named: NSImage.applicationIconName)
        imageScaling = .scaleProportionallyUpOrDown
        toolTip = "끌어다 놓기"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseDragged(with event: NSEvent) {
        let payload = PermissionDragPanel.dragFileURL
        let item = NSDraggingItem(pasteboardWriter: payload as NSURL)
        let image = self.image ?? NSImage(size: bounds.size)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
