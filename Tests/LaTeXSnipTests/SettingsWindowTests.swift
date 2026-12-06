import AppKit
import XCTest
@testable import LaTeXSnip

final class SettingsWindowTests: XCTestCase {

    func testWindowExposesEveryRecognitionSwitch() throws {
        // The README tells people to turn these off in Settings, so the window
        // has to actually carry them.
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        let titles = allViews(in: controller.view)
            .compactMap { ($0 as? NSButton)?.title }
        for expected in ["두 번 읽어", "2배 확대", "재읽기", "중첩 분수", "미리 데우기"] {
            XCTAssertTrue(titles.contains { $0.contains(expected) },
                          "missing switch containing '\(expected)': \(titles)")
        }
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

    func testSavingWritesTheSwitchesBack() throws {
        _ = NSApplication.shared
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        store.verifyRead = false
        store.recognizeScale = 1
        store.fracFix = false

        let controller = SettingsViewController(settings: store)
        controller.loadViewIfNeeded()
        controller.saveForTesting()
        XCTAssertFalse(store.verifyRead, "unchecked in the window means off in the store")
        XCTAssertEqual(store.recognizeScale, 1)
        XCTAssertFalse(store.fracFix)
        XCTAssertTrue(store.tailFix, "checked switches stay on")
    }

    private func allViews(in view: NSView) -> [NSView] {
        view.subviews.reduce(into: [view]) { result, subview in
            result.append(contentsOf: allViews(in: subview))
        }
    }
}
