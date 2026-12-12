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
        let popups = views.compactMap { $0 as? NSPopUpButton }
        XCTAssertTrue(popups.contains { $0.titleOfSelectedItem == "1시간" }, "interval popup shows the saved value")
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

    private func allViews(in view: NSView) -> [NSView] {
        view.subviews.reduce(into: [view]) { result, subview in
            result.append(contentsOf: allViews(in: subview))
        }
    }
}
