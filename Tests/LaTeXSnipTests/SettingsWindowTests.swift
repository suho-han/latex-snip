import AppKit
import XCTest
@testable import LaTeXSnip

final class SettingsWindowTests: XCTestCase {

    func testRecognitionBehaviorsAreExplainedWithoutSwitches() throws {
        // 인식 동작은 켜고 끄는 옵션이 아니다. 창에는 무엇을 하는지(측정 예시)만
        // 남고, 조작할 수 있는 스위치는 없어야 한다.
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let views = allViews(in: controller.view)
        let toggleTitles = views.compactMap { ($0 as? BrandSwitch)?.title }
        for gone in ["두 번 읽어", "2배 확대", "재읽기", "중첩 분수", "미리 데우기"] {
            XCTAssertFalse(toggleTitles.contains { $0.contains(gone) },
                           "recognition behavior is not a switch: '\(gone)' in \(toggleTitles)")
        }
        let labels = views.compactMap { ($0 as? NSTextField)?.stringValue }
        for expected in ["두 번 읽어 교차 확인", "읽기 전에 2배 확대", "첨자·위첨자 재읽기", "시작할 때 모델 미리 데우기"] {
            XCTAssertTrue(labels.contains { $0.contains(expected) },
                          "missing explanation '\(expected)'")
        }
        // 한 번만 안내하는 문장이 섹션 위에 있다(카드마다 반복하지 않는다).
        XCTAssertTrue(labels.contains { $0.contains("늘 켜져") }, "the section says the behaviors are always on")
    }

    func testWindowExposesTheUpdateControls() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        store.updateFeedURL = "http://127.0.0.1:9/latest.json"
        store.updateAutoCheck = true
        store.updateAutoApply = false
        store.updateIntervalMinutes = 60

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let views = allViews(in: controller.view)
        let buttonTitles = views.compactMap { ($0 as? NSButton)?.title }
        XCTAssertTrue(buttonTitles.contains { $0.contains("주기적으로 확인") }, "periodic check toggle: \(buttonTitles)")
        XCTAssertTrue(buttonTitles.contains { $0.contains("자동 적용") }, "auto-apply toggle: \(buttonTitles)")
        XCTAssertTrue(buttonTitles.contains("지금 확인"), "manual check button: \(buttonTitles)")

