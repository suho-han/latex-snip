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
    /// 사용자가 패널을 직접 끌었으면 설정 창을 따라가지 않는다.
    private var userMoved = false
    /// 우리가 옮기는 중인지(이동 알림과 구분).
    private var positioning = false

    private init() {
        let size = PermissionDragPanel.panelSize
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
        delegate = self

        // 시스템 설정 창과 같은 결: 창 배경 머티리얼 + 둥근 모서리 + 얇은 테두리.
        let surface = NSVisualEffectView()
        surface.material = .popover
        surface.blendingMode = .behindWindow
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 12
        surface.layer?.masksToBounds = true
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor
        surface.translatesAutoresizingMaskIntoConstraints = false

        let host = NSView(frame: NSRect(origin: .zero, size: size))
        host.autoresizingMask = [.width, .height]
        host.addSubview(surface)
        contentView = host
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            surface.topAnchor.constraint(equalTo: host.topAnchor),
            surface.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])

        // 설정 창의 묶음 머리글과 같은 모양: 작은 회색 제목 + 목록 상자.
        let header = NSTextField(labelWithString: "화면 기록")
        header.font = .systemFont(ofSize: 11, weight: .semibold)
        header.textColor = .secondaryLabelColor

        let icon = AppDragIconView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let name = NSTextField(labelWithString: "LaTeXSnip")
        name.font = .systemFont(ofSize: 13)
        name.textColor = .labelColor
        name.translatesAutoresizingMaskIntoConstraints = false
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)

        // 목록 행의 스위치와 같은 모양(정보 표시용이라 켜지지 않는다).
        let toggle = NSSwitch()
        toggle.state = .off
        toggle.isEnabled = false
        toggle.translatesAutoresizingMaskIntoConstraints = false

        let rowContent = NSView()
        rowContent.translatesAutoresizingMaskIntoConstraints = false
        for view in [icon, name, toggle] { rowContent.addSubview(view) }
        NSLayoutConstraint.activate([
            rowContent.heightAnchor.constraint(equalToConstant: 44),
            icon.leadingAnchor.constraint(equalTo: rowContent.leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: rowContent.centerYAnchor),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            name.centerYAnchor.constraint(equalTo: rowContent.centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: rowContent.trailingAnchor, constant: -12),
            toggle.centerYAnchor.constraint(equalTo: rowContent.centerYAnchor),
            name.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -8),
        ])

        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.borderType = .noBorder
        box.cornerRadius = 8
        box.fillColor = .controlBackgroundColor
        box.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(rowContent)
        NSLayoutConstraint.activate([
            rowContent.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            rowContent.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            rowContent.topAnchor.constraint(equalTo: box.topAnchor),
            rowContent.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])

        // 안내 문구는 목록 상자 아래에 둔다.
        let hint = NSTextField(wrappingLabelWithString: "이 아이콘을 목록으로 끌어다 놓으세요")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = size.width - 32

        let stack = NSStackView(views: [header, box, hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(4, after: header)
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: surface.bottomAnchor, constant: -12),
            box.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        let close = NSButton(title: "", target: self, action: #selector(closePressed))
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "닫기")
        close.isBordered = false
        close.contentTintColor = .secondaryLabelColor
        close.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(close)
        NSLayoutConstraint.activate([
            close.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -8),
            close.topAnchor.constraint(equalTo: surface.topAnchor, constant: 8),
            close.widthAnchor.constraint(equalToConstant: 16),
            close.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    /// 창 크기(설정 창의 목록 행 + 아래 안내 문구가 들어가는 만큼).
    static let panelSize = NSSize(width: 300, height: 122)

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    /// 시스템 설정(개인정보 보호 및 보안)이 열린 뒤에 부른다. 이미 권한이 있으면
    /// 아무 것도 하지 않는다.
    public static func present(force: Bool = false, onClosed: (() -> Void)? = nil) {
        // force: 데모/스냅샷용. 권한이 이미 있어도 패널을 띄워 자리를 확인한다.
        guard force || !ScreenCapture.isTrusted else { return }
        let panel = shared
        panel.closeHandler = onClosed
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

    /// 시스템 설정 창이 보이면 그 바로 아래(자리가 없으면 옆)에 붙고, 창이 움직이면
    /// 따라간다. 설정 창이 아직 안 떴으면 잠시 뒤 다시 찾는다 — `open` 직후에는
    /// 창이 없어서 한 번만 보고 위치를 정하면 항상 화면 위쪽에 떨어졌다.
    private func followSystemSettings() {
        guard !userMoved else { return }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        guard let settings = PermissionDragPanel.systemSettingsFrame() else {
            if !isVisible { return }
            return
        }
        let origin = PermissionDragPanel.placement(near: settings,
                                                   panel: frame.size,
                                                   screen: screen)
        guard abs(origin.x - frame.minX) > 1 || abs(origin.y - frame.minY) > 1 else { return }
        positioning = true
        setFrameOrigin(origin)
        positioning = false
    }

    /// 순수 계산: 설정 창 **오른쪽 아래**에 붙인다(목록이 있는 오른쪽 변에 맞춤).
    /// 아래 자리가 없으면 창 오른쪽, 그것도 안 되면 왼쪽으로 옮기고, 마지막에 화면
    /// 안으로 밀어 넣는다.
    static func placement(near settings: NSRect, panel: NSSize, screen: NSRect) -> NSPoint {
        let gap: CGFloat = 12
        let inset: CGFloat = 24
        var origin = NSPoint(x: settings.maxX - panel.width - inset,
                             y: settings.minY - panel.height - gap)
        if origin.y < screen.minY + 8 {
            origin = NSPoint(x: settings.maxX + gap,
                             y: settings.maxY - panel.height - 40)
        }
        if origin.x + panel.width > screen.maxX - 8 {
            let left = NSPoint(x: settings.minX - panel.width - gap,
                               y: settings.maxY - panel.height - 40)
            if left.x > screen.minX + 8 { origin = left }
        }
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - panel.width - 8)
        origin.y = min(max(origin.y, screen.minY + 8), screen.maxY - panel.height - 8)
        return origin
    }

    /// 다른 앱(System Settings)의 창 위치는 공개 API 가 없어 창 목록에서 찾는다.
    static func systemSettingsFrame() -> NSRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in list {
            let owner = window[kCGWindowOwnerName as String] as? String ?? ""
            guard owner == "System Settings" else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let rect = NSRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
                              width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            // CGWindow 좌표는 주 화면 기준(top-left 원점)이라 AppKit 좌표로 뒤집는다.
            let screenHeight = NSScreen.screens.first?.frame.maxY ?? 0
            return NSRect(x: rect.minX, y: screenHeight - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    private func startWatching() {
        stopWatching()
        userMoved = false
        followSystemSettings()
        watcher = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            if ScreenCapture.isTrusted {
                Log.shared.write("permission-help: permission granted, closing panel")
                PermissionDragPanel.dismiss()
                return
            }
            self.followSystemSettings()
        }
    }

    private func stopWatching() {
        watcher?.invalidate()
        watcher = nil
    }
}

extension PermissionDragPanel: NSWindowDelegate {
    public func windowDidMove(_ notification: Notification) {
        guard !positioning else { return }
        userMoved = true
    }
}

/// 창 안의 앱 아이콘. 끌면 앱 번들(파일 URL)을 들고 나가므로 시스템 설정의
/// 화면 기록 목록 위에 떨어뜨리면 그 앱이 목록에 추가된다.
final class AppDragIconView: NSImageView, NSDraggingSource {

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // 끌어다 놓는 대상과 같은 아이콘을 보여 준다(설치된 앱이면 앱 아이콘).
        image = NSWorkspace.shared.icon(forFile: PermissionDragPanel.dragFileURL.path)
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
