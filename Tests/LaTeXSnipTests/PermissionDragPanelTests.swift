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
        PermissionDragPanel.present()
        let panel = PermissionDragPanel.shared

        XCTAssertTrue(panel.isVisible, "the helper is on screen")
        XCTAssertNil(NSApp.modalWindow, "no modal session — System Settings keeps focus")
        XCTAssertEqual(panel.level, .floating, "it floats above the privacy pane")
        XCTAssertFalse(panel.canBecomeKey, "clicking it must not steal focus")
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))

        let texts = allText(in: panel.contentView)
        XCTAssertTrue(texts.contains { $0.contains("끌어다") }, "the drag hint is shown: \(texts)")
        XCTAssertTrue(texts.contains { $0.contains("LaTeXSnip") }, "the app name is shown")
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

    // MARK: - helpers

    private func allViews(in view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return view.subviews.reduce(into: [view]) { result, subview in
            result.append(contentsOf: allViews(in: subview))
        }
    }

    private func allText(in view: NSView?) -> [String] {
        allViews(in: view).compactMap { ($0 as? NSTextField)?.stringValue }
    }
}
