import CoreGraphics
import XCTest
@testable import LaTeXSnip

final class BoldCaseTests: XCTestCase {

    /// Two bold letters at an intermediate height, each with a subscript
    /// hanging below it: the shape of `\mathbf{x}_{i}\mathbf{x}_{i}`.
    private func letterWithSubscript(letterHeight: Int, width: Int,
                                     scriptHeight: Int = 8, markHeight: Int = 0) -> CGImage? {
        let imageWidth = 64, imageHeight = 48
        guard let context = CGContext(data: nil, width: imageWidth, height: imageHeight,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        // the two letters, sitting at the bottom of the image (y grows downwards)
        // CoreGraphics counts y from the bottom, so the letter is drawn from
        // row 29 upwards and its subscript 6 px lower, which lands under the
        // baseline once the image is read top-down
        context.fill(CGRect(x: 6, y: 29 - letterHeight + 12, width: width, height: letterHeight))
        context.fill(CGRect(x: 6 + width + 12, y: 29 - letterHeight + 12, width: width, height: letterHeight))
        // a real subscript is drawn at about 0.7 of the letter's x-height
        let script = max(5, scriptHeight)
        context.fill(CGRect(x: 6 + width + 3, y: 20, width: 5, height: script))
        context.fill(CGRect(x: 6 + 2 * width + 15, y: 20, width: 5, height: script))
        if markHeight > 0 {
            // something taller on the line, like the `n` above the sum
            context.fill(CGRect(x: 6 + 2 * width + 24, y: 29 - letterHeight + 12 + letterHeight - markHeight,
                                width: 2, height: markHeight))
        }
        return context.makeImage()
    }

    func testSubscriptTellsTheLetterIsXHeight() throws {
        // 12 px letter with an 8 px script: 8 / 0.7 = 11.4, so the letter is at
        // x-height and a claimed capital is the model's mistake
        let image = try XCTUnwrap(letterWithSubscript(letterHeight: 12, width: 15,
                                                      scriptHeight: 8, markHeight: 13))
        let repaired = BoldWrap.wrap(latex: #"\mathbf{X} \mathbf{X}"#, around: image)
        XCTAssertEqual(repaired, #"\mathbf{x} \mathbf{x}"#, BoldInk.report(image))
    }

    func testCapitalStaysCapitalWithoutEvidence() throws {
        // 19 px letter: taller than the 11.4 px x-height the script suggests,
        // so nothing proves it is lowercase and the reading is kept
        let image = try XCTUnwrap(letterWithSubscript(letterHeight: 19, width: 22, scriptHeight: 8))
        let latex = #"\mathbf{W} \mathbf{W}"#
        XCTAssertEqual(BoldWrap.wrap(latex: latex, around: image), latex)
    }

    func testNoScriptMeansNoCaseChange() throws {
        let image = try XCTUnwrap(letterWithSubscript(letterHeight: 12, width: 15,
                                                      scriptHeight: 8, markHeight: 13))
        let latex = #"\mathbf{X} y z"#
        // three symbols against two bold glyphs: they disagree, so nothing is
        // wrapped and no case is changed
        XCTAssertEqual(BoldWrap.wrap(latex: latex, around: image), latex)
    }
}
