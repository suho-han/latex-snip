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

    /// Demo harness hook (--demo-settings --engine <name>): selects, saves nothing.
    func showEngine(_ backend: RecognizerBackend) {
        contentController?.selectEngine(backend)
    }

    /// Demo harness hook (--demo-settings --advanced).
    func showAdvancedSection() {
        contentController?.setAdvancedVisible(true)
    }

    /// Demo harness hook (--demo-settings --notes-file <path>): renders the
    /// notes box with given text so a snapshot needs no live release check.
    func showReleaseNotesForDemo(_ text: String) {
        contentController?.setDemoReleaseNotes(text)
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
        // The window is reused: a check may have run while it was closed, so the
        // notes and the last result are re-read as it opens.
        contentController?.refreshForDisplay()
        window?.center()
        window?.makeKeyAndOrderFront(sender)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Settings

final class SettingsViewController: NSViewController {
    private let settings: SettingsStore
    private let modelStore: Pix2TextModelStore
    private var modelObserver: NSObjectProtocol?

    /// Asks the CLI at this path whether it is signed in (blocking).
    private let codexState: (String) -> CodexLogin.State

    init(settings: SettingsStore = .shared, modelStore: Pix2TextModelStore = .shared,
         codexState: @escaping (String) -> CodexLogin.State = { CodexLogin(path: $0).state() }) {
        self.settings = settings
        self.codexState = codexState
        self.modelStore = modelStore
        super.init(nibName: nil, bundle: nil)
    }

    deinit {
        if let modelObserver { NotificationCenter.default.removeObserver(modelObserver) }
        codexPoll?.invalidate()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Exposed so a test can exercise the same path the Save button uses.
    func saveForTesting() { save() }

    /// Same as clicking the segment (tests and the snapshot harness).
    func selectEngine(_ backend: RecognizerBackend) {
        guard let index = RecognizerBackend.allCases.firstIndex(of: backend) else { return }
        engineSegment.selectedIndex = index
    }

    // Controls. The nested `field`/`popup` names are what the rest of the class
    // (and the tests) read values from.
    private let engineSegment = BrandSegmented(items: RecognizerBackend.allCases.map(\.shortTitle))
    private let codexPathField = NSTextField()
    private let modelField = NSTextField()
    private let baseURLField = NSTextField()
    private let apiKeyField = NSSecureTextField()
    private let promptArea = BrandTextArea(height: 128)
    private let recorder = BrandHotKeyRecorder()
    private let statusLabel = NSTextField(labelWithString: "")
    private let updateFeedLabel = BrandValueLabel()
    private let releaseNotesView = BrandNotesView(height: 100)
    private let updateCheckCheck = BrandSwitch(title: "새 버전이 있는지 주기적으로 확인",
                                               subtitle: "새 버전이 있으면 메뉴에서 알려드립니다")
    private let updateApplyCheck = BrandSwitch(title: "새 버전 자동 적용",
                                               subtitle: "릴리스에서 받은 앱으로 교체하고 다시 실행합니다")
    private let updateIntervalPopup = BrandPopUp(frame: .zero, pullsDown: false)
    private let updateStatusLabel = NSTextField(labelWithString: "")
    private let permissionPill = BrandPill()
    private let engineHint = NSTextField(labelWithString: "")
    private let footerStatus = NSTextField(labelWithString: "")
    /// Minutes; index-matched with the popup titles below.
    private let updateIntervals = [1, 15, 60, 360, 1440]
    private let updateIntervalTitles = ["1분", "15분", "1시간", "6시간", "1일"]

    /// Where the 「GitHub 저장소」 button sends the browser; a test swaps this.
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Snapshot-only override: shows notes the harness supplied instead of the
    /// ones a real check stored (so a screenshot needs no live check).
    private var demoReleaseNotes: String?

    /// Address, model and key: only the Custom API engine has them.
    private var customAPIRows: [NSView] = []
    private var modelFileRow: NSView?
    private let modelFileLabel = NSTextField(wrappingLabelWithString: "")
    private lazy var modelFileButton = BrandButton(title: "내려받기", weight: .secondary,
                                                   target: self, action: #selector(modelFileAction))
    private var codexLoginRow: NSView?
    private let codexLoginLabel = NSTextField(wrappingLabelWithString: "")
    private lazy var codexLoginButton = BrandButton(title: "로그인", weight: .secondary,
                                                    target: self, action: #selector(codexLoginAction))
    /// nil while the first answer is on its way
    private var codexLogin: CodexLogin.State?
    private var codexCheckRunning = false
    private var codexPoll: Timer?
    /// How `codex login` is started; a test swaps this.
    var startCodexLogin: (String) throws -> Void = { try CodexLogin(path: $0).start() }
    private var advancedTitleView: NSView?
    private var advancedBodyView: NSView?
    private var advancedToggle: BrandButton?
    private var permissionButton: BrandButton?
    private var scrollView: NSScrollView?
    private var advancedVisible = false
    /// Example strips under the behavior headings, keyed by behavior.
    private var demoStrips: [String: BrandDemoStrip] = [:]
    private var behaviorRows: [(key: String, title: String, subtitle: String)] = []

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
        modelObserver = NotificationCenter.default.addObserver(forName: Pix2TextModelStore.didChange,
                                                               object: modelStore, queue: .main) { [weak self] _ in
            self?.updateFieldStates()
        }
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

    /// What an engine still needs, with the one button that provides it.
    private func stateRow(_ title: String, label: NSTextField, button: BrandButton) -> NSView {
        label.font = Brand.Font.body(12)
        label.textColor = Brand.text
        label.isSelectable = false
        label.maximumNumberOfLines = 3
        label.preferredMaxLayoutWidth = 380
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let controls = NSStackView(views: [label, button])
        controls.orientation = .horizontal
        controls.spacing = 10
        controls.alignment = .centerY
        controls.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        return horizontalRow(label: title, control: controls, stretch: false)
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

    /// A behavior that is always on, with the measured example of what it does.
    /// There is no switch: these are the defaults the app ships with, and the
    /// card shows the before/after so the change is visible without a control.
    private func behaviorRow(key: String, title: String, subtitle: String) -> NSView {
        let heading = NSTextField(labelWithString: title)
        heading.font = Brand.Font.title(13)
        heading.textColor = Brand.text
        heading.translatesAutoresizingMaskIntoConstraints = false
        let caption = NSTextField(labelWithString: subtitle)
        caption.font = Brand.Font.caption(11)
        caption.textColor = Brand.textFaint
        caption.lineBreakMode = .byWordWrapping
        caption.maximumNumberOfLines = 2
        caption.preferredMaxLayoutWidth = 560
        caption.translatesAutoresizingMaskIntoConstraints = false
        var views: [NSView] = [heading, caption]
        if let demo = RecognitionDemo.demo(for: key) {
            let strip = BrandDemoStrip(demo: demo)
            strip.set(active: true)
            demoStrips[key] = strip
            views.append(strip)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in views { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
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

    /// Demo harness hook: `--demo-settings --set scale=off` shows the card as it
    /// looked *without* the behavior, which is how its screenshot is captured.
    /// It does not change what the app does — nothing can turn these off.
    func setSwitch(key: String, on: Bool) {
        demoStrips[key]?.set(active: on)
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
        engineSegment.onSelectionChanged = { [weak self] _ in
            self?.updateFieldStates()
            self?.checkCodexLogin()
        }
        engineSegment.translatesAutoresizingMaskIntoConstraints = false
        engineSegment.heightAnchor.constraint(equalToConstant: 32).isActive = true

        for field in [codexPathField, modelField, baseURLField, apiKeyField] {
            field.translatesAutoresizingMaskIntoConstraints = false
        }
        // 경로를 고치면 그 실행 파일의 로그인 상태를 다시 묻는다.
        codexPathField.target = self
        codexPathField.action = #selector(codexPathEdited)
        codexPathField.cell?.sendsActionOnEndEditing = true
        let codexBox = fieldBox(codexPathField, placeholder: "/opt/homebrew/bin/codex")
        let modelBox = fieldBox(modelField, placeholder: "gpt-4.1-mini")
        let baseURLBox = fieldBox(baseURLField, placeholder: "https://api.openai.com/v1")
        let apiKeyBox = fieldBox(apiKeyField, placeholder: "sk-… (로컬 서버는 비워 두어도 됩니다)")

        promptArea.translatesAutoresizingMaskIntoConstraints = false

        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.heightAnchor.constraint(equalToConstant: 38).isActive = true
        recorder.widthAnchor.constraint(equalToConstant: 240).isActive = true

        engineHint.font = Brand.Font.caption(11)
        engineHint.textColor = Brand.textFaint
        engineHint.lineBreakMode = .byWordWrapping
        engineHint.maximumNumberOfLines = 4
        engineHint.preferredMaxLayoutWidth = 640

        // Pix2Text 는 파일 상태, Codex 는 로그인 상태: 한 줄과 버튼 하나.
        let modelFileRowView = stateRow("모델 파일", label: modelFileLabel, button: modelFileButton)
        modelFileRow = modelFileRowView
        let codexLoginRowView = stateRow("로그인", label: codexLoginLabel, button: codexLoginButton)
        codexLoginRow = codexLoginRowView

        // 사용자 화면: 엔진을 고르고, 그 엔진에 필요한 칸만 보인다.
        customAPIRows = [
            fieldRow("주소", baseURLBox),
            fieldRow("모델", modelBox),
            fieldRow("API 키", apiKeyBox),
        ]
        let engineRows: [NSView] = [horizontalRow(label: "엔진", control: engineSegment)]
            + customAPIRows + [modelFileRowView, codexLoginRowView, engineHint]

        // 단축키
        let recorderHint = BrandHintLabel("칸을 클릭한 뒤 원하는 조합을 누르세요. 화면 어디서든 이 키로 캡처가 시작됩니다.")
        let hotKeyRows: [NSView] = [
            horizontalRow(label: "수식 캡처", control: recorder, stretch: false),
            recorderHint,
        ]

        // 인식 동작 — 끄고 켜는 옵션이 아니라 늘 켜져 있는 기본값이다. 각 동작이
        // 실제로 무엇을 바꾸는지 측정 예시로만 보여 준다. 조작할 것이 없고 기본 화면만
        // 길어지므로 아래 고급 영역 안에 접어 둔다.
        behaviorRows = [
            ("verify", "두 번 읽어 교차 확인",
             "반전 이미지로 한 번 더 읽어 지어낸 내용을 잡습니다. 두 판독이 다르면 고르지 않고 알려 줍니다."),
            ("scale", "읽기 전에 2배 확대",
             "작은 아래첨자와 굵은 글씨를 살립니다."),
            ("nest", "첨자·위첨자 재읽기",
             "d^{e^{f}}, T^{k^{l}} 같은 중첩을 복구합니다."),
            ("frac", "중첩 분수는 그림에서 다시 조립",
             "분수 안의 분수를 원본 그림 기준으로 정리합니다."),
            ("bold", "획 두께로 굵은 글씨 복구",
             "그림의 획 두께를 재서 \\mathbf 을 되살립니다."),
            ("accent", "그림에 없는 악센트 제거",
             "모델이 덧붙인 \\(\\dot 등) 악센트를 지웁니다."),
            ("warmup", "시작할 때 모델 미리 데우기",
             "첫 캡처가 빨라집니다(2.4초 → 1.3초)."),
        ]
        let behaviorHint = BrandHintLabel("아래 동작은 모두 늘 켜져 있습니다 — 측정으로 이득이 확인된 기본값이라 끄는 스위치를 두지 않았습니다.")
        var switchRows: [NSView] = [behaviorHint]
        for (index, behavior) in behaviorRows.enumerated() {
            if index > 0 { switchRows.append(divider()) }
            switchRows.append(behaviorRow(key: behavior.key, title: behavior.title, subtitle: behavior.subtitle))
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
        let githubButton = BrandButton(title: "GitHub 저장소", weight: .secondary, target: self, action: #selector(openRepository))
        let updateButtonRow = NSStackView(views: [checkNowButton, githubButton])
        updateButtonRow.orientation = .horizontal
        updateButtonRow.spacing = 8
        updateButtonRow.alignment = .centerY

        // 릴리스 노트: 릴리스가 게시한 그대로 보여 주기만 한다(선택·복사만 가능).
        // 이 창에서 고칠 수 있으면 “무엇이 바뀌었는지”가 앱의 기록이 아니게 된다.
        releaseNotesView.placeholder = "아직 릴리스 노트를 받지 않았습니다 — 「지금 확인」을 누르면 최신 릴리스 노트를 가져옵니다."
        let notesTitle = titleLabel("릴리스 노트", font: Brand.Font.section(), color: Brand.textFaint)
        let notesHint = BrandHintLabel("릴리스가 게시한 글을 그대로 보여 줍니다 — 읽고 복사만 할 수 있습니다. 새 버전을 확인하면 갱신됩니다.")

        let updateRows: [NSView] = [
            updateCheckCheck,
            horizontalRow(label: "확인 주기", control: updateIntervalPopup, stretch: false),
            updateApplyCheck,
            updateStatusLabel,
            notesTitle,
            releaseNotesView,
            notesHint,
            rowContainer(updateButtonRow),
        ]

        // 고급(개발자): 기본 화면에는 나오지 않고 아래 "고급" 버튼으로 연다.
        // 릴리스 피드는 고정값이다 — 사용자가 주소를 잘못 넣으면 업데이트가
        // 엉뚱한 곳을 보게 되므로, 화면에는 보여 주기만 하고 고칠 수 없다
        // (시험은 실행 단위 override 인 `--release-feed` 로만 한다).
        updateFeedLabel.translatesAutoresizingMaskIntoConstraints = false
        updateFeedLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let feedRow = horizontalRow(label: "릴리스 피드", control: updateFeedLabel)

        let logButton = BrandButton(title: "로그 열기", weight: .ghost, target: self, action: #selector(openLog))
        let resetPermissionButton = BrandButton(title: "권한 초기화", weight: .ghost, target: self, action: #selector(resetPermission))
        let tools = NSStackView(views: [logButton, resetPermissionButton])
        tools.orientation = .horizontal
        tools.spacing = 8
        tools.alignment = .centerY

        // 고급 안의 첫 묶음: 인식 동작(늘 켜져 있는 기본값과 그 측정 예시). 조작할 것이 없어 기본
        // 화면에서는 빼고 여기에만 둔다 → 기본 설정은 엔진·단축키·업데이트만 남는다.
        var advancedRows: [NSView] = [
            titleLabel("인식 동작", font: Brand.Font.section(), color: Brand.textFaint),
        ]
        advancedRows.append(contentsOf: switchRows)
        advancedRows.append(divider())
        // 두 번째 묶음: 개발자 설정(프롬프트·경로·릴리스 피드·도구).
        advancedRows.append(titleLabel("개발자 설정", font: Brand.Font.section(), color: Brand.textFaint))
        advancedRows.append(contentsOf: [
            horizontalRow(label: "프롬프트", control: promptArea),
            fieldRow("codex 경로", codexBox),
            divider(),
            feedRow,
            BrandHintLabel("고정값입니다 — 다른 피드로 시험할 때는 `LaTeXSnip --release-feed <url>` 로 실행합니다."),
            divider(),
            rowContainer(tools),
        ])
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
        updateFeedLabel.stringValue = settings.updateFeedURL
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
        showReleaseNotes()
    }

    /// The notes come from the release (stored by the last check), never from
    /// this window: the view is read-only.
    private func showReleaseNotes() {
        releaseNotesView.string = demoReleaseNotes ?? settings.updateLastNotes
    }

    /// Re-reads what a check wrote (summary, release notes) as the window opens.
    func refreshForDisplay() {
        updateUpdateStatus()
        checkCodexLogin()
    }

    /// Persists just the update fields (the "지금 확인" button must not close
    /// the window the way Save does).
    private func saveUpdateFields() {
        // 릴리스 피드는 읽기 전용이라 저장하지 않는다(주소는 --release-feed 로만 바뀐다).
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
        customAPIRows.forEach { $0.isHidden = backend != .openai }
        modelFileRow?.isHidden = backend != .pix2text
        updateModelFileRow()
        codexLoginRow?.isHidden = backend != .codex
        updateCodexLoginRow()
        codexPathField.isEnabled = backend == .codex
        modelField.isEnabled = backend == .openai
        baseURLField.isEnabled = backend == .openai
        apiKeyField.isEnabled = backend == .openai

        var hintText = "기본은 기기 안에서 도는 Apple 모델입니다 — 이미지가 네트워크로 나가지 않습니다."
        if backend == .applemodel, !AppleModelStatus.isAvailable {
            hintText = "⚠️ Apple Intelligence가 꺼져 있어 온디바이스 인식이 동작하지 않습니다. 시스템 설정 > Apple Intelligence 및 Siri 에서 켜거나 다른 엔진을 고르세요. (" + AppleModelStatus.detail + ")"
            engineHint.textColor = Brand.warn
        } else if backend.usesExternalService {
            hintText = externalWarning(for: backend)
            engineHint.textColor = Brand.warn
        } else if backend == .pix2text {
            hintText = pix2textHint()
            engineHint.textColor = Brand.textFaint
        } else {
            engineHint.textColor = Brand.textFaint
        }
        engineHint.stringValue = hintText
    }

    private func externalWarning(for backend: RecognizerBackend) -> String {
        backend == .codex
            ? "⚠️ 캡처한 수식 이미지가 외부(OpenAI)로 전송될 수 있습니다."
            : "⚠️ 캡처한 수식 이미지가 입력한 주소의 서버로 전송될 수 있습니다."
    }

    private func pix2textHint() -> String {
        var text = "인식은 이 Mac 안에서만 합니다 — 이미지가 네트워크로 나가지 않습니다."
        switch modelStore.state {
        case .missing, .failed:
            text += " 모델 파일 없이 저장하면 내려받기(\(Pix2TextModelStore.downloadSizeText))를 시작합니다."
        case .unsupported, .downloading, .installed:
            break
        }
        return text
    }

    private func updateModelFileRow() {
        let text: String
        var button: String?
        switch modelStore.state {
        case .missing:
            text = "모델을 내려받아야 합니다 (\(Pix2TextModelStore.downloadSizeText))"
            button = "내려받기"
        case .downloading(let done):
            text = "내려받는 중 \(Int(done * 100))%"
            button = "취소"
        case .installed:
            text = "설치됨"
        case .failed(let reason):
            text = reason
            button = "다시 시도"
        case .unsupported:
            text = "Apple Silicon Mac 에서만 쓸 수 있습니다"
        }
        show(text, button: button, in: modelFileLabel, modelFileButton)
    }

    private func show(_ text: String, button title: String?, in label: NSTextField, _ button: BrandButton) {
        label.stringValue = text
        button.isHidden = title == nil
        if let title {
            button.title = title
            button.invalidateIntrinsicContentSize()
            button.needsDisplay = true
        }
    }

    // MARK: - Codex login

    private func updateCodexLoginRow() {
        let text: String
        var button: String?
        switch codexLogin {
        case nil:
            text = "확인 중…"
        case .subscription:
            text = "ChatGPT 계정으로 로그인됨"
        case .other:
            text = "ChatGPT 구독이 아닌 방식(API 키 등)으로 로그인됨"
            button = "ChatGPT로 로그인"
        case .loggedOut where codexPoll != nil:
            text = "터미널과 브라우저에서 로그인을 마치면 여기에 표시됩니다"
            button = "다시 열기"
        case .loggedOut:
            text = "로그인되어 있지 않습니다"
            button = "로그인"
        case .missing:
            text = "Codex CLI 를 찾지 못했습니다. 설치하거나 「고급」에서 경로를 확인하세요."
            button = "설치 방법"
        case .failed(let reason):
            text = "로그인 상태를 확인하지 못했습니다: " + reason
            button = "로그인"
        }
        show(text, button: button, in: codexLoginLabel, codexLoginButton)
    }

    /// Only while Codex is the selected engine: nobody else needs its CLI run.
    private func checkCodexLogin() {
        guard selectedBackend() == .codex, !codexCheckRunning else { return }
        codexCheckRunning = true
        let (path, codexState) = (codexPathField.stringValue, self.codexState)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let state = codexState(path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.codexCheckRunning = false
                guard path == self.codexPathField.stringValue else { return self.checkCodexLogin() }
                self.codexLogin = state
                if state == .subscription { self.stopCodexPoll() }
                self.updateCodexLoginRow()
            }
        }
    }

    @objc private func codexPathEdited() {
        codexLogin = nil
        updateCodexLoginRow()
        checkCodexLogin()
    }

    /// The login finishes in another app, so the window asks until it is done.
    private func startCodexPoll() {
        stopCodexPoll()
        let deadline = Date().addingTimeInterval(600)
        codexPoll = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self else { return }
            if Date() > deadline || self.view.window?.isVisible != true || self.selectedBackend() != .codex {
                self.stopCodexPoll()
                self.updateCodexLoginRow()
            } else {
                self.checkCodexLogin()
            }
        }
    }

    private func stopCodexPoll() {
        codexPoll?.invalidate()
        codexPoll = nil
    }

    @objc private func codexLoginAction() {
        if codexLogin == .missing {
            openURL(CodexLogin.installGuide)
            return
        }
        do {
            try startCodexLogin(codexPathField.stringValue)
            startCodexPoll()
            updateCodexLoginRow()
        } catch {
            codexLogin = .failed(error.localizedDescription)
            updateCodexLoginRow()
        }
    }

    /// The path the login button takes (tests).
    func codexLoginForTesting() { codexLoginAction() }

    // MARK: - Actions

    @objc private func modelFileAction() {
        if case .downloading = modelStore.state {
            modelStore.cancelDownload()
        } else {
            modelStore.startDownload()
        }
    }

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
        saveUpdateFields()
        if settings.backend == .pix2text { modelStore.startDownload() }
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

    // MARK: - Repository link

    /// The repository the release channel points at (a fork build links to its
    /// own repository, not to this project).
    var repositoryURL: String {
        let fromFeed = ReleaseFeed.repositoryURL(forAPI: settings.updateFeedURL)
        return fromFeed.isEmpty ? ReleaseFeed.defaultRepositoryURL : fromFeed
    }

    @objc private func openRepository() { openRepositoryForTesting() }

    /// Same path the button takes, so a test can check the address without a
    /// browser window.
    func openRepositoryForTesting() {
        guard let url = URL(string: repositoryURL) else { return }
        openURL(url)
        Log.shared.write("settings: opened the repository \(repositoryURL)")
    }

    /// Snapshot harness hook (`--demo-settings --notes-file <path>`).
    func setDemoReleaseNotes(_ text: String) {
        demoReleaseNotes = text
        showReleaseNotes()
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
        settings.updateFeedURL = ""
        settings.updateAutoCheck = true
        settings.updateAutoApply = false
        settings.updateIntervalMinutes = 360
        loadValues()
        if settings === SettingsStore.shared { UpdateScheduler.shared.start() }
    }
}
