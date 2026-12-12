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
    /// 설정 창을 한 번이라도 봤는지(닫힘 판정은 그 뒤에만 한다).
    private var sawSettings = false
    /// 설정 창을 연속으로 못 본 횟수 — 창을 닫으면 패널도 닫는다.
    private var settingsMisses = 0
    private var hintLabel: NSTextField?
    private var activationObserver: NSObjectProtocol?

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

        // 시스템 설정 창과 같은 결: 창 바탕색 + 둥근 모서리 + 얇은 테두리.
        // 레이어 대신 직접 그린다 — 오프스크린 스냅샷과 화면이 같게 보이도록.
        let surface = FillView(color: .windowBackgroundColor,
                               cornerRadius: 12,
                               corners: .all,
                               border: NSColor.separatorColor.withAlphaComponent(0.6))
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

        // 목록 행을 **그대로** 옮겨 온다: 목록 바탕색 위에 아이콘·이름·스위치,
        // 그 아래 구분선, 그리고 바깥에 안내 문구.
        let rowBack = FillView(color: .controlBackgroundColor,
                               cornerRadius: 12,
                               corners: [.topLeft, .topRight])
        rowBack.translatesAutoresizingMaskIntoConstraints = false

        let icon = AppDragIconView()
        icon.translatesAutoresizingMaskIntoConstraints = false

        let name = NSTextField(labelWithString: "LaTeXSnip")
        name.font = .systemFont(ofSize: 13)
        name.textColor = .labelColor
        name.translatesAutoresizingMaskIntoConstraints = false

        // 목록 행의 스위치와 똑같이 보이게 두되, 여기서는 켜지지 않는다(누르면
        // 목록에서 직접 켜야 한다고 알려 준다).
        let toggle = NSSwitch()
        toggle.state = .off
        toggle.target = self
        toggle.action = #selector(toggleTapped)
        toggle.translatesAutoresizingMaskIntoConstraints = false

        let separator = FillView(color: NSColor.separatorColor.withAlphaComponent(0.5),
                                 cornerRadius: 0,
                                 corners: [])
        separator.translatesAutoresizingMaskIntoConstraints = false

        let hint = NSTextField(wrappingLabelWithString: "이 아이콘을 목록으로 끌어다 놓으세요 — 켠 뒤에는 다시 시작이 필요합니다")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = size.width - 140
        hintLabel = hint

        let restart = NSButton(title: "다시 시작", target: self, action: #selector(restartPressed))
        restart.bezelStyle = .rounded
        restart.controlSize = .small
        restart.toolTip = "권한을 켠 뒤 앱을 다시 시작합니다"
        restart.translatesAutoresizingMaskIntoConstraints = false

        let close = NSButton(title: "", target: self, action: #selector(closePressed))
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "닫기")
        close.isBordered = false
        close.contentTintColor = .secondaryLabelColor
        close.translatesAutoresizingMaskIntoConstraints = false

        let footer = NSStackView(views: [hint, NSView(), restart, close])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false

        for view in [rowBack, icon, name, toggle, separator, footer] { surface.addSubview(view) }
        NSLayoutConstraint.activate([
            rowBack.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            rowBack.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            rowBack.topAnchor.constraint(equalTo: surface.topAnchor),
            rowBack.heightAnchor.constraint(equalToConstant: PermissionDragPanel.rowHeight),

            icon.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 16),
            icon.centerYAnchor.constraint(equalTo: rowBack.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),

            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14),
            name.centerYAnchor.constraint(equalTo: rowBack.centerYAnchor),

            toggle.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -16),
            toggle.centerYAnchor.constraint(equalTo: rowBack.centerYAnchor),
            name.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -8),

            separator.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 58),
            separator.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -16),
            separator.topAnchor.constraint(equalTo: rowBack.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),

            footer.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12),
            footer.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 8),
            footer.bottomAnchor.constraint(lessThanOrEqualTo: surface.bottomAnchor, constant: -8),
            close.widthAnchor.constraint(equalToConstant: 16),
            close.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    /// 창 크기. 너비는 설정 창 너비를 따라가고(같은 폭으로 이어져 보이게), 높이는
    /// 목록 행(50) + 구분선 + 안내 문구가 들어가는 만큼 고정한다.
    static let panelSize = NSSize(width: 300, height: 92)
    static let panelHeight: CGFloat = 92
    static let rowHeight: CGFloat = 50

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

    /// 이 창의 스위치는 흉내일 뿐이라 상태를 되돌리고 목록에서 켜라고 알려 준다.
    @objc private func toggleTapped(_ sender: NSSwitch) {
        sender.state = .off
        hintLabel?.stringValue = "목록의 LaTeXSnip 스위치를 직접 켜 주세요"
    }

    /// 권한을 켠 뒤 시스템이 요구하는 재시작을 패널에서 바로 한다.
    @objc private func restartPressed() {
        Log.shared.write("permission-help: restart from panel")
        PermissionDragPanel.dismiss()
        AppMaintenance.relaunch()
    }

    /// 시스템 설정 창이 보이면 그 바로 아래(자리가 없으면 옆)에 붙고, 창이 움직이면
    /// 따라간다. 설정 창이 아직 안 떴으면 잠시 뒤 다시 찾는다 — `open` 직후에는
    /// 창이 없어서 한 번만 보고 위치를 정하면 항상 화면 위쪽에 떨어졌다.
    private func followSystemSettings() {
        guard !userMoved else { return }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        guard let settings = PermissionDragPanel.systemSettingsFrame() else {
            // 설정 창을 한 번 본 뒤 사라지면(닫으면) 패널도 함께 닫는다.
            if sawSettings {
                settingsMisses += 1
                if settingsMisses >= 8 {
                    Log.shared.write("permission-help: settings window closed, hiding panel")
                    PermissionDragPanel.dismiss()
                }
            }
            return
        }
        sawSettings = true
        settingsMisses = 0
        // 설정 창과 같은 폭으로 맞춘다 — 창 아래에 이어 붙은 것처럼 보이게.
        let width = max(260, min(settings.width, screen.width - 16))
        if abs(frame.width - width) > 1 {
            setContentSize(NSSize(width: width, height: PermissionDragPanel.panelHeight))
            hintLabel?.preferredMaxLayoutWidth = width - 32
        }
        let origin = PermissionDragPanel.placement(near: settings,
                                                   panel: frame.size,
                                                   screen: screen)
        guard abs(origin.x - frame.minX) > 1 || abs(origin.y - frame.minY) > 1 else { return }
        positioning = true
        setFrameOrigin(origin)
        positioning = false
    }

    /// 순수 계산: 설정 창 **바로 아래**에 같은 폭으로 붙인다(폭이 더 좁으면 오른쪽
    /// 정렬). 아래 자리가 없으면 창 위로 올리고, 마지막에 화면 안으로 밀어 넣는다.
    static func placement(near settings: NSRect, panel: NSSize, screen: NSRect) -> NSPoint {
        let gap: CGFloat = 12
        let inset: CGFloat = 24
        var origin = NSPoint(x: panel.width < settings.width ? settings.maxX - panel.width - inset : settings.minX,
                             y: settings.minY - panel.height - gap)
        if origin.y < screen.minY + 8 {
            let above = settings.maxY + gap
            origin.y = above + panel.height <= screen.maxY - 8 ? above : screen.minY + 8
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
        // 사용자가 설정을 마치고 이 앱으로 돌아오면(메뉴 클릭 등) 도우미는 역할이 끝났다.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            guard let self, self.isVisible else { return }
            Log.shared.write("permission-help: app became active, hiding panel")
            PermissionDragPanel.dismiss()
        }
        userMoved = false
        sawSettings = false
        settingsMisses = 0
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
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
            self.activationObserver = nil
        }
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

