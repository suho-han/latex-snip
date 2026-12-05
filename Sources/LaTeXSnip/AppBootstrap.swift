import AppKit

public enum AppBootstrap {

    private static var delegate: AppDelegate?

    public static func run() {
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                Log.shared.write("launch: another instance already running, exiting")
                exit(0)
            }
        }

        let app = NSApplication.shared
        let appDelegate = AppDelegate()
        delegate = appDelegate
        app.delegate = appDelegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

public final class AppDelegate: NSObject, NSApplicationDelegate {

    private let settings = SettingsStore.shared
    private var statusItem: NSStatusItem?
    private var settingsWindowController: SettingsWindowController?
    private let menuController = StatusMenuPanelController()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        Log.shared.write("launch: bundle=\(Bundle.main.bundlePath) trusted=\(ScreenCapture.isTrusted) cdhash=\(Diagnostics.cdhash())")
        Log.shared.write("launch: requirement=\(Diagnostics.designatedRequirement()) adhoc-pinned=\(Diagnostics.isAdHocPinnedToCdhash())")
        setupStatusItem()
        registerHotKey()
        Warmup.schedule(settings: settings)
        startUpdateChecks()
        showFirstRunGuideIfNeeded()

        NotificationCenter.default.addObserver(forName: .latexSnipHotKeyChanged, object: nil, queue: .main) { [weak self] _ in
            self?.registerHotKey()
        }


    }

    public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: - Status item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = BrandIcon.statusBarImage()
            image.accessibilityDescription = "LaTeXSnip"
            button.image = image
            button.target = self
            button.action = #selector(toggleMenu(_:))
            button.toolTip = "LaTeXSnip — " + HotKeyNames.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        }
        statusItem = item
        if let button = item.button {
            Log.shared.write("status item: created (hasButton=true, visible=\(button.isHidden == false))")
        } else {
            Log.shared.write("status item: created without button")
        }
    }

    // MARK: - Custom status menu

    @objc private func toggleMenu(_ sender: Any?) {
        guard let button = statusItem?.button else { return }
        if menuController.isVisible {
            menuController.dismiss()
            return
        }
        menuController.present(relativeTo: button,
                               header: menuHeader(),
                               groups: menuGroups(),
                               footer: menuFooter(),
                               onCapture: { [weak self] in self?.capture() })
    }

    private func backendShortTitle() -> String {
        switch settings.backend {
        case .applemodel: return "Apple 온디바이스"
        case .openai: return "OpenAI API"
        case .codex: return "Codex CLI"
        }
    }

    /// The shortcut as individual key chips, in the order macOS shows them.
    private func keyChips() -> [String] {
        var chips: [String] = []
        let modifiers = settings.hotKeyModifiers
        if modifiers & HotKeyNames.control != 0 { chips.append("\u{2303}") }
        if modifiers & HotKeyNames.option != 0 { chips.append("\u{2325}") }
        if modifiers & HotKeyNames.shift != 0 { chips.append("\u{21E7}") }
        if modifiers & HotKeyNames.cmd != 0 { chips.append("\u{2318}") }
        chips.append(HotKeyNames.name(forKeyCode: settings.hotKeyCode))
        return chips
    }

    private func menuHeader() -> StatusMenuHeader {
        var subtitle = "인식 엔진 · " + backendShortTitle()
        if let last = SnipController.shared.lastLatex {
            subtitle = "마지막 결과 · " + last
        }
        if !ScreenCapture.isTrusted {
            subtitle = "화면 기록 권한이 꺼져 있습니다"
        }
        return StatusMenuHeader(title: "수식 캡처", subtitle: subtitle, keys: keyChips())
    }

    private func menuFooter() -> String {
        "LaTeXSnip " + RecognizerBackend.version + " · 단축키와 엔진은 설정에서 바꿉니다"
    }

    private func menuGroups() -> [[StatusMenuRow]] {
        var groups: [[StatusMenuRow]] = []

        var result: [StatusMenuRow] = []
        if let last = SnipController.shared.lastLatex {
            result.append(StatusMenuRow(title: "마지막 결과 복사",
                                        subtitle: last,
                                        onActivate: { [weak self] in self?.copyLastAction() }))
            result.append(StatusMenuRow(title: "마지막 결과 미리보기",
                                        trailing: "P",
                                        onActivate: { [weak self] in self?.previewLastAction() }))
        }
        if let error = SnipController.shared.lastError {
            result.append(StatusMenuRow(title: "최근 오류",
                                        subtitle: String(error.prefix(60)),
                                        style: .danger,
                                        onActivate: { [weak self] in self?.showLogAction() }))
        }
        if let hint = AppleModelStatus.hint, settings.backend == .applemodel {
            result.append(StatusMenuRow(title: "Apple Intelligence 꺼짐",
                                        subtitle: hint,
                                        style: .danger,
                                        onActivate: { [weak self] in self?.openAppleIntelligenceAction() }))
        }
        if !result.isEmpty { groups.append(result) }

        var historyRows: [StatusMenuRow] = []
        let history = settings.history
        if history.isEmpty {
            historyRows.append(StatusMenuRow(title: "아직 변환한 수식이 없습니다", style: .muted, isEnabled: false))
        } else {
            for (index, latex) in history.enumerated() {
                let row = StatusMenuRow(title: latex, trailing: nil, onActivate: { [weak self] in
                    self?.copyHistory(index)
                })
                historyRows.append(row)
            }
        }

        var work: [StatusMenuRow] = [
            StatusMenuRow(title: "최근 변환",
                          badge: history.isEmpty ? nil : String(history.count),
                          submenu: historyRows),
        ]
        if let report = UpdateScheduler.shared.lastReport, report.canApply {
            work.append(StatusMenuRow(title: "업데이트 적용",
                                      subtitle: report.summary,
                                      style: .accent,
                                      onActivate: { [weak self] in self?.applyUpdateAction() }))
        } else {
            let summary = settings.updateLastSummary
            work.append(StatusMenuRow(title: "업데이트 확인",
                                      subtitle: summary.isEmpty ? nil : summary,
                                      onActivate: { [weak self] in self?.checkUpdateAction() }))
        }
        work.append(StatusMenuRow(title: "업데이트 로그 열기",
                                  onActivate: { [weak self] in self?.openUpdateLogAction() }))
        groups.append(work)

        let trusted = ScreenCapture.isTrusted
        groups.append([
            StatusMenuRow(title: "설정", trailing: "\u{2318},", onActivate: { [weak self] in self?.openSettingsAction() }),
            StatusMenuRow(title: "화면 기록 권한",
                          subtitle: trusted ? "허용됨" : "꺼짐 — 켠 뒤 다시 실행하세요",
                          style: trusted ? .muted : .danger,
                          onActivate: { [weak self] in self?.permissionAction() }),
            StatusMenuRow(title: "권한 확인 후 재시작", onActivate: { [weak self] in self?.confirmPermissionAndRelaunch() }),
            StatusMenuRow(title: "권한 초기화(tccutil) 후 재시작", onActivate: { [weak self] in self?.resetPermissionAndRelaunch() }),
            StatusMenuRow(title: "로그 열기", onActivate: { [weak self] in self?.showLogAction() }),
        ])

        groups.append([
            StatusMenuRow(title: "종료", trailing: "\u{2318}Q", style: .muted, onActivate: { NSApp.terminate(nil) }),
        ])
        return groups
    }

    private func copyHistory(_ index: Int) {
        let history = settings.history
        guard index >= 0, index < history.count else { return }
        Clipboard.copy(history[index])
    }

    /// Periodic git check. It only reports unless the user turned auto-update
    /// on, and it never runs while a capture is open.
    private func startUpdateChecks() {
        let scheduler = UpdateScheduler.shared
        scheduler.isIdle = { !SnipController.shared.isCapturing }
        scheduler.onReport = { report in
            Log.shared.write("update: menu shows '" + report.summary + "'")
        }
        scheduler.start()
    }

    private func registerHotKey() {
        let ok = HotKeyCenter.shared.register(keyCode: settings.hotKeyCode,
                                              modifiers: settings.hotKeyModifiers) { [weak self] in
            self?.capture()
        }
        if !ok {
            Log.shared.write("hotkey: registration failed; use the menu bar item instead")
        }
        statusItem?.button?.toolTip = "LaTeXSnip — " + HotKeyNames.describe(keyCode: settings.hotKeyCode,
                                                                            modifiers: settings.hotKeyModifiers)
    }

    /// One short explanation the first time the app runs: what the hotkey is,
    /// whether screen recording is granted, and which engine does the reading.
    private func showFirstRunGuideIfNeeded() {
        guard !settings.hasOnboarded else { return }
        settings.hasOnboarded = true
        let trusted = ScreenCapture.isTrusted
        let alert = NSAlert()
        alert.messageText = "LaTeXSnip 준비 완료"
        var lines: [String] = []
        lines.append("단축키 " + HotKeyNames.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers) + " 로 화면을 고정하고, 두 번 클릭해 수식을 선택하세요.")
        lines.append("인식 엔진: " + settings.backend.title + (settings.backend == .applemodel ? " (기기 안에서 처리, 네트워크 전송 없음)" : " (네트워크 사용)"))
        if !trusted {
            lines.append("⚠️ 화면 기록 권한이 아직 없습니다. 아래 버튼으로 켠 뒤 앱을 다시 실행하세요.")
        }
        if let hint = AppleModelStatus.hint {
            lines.append(hint)
        }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: trusted ? "시작하기" : "권한 설정 열기")
        alert.addButton(withTitle: "나중에")
        if alert.runModal() == .alertFirstButtonReturn, !trusted {
            _ = ScreenCapture.requestPermission()
            openSystemSettingsPrivacy()
        }
    }

    private func capture() {
        SnipController.shared.beginSnipping()
    }

    private func promptForScreenPermission() {
        let alert = NSAlert()
        alert.messageText = "화면 기록 권한이 필요합니다"
        alert.informativeText = "LaTeXSnip은 단축키로 화면을 캡처해 수식을 읽습니다.\n시스템 설정 > 개인정보 보호 및 보안 > 화면 기록에서 LaTeXSnip을 켠 뒤 앱을 다시 실행하세요."
        alert.addButton(withTitle: "권한 요청")
        alert.addButton(withTitle: "나중에")
        if alert.runModal() == .alertFirstButtonReturn {
            _ = ScreenCapture.requestPermission()
            openSystemSettingsPrivacy()
        }
    }

    private func openSystemSettingsPrivacy() {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }

    // MARK: - Actions

    @objc private func captureAction() { capture() }

    @objc private func openAppleIntelligenceAction() {
        AppleModelStatus.openSettings()
    }

    @objc private func copyLastAction() {
        if let last = SnipController.shared.lastLatex {
            Clipboard.copy(last)
        }
    }

    @objc private func previewLastAction() {
        SnipController.shared.showLastPreview()
    }

    @objc private func checkUpdateAction() {
        guard let source = UpdateScheduler.shared.source else {
            showUpdateSourceMissing()
            return
        }
        HUD.shared.show("업데이트 확인 중…", spinning: true, near: nil, duration: 8)
        UpdateScheduler.shared.onReport = { report in
            HUD.shared.show(report.summary, spinning: false, near: nil, duration: report.canApply ? 8 : 3)
        }
        DispatchQueue.global(qos: .utility).async {
            Log.shared.write("update: manual check via menu (repo=\(source.repoPath))")
            UpdateScheduler.shared.checkNow(autoApply: false)
        }
    }

    @objc private func applyUpdateAction() {
        let report = UpdateScheduler.shared.lastReport
        let alert = NSAlert()
        alert.messageText = "업데이트를 적용할까요?"
        alert.informativeText = (report?.summary ?? "새 커밋을 확인한 뒤 적용합니다.") + "\n\n저장소를 fast-forward 하고(로컬 수정이 있으면 중단) 새로 빌드해 /Applications/LaTeXSnip.app 을 교체한 뒤 앱을 다시 실행합니다. 1~2분 걸리고 그동안은 앱을 쓸 수 없습니다."
        alert.addButton(withTitle: "지금 업데이트")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard UpdateScheduler.shared.source != nil else {
            showUpdateSourceMissing()
            return
        }
        HUD.shared.show("업데이트를 시작합니다 — 잠시 뒤 앱이 다시 실행됩니다", spinning: false, near: nil, duration: 6)
        DispatchQueue.global(qos: .utility).async {
            UpdateScheduler.shared.checkNow(autoApply: true)
        }
    }

    @objc private func openUpdateLogAction() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/LaTeXSnip-update.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: Data())
        }
        NSWorkspace.shared.open(url)
    }

    private func showUpdateSourceMissing() {
        let alert = NSAlert()
        alert.messageText = "업데이트 소스를 찾지 못했습니다"
        alert.informativeText = "설정 ▸ 업데이트 소스에 이 앱을 빌드한 git 저장소 경로를 지정하세요.\n예: ~/Projects/latex-snip"
        alert.addButton(withTitle: "설정 열기")
        alert.addButton(withTitle: "닫기")
        if alert.runModal() == .alertFirstButtonReturn { openSettingsAction() }
    }

    @objc private func openSettingsAction() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func permissionAction() {
        if ScreenCapture.isTrusted {
            let alert = NSAlert()
            alert.messageText = "화면 기록 권한이 허용되어 있습니다"
            alert.informativeText = "단축키 " + HotKeyNames.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers) + " 로 캡처할 수 있습니다."
            alert.runModal()
            return
        }
        promptForScreenPermission()
    }

    @objc private func confirmPermissionAndRelaunch() {
        if ScreenCapture.isTrusted {
            Log.shared.write("permission: trusted, relaunching")
            relaunch()
            return
        }
        let alert = NSAlert()
        alert.messageText = "화면 기록 권한이 아직 앱에 전달되지 않았습니다"
        alert.informativeText = """
        시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip을 켠 뒤,
        이 앱을 완전히 종료하고 다시 실행해야 합니다(권한은 실행 중인 프로세스에 즉시 반영되지 않습니다).

        목록에 항목이 여러 개 보이거나 토글이 켜져 있는데도 계속 물어본다면,
        아래 "권한 초기화 후 재시작"을 한 번 실행하세요.
        """
        alert.addButton(withTitle: "시스템 설정 열기")
        alert.addButton(withTitle: "닫기")
        if alert.runModal() == .alertFirstButtonReturn {
            openSystemSettingsPrivacy()
        }
    }

    @objc private func resetPermissionAndRelaunch() {
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.suhohan.LaTeXSnip"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "ScreenCapture", bundleID]
        do {
            try process.run()
            process.waitUntilExit()
            Log.shared.write("permission: tccutil reset ScreenCapture \(bundleID) exited \(process.terminationStatus)")
        } catch {
            Log.shared.write("permission: tccutil failed: \(error.localizedDescription)")
        }
        relaunch()
    }

    private func relaunch() {
        let bundlePath = Bundle.main.bundlePath
        guard bundlePath.hasSuffix(".app") else {
            NSApp.terminate(nil)
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", bundlePath]
        do {
            try process.run()
            Log.shared.write("relaunch: opened \(bundlePath)")
        } catch {
            Log.shared.write("relaunch: failed \(error.localizedDescription)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NSApp.terminate(nil)
        }
    }

    @objc private func showLogAction() {
        NSWorkspace.shared.open(Log.shared.fileURL)
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
