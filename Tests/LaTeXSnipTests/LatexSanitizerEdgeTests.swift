import XCTest
@testable import LaTeXSnip

/// Edge cases of the sanitizer that the main suite does not cover yet: the
/// unicode fallback, glyph lookup and brace balance used by the recognisers.
final class LatexSanitizerEdgeTests: XCTestCase {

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