/// 목록 바탕·구분선처럼 동적 색을 칠하는 단순 뷰(라이트/다크를 따라간다).
/// 레이어를 쓰지 않고 직접 그려서 오프스크린 스냅샷과 화면이 같게 보인다.
final class FillView: NSView {
    struct Corners: OptionSet {
        let rawValue: Int
        static let topLeft = Corners(rawValue: 1 << 0)
        static let topRight = Corners(rawValue: 1 << 1)
        static let bottomLeft = Corners(rawValue: 1 << 2)
        static let bottomRight = Corners(rawValue: 1 << 3)
        static let all: Corners = [.topLeft, .topRight, .bottomLeft, .bottomRight]
    }

    private let color: NSColor
    private let cornerRadius: CGFloat
    private let corners: Corners
    private let border: NSColor?

    init(color: NSColor, cornerRadius: CGFloat = 0, corners: Corners = [], border: NSColor? = nil) {
        self.color = color
        self.cornerRadius = cornerRadius
        self.corners = corners
        self.border = border
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let path = corners.isEmpty ? NSBezierPath(rect: bounds) : roundedPath()
        color.setFill()
        path.fill()
        if let border {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    /// 지정한 모서리만 둥근 사각형 경로.
    private func roundedPath() -> NSBezierPath {
        let r = cornerRadius
        let b = bounds
        let path = NSBezierPath()
        path.move(to: NSPoint(x: b.minX + (corners.contains(.bottomLeft) ? r : 0), y: b.minY))
        path.line(to: NSPoint(x: b.maxX - (corners.contains(.bottomRight) ? r : 0), y: b.minY))
        if corners.contains(.bottomRight) {
            path.appendArc(withCenter: NSPoint(x: b.maxX - r, y: b.minY + r), radius: r,
                           startAngle: 270, endAngle: 0)
        }
        path.line(to: NSPoint(x: b.maxX, y: b.maxY - (corners.contains(.topRight) ? r : 0)))
        if corners.contains(.topRight) {
            path.appendArc(withCenter: NSPoint(x: b.maxX - r, y: b.maxY - r), radius: r,
                           startAngle: 0, endAngle: 90)
        }
        path.line(to: NSPoint(x: b.minX + (corners.contains(.topLeft) ? r : 0), y: b.maxY))
        if corners.contains(.topLeft) {
            path.appendArc(withCenter: NSPoint(x: b.minX + r, y: b.maxY - r), radius: r,
                           startAngle: 90, endAngle: 180)
        }
        path.line(to: NSPoint(x: b.minX, y: b.minY + (corners.contains(.bottomLeft) ? r : 0)))
        if corners.contains(.bottomLeft) {
            path.appendArc(withCenter: NSPoint(x: b.minX + r, y: b.minY + r), radius: r,
                           startAngle: 180, endAngle: 270)
        }
        path.close()
        return path
    }
}
