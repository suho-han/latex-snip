import AppKit
import XCTest
@testable import LaTeXSnip

/// 첫 실행 안내는 모달이 아니어야 한다. 모달 세션을 열면(그리고 그 창이 다른 앱
/// 뒤에 깔리면) 사용자 눈에는 "처음 켰더니 메뉴 막대 아이콘을 눌러도 반응이 없다"로
/// 보인다 — 실제로 그렇게 보고됐다. 안내가 떠 있는 동안에도 앱이 이벤트를 계속
/// 처리하는지(모달 없음·창 보임·버튼이 각자 동작)를 고정한다.
final class FirstRunGuideTests: XCTestCase {

    func testTheGuideDoesNotOpenAModalSession() throws {
        _ = NSApplication.shared
        let guide = FirstRunGuideWindow.present(trusted: false,
                                                shortcut: "⇧⌘X",
                                                engine: "Apple 온디바이스 (기기 안에서 처리, 네트워크 전송 없음)",
                                                hint: nil,
                                                onPermission: {})
        defer { guide.orderOut(nil) }

        XCTAssertNil(NSApp.modalWindow, "the guide must not start a modal session")
        XCTAssertTrue(guide.isVisible, "the guide is on screen, not hidden behind other apps")
        XCTAssertEqual(guide.title, "LaTeXSnip 준비 완료")
        let texts = allText(in: guide.contentView)
        XCTAssertTrue(texts.contains { $0.contains("⇧⌘X") }, "the shortcut is explained")
        XCTAssertTrue(texts.contains { $0.contains("화면 기록 권한이 필요합니다") },
                      "the missing permission is explained: \(texts)")
        XCTAssertEqual(buttonTitles(in: guide.contentView), ["나중에", "권한 설정 열기"])
    }

    /// 첫 버튼 = 권한 안내 열기, 둘째 버튼 = 그냥 닫기(아무 것도 실행하지 않음).
    func testThePermissionButtonRunsItsActionOnce() throws {
        _ = NSApplication.shared
        var asked = 0
        let guide = FirstRunGuideWindow.present(trusted: false,
                                                shortcut: "⇧⌘X",
                                                engine: "Apple 온디바이스",
                                                onPermission: { asked += 1 })
        let permission = try XCTUnwrap(button(named: "권한 설정 열기", in: guide.contentView))
        permission.performClick(nil)
        XCTAssertEqual(asked, 1, "the first button opens the permission guidance")
        XCTAssertFalse(guide.isVisible, "pressing a button closes the guide")
    }

    /// "나중에" 는 창만 닫는다(권한 안내를 열지 않는다).
    func testTheLaterButtonOnlyCloses() throws {
        _ = NSApplication.shared
        var asked = 0
        let guide = FirstRunGuideWindow.present(trusted: false,
                                                shortcut: "⇧⌘X",
                                                engine: "Apple 온디바이스",
                                                onPermission: { asked += 1 })
        let later = try XCTUnwrap(button(named: "나중에", in: guide.contentView))
        later.performClick(nil)
        XCTAssertEqual(asked, 0, "'나중에' does not open the permission settings")
        XCTAssertFalse(guide.isVisible)
    }

    /// 권한이 이미 있으면 첫 버튼은 "시작하기"이고 아무 것도 열지 않는다.
    func testTrustedGuideJustSaysStart() throws {
        _ = NSApplication.shared
        var asked = 0
        let guide = FirstRunGuideWindow.present(trusted: true,
                                                shortcut: "⇧⌘X",
                                                engine: "Apple 온디바이스",
                                                onPermission: { asked += 1 })
        XCTAssertEqual(buttonTitles(in: guide.contentView), ["나중에", "시작하기"])
        let texts = allText(in: guide.contentView)
        XCTAssertFalse(texts.contains { $0.contains("화면 기록 권한이 필요합니다") })
        let start = try XCTUnwrap(button(named: "시작하기", in: guide.contentView))
        start.performClick(nil)
        XCTAssertEqual(asked, 0, "nothing to open when permission is already granted")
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

    private func buttonTitles(in view: NSView?) -> [String] {
        allViews(in: view).compactMap { ($0 as? NSButton)?.title }.filter { !$0.isEmpty }
    }

    private func button(named title: String, in view: NSView?) -> NSButton? {
        allViews(in: view).compactMap { $0 as? NSButton }.first { $0.title == title }
    }
}
