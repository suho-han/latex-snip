import AppKit
import XCTest
@testable import LaTeXSnip

/// 화면 기록 권한을 켤 때 뜨는 "끌어다 놓기" 도우미 창. 시스템 설정의 포커스를
/// 뺏지 않아야(비활성 패널·모달 아님) 사용자가 목록으로 아이콘을 끌 수 있다.
final class PermissionDragPanelTests: XCTestCase {

    override func tearDown() {
        PermissionDragPanel.dismiss()
        super.tearDown()
    }

    func testTheHelperIsAFloatingNonActivatingPanel() throws {
        _ = NSApplication.shared
        // force: 권한이 이미 있는 Mac 에서는 present() 가 창을 띄우지 않는다
        PermissionDragPanel.present(force: true)
        let panel = PermissionDragPanel.shared

        XCTAssertTrue(panel.isVisible, "the helper is on screen")
        XCTAssertNil(NSApp.modalWindow, "no modal session — System Settings keeps focus")
        XCTAssertEqual(panel.level, .floating, "it floats above the privacy pane")
        XCTAssertFalse(panel.canBecomeKey, "clicking it must not steal focus")
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))

        let texts = allText(in: panel.contentView)
        XCTAssertTrue(texts.contains { $0.contains("끌어다") }, "the drag hint is shown below the row: \(texts)")
        XCTAssertTrue(texts.contains { $0.contains("켠 뒤에는 다시 시작") }, "the hint also says a restart is needed: \(texts)")
        XCTAssertTrue(allViews(in: panel.contentView).contains { $0 is NSSwitch },
                      "the row shows the same switch as the settings list")
        XCTAssertTrue(buttonTitles(in: panel.contentView).contains("다시 시작"),
                      "a restart button finishes the flow: \(buttonTitles(in: panel.contentView))")
        XCTAssertTrue(texts.contains { $0.contains("LaTeXSnip") }, "the app name is shown")
    }

    /// 권한이 없을 때만 저절로 뜬다. 기대값은 테스트를 돌리는 Mac 의 권한을 따른다.
    func testTheHelperOnlyShowsWhileThePermissionIsMissing() {
        _ = NSApplication.shared
        PermissionDragPanel.present()
        XCTAssertEqual(PermissionDragPanel.shared.isVisible, !ScreenCapture.isTrusted)
    }

    /// 끌어다 놓는 대상은 이 앱 번들 자신이어야 목록에 추가된다.
    func testTheDragCarriesThisAppBundle() {
        XCTAssertEqual(PermissionDragPanel.dragFileURL, Bundle.main.bundleURL)
        XCTAssertTrue(PermissionDragPanel.dragFileURL.isFileURL)
        // 실제 앱 번들로 실행될 때만 확장자를 확인한다(테스트는 xctest 번들 안에서 돈다).
        if Bundle.main.bundleURL.pathExtension == "app" {
            XCTAssertEqual(PermissionDragPanel.dragFileURL.pathExtension, "app")
        }
        let icon = allViews(in: PermissionDragPanel.shared.contentView).first { $0 is AppDragIconView }
        XCTAssertNotNil(icon, "the draggable icon is in the panel")
        XCTAssertTrue(icon is NSDraggingSource, "the icon starts a file drag")
    }


    /// 설정 창 **바로 아래**에 같은 폭으로 붙는다 — 창과 이어져 보이게.
    func testThePanelSitsDirectlyBelowWithTheSameWidth() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let settings = NSRect(x: 100, y: 400, width: 740, height: 480)
        let origin = PermissionDragPanel.placement(near: settings,
                                                   panel: NSSize(width: 740, height: PermissionDragPanel.panelHeight),
                                                   screen: screen)
        XCTAssertEqual(origin.x, settings.minX, "the edges line up with the settings window")
        XCTAssertEqual(origin.y, 400 - PermissionDragPanel.panelHeight - 12, "hangs 12pt below it")
    }

    /// 폭이 더 좁으면 오른쪽(목록 쪽)에 맞춘다.
    func testANarrowerPanelHugsTheRightEdge() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let settings = NSRect(x: 100, y: 400, width: 740, height: 480)
        let origin = PermissionDragPanel.placement(near: settings,
                                                   panel: NSSize(width: 300, height: 118),
                                                   screen: screen)
        XCTAssertEqual(origin.x, 100 + 740 - 300 - 24)
    }

    /// 아래 자리가 없으면 창 위로 올린다.
    func testThePanelGoesAboveWhenThereIsNoRoomBelow() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let settings = NSRect(x: 100, y: 40, width: 740, height: 600)
        let origin = PermissionDragPanel.placement(near: settings,
                                                   panel: NSSize(width: 740, height: 118),
                                                   screen: screen)
        XCTAssertEqual(origin.y, 40 + 600 + 12, "sits above the window")
    }

    func testThePanelStaysOnScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let settings = NSRect(x: 1250, y: 40, width: 740, height: 600)
        let origin = PermissionDragPanel.placement(near: settings,
                                                   panel: NSSize(width: 740, height: 118),
                                                   screen: screen)
        XCTAssertLessThanOrEqual(origin.x + 740, screen.maxX - 8, "never leaves the screen")
        XCTAssertLessThanOrEqual(origin.y + 118, screen.maxY - 8)
        XCTAssertGreaterThanOrEqual(origin.y, screen.minY + 8)
    }

    // MARK: - helpers

    private func allViews(in view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return view.subviews.reduce(into: [view]) { result, subview in
            result.append(contentsOf: allViews(in: subview))
        }
    }

    private func buttonTitles(in view: NSView?) -> [String] {
        allViews(in: view).compactMap { ($0 as? NSButton)?.title }.filter { !$0.isEmpty }
    }

    private func allText(in view: NSView?) -> [String] {
        allViews(in: view).compactMap { ($0 as? NSTextField)?.stringValue }
    }
}
