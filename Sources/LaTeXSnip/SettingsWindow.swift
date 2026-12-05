import AppKit

public extension Notification.Name {
    static let latexSnipHotKeyChanged = Notification.Name("LatexSnipHotKeyChanged")
}

final class SettingsWindowController: NSWindowController {

    convenience init() {
        let controller = SettingsViewController()
        let window = NSWindow(contentViewController: controller)
        window.title = "LaTeXSnip 설정"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
    }
}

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

    private let backendPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let codexPathField = NSTextField()
    private let modelField = NSTextField()
    private let baseURLField = NSTextField()
    private let apiKeyField = NSSecureTextField()
    private let promptView = NSTextView()
    private let recorder = HotKeyRecorderView()
    private let verifyCheck = NSButton(checkboxWithTitle: "두 번 읽어 교차 확인 (느려지지만 지어낸 내용을 잡습니다)", target: nil, action: nil)
    private let scaleCheck = NSButton(checkboxWithTitle: "읽기 전에 2배 확대 (작은 아래첨자·굵은 글씨)", target: nil, action: nil)
    private let nestedCheck = NSButton(checkboxWithTitle: "첨자·위첨자 재읽기 (d^{e^{f}}, T^{k^{l}} 같은 중첩 복구)", target: nil, action: nil)
    private let fracCheck = NSButton(checkboxWithTitle: "중첩 분수는 그림에서 다시 조립", target: nil, action: nil)
    private let boldCheck = NSButton(checkboxWithTitle: "획 두께로 굵은 글씨(\\mathbf) 복구", target: nil, action: nil)
    private let accentCheck = NSButton(checkboxWithTitle: "그림에 없는 악센트(\\(\\dot 등) 제거", target: nil, action: nil)
    private let warmupCheck = NSButton(checkboxWithTitle: "시작할 때 모델 미리 데우기 (첫 캡처가 빨라집니다)", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let updateRepoField = NSTextField()
    private let updateRemoteField = NSTextField()
    private let updateCheckCheck = NSButton(checkboxWithTitle: "주기적으로 원격에 새 커밋 확인 (git fetch 만)", target: nil, action: nil)
    private let updateApplyCheck = NSButton(checkboxWithTitle: "자동 업데이트 (새 커밋이 있으면 다시 빌드해 앱 재실행)", target: nil, action: nil)
    private let updateIntervalPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let updateStatusLabel = NSTextField(labelWithString: "")
    /// Minutes; index-matched with the popup titles below.
    private let updateIntervals = [1, 15, 60, 360, 1440]
    private let updateIntervalTitles = ["1분", "15분", "1시간", "6시간", "1일"]

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 700))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()
        loadValues()
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        field.font = .systemFont(ofSize: 12)
        field.textColor = .secondaryLabelColor
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 96).isActive = true
        return field
    }

    private func row(_ title: String, _ control: NSView) -> NSStackView {
        let stack = NSStackView(views: [label(title), control])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.alignment = .firstBaseline
        return stack
    }

    private func buildUI() {
        backendPopup.removeAllItems()
        backendPopup.addItems(withTitles: RecognizerBackend.allCases.map { $0.title })
        backendPopup.target = self
        backendPopup.action = #selector(backendChanged)

        codexPathField.placeholderString = "/opt/homebrew/bin/codex"
        modelField.placeholderString = "gpt-4.1-mini"
        baseURLField.placeholderString = "https://api.openai.com/v1"
        apiKeyField.placeholderString = "sk-..."
        for field in [codexPathField, modelField, baseURLField, apiKeyField] {
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true
        }

        let promptScroll = NSScrollView()
        promptScroll.hasVerticalScroller = true
        promptScroll.borderType = .bezelBorder
        promptScroll.translatesAutoresizingMaskIntoConstraints = false
        promptScroll.heightAnchor.constraint(equalToConstant: 96).isActive = true
        promptView.isRichText = false
        promptView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        promptView.autoresizingMask = [.width]
        promptView.isVerticallyResizable = true
        promptScroll.documentView = promptView

        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.heightAnchor.constraint(equalToConstant: 28).isActive = true
        recorder.widthAnchor.constraint(equalToConstant: 180).isActive = true

        let saveButton = NSButton(title: "저장", target: self, action: #selector(save))
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        let permissionButton = NSButton(title: "화면 기록 권한 요청", target: self, action: #selector(requestPermission))
        permissionButton.bezelStyle = .rounded
        let logButton = NSButton(title: "로그 열기", target: self, action: #selector(openLog))
        logButton.bezelStyle = .rounded
        let resetButton = NSButton(title: "기본값으로", target: self, action: #selector(resetDefaults))
        resetButton.bezelStyle = .rounded

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.preferredMaxLayoutWidth = 520

        let buttonRow = NSStackView(views: [saveButton, permissionButton, logButton, resetButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8

        var hintText = "기본은 기기 내 Apple 온디바이스 모델입니다(네트워크 전송 없음, 수식 정확도 높음). 최고 정확도가 필요할 때만 Codex/OpenAI를 직접 선택하세요."
        if !AppleModelStatus.isAvailable {
            hintText = "⚠️ Apple Intelligence가 꺼져 있어 온디바이스 인식이 동작하지 않습니다. 시스템 설정 > Apple Intelligence 및 Siri 에서 켜거나, Codex/OpenAI를 선택하세요. (" + AppleModelStatus.detail + ")"
        }
        let hint = NSTextField(labelWithString: hintText)
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        hint.lineBreakMode = .byWordWrapping
        hint.maximumNumberOfLines = 3
        hint.preferredMaxLayoutWidth = 520

        let advanced = NSStackView(views: [verifyCheck, scaleCheck, nestedCheck, fracCheck, boldCheck, accentCheck, warmupCheck])
        advanced.orientation = .vertical
        advanced.alignment = .leading
        advanced.spacing = 6

        updateRepoField.placeholderString = "~/Projects/latex-snip (비우면 빌드할 때 넣은 경로)"
        updateRepoField.translatesAutoresizingMaskIntoConstraints = false
        updateRepoField.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true
        updateRemoteField.placeholderString = "origin"
        updateRemoteField.translatesAutoresizingMaskIntoConstraints = false
        updateRemoteField.widthAnchor.constraint(equalToConstant: 120).isActive = true
        updateIntervalPopup.removeAllItems()
        updateIntervalPopup.addItems(withTitles: updateIntervalTitles)
        updateCheckCheck.target = self
        updateCheckCheck.action = #selector(updateChecksToggled)
        updateApplyCheck.target = self
        updateApplyCheck.action = #selector(updateChecksToggled)
        updateStatusLabel.font = .systemFont(ofSize: 11)
        updateStatusLabel.textColor = .secondaryLabelColor
        updateStatusLabel.lineBreakMode = .byWordWrapping
        updateStatusLabel.maximumNumberOfLines = 3
        updateStatusLabel.preferredMaxLayoutWidth = 520

        let updateNowButton = NSButton(title: "지금 확인", target: self, action: #selector(checkUpdateNow))
        updateNowButton.bezelStyle = .rounded
        let updateSection = NSStackView(views: [updateCheckCheck, updateApplyCheck, updateNowButton])
        updateSection.orientation = .vertical
        updateSection.alignment = .leading
        updateSection.spacing = 6

        let stack = NSStackView(views: [
            row("인식 엔진", backendPopup),
            row("codex 경로", codexPathField),
            row("모델", modelField),
            row("Base URL", baseURLField),
            row("API 키", apiKeyField),
            row("단축키", recorder),
            row("프롬프트", promptScroll),
            row("인식", advanced),
            row("업데이트 소스", updateRepoField),
            row("원격", updateRemoteField),
            row("확인 주기", updateIntervalPopup),
            row("업데이트", updateSection),
            buttonRow,
            hint,
            updateStatusLabel,
            statusLabel,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        // The window is fixed size and the form keeps growing, so the form
        // scrolls instead of running off the bottom edge.
        let content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = content
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
    }

    private func loadValues() {
        backendPopup.selectItem(at: RecognizerBackend.allCases.firstIndex(of: settings.backend) ?? 0)
        codexPathField.stringValue = settings.codexPath
        modelField.stringValue = settings.openAIModel
        baseURLField.stringValue = settings.openAIBaseURL
        apiKeyField.stringValue = settings.openAIKey
        promptView.string = settings.prompt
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
        statusLabel.stringValue = "화면 기록 권한: " + (trusted ? "허용됨" : "없음 — 권한을 켠 뒤 앱을 재실행하세요")
        statusLabel.textColor = trusted ? .secondaryLabelColor : .systemRed
    }

    private func updateUpdateStatus() {
        var text = settings.updateLastSummary.isEmpty ? "아직 확인한 적이 없습니다" : settings.updateLastSummary
        if let checked = settings.updateLastCheckedAt {
            let formatter = DateFormatter()
            formatter.dateFormat = "MM-dd HH:mm"
            text += " (마지막 확인 " + formatter.string(from: checked) + ")"
        }
        if let source = UpdateScheduler.shared.source {
            let branch = source.branch.isEmpty ? "현재 브랜치" : source.branch
            text += "\n소스: " + source.repoPath + " → " + source.remote + "/" + branch
        } else {
            text += "\n소스: 찾지 못했습니다 — 저장소 경로를 지정하거나 저장소 안에서 다시 빌드하세요"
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

    private func updateFieldStates() {
        let backend = RecognizerBackend.allCases[max(0, backendPopup.indexOfSelectedItem)]
        codexPathField.isEnabled = backend == .codex
        modelField.isEnabled = backend == .openai
        baseURLField.isEnabled = backend == .openai
        apiKeyField.isEnabled = backend == .openai
    }

    @objc private func backendChanged() { updateFieldStates() }

    @objc private func save() {
        if backendPopup.indexOfSelectedItem >= 0 {
            settings.backend = RecognizerBackend.allCases[backendPopup.indexOfSelectedItem]
        }
        settings.codexPath = codexPathField.stringValue
        settings.openAIModel = modelField.stringValue
        settings.openAIBaseURL = baseURLField.stringValue
        settings.openAIKey = apiKeyField.stringValue
        settings.prompt = promptView.string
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
        if settings === SettingsStore.shared { UpdateScheduler.shared.start() }
    }
}

/// Captures a modifier+key combination for the global hot key.
final class HotKeyRecorderView: NSView {
    var keyCode: UInt32 = 37 { didSet { needsDisplay = true } }
    var modifiers: UInt32 = HotKeyNames.cmd | HotKeyNames.option | HotKeyNames.control { didSet { needsDisplay = true } }

    private var recording = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        recording = true
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.15) : NSColor.quaternaryLabelColor.withAlphaComponent(0.25)).setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()

        let text: String
        if recording {
            text = "키를 누르세요 (Esc: 취소)"
        } else {
            text = HotKeyNames.describe(keyCode: keyCode, modifiers: modifiers)
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: recording ? NSColor.controlAccentColor : NSColor.labelColor,
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                  withAttributes: attributes)
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 {
            recording = false
            needsDisplay = true
            return
        }
        var mask: UInt32 = 0
        if event.modifierFlags.contains(.control) { mask |= HotKeyNames.control }
        if event.modifierFlags.contains(.option) { mask |= HotKeyNames.option }
        if event.modifierFlags.contains(.shift) { mask |= HotKeyNames.shift }
        if event.modifierFlags.contains(.command) { mask |= HotKeyNames.cmd }
        guard mask != 0 else {
            NSSound.beep()
            return
        }
        keyCode = UInt32(event.keyCode)
        modifiers = mask
        recording = false
        needsDisplay = true
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        needsDisplay = true
        return true
    }
}
