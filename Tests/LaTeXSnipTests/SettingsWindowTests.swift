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
