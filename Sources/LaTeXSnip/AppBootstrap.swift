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
        Log.shared.write("launch: bundle=\(Bundle.main.bundlePath) trusted=\(ScreenCapture.isTrusted)")
        setupStatusItem()
        registerHotKey()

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

        if let last = SnipController.shared.lastLatex {
            let lastItem = NSMenuItem(title: "마지막 결과 복사", action: #selector(copyLastAction), keyEquivalent: "")
            lastItem.target = self
            lastItem.toolTip = last
            menu.addItem(lastItem)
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

        let settingsItem = NSMenuItem(title: "설정…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let permissionTitle = ScreenCapture.isTrusted ? "화면 기록 권한: 허용됨" : "화면 기록 권한 요청…"
        let permissionItem = NSMenuItem(title: permissionTitle, action: #selector(permissionAction), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)

        let logItem = NSMenuItem(title: "로그 열기", action: #selector(showLogAction), keyEquivalent: "")
        logItem.target = self
        menu.addItem(logItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "종료", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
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

    @objc private func copyLastAction() {
        if let last = SnipController.shared.lastLatex {
            Clipboard.copy(last)
        }
    }

    @objc private func copyHistoryAction(_ sender: NSMenuItem) {
        let history = settings.history
        guard sender.tag >= 0, sender.tag < history.count else { return }
        Clipboard.copy(history[sender.tag])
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

    @objc private func showLogAction() {
        NSWorkspace.shared.open(Log.shared.fileURL)
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
