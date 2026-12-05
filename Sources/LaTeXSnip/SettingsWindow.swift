import AppKit

public extension Notification.Name {
    static let latexSnipHotKeyChanged = Notification.Name("LatexSnipHotKeyChanged")
}

// MARK: - Window

/// Borderless window with our own chrome: the panel, header and close button
/// are drawn by the app, not by AppKit's titled window.
final class SettingsWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc closes the panel, like every other sheet.
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

final class SettingsWindowController: NSWindowController {

    // Held so the content controller outlives the window.
    private var contentController: SettingsViewController?

    convenience init() {
        let controller = SettingsViewController()
        _ = controller.view
        let size = NSSize(width: Brand.Metric.settingsWidth, height: Brand.Metric.settingsHeight)
        let window = SettingsWindow(contentRect: NSRect(origin: .zero, size: size),
                                    styleMask: [.borderless],
                                    backing: .buffered,
                                    defer: false)

        // The window gets a plain, fixed-size host view. Handing the window an
        // Auto Layout-managed content view makes AppKit shrink a borderless
        // window to the form's minimum width on every layout pass; the panel is
        // a fixed sheet, so it is pinned to the host instead.
        let host = NSView(frame: NSRect(origin: .zero, size: size))
        host.autoresizingMask = [.width, .height]
        controller.view.translatesAutoresizingMaskIntoConstraints = true
        controller.view.frame = host.bounds
        controller.view.autoresizingMask = [.width, .height]
        host.addSubview(controller.view)
        window.contentView = host
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 640, height: 520)
        window.title = "LaTeXSnip 설정"
        Brand.enforceDark(window)
        window.center()
        self.init(window: window)
        contentController = controller
    }

    /// Demo harness hook (--demo-settings --advanced).
    func showAdvancedSection() {
        contentController?.setAdvancedVisible(true)
    }

    /// Demo harness hook (--demo-settings --set scale=off).
    func setSwitch(key: String, on: Bool) {
        contentController?.setSwitch(key: key, on: on)
    }

    /// Demo harness hook (--demo-settings --focus scale).
    func scrollToDemo(key: String) {
        contentController?.scrollToDemo(key: key)
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.center()
        window?.makeKeyAndOrderFront(sender)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Settings

final class SettingsViewController: NSViewController {
    private let settings: SettingsStore

    init(settings: SettingsStore = .shared) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Exposed so a test can exercise the same path the Save button uses.
    func saveForTesting() { save() }

    // Controls. The nested `field`/`popup` names are what the rest of the class
    // (and the tests) read values from.
    private let engineSegment = BrandSegmented(items: ["Apple 온디바이스", "OpenAI API", "Codex CLI"])
    private let codexPathField = NSTextField()
    private let modelField = NSTextField()
    private let baseURLField = NSTextField()
    private let apiKeyField = NSSecureTextField()
    private let promptArea = BrandTextArea(height: 128)
    private let recorder = BrandHotKeyRecorder()
    private let verifyCheck = BrandSwitch(title: "두 번 읽어 교차 확인",
                                          subtitle: "반전 이미지로 한 번 더 읽어 지어낸 내용을 잡습니다 (느려짐)")
    private let scaleCheck = BrandSwitch(title: "읽기 전에 2배 확대",
                                         subtitle: "작은 아래첨자와 굵은 글씨를 살립니다")
    private let nestedCheck = BrandSwitch(title: "첨자·위첨자 재읽기",
                                          subtitle: "d^{e^{f}}, T^{k^{l}} 같은 중첩을 복구합니다")
    private let fracCheck = BrandSwitch(title: "중첩 분수는 그림에서 다시 조립",
                                        subtitle: "분수 안의 분수를 원본 그림 기준으로 정리합니다")
    private let boldCheck = BrandSwitch(title: "획 두께로 굵은 글씨 복구",
                                        subtitle: "그림의 획 두께로 \\mathbf 을 되살립니다")
    private let accentCheck = BrandSwitch(title: "그림에 없는 악센트 제거",
                                          subtitle: "\\(\\dot 등) 모델이 덧붙인 악센트를 지웁니다")
    private let warmupCheck = BrandSwitch(title: "시작할 때 모델 미리 데우기",
                                          subtitle: "첫 캡처가 빨라집니다")
    private let statusLabel = NSTextField(labelWithString: "")
    private let updateRepoField = NSTextField()
    private let updateRemoteField = NSTextField()
    private let updateCheckCheck = BrandSwitch(title: "새 버전이 있는지 주기적으로 확인",
                                               subtitle: "새 버전이 있으면 메뉴에서 알려드립니다")
    private let updateApplyCheck = BrandSwitch(title: "새 버전 자동 적용",
                                               subtitle: "소스를 내려받아 다시 빌드하고 앱을 재실행합니다")
    private let updateIntervalPopup = BrandPopUp(frame: .zero, pullsDown: false)
    private let updateStatusLabel = NSTextField(labelWithString: "")
    private let permissionPill = BrandPill()
    private let engineHint = NSTextField(labelWithString: "")
    private let footerStatus = NSTextField(labelWithString: "")
    /// Minutes; index-matched with the popup titles below.
    private let updateIntervals = [1, 15, 60, 360, 1440]
    private let updateIntervalTitles = ["1분", "15분", "1시간", "6시간", "1일"]

    private var apiKeyRow: NSView?
    private var advancedTitleView: NSView?
    private var advancedBodyView: NSView?
    private var advancedToggle: BrandButton?
    private var permissionButton: BrandButton?
    private var scrollView: NSScrollView?
    private var advancedVisible = false
    /// Example strips under the recognition switches, keyed by behavior.
    private var demoStrips: [String: BrandDemoStrip] = [:]
    private var demoKeyForToggle: [ObjectIdentifier: String] = [:]
    private var recognitionToggles: [BrandSwitch] = []

    override func loadView() {
        let panel = BrandPanelBackground(frame: NSRect(x: 0, y: 0,
                                                      width: Brand.Metric.settingsWidth,
                                                      height: Brand.Metric.settingsHeight))
        panel.wantsLayer = true
        panel.layer?.cornerRadius = Brand.Metric.panelRadius
        panel.layer?.masksToBounds = true
        preferredContentSize = NSSize(width: Brand.Metric.settingsWidth, height: Brand.Metric.settingsHeight)
        panel.translatesAutoresizingMaskIntoConstraints = true
        panel.autoresizingMask = [.width, .height]
        view = panel
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Brand.enforceDark(view)
        buildUI()
        loadValues()
        refreshDemoStrips()
    }

    override func cancelOperation(_ sender: Any?) {
        view.window?.close()
    }

    // MARK: - Building blocks

    private func titleLabel(_ text: String, font: NSFont = Brand.Font.body(12), color: NSColor = Brand.textMuted) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.alignment = .left
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    private func horizontalRow(label: String,
                               control: NSView,
                               labelWidth: CGFloat = 104,
                               stretch: Bool = true) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        let labelView = titleLabel(label)
        labelView.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        control.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(labelView)
        container.addSubview(control)
        var constraints: [NSLayoutConstraint] = [
            labelView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            labelView.widthAnchor.constraint(equalToConstant: labelWidth),
            labelView.topAnchor.constraint(equalTo: container.topAnchor, constant: 7),
            control.leadingAnchor.constraint(equalTo: labelView.trailingAnchor, constant: 12),
            control.topAnchor.constraint(equalTo: container.topAnchor),
            control.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
        ]
        if stretch {
            constraints.append(control.trailingAnchor.constraint(equalTo: container.trailingAnchor))
        } else {
            constraints.append(control.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        return container
    }

    private func fieldRow(_ label: String, _ box: BrandFieldBox, stretch: Bool = true) -> NSView {
        horizontalRow(label: label, control: box, stretch: stretch)
    }

    private func sectionHeader(_ text: String) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        let tick = NSView()
        tick.wantsLayer = true
        tick.layer?.backgroundColor = Brand.accentAlpha(0.85).cgColor
        tick.layer?.cornerRadius = 1.5
        tick.translatesAutoresizingMaskIntoConstraints = false
        let label = titleLabel(text, font: Brand.Font.section(), color: Brand.textFaint)
        container.addSubview(tick)
        container.addSubview(label)
        NSLayoutConstraint.activate([
            tick.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 2),
            tick.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            tick.widthAnchor.constraint(equalToConstant: 3),
            tick.heightAnchor.constraint(equalToConstant: 11),
            label.leadingAnchor.constraint(equalTo: tick.trailingAnchor, constant: 8),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
        ])
        return container
    }

    private func card(_ rows: [NSView], spacing: CGFloat = 10) -> BrandCard {
        let card = BrandCard()
        card.translatesAutoresizingMaskIntoConstraints = false
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Brand.Metric.cardPadding),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Brand.Metric.cardPadding),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: Brand.Metric.cardPadding),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Brand.Metric.cardPadding),
        ])
        for row in rows {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return card
    }

    /// A recognition switch plus its measured before/after example.
    private func switchRow(_ toggle: BrandSwitch, key: String) -> NSView {
        guard let demo = RecognitionDemo.demo(for: key) else { return toggle }
        let strip = BrandDemoStrip(demo: demo)
        strip.set(active: toggle.state == .on)
        demoStrips[key] = strip
        let stack = NSStackView(views: [toggle, strip])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        strip.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    /// The strips are built before loadValues() sets the switch states, so the
    /// highlight is snapped to the loaded values once everything exists.
    private func refreshDemoStrips() {
        for toggle in recognitionToggles {
            guard let key = demoKeyForToggle[ObjectIdentifier(toggle)] else { continue }
            demoStrips[key]?.set(active: toggle.state == .on)
        }
    }

    @objc private func recognitionToggled(_ sender: BrandSwitch) {
        guard let key = demoKeyForToggle[ObjectIdentifier(sender)] else { return }
        demoStrips[key]?.set(active: sender.state == .on)
    }

    /// Demo harness hook: scrolls the switch's example strip into view.
    func scrollToDemo(key: String) {
        guard let strip = demoStrips[key], let scroll = scrollView, let document = scroll.documentView else {
            return
        }
        view.layoutSubtreeIfNeeded()
        scroll.layoutSubtreeIfNeeded()
        let frame = strip.convert(strip.bounds, to: document)
        let target = max(0, frame.minY - 150)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: target))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// Demo harness hook: --demo-settings --set scale=off
    func setSwitch(key: String, on: Bool) {
        guard let toggle = recognitionToggles.first(where: { demoKeyForToggle[ObjectIdentifier($0)] == key }) else {
            return
        }
        toggle.state = on ? .on : .off
        recognitionToggled(toggle)
    }

    private func fieldBox(_ field: NSTextField, placeholder: String) -> BrandFieldBox {
        let box = BrandFieldBox(field: field)
        box.placeholder = placeholder
        return box
    }

    /// Wraps a horizontal stack so a card's full-width row rule stretches the
    /// container instead of the buttons inside it.
    private func rowContainer(_ inner: NSView) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        inner.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            inner.topAnchor.constraint(equalTo: container.topAnchor),
            inner.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            inner.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
        ])
        return container
    }

    private func divider() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        let line = BrandHairline()
        line.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            line.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            line.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])
        return container
    }

    // MARK: - UI

    private func buildUI() {
        engineSegment.onSelectionChanged = { [weak self] _ in self?.updateFieldStates() }
        engineSegment.translatesAutoresizingMaskIntoConstraints = false
        engineSegment.heightAnchor.constraint(equalToConstant: 32).isActive = true

        for field in [codexPathField, modelField, baseURLField, apiKeyField] {
            field.translatesAutoresizingMaskIntoConstraints = false
        }
        let codexBox = fieldBox(codexPathField, placeholder: "/opt/homebrew/bin/codex")
        let modelBox = fieldBox(modelField, placeholder: "gpt-4.1-mini")
        let baseURLBox = fieldBox(baseURLField, placeholder: "https://api.openai.com/v1")
        let apiKeyBox = fieldBox(apiKeyField, placeholder: "sk-…")

        promptArea.translatesAutoresizingMaskIntoConstraints = false

        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.heightAnchor.constraint(equalToConstant: 38).isActive = true
        recorder.widthAnchor.constraint(equalToConstant: 240).isActive = true

        engineHint.font = Brand.Font.caption(11)
        engineHint.textColor = Brand.textFaint
        engineHint.lineBreakMode = .byWordWrapping
        engineHint.maximumNumberOfLines = 3
        engineHint.preferredMaxLayoutWidth = 560

        // 사용자 화면: 엔진만 고르고, OpenAI 를 고를 때만 키를 묻는다.
        let apiKeyRowView = fieldRow("API 키", apiKeyBox)
        apiKeyRow = apiKeyRowView
        let engineRows: [NSView] = [
            horizontalRow(label: "엔진", control: engineSegment),
            apiKeyRowView,
            engineHint,
        ]

        // 단축키
        let recorderHint = BrandHintLabel("칸을 클릭한 뒤 원하는 조합을 누르세요. 화면 어디서든 이 키로 캡처가 시작됩니다.")
        let hotKeyRows: [NSView] = [
            horizontalRow(label: "수식 캡처", control: recorder, stretch: false),
            recorderHint,
        ]

        // 인식 동작 — 스위치마다 그 동작이 실제로 바꾼 결과를 나란히 보여준다.
        let toggles: [(BrandSwitch, String)] = [
            (verifyCheck, "verify"), (scaleCheck, "scale"), (nestedCheck, "nest"),
            (fracCheck, "frac"), (boldCheck, "bold"), (accentCheck, "accent"),
            (warmupCheck, "warmup"),
        ]
        var switchRows: [NSView] = []
        for (index, pair) in toggles.enumerated() {
            if index > 0 { switchRows.append(divider()) }
            pair.0.target = self
            pair.0.action = #selector(recognitionToggled(_:))
            demoKeyForToggle[ObjectIdentifier(pair.0)] = pair.1
            recognitionToggles.append(pair.0)
            switchRows.append(switchRow(pair.0, key: pair.1))
        }

        // 업데이트: 사용자에게 필요한 것만 (주기 확인, 간격, 지금 확인).
        updateIntervalPopup.removeAllItems()
        updateIntervalPopup.addItems(withTitles: updateIntervalTitles)
        updateIntervalPopup.translatesAutoresizingMaskIntoConstraints = false
        updateCheckCheck.target = self
        updateCheckCheck.action = #selector(updateChecksToggled)
        updateApplyCheck.target = self
        updateApplyCheck.action = #selector(updateChecksToggled)

        updateStatusLabel.font = Brand.Font.caption(11)
        updateStatusLabel.textColor = Brand.textFaint
        updateStatusLabel.lineBreakMode = .byWordWrapping
        updateStatusLabel.maximumNumberOfLines = 3
        updateStatusLabel.preferredMaxLayoutWidth = 560

        let checkNowButton = BrandButton(title: "지금 확인", weight: .secondary, target: self, action: #selector(checkUpdateNow))
        let updateButtonRow = NSStackView(views: [checkNowButton])
        updateButtonRow.orientation = .horizontal
        updateButtonRow.alignment = .centerY

        let updateRows: [NSView] = [
            updateCheckCheck,
            horizontalRow(label: "확인 주기", control: updateIntervalPopup, stretch: false),
            updateStatusLabel,
            rowContainer(updateButtonRow),
        ]

        // 고급(개발자): 기본 화면에는 나오지 않고 아래 "고급" 버튼으로 연다.
        updateRepoField.translatesAutoresizingMaskIntoConstraints = false
        updateRemoteField.translatesAutoresizingMaskIntoConstraints = false
        let repoBox = fieldBox(updateRepoField, placeholder: "~/Projects/latex-snip (비우면 빌드할 때 넣은 경로)")
        let remoteBox = fieldBox(updateRemoteField, placeholder: "origin")
        remoteBox.widthAnchor.constraint(equalToConstant: 160).isActive = true
        updateRemoteField.widthAnchor.constraint(equalToConstant: 138).isActive = true

        let logButton = BrandButton(title: "로그 열기", weight: .ghost, target: self, action: #selector(openLog))
        let updateLogButton = BrandButton(title: "업데이트 로그", weight: .ghost, target: self, action: #selector(openUpdateLog))
        let resetPermissionButton = BrandButton(title: "권한 초기화", weight: .ghost, target: self, action: #selector(resetPermission))
        let tools = NSStackView(views: [logButton, updateLogButton, resetPermissionButton])
        tools.orientation = .horizontal
        tools.spacing = 8
        tools.alignment = .centerY

        let advancedRows: [NSView] = [
            horizontalRow(label: "프롬프트", control: promptArea),
            fieldRow("codex 경로", codexBox),
            fieldRow("모델", modelBox),
            fieldRow("Base URL", baseURLBox),
            divider(),
            fieldRow("저장소 경로", repoBox),
            fieldRow("원격", remoteBox, stretch: false),
            divider(),
            updateApplyCheck,
            divider(),
            rowContainer(tools),
        ]
        let advancedBody = card(advancedRows)
        let advancedTitle = sectionHeader("고급 (개발자)")
        advancedBodyView = advancedBody
        advancedTitleView = advancedTitle

        // Footer: 사용자용 버튼만.
        let resetButton = BrandButton(title: "기본값으로", weight: .ghost, target: self, action: #selector(resetDefaults))
        let saveButton = BrandButton(title: "저장", weight: .primary, target: self, action: #selector(save))
        let advancedButton = BrandButton(title: "고급", weight: .ghost, target: self, action: #selector(toggleAdvanced))
        advancedToggle = advancedButton
        let permissionActionButton = BrandButton(title: "시스템 설정 열기", weight: .secondary,
                                                 target: self, action: #selector(openPrivacySettings))
        permissionButton = permissionActionButton

        let footerButtons = NSStackView(views: [advancedButton, resetButton, permissionActionButton, saveButton])
        footerButtons.orientation = .horizontal
        footerButtons.spacing = 8
        footerButtons.translatesAutoresizingMaskIntoConstraints = false

        permissionPill.translatesAutoresizingMaskIntoConstraints = false
        footerStatus.font = Brand.Font.caption(11)
        footerStatus.textColor = Brand.textFaint
        footerStatus.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.isHidden = true

        // Assemble.
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false

        let sections: [(String, [NSView])] = [
            ("인식 엔진", engineRows),
            ("단축키", hotKeyRows),
            ("인식 동작", switchRows),
            ("업데이트", updateRows),
        ]
        for (title, rows) in sections {
            let header = sectionHeader(title)
            stack.addArrangedSubview(header)
            header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            let body = card(rows)
            stack.addArrangedSubview(body)
            body.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            stack.setCustomSpacing(8, after: header)
        }

        stack.addArrangedSubview(advancedTitle)
        advancedTitle.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.setCustomSpacing(8, after: advancedTitle)
        stack.addArrangedSubview(advancedBody)
        advancedBody.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        advancedTitle.isHidden = true
        advancedBody.isHidden = true

        let content = FlippedContainer()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            // The sheet's width is fixed; pinning the form keeps AppKit from
            // shrinking the window to the form's narrowest fitting width.
            stack.widthAnchor.constraint(equalToConstant: Brand.Metric.settingsWidth - 44),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.documentView = content
        scroll.contentView.postsBoundsChangedNotifications = true
        self.scrollView = scroll

        let header = buildHeader()
        let footer = buildFooter(buttons: footerButtons)
        view.addSubview(header)
        view.addSubview(scroll)
        view.addSubview(footer)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.heightAnchor.constraint(equalToConstant: 66),

            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor),
            content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),

            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 62),
        ])
    }

    private func buildHeader() -> NSView {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false

        let mark = BrandMarkView()
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.widthAnchor.constraint(equalToConstant: 30).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 30).isActive = true

        let title = titleLabel("LaTeXSnip", font: Brand.Font.title(15), color: Brand.text)
        let subtitle = titleLabel("화면 수식 → LaTeX", font: Brand.Font.caption(11), color: Brand.textFaint)

        let titles = NSStackView(views: [title, subtitle])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 1
        titles.translatesAutoresizingMaskIntoConstraints = false

        let close = BrandButton(title: "✕", weight: .ghost, target: self, action: #selector(closeWindow))
        close.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(mark)
        header.addSubview(titles)
        header.addSubview(close)
        let line = BrandHairline()
        line.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(line)
        NSLayoutConstraint.activate([
            mark.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 22),
            mark.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            titles.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 10),
            titles.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            close.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -18),
            close.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            line.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            line.bottomAnchor.constraint(equalTo: header.bottomAnchor),
        ])
        return header
    }

    private func buildFooter(buttons: NSStackView) -> NSView {
        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        let line = BrandHairline()
        line.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(line)
        footer.addSubview(permissionPill)
        footer.addSubview(footerStatus)
        footer.addSubview(buttons)

        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
            line.topAnchor.constraint(equalTo: footer.topAnchor),

            permissionPill.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 22),
            permissionPill.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            footerStatus.leadingAnchor.constraint(equalTo: permissionPill.trailingAnchor, constant: 10),
            footerStatus.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            footerStatus.trailingAnchor.constraint(lessThanOrEqualTo: buttons.leadingAnchor, constant: -12),

            buttons.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -22),
            buttons.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
        ])
        return footer
    }

    @objc private func closeWindow() {
        view.window?.close()
    }

    // MARK: - Values

    private func loadValues() {
        if let index = RecognizerBackend.allCases.firstIndex(of: settings.backend) {
            engineSegment.selectedIndex = index
        }
        codexPathField.stringValue = settings.codexPath
        modelField.stringValue = settings.openAIModel
        baseURLField.stringValue = settings.openAIBaseURL
        apiKeyField.stringValue = settings.openAIKey
        promptArea.string = settings.prompt
        recorder.keyCode = settings.hotKeyCode
        recorder.modifiers = settings.hotKeyModifiers
        verifyCheck.state = settings.verifyRead ? .on : .off
        scaleCheck.state = settings.recognizeScale > 1 ? .on : .off
        nestedCheck.state = (settings.tailFix && settings.nestFix) ? .on : .off
        fracCheck.state = settings.fracFix ? .on : .off
        boldCheck.state = settings.boldFix ? .on : .off
        accentCheck.state = settings.accentFix ? .on : .off
        warmupCheck.state = settings.warmupModel ? .on : .off
        updateRepoField.stringValue = settings.updateRepoPath
        updateRemoteField.stringValue = settings.updateRemote
        updateIntervalPopup.selectItem(at: updateIntervals.firstIndex(of: settings.updateIntervalMinutes) ?? 3)
        updateCheckCheck.state = settings.updateAutoCheck ? .on : .off
        updateApplyCheck.state = settings.updateAutoApply ? .on : .off
        updateApplyCheck.isEnabled = settings.updateAutoCheck
        updateUpdateStatus()
        updateStatus()
        updateFieldStates()
    }

    private func updateStatus() {
        let trusted = ScreenCapture.isTrusted
        permissionPill.text = trusted ? "화면 기록 허용됨" : "화면 기록 꺼짐"
        permissionPill.color = trusted ? Brand.accent : Brand.danger
        permissionPill.invalidateIntrinsicContentSize()
        footerStatus.stringValue = trusted ? "" : "권한을 켠 뒤 앱을 다시 실행하세요"
        footerStatus.textColor = Brand.danger
        permissionButton?.isHidden = trusted
        statusLabel.stringValue = "화면 기록 권한: " + (trusted ? "허용됨" : "없음 — 권한을 켠 뒤 앱을 재실행하세요")
    }

    private func updateUpdateStatus() {
        var text = settings.updateLastUserSummary
        if text.isEmpty {
            // Only a check run by an older build leaves an empty user summary.
            text = "아직 확인하지 않았습니다"
        } else if let checked = settings.updateLastCheckedAt {
            let formatter = DateFormatter()
            formatter.dateFormat = "MM-dd HH:mm"
            text += " · " + formatter.string(from: checked) + " 확인"
        }
        updateStatusLabel.stringValue = text
    }

    /// Persists just the update fields (the "지금 확인" button must not close
    /// the window the way Save does).
    private func saveUpdateFields() {
        settings.updateRepoPath = updateRepoField.stringValue.trimmingCharacters(in: .whitespaces)
        settings.updateRemote = updateRemoteField.stringValue.trimmingCharacters(in: .whitespaces)
        settings.updateAutoCheck = updateCheckCheck.state == .on
        settings.updateAutoApply = updateApplyCheck.state == .on
        let index = max(0, min(updateIntervalPopup.indexOfSelectedItem, updateIntervals.count - 1))
        settings.updateIntervalMinutes = updateIntervals[index]
        // Only the app's own store owns the scheduler; an injected store (tests)
        // must not arm a real timer.
        if settings === SettingsStore.shared { UpdateScheduler.shared.start() }
    }

    @objc private func updateChecksToggled() {
        updateApplyCheck.isEnabled = updateCheckCheck.state == .on
    }

    @objc private func checkUpdateNow() {
        saveUpdateFields()
        updateStatusLabel.stringValue = "확인 중…"
        UpdateScheduler.shared.onReport = { [weak self] report in
            self?.updateUpdateStatus()
            if report.canApply {
                self?.updateStatusLabel.stringValue = report.summary
            }
        }
        DispatchQueue.global(qos: .utility).async {
            UpdateScheduler.shared.checkNow(autoApply: false)
        }
    }

    private func selectedBackend() -> RecognizerBackend {
        let index = max(0, min(engineSegment.selectedIndex, RecognizerBackend.allCases.count - 1))
        return RecognizerBackend.allCases[index]
    }

    /// Only the fields the chosen engine actually uses stay on screen.
    private func updateFieldStates() {
        let backend = selectedBackend()
        apiKeyRow?.isHidden = backend != .openai
        codexPathField.isEnabled = backend == .codex
        modelField.isEnabled = backend == .openai
        baseURLField.isEnabled = backend == .openai
        apiKeyField.isEnabled = backend == .openai

        var hintText = "기본은 기기 안에서 도는 Apple 모델입니다 — 이미지가 네트워크로 나가지 않습니다."
        if backend == .applemodel, !AppleModelStatus.isAvailable {
            hintText = "⚠️ Apple Intelligence가 꺼져 있어 온디바이스 인식이 동작하지 않습니다. 시스템 설정 > Apple Intelligence 및 Siri 에서 켜거나 다른 엔진을 고르세요. (" + AppleModelStatus.detail + ")"
            engineHint.textColor = Brand.warn
        } else if backend.usesExternalService {
            hintText = "선택한 엔진은 수식 이미지를 네트워크로 보냅니다. 기본값으로 되돌리려면 위에서 Apple 온디바이스를 고르세요."
            engineHint.textColor = Brand.textFaint
        } else {
            engineHint.textColor = Brand.textFaint
        }
        engineHint.stringValue = hintText
    }

    // MARK: - Actions

    @objc private func save() {
        let index = max(0, min(engineSegment.selectedIndex, RecognizerBackend.allCases.count - 1))
        settings.backend = RecognizerBackend.allCases[index]
        settings.codexPath = codexPathField.stringValue
        settings.openAIModel = modelField.stringValue
        settings.openAIBaseURL = baseURLField.stringValue
        settings.openAIKey = apiKeyField.stringValue
        settings.prompt = promptArea.string
        settings.hotKeyCode = recorder.keyCode
        settings.hotKeyModifiers = recorder.modifiers
        settings.verifyRead = verifyCheck.state == .on
        settings.recognizeScale = scaleCheck.state == .on ? 2 : 1
        settings.tailFix = nestedCheck.state == .on
        settings.nestFix = nestedCheck.state == .on
        settings.fracFix = fracCheck.state == .on
        settings.boldFix = boldCheck.state == .on
        settings.accentFix = accentCheck.state == .on
        settings.warmupModel = warmupCheck.state == .on
        saveUpdateFields()
        NotificationCenter.default.post(name: .latexSnipHotKeyChanged, object: nil)
        Log.shared.write("settings saved: backend=\(settings.backend.rawValue) hotkey=\(HotKeyNames.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)) update-auto-check=\(settings.updateAutoCheck) update-auto-apply=\(settings.updateAutoApply) interval=\(settings.updateIntervalMinutes)m")
        updateStatus()
        updateUpdateStatus()
        view.window?.close()
    }

    @objc private func requestPermission() {
        _ = ScreenCapture.requestPermission()
        updateStatus()
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(Log.shared.fileURL)
    }

    @objc private func openUpdateLog() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/LaTeXSnip-update.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: Data())
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func resetPermission() {
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.suhohan.LaTeXSnip"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "ScreenCapture", bundleID]
        try? process.run()
        process.waitUntilExit()
        Log.shared.write("permission: tccutil reset ScreenCapture (bundleID) from settings")
        AppMaintenance.relaunch()
    }

    @objc private func openPrivacySettings() {
        _ = ScreenCapture.requestPermission()
        AppMaintenance.openPrivacySettings()
    }

    func setAdvancedVisible(_ visible: Bool) {
        guard visible != advancedVisible else { return }
        toggleAdvanced()
    }

    /// Reveals the developer section (prompt, endpoints, update source, tools).
    @objc private func toggleAdvanced() {
        advancedVisible.toggle()
        advancedTitleView?.isHidden = !advancedVisible
        advancedBodyView?.isHidden = !advancedVisible
        advancedToggle?.title = advancedVisible ? "고급 닫기" : "고급"
        advancedToggle?.invalidateIntrinsicContentSize()
        advancedToggle?.needsDisplay = true
        view.layoutSubtreeIfNeeded()
        scrollView?.layoutSubtreeIfNeeded()
        if advancedVisible, let scroll = scrollView, let document = scroll.documentView {
            let bottom = max(0, document.frame.height - scroll.contentView.bounds.height)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    @objc private func resetDefaults() {
        settings.backend = RecognizerBackend.defaultBackend
        settings.codexPath = SettingsStore.defaultCodexPath()
        settings.openAIModel = "gpt-4.1-mini"
        settings.openAIBaseURL = "https://api.openai.com/v1"
        settings.prompt = SettingsStore.defaultPrompt
        settings.hotKeyCode = SettingsStore.defaultHotKeyCode
        settings.hotKeyModifiers = SettingsStore.defaultHotKeyModifiers
        settings.updateRepoPath = ""
        settings.updateRemote = "origin"
        settings.updateAutoCheck = true
        settings.updateAutoApply = false
        settings.updateIntervalMinutes = 360
        loadValues()
        refreshDemoStrips()
        if settings === SettingsStore.shared { UpdateScheduler.shared.start() }
    }
}
