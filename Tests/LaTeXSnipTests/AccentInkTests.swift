import CoreGraphics
import XCTest
@testable import LaTeXSnip

final class AccentInkTests: XCTestCase {

    /// A letter with one wide mark above it (a hat) and nothing else.
    private func hattedLetter() -> CGImage? {
        let width = 48, height = 40
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 16, y: 6, width: 3, height: 18))       // the letter's stem
        context.fill(CGRect(x: 12, y: 31, width: 14, height: 3))      // one wide mark above it
        return context.makeImage()
    }

    func testFindsTheClaimedMarks() {
        let claims = AccentInk.claims(in: #"\hat{y} + \dot{z}"#)
        XCTAssertEqual(claims.map { $0.command }, ["hat", "dot"])
    }

    func testSeesNestedClaims() {
        // the outer hat hides the inner dot unless the scan goes inside
        let claims = AccentInk.claims(in: #"\hat{\mathbf{\dot{y}}}"#)
        XCTAssertEqual(claims.map { $0.command }, ["hat", "dot"])
    }

    func testInkCountsOneWideMark() throws {
        let image = try XCTUnwrap(hattedLetter())
        let marks = AccentInk.marks(in: image)
        XCTAssertEqual(marks.wide, 1, "one wide mark above the letter")
        XCTAssertEqual(marks.dot, 0, "there is no dot in the picture")
    }

    func testDropsTheExtraMark() throws {
        let image = try XCTUnwrap(hattedLetter())
        let repaired = AccentInk.verify(latex: #"\hat{\mathbf{\dot{y}}}"#, around: image)
        XCTAssertEqual(repaired, #"\hat{\mathbf{y}}"#, "the dot is not in the picture")
    }

    /// A stroke one pixel thick, drawn column by column. `profile` is the row
    /// index of the ink in each column (counted from the top), so the top edge
    /// is exactly what the classifier measures.
    private func mark(profile: [Int]) -> CGImage? {
        let imageWidth = profile.count + 8
        let imageHeight = 16
        guard let context = CGContext(data: nil, width: imageWidth, height: imageHeight,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for (index, top) in profile.enumerated() {
            let rect = CGRect(x: index + 4, y: imageHeight - 2 - top, width: 1, height: 1)
            context.fill(rect)
        }
        return context.makeImage()
    }

    func testMarkShapesComeFromTheEndsAndTheMiddle() throws {
        // \tilde: one end up, the other down
        let tilde = try XCTUnwrap(mark(profile: [0, 0, 0, 0, 1]))
        let tildeComponents = try XCTUnwrap(AccentAdd.components(of: tilde))
        XCTAssertEqual(AccentAdd.shape(of: try XCTUnwrap(tildeComponents.first)), .tilde)
        // \hat: both ends low, the middle high
        let hat = try XCTUnwrap(mark(profile: [2, 1, 0, 0, 0, 1, 2]))
        let hatComponents = try XCTUnwrap(AccentAdd.components(of: hat))
        XCTAssertEqual(AccentAdd.shape(of: try XCTUnwrap(hatComponents.first)), .hat)
    }

    /// Letters and a pair of tall thin rules, the way `\|x\|_2` renders.
    private func normBars() -> CGImage? {
        let width = 64, height = 40
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for x in [8, 11, 40, 43] { context.fill(CGRect(x: x, y: 4, width: 1, height: 30)) }
        context.fill(CGRect(x: 20, y: 12, width: 12, height: 14))     // a letter body
        return context.makeImage()
    }

    func testOnlyThePictureDecidesWhetherABarPairExists() throws {
        // a plain run of letters: no tall thin component, so an invented \left| pair goes
        let letters = try XCTUnwrap(hattedLetter())
        XCTAssertFalse(DelimiterInk.hasRule(in: letters))
        XCTAssertEqual(DelimiterInk.drop(latex: #"\left| y \right|"#, around: letters), "y")
        // the same call leaves a formula that has no pair alone
        XCTAssertNil(DelimiterInk.drop(latex: #"y = x"#, around: letters))
        // a real norm keeps its bars: the rules are taller than the letters, and
        // they must not inflate the reference height (measured on \(\|\mathbf{x}\|_2\))
        let bars = try XCTUnwrap(normBars())
        XCTAssertTrue(DelimiterInk.hasRule(in: bars))
        XCTAssertNil(DelimiterInk.drop(latex: #"\left\vert x \right\vert_{2}"#, around: bars))
    }

    func testKeepsMarksThatAreThere() throws {
        let image = try XCTUnwrap(hattedLetter())
        XCTAssertEqual(AccentInk.verify(latex: #"\hat{y}"#, around: image), #"\hat{y}"#)
        XCTAssertEqual(AccentInk.verify(latex: #"y = x + 1"#, around: image), #"y = x + 1"#)
    }
}
