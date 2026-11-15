import XCTest
import CoreGraphics
@testable import LaTeXSnip

final class MiniLatexTests: XCTestCase {

    func testFraction() {
        let parsed = MiniLatex.parse("\\frac{a}{b}")
        XCTAssertEqual(parsed.root, .frac(.glyphs("a"), .glyphs("b")))
        XCTAssertTrue(parsed.unknownCommands.isEmpty)
    }

    func testSuperscriptAndSubscript() {
        XCTAssertEqual(MiniLatex.parse("x^{2}").root, .script(.glyphs("x"), sup: .glyphs("2"), sub: nil))
        XCTAssertEqual(MiniLatex.parse("a_{n}").root, .script(.glyphs("a"), sup: nil, sub: .glyphs("n")))
        XCTAssertEqual(MiniLatex.parse("x_{1}^{2}").root, .script(.glyphs("x"), sup: .glyphs("2"), sub: .glyphs("1")))
        XCTAssertEqual(MiniLatex.parse("x^{2}_{1}").root, .script(.glyphs("x"), sup: .glyphs("2"), sub: .glyphs("1")))
    }

    func testSqrtAndNestedFraction() {
        let parsed = MiniLatex.parse("\\sqrt{\\frac{1}{n}}")
        XCTAssertEqual(parsed.root, .sqrt(.frac(.glyphs("1"), .glyphs("n"))))
    }

    func testUnknownCommandIsReported() {
        let parsed = MiniLatex.parse("\\foo{x}")
        XCTAssertEqual(parsed.unknownCommands, ["foo"])
    }

    func testSpacingCommandsAreNotUnknown() {
        let parsed = MiniLatex.parse("a\\,b\\;c\\!d")
        XCTAssertTrue(parsed.unknownCommands.isEmpty, "\(parsed.unknownCommands)")
    }

    func testMatrixTwoByTwo() {
        let parsed = MiniLatex.parse("\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}")
        guard case .matrix(let rows) = parsed.root else {
            return XCTFail("expected matrix, got \(parsed.root)")
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].count, 2)
        XCTAssertEqual(rows[1].count, 2)
        XCTAssertEqual(rows[0][0], .glyphs("a"))
        XCTAssertEqual(rows[1][1], .glyphs("d"))
    }

    func testLeftRightDelimitersAreUnwrapped() {
        let parsed = MiniLatex.parse("\\left( x \\right)")
        XCTAssertTrue(parsed.unknownCommands.isEmpty, "\(parsed.unknownCommands)")
        if case .row(let nodes) = parsed.root {
            XCTAssertEqual(nodes.first, .glyphs("("))
            XCTAssertEqual(nodes.last, .glyphs(")"))
        } else {
            XCTFail("expected row, got \(parsed.root)")
        }
    }

    func testTextCommandKeepsText() {
        let parsed = MiniLatex.parse("\\text{max}")
        XCTAssertEqual(parsed.root, .glyphs("max"))
    }

    func testRendererProducesImage() {
        let output = MiniLatexRenderer.render("\\frac{\\pi^{2}}{6}", baseSize: 28, maxWidth: 600, scale: 2)
        let image = try? XCTUnwrap(output.image)
        XCTAssertNotNil(image, "renderer returned no image")
        if let image {
            XCTAssertGreaterThan(image.width, 20)
            XCTAssertGreaterThan(image.height, 20)
        }
    }

    func testRendererReportsUnknownCommands() {
        let output = MiniLatexRenderer.render("\\foo{1} + 2")
        XCTAssertEqual(output.unknownCommands, ["foo"])
    }

    func testRendererScalesDownToMaxWidth() {
        let long = String(repeating: "x + ", count: 60) + "y"
        let output = MiniLatexRenderer.render(long, baseSize: 28, maxWidth: 400, scale: 1)
        if let image = output.image {
            XCTAssertLessThanOrEqual(image.width, 460)
        } else {
            XCTFail("no image")
        }
    }
}
