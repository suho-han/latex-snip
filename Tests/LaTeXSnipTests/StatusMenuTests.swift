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

    /// 최근 변환 행: 렌더된 수식 이미지를 가지고, 같은 LaTeX은 캐시로 재사용한다.
    func testFormulaRowRendersAndCaches() {
        FormulaGlyph.cache.removeAllObjects()
        let row = StatusMenuRow(title: "\\frac{-b \\pm \\sqrt{b^{2}-4ac}}{2a}",
                                formula: "\\frac{-b \\pm \\sqrt{b^{2}-4ac}}{2a}")
        let entry = try? XCTUnwrap(FormulaGlyph.prepared(row.formula ?? ""))
        guard let entry else { return }
        XCTAssertGreaterThan(entry.displaySize.width, 4)
        XCTAssertLessThanOrEqual(entry.displaySize.width, 240, "서브메뉴 폭 안에 들어와야 한다")
        XCTAssertIdentical(FormulaGlyph.prepared(row.formula ?? ""), entry, "같은 수식은 캐시에서 온다")
    }

    /// 메뉴 맨 아래: 「재시작」이 「종료」 바로 위에 오고, 클릭이 각 동작으로 이어진다.
    func testTheMenuEndsWithRestartAboveQuit() throws {
        var calls: [String] = []
        let rows = StatusMenuRow.appLifecycle(restart: { calls.append("restart") },
                                              quit: { calls.append("quit") })
        XCTAssertEqual(rows.map { $0.title }, ["재시작", "종료"], "restart comes right above quit")
        XCTAssertEqual(rows[0].style, .muted)
        XCTAssertNil(rows[0].trailing, "restart has no key chip")
        XCTAssertEqual(rows[1].trailing, "\u{2318}Q")

        let content = makeContent(rows: rows)
        content.onHover = { _, _ in }
        content.onChoose = { row, _ in row.onActivate?() }
        let restart = try XCTUnwrap(content.interactiveRows.first)
        restart.onChoose?(restart.row, restart)
        let quit = try XCTUnwrap(content.interactiveRows.last)
        quit.onChoose?(quit.row, quit)
        XCTAssertEqual(calls, ["restart", "quit"], "a click runs that row's action")
    }
}
