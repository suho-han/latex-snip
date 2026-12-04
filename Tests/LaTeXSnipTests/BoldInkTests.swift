import CoreGraphics
import XCTest
@testable import LaTeXSnip

final class BoldInkTests: XCTestCase {

    /// Two glyphs on one line, with stroke widths given in pixels.
    private func twoGlyphImage(first: Int = 4, second: Int = 1) -> CGImage? {
        let width = 64, height = 32
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        // the 2x stroke gap that bold produces in a 10 pt render
        context.fill(CGRect(x: 8, y: 8, width: first, height: 16))
        context.fill(CGRect(x: 40, y: 8, width: second, height: 16))
        return context.makeImage()
    }

    func testSeparatesGlyphs() throws {
        let image = try XCTUnwrap(twoGlyphImage())
        let glyphs = BoldInk.glyphs(in: image)
        XCTAssertEqual(glyphs.count, 2, "two strokes, two glyphs")
        XCTAssertLessThan(glyphs[0].minX, glyphs[1].minX, "ordered left to right")
    }

    func testThickStrokeWins() throws {
        let image = try XCTUnwrap(twoGlyphImage())
        let flags = BoldInk.boldFlags(BoldInk.glyphs(in: image))
        XCTAssertTrue(flags.contains { $0.bold }, "a 4 px stroke next to a 1 px stroke is not thin")
    }

    func testThinLineGetsNoBold() throws {
        let image = try XCTUnwrap(twoGlyphImage(first: 1, second: 1))
        let flags = BoldInk.boldFlags(BoldInk.glyphs(in: image))
        XCTAssertFalse(flags.contains { $0.bold }, "two thin strokes must not produce a bold candidate")
    }

    func testSymbolsKeepBoldFlags() {
        let symbols = BoldWrap.symbols(in: #"\mathbf{W}\mathbf{x} + b"#)
        XCTAssertEqual(symbols.map { $0.text }, ["W", "x", "b"])
        XCTAssertEqual(symbols.map { $0.bold }, [true, true, false])
    }

    func testSymbolsSkipStructuralBraces() {
        // the letters inside operator-name are glyphs, the fraction command is not a symbol
        let symbols = BoldWrap.symbols(in: #"\frac{a}{b} + \operatorname{softmax}(z)"#)
        XCTAssertEqual(symbols.map { $0.text }, ["a", "b", "s", "o", "f", "t", "m", "a", "x", "z"],
                       "fraction halves and operator-name letters are all drawn, the command is not")
    }

    func testMismatchedCountLeavesLatexAlone() throws {
        let image = try XCTUnwrap(twoGlyphImage())
        // three symbols against two glyphs: the repair must not guess
        let latex = #"W x + b"#
        XCTAssertEqual(BoldWrap.wrap(latex: latex, around: image), latex)
    }

    func testRepairWrapsTheThickLetterOnly() throws {
        let image = try XCTUnwrap(twoGlyphImage())
        let repaired = BoldWrap.wrap(latex: "W x", around: image)
        XCTAssertEqual(repaired, #"\mathbf{W} x"#, "only the thick glyph is bolded")
    }
}
