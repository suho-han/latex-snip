import AppKit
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

    /// 글자 폭·위치를 지정해 스트로크를 그린다 (굵은 덩어리가 붙은 경우 재현용).
    private func strokeImage(strokes: [(x: Int, width: Int, height: Int)]) -> CGImage? {
        let width = 80, height = 32
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for stroke in strokes {
            context.fill(CGRect(x: stroke.x, y: 8, width: stroke.width, height: stroke.height))
        }
        return context.makeImage()
    }

    func testTouchingBoldRunBoldsTheFollowingLetter() throws {
        // 얇은 x, 1px 간격으로 붙어 있는 굵은 두 글자(한 덩어리), 얇은 y
        let image = try XCTUnwrap(strokeImage(strokes: [(6, 1, 16), (20, 4, 16), (25, 4, 16), (60, 1, 16)]))
        let reading = "x\\mathbf{W} h y"
        let fixed = BoldWrap.extendMergedRun(latex: reading, around: image)
        // 원문의 공백은 그대로 두고 글자만 감싼다
        XCTAssertEqual(fixed, "x\\mathbf{W} \\mathbf{h} y", "붙은 굵은 성분 두 개 = 글자 두 개")
    }

    func testSeparatedBoldComponentsAreNotARun() throws {
        let image = try XCTUnwrap(strokeImage(strokes: [(6, 1, 16), (20, 4, 16), (40, 4, 16), (60, 1, 16)]))
        XCTAssertNil(BoldWrap.extendMergedRun(latex: "x\\mathbf{W} h y", around: image),
                     "떨어진 두 굵은 성분은 한 덩어리가 아니다")
    }

    func testAlreadyBoldLettersAreLeftAlone() throws {
        let image = try XCTUnwrap(strokeImage(strokes: [(6, 1, 16), (20, 4, 16), (25, 4, 16), (60, 1, 16)]))
        XCTAssertNil(BoldWrap.extendMergedRun(latex: "x\\mathbf{W}\\mathbf{h} y", around: image),
                     "이미 두 글자 모두 굵으면 더할 것이 없다")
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
