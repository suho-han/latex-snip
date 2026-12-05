import AppKit
import XCTest
@testable import LaTeXSnip

/// The status menu is drawn by hand, so its behaviour is only as good as the
/// wiring: a pointer that merely moves onto a row must not run that row's
/// action (that made the menu feel like it clicked itself).
final class StatusMenuTests: XCTestCase {

    private func makeContent(rows: [StatusMenuRow]) -> StatusMenuContent {
        let content = StatusMenuContent(header: nil, groups: [rows], footer: "")
        content.layoutSubtreeIfNeeded()
        return content
    }

    func testHoveringARowDoesNotRunItsAction() {
        var activated = 0
        var hovered: [String] = []
        var chosen = 0
        let row = StatusMenuRow(title: "수식 캡처", onActivate: { activated += 1 })
        let content = makeContent(rows: [row])
        content.onHover = { row, _ in hovered.append(row.title) }
        content.onChoose = { _, _ in chosen += 1 }

        let view = try? XCTUnwrap(content.interactiveRows.first)
        view?.onHover?()

        XCTAssertEqual(hovered, ["수식 캡처"], "hover is reported to the panel")
        XCTAssertEqual(chosen, 0, "hover must not count as a click")
        XCTAssertEqual(activated, 0, "hover must not run the row action")
    }

    func testClickingARowChoosesIt() {
        var chosen: [String] = []
        let row = StatusMenuRow(title: "최근 변환", submenu: [StatusMenuRow(title: "x")])
        let content = makeContent(rows: [row])
        content.onHover = { _, _ in }
        content.onChoose = { row, _ in chosen.append(row.title) }

        let view = try? XCTUnwrap(content.interactiveRows.first)
        view?.onChoose?(view?.row ?? row, view ?? NSView())

        XCTAssertEqual(chosen, ["최근 변환"])
    }

    func testHoverCarriesTheSubmenuRows() {
        let child = StatusMenuRow(title: "\\mathbf{x}_{i}^{t}")
        var seen: [String] = []
        let content = makeContent(rows: [StatusMenuRow(title: "최근 변환", submenu: [child])])
        content.onHover = { row, _ in
            seen = (row.submenu ?? []).map { $0.title }
        }

        content.interactiveRows.first?.onHover?()
        XCTAssertEqual(seen, ["\\mathbf{x}_{i}^{t}"], "the panel opens the submenu from the hover event")
    }

    func testDisabledRowIsNotInteractive() {
        let row = StatusMenuRow(title: "아직 없음", isEnabled: false)
        let content = makeContent(rows: [row])
        XCTAssertEqual(content.interactiveRows.count, 1)
        XCTAssertFalse(content.interactiveRows[0].row.isEnabled)
    }
}
