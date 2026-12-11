import XCTest
@testable import LaTeXSnip

/// Edge cases of the sanitizer that the main suite does not cover yet: the
/// unicode fallback, glyph lookup and brace balance used by the recognisers.
final class LatexSanitizerEdgeTests: XCTestCase {

    func testBoldGreekBecomesBoldsymbol() {
        // \mathbf 은 그리스 문자를 굵게 만들지 않는다 — 그림이 굵으면 \boldsymbol 이다
        XCTAssertEqual(LatexSanitizer.sanitize(#"\hat{\mathbf{y}} = \mathbf{X}\mathbf{\beta}"#),
                       #"\hat{\mathbf{y}} = \mathbf{X}\boldsymbol{\beta}"#)
        XCTAssertEqual(LatexSanitizer.sanitize(#"\mathbf{\alpha\beta}"#), #"\boldsymbol{\alpha\beta}"#)
    }

    func testCommandNameKeepsItsTerminatingSpace() {
        // \beta 뒤의 공백은 명령 이름을 끝내는 문자다 — 지우면 \betax 라는 없는 명령이 된다
        XCTAssertEqual(LatexSanitizer.sanitize(#"\mathbf{\beta x}"#), #"\mathbf{\beta x}"#)
        // 이름표는 그대로 붙인다
        XCTAssertEqual(LatexSanitizer.sanitize(#"\mathrm{s o f t m a x}"#), #"\mathrm{softmax}"#)
    }

    func testRadicandBarIsTheRadicalsOwn() {
        XCTAssertEqual(LatexSanitizer.sanitize(#"\frac{\sqrt{\overline{a}}}{b}"#), #"\frac{\sqrt{a}}{b}"#)
        XCTAssertEqual(LatexSanitizer.sanitize(#"\sqrt{\overline{x + 1}}"#), #"\sqrt{x + 1}"#)
        // 겹친 중괄호 한 겹도 같은 규칙
        XCTAssertEqual(LatexSanitizer.sanitize(#"\frac{\sqrt{\overline{{a}}}}{b}"#), #"\frac{\sqrt{a}}{b}"#)
        // 근호 밖의 overline 은 그대로 둔다
        XCTAssertEqual(LatexSanitizer.sanitize(#"\overline{ab} + \sqrt{c}"#), #"\overline{ab} + \sqrt{c}"#)
    }

    func testDoubledBoldLayerIsDropped() {
        XCTAssertEqual(LatexSanitizer.normalizeBold(#"\mathbf{\boldsymbol{\beta}}"#), #"\boldsymbol{\beta}"#)
        XCTAssertEqual(LatexSanitizer.normalizeBold(#"\mathbf{\boldsymbol \beta}"#), #"\boldsymbol{\beta}"#)
        // 악센트가 사이에 끼어도 굵기는 한 번이면 된다
        XCTAssertEqual(LatexSanitizer.normalizeBold(#"\mathbf{\dot{\boldsymbol \beta}}"#), #"\dot{\boldsymbol{\beta}}"#)
        // 악센트가 떨어진 뒤 남은 그리스 굵기도 정리된다
        XCTAssertEqual(LatexSanitizer.normalizeBold(#"\mathbf{\theta}"#), #"\boldsymbol{\theta}"#)
    }

    func testOuterBoldWithAPlainLetterStays() {
        // 바깥 \mathbf 이 실제로 글자를 굵게 하는 경우는 그대로 둔다
        XCTAssertEqual(LatexSanitizer.normalizeBold(#"\mathbf{a\boldsymbol\beta}"#), #"\mathbf{a\boldsymbol\beta}"#)
        XCTAssertEqual(LatexSanitizer.normalizeBold(#"\mathbf{W}"#), #"\mathbf{W}"#)
    }

    func testAsciiStaysMathbf() {
        // ASCII 글자는 \mathbf 그대로, 그리스와 섞여 있으면 손대지 않는다
        XCTAssertEqual(LatexSanitizer.sanitize(#"\mathbf{W}"#), #"\mathbf{W}"#)
        XCTAssertEqual(LatexSanitizer.sanitize(#"\mathbf{\beta x}"#), #"\mathbf{\beta x}"#)
        XCTAssertEqual(LatexSanitizer.sanitize(#"\mathbb{R}"#), #"\mathbb{R}"#)
    }

    func testEmptyAndWhitespaceOnlyInputYieldEmptyOutput() {
        XCTAssertEqual(LatexSanitizer.sanitize(""), "")
        XCTAssertEqual(LatexSanitizer.sanitize("   \n\t "), "")
    }

    func testBalancedBraceCheckAcceptsNestedAndRejectsBroken() {
        XCTAssertTrue(LatexSanitizer.hasBalancedBraces("\\frac{\\sqrt{x}}{y}"))
        XCTAssertTrue(LatexSanitizer.hasBalancedBraces("x_1 + y^2"))
        XCTAssertFalse(LatexSanitizer.hasBalancedBraces("\\frac{a}{b"))
        XCTAssertFalse(LatexSanitizer.hasBalancedBraces("}x{"))
    }

    func testUnicodeFallbackTurnsPlainLettersIntoSymbols() {
        XCTAssertEqual(LatexSanitizer.fromUnicode("αβγ"), "\\alpha \\beta \\gamma")
        XCTAssertEqual(LatexSanitizer.fromUnicode("≤"), "\\leq")
        XCTAssertEqual(LatexSanitizer.fromUnicode("abc"), "abc", "ASCII stays untouched")
        XCTAssertEqual(LatexSanitizer.fromUnicode("x²"), "x^{2}", "superscript glyphs become ^{..}")
    }

    func testSymbolLatexResolvesGlyphsAndPassesUnknownThrough() {
        XCTAssertEqual(LatexSanitizer.symbolLatex("α"), "\\alpha")
        XCTAssertEqual(LatexSanitizer.symbolLatex("∞"), "\\infty")
        XCTAssertEqual(LatexSanitizer.symbolLatex("q"), "q", "unknown characters pass through")
    }

    func testSanitizeDropsInlineAndDisplayDelimitersTogether() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\[\nx = y\n\\]"), "x = y")
        XCTAssertEqual(LatexSanitizer.sanitize("$$ x = y $$"), "x = y")
    }
}