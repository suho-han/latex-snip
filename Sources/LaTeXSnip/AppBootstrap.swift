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

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private let settings = SettingsStore.shared
    private var statusItem: NSStatusItem?
    private var settingsWindowController: SettingsWindowController?
    private var backendItem: NSMenuItem?
    private var historyMenu = NSMenu()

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
            if let image = NSImage(systemSymbolName: "function", accessibilityDescription: "LaTeXSnip") {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "fx"
            }
            button.toolTip = "LaTeXSnip — " + HotKeyNames.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        if let button = item.button {
            Log.shared.write("status item: created (hasButton=true, visible=\(button.isHidden == false))")
        } else {
            Log.shared.write("status item: created without button")
        }
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let captureItem = NSMenuItem(title: "수식 캡처",
                                     action: #selector(captureAction),
                                     keyEquivalent: "")
        captureItem.target = self
        captureItem.toolTip = HotKeyNames.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        menu.addItem(captureItem)

        let backendLabel = NSMenuItem(title: "인식 엔진: " + settings.backend.title, action: nil, keyEquivalent: "")
        backendLabel.isEnabled = false
        menu.addItem(backendLabel)

        if let hint = AppleModelStatus.hint, settings.backend == .applemodel {
            let warning = NSMenuItem(title: hint,
                                     action: #selector(openAppleIntelligenceAction),
                                     keyEquivalent: "")
            warning.target = self
            warning.toolTip = AppleModelStatus.detail + " · 시스템 설정 > Apple Intelligence 및 Siri"
            menu.addItem(warning)
        }

        if let last = SnipController.shared.lastLatex {
            let lastItem = NSMenuItem(title: "마지막 결과 복사", action: #selector(copyLastAction), keyEquivalent: "")
            lastItem.target = self
            lastItem.toolTip = last
            menu.addItem(lastItem)

            let previewItem = NSMenuItem(title: "마지막 결과 미리보기", action: #selector(previewLastAction), keyEquivalent: "p")
            previewItem.target = self
            menu.addItem(previewItem)
        }
        if let error = SnipController.shared.lastError {
            let errorItem = NSMenuItem(title: "최근 오류: " + String(error.prefix(48)),
                                       action: #selector(showLogAction),
                                       keyEquivalent: "")
            errorItem.target = self
            menu.addItem(errorItem)
        }

        menu.addItem(.separator())

        let historyItem = NSMenuItem(title: "최근 변환", action: nil, keyEquivalent: "")
        historyMenu.removeAllItems()
        let history = settings.history
        if history.isEmpty {
            let empty = NSMenuItem(title: "(없음)", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            historyMenu.addItem(empty)
        } else {
            for (index, latex) in history.enumerated() {
                let title = latex.count > 60 ? String(latex.prefix(60)) + "…" : latex
                let item = NSMenuItem(title: title, action: #selector(copyHistoryAction(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                item.toolTip = latex
                historyMenu.addItem(item)
            }
        }
        historyItem.submenu = historyMenu
        menu.addItem(historyItem)

        menu.addItem(.separator())

        if let report = UpdateScheduler.shared.lastReport, report.canApply {
            let updateItem = NSMenuItem(title: "업데이트: " + report.summary,
                                        action: #selector(applyUpdateAction),
                                        keyEquivalent: "")
            updateItem.target = self
            updateItem.toolTip = "저장소를 fast-forward 하고 다시 빌드해 /Applications 를 교체한 뒤 앱을 재실행합니다 (로컬 수정이 있으면 중단)"
            menu.addItem(updateItem)
        } else {
            let checkItem = NSMenuItem(title: "업데이트 확인", action: #selector(checkUpdateAction), keyEquivalent: "")
            checkItem.target = self
            checkItem.toolTip = settings.updateLastSummary
            menu.addItem(checkItem)
        }

        let updateLogItem = NSMenuItem(title: "업데이트 로그 열기", action: #selector(openUpdateLogAction), keyEquivalent: "")
        updateLogItem.target = self
        updateLogItem.toolTip = "fast-forward → 재빌드 → 설치 과정이 ~/Library/Logs/LaTeXSnip-update.log 에 남습니다"
        menu.addItem(updateLogItem)

        let settingsItem = NSMenuItem(title: "설정…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let permissionTitle = ScreenCapture.isTrusted ? "화면 기록 권한: 허용됨" : "⚠️ 화면 기록 권한: 꺼짐 — 요청하기"
        let permissionItem = NSMenuItem(title: permissionTitle, action: #selector(permissionAction), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)

        let restartItem = NSMenuItem(title: "권한 확인 후 재시작", action: #selector(confirmPermissionAndRelaunch), keyEquivalent: "")
        restartItem.target = self
        if Diagnostics.isAdHocPinnedToCdhash() {
            restartItem.toolTip = "이 빌드는 ad-hoc 서명이라 재빌드할 때마다 권한이 초기화됩니다 (scripts/build-app.sh가 서명 인증서를 자동 사용)"
        }
        menu.addItem(restartItem)

        let resetItem = NSMenuItem(title: "권한 초기화(tccutil) 후 재시작", action: #selector(resetPermissionAndRelaunch), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let logItem = NSMenuItem(title: "로그 열기", action: #selector(showLogAction), keyEquivalent: "")
        logItem.target = self
        menu.addItem(logItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "종료", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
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

    @objc private func copyHistoryAction(_ sender: NSMenuItem) {
        let history = settings.history
        guard sender.tag >= 0, sender.tag < history.count else { return }
        Clipboard.copy(history[sender.tag])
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
