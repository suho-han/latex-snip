import XCTest
@testable import LaTeXSnip

final class TextFormulaTests: XCTestCase {

    private func token(_ text: String, x: CGFloat, midY: CGFloat, height: CGFloat, width: CGFloat = 0.06) -> TextToken {
        TextToken(text: text, box: CGRect(x: x, y: midY - height / 2, width: width, height: height))
    }

    func testSuperscriptFromGeometry() {
        let line = [
            token("x", x: 0.10, midY: 0.50, height: 0.20),
            token("2", x: 0.17, midY: 0.62, height: 0.12),
        ]
        XCTAssertEqual(TextFormula.lineLatex(line), "x^{2}")
    }

    func testSubscriptFromGeometry() {
        let line = [
            token("a", x: 0.10, midY: 0.50, height: 0.20),
            token("1", x: 0.17, midY: 0.38, height: 0.12),
        ]
        XCTAssertEqual(TextFormula.lineLatex(line), "a_{1}")
    }

    func testConsecutiveSuperscriptsShareOneGroup() {
        let line = [
            token("e", x: 0.10, midY: 0.50, height: 0.20),
            token("2", x: 0.17, midY: 0.62, height: 0.12),
            token("n", x: 0.24, midY: 0.62, height: 0.12),
        ]
        XCTAssertEqual(TextFormula.lineLatex(line), "e^{2 n}")
    }

    func testGreekAndOperatorGlyphsBecomeLatex() {
        let line = [
            token("\u{03B1}", x: 0.10, midY: 0.50, height: 0.20),
            token("+", x: 0.20, midY: 0.50, height: 0.20),
            token("\u{03B2}", x: 0.30, midY: 0.50, height: 0.20),
        ]
        let latex = TextFormula.lineLatex(line)
        XCTAssertTrue(latex.contains("\\alpha"), latex)
        XCTAssertTrue(latex.contains("\\beta"), latex)
    }

    func testSmallTokenJoinsNearestBaseline() {
        let tokens = [
            token("A", x: 0.10, midY: 0.80, height: 0.20),
            token("B", x: 0.10, midY: 0.30, height: 0.20),
            token("2", x: 0.17, midY: 0.92, height: 0.11),
        ]
        let lines = TextFormula.groupIntoLines(tokens)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].count, 2)
        XCTAssertEqual(lines[1].count, 1)
    }

    func testTwoLinesAreJoinedWithSpace() {
        let tokens = [
            token("A", x: 0.10, midY: 0.80, height: 0.20),
            token("=", x: 0.20, midY: 0.80, height: 0.20),
            token("B", x: 0.10, midY: 0.30, height: 0.20),
        ]
        let latex = TextFormula.latex(from: tokens)
        XCTAssertTrue(latex.contains("A = B"), latex)
    }

    func testEmptyInput() {
        XCTAssertEqual(TextFormula.latex(from: []), "")
        XCTAssertEqual(TextFormula.lineLatex([]), "")
    }
}

final class BuildVariantTests: XCTestCase {

    func testBackendCatalogIsConsistent() {
        XCTAssertEqual(RecognizerBackend.allCases.first, RecognizerBackend.defaultBackend)
        XCTAssertTrue(RecognizerBackend.allCases.contains(.vision))
        XCTAssertFalse(RecognizerBackend.vision.usesExternalService)
        XCTAssertFalse(RecognizerBackend.defaultBackend.usesExternalService)
#if LATEXSNIP_NO_AI
        XCTAssertTrue(RecognizerBackend.isAIFreeBuild)
        XCTAssertEqual(RecognizerBackend.allCases, [.vision])
        XCTAssertEqual(RecognizerBackend.defaultBackend, .vision)
#else
        XCTAssertFalse(RecognizerBackend.isAIFreeBuild)
        XCTAssertTrue(RecognizerBackend.allCases.contains(.applemodel))
        XCTAssertFalse(RecognizerBackend.applemodel.usesExternalService)
        XCTAssertEqual(RecognizerBackend.defaultBackend, .applemodel)
#endif
    }
}
