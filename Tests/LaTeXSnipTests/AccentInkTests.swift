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

    func testKeepsMarksThatAreThere() throws {
        let image = try XCTUnwrap(hattedLetter())
        XCTAssertEqual(AccentInk.verify(latex: #"\hat{y}"#, around: image), #"\hat{y}"#)
        XCTAssertEqual(AccentInk.verify(latex: #"y = x + 1"#, around: image), #"y = x + 1"#)
    }
}
