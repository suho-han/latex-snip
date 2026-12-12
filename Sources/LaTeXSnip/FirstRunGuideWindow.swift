import AppKit

/// 첫 실행 안내 창.
///
/// 예전에는 `applicationDidFinishLaunching` 안에서 `NSAlert.runModal()` 을 돌렸다.
/// 이 앱은 `.accessory` 정책이라 실행 직후 활성화되지 않고, 그 상태에서 시작한 모달
/// 세션은 창이 다른 앱 뒤에 깔린 채 **모든 클릭을 삼킨다** — 사용자 눈에는 "처음
/// 켰더니 메뉴 막대 아이콘을 눌러도 아무 일이 없다"로 보인다(실제로 그렇게 보고됐다).
///
/// 그래서 안내는 ① 모달이 아니라 앱을 앞으로 올린 보통 창으로, ② 앱의 다른 화면과
/// 같은 브랜드 패널로 그린다. 안내가 떠 있는 동안에도 상태 아이콘·단축키는 그대로
/// 동작하고, 버튼은 창을 닫은 뒤 할 일만 한다.
public final class FirstRunGuideWindow: NSWindow {

    /// 표지가 떠 있는 동안 유지해야 하는 참조(버튼 target 이자 창 소유자).
    public static let shared = FirstRunGuideWindow()

    private var onPermission: (() -> Void)?
    private var trusted = true
    private var onClose: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "LaTeXSnip 준비 완료")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let primaryButton = BrandButton(title: "시작하기", weight: .primary)
    private let laterButton = BrandButton(title: "나중에", weight: .ghost)
    private var contentStack: NSStackView?

    private init() {
        let width: CGFloat = 430
        super.init(contentRect: NSRect(x: 0, y: 0, width: width, height: 240),
                   styleMask: [.borderless],
                   backing: .buffered,
                   defer: false)
        title = "LaTeXSnip 준비 완료"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        level = .floating
        Brand.enforceDark(self)

        let panel = GuidePanelView()
        panel.translatesAutoresizingMaskIntoConstraints = false
        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 240))
        host.autoresizingMask = [.width, .height]
        host.addSubview(panel)
        contentView = host
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            panel.topAnchor.constraint(equalTo: host.topAnchor),
            panel.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])

        // 헤더: 아이콘 + 제목/부제.
        let mark = BrandMarkView()
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.widthAnchor.constraint(equalToConstant: 34).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 34).isActive = true
        titleLabel.font = Brand.Font.title(16)
        titleLabel.textColor = Brand.text
        let subtitle = NSTextField(labelWithString: "화면 수식 → LaTeX")
        subtitle.font = Brand.Font.caption(11)
        subtitle.textColor = Brand.textFaint
        let titles = NSStackView(views: [titleLabel, subtitle])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 1

        let header = NSStackView(views: [mark, titles])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 10

        bodyLabel.font = Brand.Font.body(12)
        bodyLabel.textColor = Brand.textMuted
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        bodyLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        primaryButton.target = self
        primaryButton.action = #selector(primaryPressed)
        laterButton.target = self
        laterButton.action = #selector(laterPressed)
        let buttons = NSStackView(views: [laterButton, primaryButton])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 8

        let stack = NSStackView(views: [header, bodyLabel, buttons])
        contentStack = stack
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: Brand.Metric.panelPadding + 4),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -(Brand.Metric.panelPadding + 4)),
            stack.topAnchor.constraint(equalTo: panel.topAnchor, constant: Brand.Metric.panelPadding + 4),
            stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -(Brand.Metric.panelPadding + 4)),
            bodyLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    /// Esc 는 "나중에" 와 같다.
    public override func cancelOperation(_ sender: Any?) {
        laterPressed()
    }

    /// 첫 실행 안내를 띄운다. `trusted` 가 false 면 첫 버튼이 권한 안내를 연다.
    @discardableResult
    public static func present(trusted: Bool,
                               shortcut: String,
                               engine: String,
                               permissionLine: String? = nil,
                               hint: String? = nil,
                               onPermission: @escaping () -> Void) -> FirstRunGuideWindow {
        let guide = shared
        guide.trusted = trusted
        guide.onPermission = onPermission

        var lines: [String] = []
        lines.append("단축키 " + shortcut + " 로 화면을 고정하고, 두 번 클릭해 수식을 선택하세요.")
        lines.append("인식 엔진: " + engine)
        if !trusted {
            lines.append(permissionLine ?? "⚠️ 화면 기록 권한이 아직 없습니다. 아래 버튼으로 켠 뒤 앱을 다시 실행하세요.")
        }
        if let hint {
            lines.append(hint)
        }
        guide.bodyLabel.stringValue = lines.joined(separator: "\n")
        guide.primaryButton.title = trusted ? "시작하기" : "권한 설정 열기"
        guide.primaryButton.invalidateIntrinsicContentSize()

        // 메뉴 막대 클릭이 계속 동작하도록 앱을 앞으로 올리고, 모달 세션은 열지 않는다.
        guide.show(title: "LaTeXSnip 준비 완료")
        Log.shared.write("first-run: guide shown (modal=false, trusted=\(trusted))")
        return guide
    }

    /// 알림 한 장(권한 요청 등). 첫 실행 안내와 같은 창을 쓴다 — 앱이 활성화되지
    /// 않은 상태에서 `NSAlert.runModal()` 을 열면 창이 뒤에 깔린 채 클릭만 삼키므로,
    /// 여기서도 모달 세션을 열지 않는다.
    @discardableResult
    public static func presentNotice(title: String,
                                     message: String,
                                     primary: String?,
                                     secondary: String = "나중에",
                                     onPrimary: @escaping () -> Void) -> FirstRunGuideWindow {
        let notice = shared
        notice.trusted = primary != nil
        notice.onPermission = onPrimary
        notice.bodyLabel.stringValue = message
        notice.primaryButton.title = primary ?? ""
        notice.primaryButton.isHidden = primary == nil
        notice.laterButton.title = secondary
        notice.primaryButton.invalidateIntrinsicContentSize()
        notice.show(title: title)
        Log.shared.write("notice: '\(title)' shown (modal=false)")
        return notice
    }

    private func show(title newTitle: String) {
        titleLabel.stringValue = newTitle
        title = newTitle
        NSApp.activate(ignoringOtherApps: true)
        setContentSize(desiredSize())
        contentView?.layoutSubtreeIfNeeded()
        setContentSize(desiredSize())
        center()
        makeKeyAndOrderFront(nil)
    }

    /// 내용 높이에 맞춘 창 크기(폭은 고정 — 본문이 한 줄로 늘어나지 않게).
    private func desiredSize() -> NSSize {
        let inset = (Brand.Metric.panelPadding + 4) * 2
        let fitting = contentStack?.fittingSize.height ?? 160
        return NSSize(width: 430, height: ceil(fitting + inset))
    }

    @objc private func primaryPressed() {
        let action = onPermission
        let needsPermission = !trusted
        dismiss()
        if needsPermission { action?() }
    }

    @objc private func laterPressed() {
        dismiss()
    }

    private func dismiss() {
        orderOut(nil)
        onPermission = nil
    }
}

/// 브랜드 패널 배경만 그리는 컨테이너(창은 투명, 모서리는 여기서 그린다).
private final class GuidePanelView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Brand.drawPanel(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: Brand.Metric.panelRadius)
    }
}
