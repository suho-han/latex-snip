import AppKit
import XCTest
@testable import LaTeXSnip

final class CodexLoginTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("latexsnip codex' " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    /// A stand-in for the CLI; the real one is never run here.
    private func fakeCodex(_ body: String) throws -> String {
        let url = root.appendingPathComponent("codex")
        try Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    func testStatusReadsWhatTheCLISays() throws {
        XCTAssertEqual(CodexLogin(path: "/nonexistent/codex").state(), .missing)
        XCTAssertEqual(CodexLogin(path: try fakeCodex("echo 'Logged in using ChatGPT' >&2")).state(), .subscription)
        XCTAssertEqual(CodexLogin(path: try fakeCodex("echo 'Logged in using an API key - sk-***' >&2")).state(), .other)
        XCTAssertEqual(CodexLogin(path: try fakeCodex("echo 'Not logged in' >&2; exit 1")).state(), .loggedOut)
        XCTAssertEqual(CodexLogin(path: try fakeCodex("echo broken; exit 3")).state(), .failed("broken"))
        XCTAssertEqual(CodexLogin(path: try fakeCodex("exec sleep 30")).state(timeout: 0.3), .failed("응답 없음"))
    }

    /// Runs the script that Terminal would open, with a path that needs quoting.
    func testTheScriptLogsInToTheHomeRecognitionUsesAndRemovesItself() throws {
        let seen = root.appendingPathComponent("seen")
        let path = try fakeCodex("echo \"$1 $CODEX_HOME\" > \(CodexLogin.quoted(seen.path))")
        let home = root.appendingPathComponent("home").path
        let script = root.appendingPathComponent("login.command")
        try Data(CodexLogin(path: path).script(environment: ["CODEX_HOME": home, "PATH": "/usr/bin:/bin"]).utf8).write(to: script)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path]
        process.environment = ["CODEX_HOME": "/some/other/account"]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(try String(contentsOf: seen, encoding: .utf8), "login \(home)\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: script.path))
    }

    func testAnUnopenedScriptIsNotLeftBehind() {
        var opened: URL?
        var login = CodexLogin(path: "/usr/bin/true")
        login.open = { opened = $0; throw RecognizerError.failed("no Terminal") }
        XCTAssertThrowsError(try login.start())
        XCTAssertNotNil(opened)
        XCTAssertFalse(FileManager.default.fileExists(atPath: opened?.path ?? "/"))
    }

    func testRecognitionSaysThatALoginIsNeeded() async throws {
        let path = try fakeCodex("[ \"$1\" = login ] && echo 'Not logged in' >&2; cat > /dev/null; exit 1")
        do {
            _ = try await CodexCLIRecognizer(codexPath: path, prompt: "p").recognize(png: Data())
            XCTFail("not signed in")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("로그인이 필요합니다"), error.localizedDescription)
        }
    }

    // MARK: - Settings window

    private func controller(_ state: @escaping (String) -> CodexLogin.State) -> SettingsViewController {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let controller = SettingsViewController(settings: SettingsStore(suite: suite), codexState: state)
        controller.loadViewIfNeeded()
        return controller
    }

    private func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

    private func waitFor(_ text: String, in controller: SettingsViewController) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if views(controller.view).contains(where: {
                ($0 as? NSTextField)?.stringValue.contains(text) == true && !$0.isHiddenOrHasHiddenAncestor
            }) { return true }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        return false
    }

    private func button(_ title: String, in controller: SettingsViewController) -> Bool {
        views(controller.view).contains { ($0 as? NSButton)?.title == title && !$0.isHiddenOrHasHiddenAncestor }
    }

    func testTheLoginButtonStartsTheLogin() {
        let controller = controller { _ in .loggedOut }
        var started: [String] = []
        controller.startCodexLogin = { started.append($0) }
        XCTAssertFalse(button("로그인", in: controller), "other engines have no login")
        controller.selectEngine(.codex)
        XCTAssertTrue(waitFor("로그인되어 있지 않습니다", in: controller))
        XCTAssertTrue(button("로그인", in: controller))
        XCTAssertEqual(started, [], "selecting the engine opens nothing")
        controller.codexLoginForTesting()
        XCTAssertEqual(started.count, 1)
        XCTAssertTrue(waitFor("로그인을 마치면", in: controller))
    }

    func testASignedInAccountNeedsNoButton() {
        let controller = controller { _ in .subscription }
        controller.selectEngine(.codex)
        XCTAssertTrue(waitFor("ChatGPT 계정으로 로그인됨", in: controller))
        XCTAssertFalse(button("로그인", in: controller))
    }

    func testAMissingCLILeadsToTheInstallGuide() {
        let controller = controller { _ in .missing }
        var opened: URL?
        controller.openURL = { opened = $0 }
        controller.selectEngine(.codex)
        XCTAssertTrue(waitFor("Codex CLI 를 찾지 못했습니다", in: controller))
        controller.codexLoginForTesting()
        XCTAssertEqual(opened, CodexLogin.installGuide)
    }

    func testTheCLIIsNotAskedForOtherEngines() {
        let controller = controller { _ in XCTFail("codex was run"); return .missing }
        for backend in RecognizerBackend.allCases where backend != .codex { controller.selectEngine(backend) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    }
}