        let fieldValues = views.compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertTrue(fieldValues.contains("http://127.0.0.1:9/latest.json"), "feed override is shown: \(fieldValues)")
        // 릴리스 피드는 보여 주기만 한다: 주소를 고칠 수 있는 필드가 있으면 안 된다.
        let feedFields = views.compactMap { $0 as? NSTextField }
            .filter { $0.stringValue == "http://127.0.0.1:9/latest.json" }
        XCTAssertFalse(feedFields.isEmpty, "the feed address is displayed")
        XCTAssertTrue(feedFields.allSatisfy { !$0.isEditable }, "nobody can type over the feed address")
        let notesBoxes = views.compactMap { $0 as? BrandNotesView }
        XCTAssertEqual(notesBoxes.count, 1, "the update card has a release-notes box")
        XCTAssertTrue(notesBoxes.first?.textView.string.contains("아직 릴리스 노트") == true,
                      "an unchecked app says it is waiting: \(notesBoxes.first?.textView.string ?? "none")")
        let popups = views.compactMap { $0 as? NSPopUpButton }
        XCTAssertTrue(popups.contains { $0.titleOfSelectedItem == "1시간" }, "interval popup shows the saved value")
    }

    /// 릴리스 노트는 릴리스가 게시한 글을 그대로 보여 주는 상자다 — 고칠 수 없다.
    func testReleaseNotesAreShownReadOnly() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        store.updateLastNotes = "## 0.2.0\n- 첫 줄\n- 둘째 줄"

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let boxes = allViews(in: controller.view).compactMap { $0 as? BrandNotesView }
        XCTAssertEqual(boxes.count, 1, "one release-notes box")
        let box = try XCTUnwrap(boxes.first)
        XCTAssertFalse(box.textView.isEditable, "the notes cannot be edited")
        XCTAssertTrue(box.textView.isSelectable, "they can still be selected and copied")
        XCTAssertTrue(box.textView.string.contains("첫 줄"), "the notes are on screen: \(box.textView.string)")
        XCTAssertFalse(box.textView.string.contains("아직 릴리스 노트"), "no placeholder once notes exist")

        // 저장해도 노트는 그대로다(화면은 릴리스의 기록을 쓰기만 한다).
        controller.saveForTesting()
        XCTAssertEqual(store.updateLastNotes, "## 0.2.0\n- 첫 줄\n- 둘째 줄", "saving cannot change the notes")
    }

    /// 「GitHub 저장소」 는 피드가 말하는 저장소를 연다(포크 빌드는 자기 저장소).
    func testTheGitHubButtonOpensTheRepository() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let titles = allViews(in: controller.view).compactMap { ($0 as? NSButton)?.title }
        XCTAssertTrue(titles.contains("GitHub 저장소"), "the repository button is in the update card: \(titles)")

        var opened: URL?
        controller.openURL = { opened = $0 }
        controller.openRepositoryForTesting()
        XCTAssertEqual(opened?.absoluteString, "https://github.com/suho-han/latex-snip")

        // 다른 피드를 쓰는 빌드는 그 저장소로 간다.
        store.updateFeedURL = "https://api.github.com/repos/example/fork/releases/latest"
        controller.openRepositoryForTesting()
        XCTAssertEqual(opened?.absoluteString, "https://github.com/example/fork")
    }

    func testSavingWritesTheUpdateSettingsBack() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        store.updateAutoCheck = true
        store.updateAutoApply = false

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        controller.saveForTesting()
        XCTAssertTrue(store.updateAutoCheck, "periodic check stays on")
        XCTAssertFalse(store.updateAutoApply, "auto-apply stays off unless it is turned on")
        XCTAssertEqual(store.updateIntervalMinutes, 360, "the popup falls back to the 6h default")
        XCTAssertEqual(store.updateFeedURL, ReleaseFeed.defaultURL, "an empty feed field means the public release feed")
    }

    /// 인식 동작은 옵션이 아니다: 창에 스위치가 없고, 저장해도 꺼지지 않는다.
    func testRecognitionBehaviorsAreFixedOnAndHaveNoSwitches() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        // 예전 버전이 저장해 둔 off 값은 읽히지도, 남지도 않는다.
        UserDefaults(suiteName: suite)?.set(false, forKey: "verifyRead")
        UserDefaults(suiteName: suite)?.set(1, forKey: "recognizeScale")
        let reloaded = SettingsStore(suite: suite)
        XCTAssertTrue(reloaded.verifyRead)
        XCTAssertEqual(reloaded.recognizeScale, 2)
        XCTAssertNil(UserDefaults(suiteName: suite)?.object(forKey: "verifyRead"), "stale switch value is removed")

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let titles = allViews(in: controller.view).compactMap { ($0 as? NSButton)?.title }
        XCTAssertFalse(titles.contains { $0.contains("교차 확인") }, "no verification switch: \(titles)")
        XCTAssertFalse(titles.contains { $0.contains("미리 데우기") }, "no warmup switch: \(titles)")

        controller.saveForTesting()
        XCTAssertTrue(store.verifyRead, "saving cannot turn a behavior off")
        XCTAssertEqual(store.recognizeScale, 2)
        XCTAssertTrue(store.fracFix)
        XCTAssertTrue(store.tailFix)
        XCTAssertTrue(store.warmupModel)
    }

    /// 벤치마크를 위한 실행 단위 override 는 계속 동작한다.
    func testOverridesStillTurnBehaviorsOffForOneRun() {
        SettingsStore.Overrides.verifyRead = false
        SettingsStore.Overrides.scale = 1
        defer {
            SettingsStore.Overrides.verifyRead = nil
            SettingsStore.Overrides.scale = nil
        }
        let store = SettingsStore(suite: "latexsnip.tests." + UUID().uuidString)
        XCTAssertFalse(store.verifyRead)
        XCTAssertEqual(store.recognizeScale, 1)
    }

    /// 인식 동작은 기본 화면이 아니라 「고급」 안에 있다: 조작할 것이 없어 기본 화면만 길게 만든다.
    func testRecognitionBehaviorsLiveInsideTheAdvancedSection() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let labels = allViews(in: controller.view).compactMap { $0 as? NSTextField }
        func shown(_ text: String) -> Bool {
            labels.contains { $0.stringValue.contains(text) && !$0.isHiddenOrHasHiddenAncestor }
        }
        // 기본 화면(고급을 열기 전): 엔진·단축키·업데이트만 보이고 인식 동작은 접혀 있다.
        for behavior in ["인식 동작", "두 번 읽어 교차 확인", "읽기 전에 2배 확대", "시작할 때 모델 미리 데우기"] {
            XCTAssertFalse(shown(behavior), "'\(behavior)' is still on the default settings screen")
        }
        XCTAssertTrue(shown("엔진"), "the engine section stays on the default screen")

        // 고급을 열면 그 안에 인식 동작이 나타난다.
        controller.setAdvancedVisible(true)
        controller.view.layoutSubtreeIfNeeded()
        for behavior in ["인식 동작", "두 번 읽어 교차 확인", "읽기 전에 2배 확대", "시작할 때 모델 미리 데우기"] {
            XCTAssertTrue(shown(behavior), "'\(behavior)' does not appear in the advanced section")
        }
        XCTAssertTrue(shown("개발자 설정"), "the developer rows keep their own group")
    }

    /// 확인 → 저장 → 화면 표시까지 한 번에 검증한다(사용자가 실제로 보는 길).
    func testACheckStoresTheNotesTheWindowShows() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        let feedURL = try writeFeed(tag: "v0.1.1", body: "릴리스 노트 확인용 첫 줄\n둘째 줄")
        // 확인은 설정에 적힌 피드를 쓴다(화면에서는 고칠 수 없지만 저장값은 쓸 수 있다).
        store.updateFeedURL = feedURL
        let scheduler = UpdateScheduler(settings: store)

        scheduler.checkNow(autoApply: false)
        let deadline = Date().addingTimeInterval(10)
        while store.updateLastNotes.isEmpty, Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(store.updateLastNotes, "릴리스 노트 확인용 첫 줄\n둘째 줄", "the check stores what the release published")

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let box = try XCTUnwrap(allViews(in: controller.view).compactMap { $0 as? BrandNotesView }.first)
        XCTAssertEqual(box.textView.string, "릴리스 노트 확인용 첫 줄\n둘째 줄", "the window shows the stored notes")
        XCTAssertFalse(box.textView.isEditable)
    }

    // MARK: - 인식 엔진

    func testEachEngineShowsOnlyItsOwnRows() throws {
        let controller = engineController(modelStore: modelStore())
        for backend in RecognizerBackend.allCases + RecognizerBackend.allCases.reversed() {
            controller.selectEngine(backend)
            controller.view.layoutSubtreeIfNeeded()
            for label in ["주소", "모델", "API 키"] {
                XCTAssertEqual(shown(label, in: controller), backend == .openai, "\(label) with \(backend)")
            }
            XCTAssertEqual(shown("모델 파일", in: controller), backend == .pix2text, "model row with \(backend)")
        }
        controller.selectEngine(.openai)
        controller.view.layoutSubtreeIfNeeded()
        let boxes = allViews(in: controller.view).compactMap { $0 as? BrandFieldBox }
            .filter { !$0.isHiddenOrHasHiddenAncestor }
        XCTAssertEqual(boxes.count, 3)
        XCTAssertTrue(boxes.allSatisfy { $0.frame.width > 300 }, "a row shown again keeps its width")
    }

    func testExternalEnginesWarnThatTheImageMayLeaveTheMac() {
        let controller = engineController(modelStore: modelStore())
        let expected: [RecognizerBackend: String] = [
            .codex: "캡처한 수식 이미지가 외부(OpenAI)로 전송될 수 있습니다",
            .openai: "캡처한 수식 이미지가 입력한 주소의 서버로 전송될 수 있습니다",
        ]
        for (backend, sentence) in expected {
            controller.selectEngine(backend)
            let warning = label(containing: sentence, in: controller)
            XCTAssertNotNil(warning, "\(backend) warns")
            XCTAssertTrue(warning?.stringValue.hasPrefix("⚠️") == true)
            XCTAssertEqual(warning?.textColor, Brand.warn)
        }
        for backend in [RecognizerBackend.applemodel, .pix2text] {
            controller.selectEngine(backend)
            XCTAssertNil(label(containing: "전송될 수 있습니다", in: controller), "\(backend) stays on the Mac")
        }
    }

    func testSelectingPix2TextDownloadsNothingUntilSaved() {
        let store = modelStore()
        let controller = engineController(modelStore: store)
        controller.selectEngine(.pix2text)
        XCTAssertEqual(store.state, .missing, "selecting the segment starts nothing")
        XCTAssertNotNil(label(containing: "모델을 내려받아야 합니다", in: controller))
        XCTAssertNotNil(label(containing: "저장하면 내려받기", in: controller), "said before saving")

        controller.saveForTesting()
        XCTAssertNotEqual(store.state, .missing, "saving starts the download")
        store.cancelDownload()
    }

    func testAFailedDownloadShowsTheReasonAndARetry() async {
        let store = modelStore { _, _ in throw RecognizerError.failed("연결이 끊겼습니다") }
        store.startDownload()
        await store.waitForDownload()
        await MainActor.run {
            let controller = engineController(modelStore: store)
            controller.selectEngine(.pix2text)
            XCTAssertNotNil(label(containing: "연결이 끊겼습니다", in: controller))
            let buttons = allViews(in: controller.view).compactMap { $0 as? BrandButton }
            XCTAssertTrue(buttons.contains { $0.title == "다시 시도" && !$0.isHiddenOrHasHiddenAncestor })
        }
    }

    // MARK: - helpers

    /// A store in an empty folder whose download never reaches the network.
    private func modelStore(fetch: @escaping Pix2TextModelStore.Fetch = { _, _ in
        try await Task.sleep(nanoseconds: 60_000_000_000)
        throw CancellationError()
    }) -> Pix2TextModelStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("latexsnip-engine-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return Pix2TextModelStore(directory: root.appendingPathComponent("model"), supported: true, fetch: fetch)
    }

    private func engineController(modelStore: Pix2TextModelStore,
                                  configure: (SettingsStore) -> Void = { _ in }) -> SettingsViewController {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        configure(store)
        let controller = SettingsViewController(settings: store, modelStore: modelStore,
                                                codexState: { _ in .subscription })
        controller.loadViewIfNeeded()
        return controller
    }

    private func label(containing text: String, in controller: SettingsViewController) -> NSTextField? {
        allViews(in: controller.view).compactMap { $0 as? NSTextField }
            .first { $0.stringValue.contains(text) && !$0.isHiddenOrHasHiddenAncestor }
    }

    /// A row label that is on screen; detached rows are not in the tree at all.
    private func shown(_ title: String, in controller: SettingsViewController) -> Bool {
        allViews(in: controller.view).compactMap { $0 as? NSTextField }
            .contains { $0.stringValue == title && !$0.isHiddenOrHasHiddenAncestor }
    }

    private func writeFeed(tag: String, body: String) throws -> String {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("latexsnip-settings-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let json: [String: Any] = [
            "tag_name": tag,
            "name": "LaTeXSnip " + tag,
            "html_url": "https://example.com/release",
            "body": body,
            "assets": [["name": "LaTeXSnip-0.1.1.zip", "browser_download_url": "/tmp/LaTeXSnip-0.1.1.zip", "size": 3]],
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        let url = root.appendingPathComponent("release.json")
        try data.write(to: url)
        return url.path
    }

    private func allViews(in view: NSView) -> [NSView] {
        view.subviews.reduce(into: [view]) { result, subview in
            result.append(contentsOf: allViews(in: subview))
        }
    }
}
