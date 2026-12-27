import AppKit

/// Process-level maintenance the menu and the settings window both need.
public enum AppMaintenance {

    /// 개인정보 보호 및 보안(화면 기록) 창을 연다. 권한이 아직 없으면 목록에 넣을
    /// 수 있도록 앱 아이콘을 끌 수 있는 작은 도우미 창을 그 옆에 띄운다.
    public static func openPrivacySettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) {
                PermissionDragPanel.present()
                return
            }
        }
    }

    public static func relaunch() {
        let bundlePath = Bundle.main.bundlePath
        guard bundlePath.hasSuffix(".app") else {
            NSApp.terminate(nil)
            return
        }
        // The new instance refuses to start while this one is alive ("another
        // instance already running"), so open it only after we are gone: a
        // detached shell waits a moment, then launches the bundle.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.8; /usr/bin/open -n \"\(bundlePath)\""]
        do {
            try process.run()
            Log.shared.write("relaunch: scheduled open \(bundlePath)")
        } catch {
            Log.shared.write("relaunch: failed \(error.localizedDescription)")
        }
        NSApp.terminate(nil)
    }
}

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
        settings.backend.shortTitle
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
        if settings.backend.usesExternalService {
            subtitle += " · 외부 전송 가능"
        }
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
        if let hint = AppleModelStatus.hint, settings.backend == .applemodel {
            result.append(StatusMenuRow(title: "Apple Intelligence 꺼짐",
                                        subtitle: hint,
                                        style: .danger,
                                        onActivate: { [weak self] in self?.openAppleIntelligenceAction() }))
        }
        if settings.backend == .pix2text, let row = modelFileRow() {
            result.append(row)
        }
        if !result.isEmpty { groups.append(result) }

        var historyRows: [StatusMenuRow] = []
        let history = settings.history
        if history.isEmpty {
            historyRows.append(StatusMenuRow(title: "아직 변환한 수식이 없습니다", style: .muted, isEnabled: false))
        } else {
            for (index, latex) in history.enumerated() {
                // 렌더된 수식을 보여주고, 클릭하면 LaTeX 코드를 클립보드에 복사한다.
                let row = StatusMenuRow(title: latex,
                                        formula: latex,
                                        onActivate: { [weak self] in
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
            work.append(StatusMenuRow(title: "업데이트 설치",
                                      subtitle: report.userSummary,
                                      style: .accent,
                                      onActivate: { [weak self] in self?.applyUpdateAction() }))
        } else {
            let summary = settings.updateLastUserSummary
            work.append(StatusMenuRow(title: "업데이트 확인",
                                      subtitle: summary.isEmpty ? nil : summary,
                                      onActivate: { [weak self] in self?.checkUpdateAction() }))
        }
        groups.append(work)

        // 사용자에게 필요한 것만: 설정, 그리고 권한이 없을 때만 그 안내.
        var system: [StatusMenuRow] = [
            StatusMenuRow(title: "설정", trailing: "\u{2318},", onActivate: { [weak self] in self?.openSettingsAction() }),
        ]
        if !ScreenCapture.isTrusted {
            system.append(StatusMenuRow(title: "화면 기록 권한 켜기",
                                        subtitle: "시스템 설정에서 켠 뒤 재시작하세요",
                                        style: .danger,
                                        onActivate: { [weak self] in self?.permissionAction() }))
        }
        groups.append(system)

        // 앱 재시작·종료는 항상 같은 순서로 맨 아래에 둔다(재시작이 종료 위).
        groups.append(StatusMenuRow.appLifecycle(
            restart: { [weak self] in self?.restartAction() },
            quit: { NSApp.terminate(nil) }))
        return groups
    }

    /// Shown while Pix2Text is chosen and its files are not there yet.
    private func modelFileRow() -> StatusMenuRow? {
        let store = Pix2TextModelStore.shared
        switch store.state {
        case .installed:
            return nil
        case .missing:
            return StatusMenuRow(title: "Pix2Text 모델 내려받기",
                                 subtitle: "내려받아야 인식됩니다 (\(Pix2TextModelStore.downloadSizeText))",
                                 onActivate: { store.startDownload() })
        case .failed(let reason):
            return StatusMenuRow(title: "Pix2Text 모델 다시 내려받기",
                                 subtitle: reason,
                                 style: .danger,
                                 onActivate: { store.startDownload() })
        case .downloading(let done):
            return StatusMenuRow(title: "Pix2Text 모델 내려받는 중 \(Int(done * 100))%",
                                 style: .muted,
                                 isEnabled: false)
        case .unsupported:
            return StatusMenuRow(title: "Pix2Text 는 Apple Silicon Mac 에서만 쓸 수 있습니다",
                                 style: .muted,
                                 isEnabled: false)
        }
    }

    private func copyHistory(_ index: Int) {
        let history = settings.history
        guard index >= 0, index < history.count else { return }
        Clipboard.copy(history[index])
    }

    /// Periodic release check. It only reports unless auto-update is on, and it
    /// never runs while a capture is open.
    private func startUpdateChecks() {
        let scheduler = UpdateScheduler.shared
        scheduler.isIdle = { !SnipController.shared.isCapturing }
        scheduler.onReport = { report in
            Log.shared.write("update: menu shows '" + report.summary + "'")
        }
        // An update staged by the previous run either replaced this bundle (the
        // build stamp changed) or it did not (offer the release again).
        scheduler.settlePendingInstall()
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
    ///
    /// 실행 직후 모달을 열면(활성화되지 않은 accessory 앱) 창이 뒤에 깔리고 상태
    /// 아이콘 클릭이 통째로 무시된다 — 그래서 런루프가 돌기 시작한 뒤 비모달 창으로 띄운다.
    private func showFirstRunGuideIfNeeded() {
        guard !settings.hasOnboarded else { return }
        settings.hasOnboarded = true
        let trusted = ScreenCapture.isTrusted
        let shortcut = HotKeyNames.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        let engine = settings.backend.title
        let hint = settings.backend == .applemodel ? AppleModelStatus.hint : nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            FirstRunGuideWindow.present(trusted: trusted,
                                  shortcut: shortcut,
                                  engine: engine,
                                  hint: hint) {
                _ = ScreenCapture.requestPermission()
                AppMaintenance.openPrivacySettings()
            }
        }
    }

    private func capture() {
        SnipController.shared.beginSnipping()
    }

    private func promptForScreenPermission() {
        // 단축키는 앱이 비활성일 때 눌리므로 모달을 열면 창이 뒤에 깔린 채 클릭을
        // 삼킨다(첫 실행 안내와 같은 함정) — 비모달 브랜드 창으로 띄운다.
        FirstRunGuideWindow.presentNotice(
            title: "화면 기록 권한이 필요합니다",
            message: "LaTeXSnip은 단축키로 화면을 캡처해 수식을 읽습니다.\n시스템 설정 > 개인정보 보호 및 보안 > 화면 기록에서 LaTeXSnip을 켠 뒤 앱을 다시 실행하세요.",
            primary: "권한 요청") {
            _ = ScreenCapture.requestPermission()
            AppMaintenance.openPrivacySettings()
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
        HUD.shared.show("업데이트 확인 중…", spinning: true, near: nil, duration: 8)
        UpdateScheduler.shared.onReport = { report in
            HUD.shared.show(report.summary, spinning: false, near: nil, duration: report.canApply ? 8 : 3)
        }
        Log.shared.write("update: manual check via menu")
        UpdateScheduler.shared.checkNow(autoApply: false)
    }

    @objc private func applyUpdateAction() {
        guard let report = UpdateScheduler.shared.lastReport, report.canApply else {
            checkUpdateAction()
            return
        }
        let alert = NSAlert()
        alert.messageText = "업데이트 " + report.latestVersion + " 을(를) 설치할까요?"
        alert.informativeText = "릴리스에서 받은 앱을 서명·버전 확인 후 /Applications/LaTeXSnip.app 으로 교체하고 다시 실행합니다. 몇 초면 끝나고, 그동안은 앱을 쓸 수 없습니다."
        alert.addButton(withTitle: "지금 업데이트")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        UpdateScheduler.shared.apply(report: report)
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
            AppMaintenance.openPrivacySettings()
        }
    }

    private func relaunch() {
        AppMaintenance.relaunch()
    }

    /// 메뉴의 「재시작」. 권한이 이미 전달됐으면 바로 다시 띄우고, 아직이면
    /// 왜 필요한지(켠 뒤 다시 시작해야 반영된다)를 알려 준다.
    @objc private func restartAction() {
        confirmPermissionAndRelaunch()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
