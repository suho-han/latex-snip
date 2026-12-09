import CoreGraphics
import XCTest
@testable import LaTeXSnip

final class UprightInkTests: XCTestCase {

    /// A formula-shaped picture: a fraction bar, and in each half a leading
    /// letter (straight or sheared) plus one clearly italic neighbour.
    ///
    /// `split` is where the fraction bar sits in y. Core Graphics draws with the
    /// origin at the bottom left; `BoldInk` scans rows top-down, so the numerator
    /// is drawn *above* the bar in both coordinate systems (larger y).
    private func fractionImage(leadingStraight: Bool = true,
                               neighbourItalic: Bool = true) -> CGImage? {
        let width = 60, height = 60
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))

        /// A 2 px wide stem, `height` tall, leaning by `lean` px per row.
        func stem(x: Int, y: Int, height: Int, lean: Double) {
            for row in 0..<height {
                let offset = Int((Double(row) * lean).rounded())
                context.fill(CGRect(x: x + offset, y: y + row, width: 3, height: 1))
            }
        }

        // numerator: rows 10..19 above the bar, denominator: rows 40..49 below
        for base in [10, 40] {
            stem(x: 14, y: base, height: 8, lean: leadingStraight ? 0 : 0.25)
            stem(x: 26, y: base, height: 8, lean: neighbourItalic ? 0.25 : 0)
        }
        // the fraction bar
        context.fill(CGRect(x: 12, y: 29, width: 26, height: 2))
        return context.makeImage()
    }

    func testStraightLeadingLettersAreRecognised() throws {
        let image = try XCTUnwrap(fractionImage())
        let bar = try XCTUnwrap(UprightInk.bar(in: image))
        let regions = try XCTUnwrap(FractionRemedy.regions(for: bar, in: image))
        let numerator = try XCTUnwrap(UprightInk.leftmost(in: image, rect: regions.numerator))
        let denominator = try XCTUnwrap(UprightInk.leftmost(in: image, rect: regions.denominator))
        XCTAssertTrue(numerator.straight, "lean \(numerator.core.lean)")
        XCTAssertTrue(denominator.straight, "lean \(denominator.core.lean)")
    }

    func testItalicLeadingLettersAreNotStraight() throws {
        let image = try XCTUnwrap(fractionImage(leadingStraight: false))
        let bar = try XCTUnwrap(UprightInk.bar(in: image))
        let regions = try XCTUnwrap(FractionRemedy.regions(for: bar, in: image))
        let numerator = try XCTUnwrap(UprightInk.leftmost(in: image, rect: regions.numerator))
        XCTAssertFalse(numerator.straight, "lean \(numerator.core.lean)")
    }

    func testWrapPutsMathrmBackOnTheDifferential() throws {
        let image = try XCTUnwrap(fractionImage())
        let wrapped = UprightWrap.wrap(latex: #"\frac{d y}{d x} = f(x)"#, around: image)
        XCTAssertEqual(wrapped, #"\frac{\mathrm{d} y}{\mathrm{d} x} = f(x)"#)
    }

    func testItalicDifferentialIsLeftAlone() throws {
        // 이탤릭 d 는 저자가 그렇게 쓴 것이므로 건드리지 않는다
        let image = try XCTUnwrap(fractionImage(leadingStraight: false))
        XCTAssertEqual(UprightWrap.wrap(latex: #"\frac{d y}{d x}"#, around: image), #"\frac{d y}{d x}"#)
    }

    func testNothingIsAddedWithoutAnItalicNeighbour() throws {
        // 전부 직립이면 수식이 아니라 본문이라 판단하고 그대로 둔다
        let image = try XCTUnwrap(fractionImage(neighbourItalic: false))
        XCTAssertEqual(UprightWrap.wrap(latex: #"\frac{d y}{d x}"#, around: image), #"\frac{d y}{d x}"#)
    }

    func testDifferentLeadingLettersAreLeftAlone() throws {
        let image = try XCTUnwrap(fractionImage())
        XCTAssertEqual(UprightWrap.wrap(latex: #"\frac{d y}{c x}"#, around: image), #"\frac{d y}{c x}"#)
    }

    func testAlreadyStyledReadingIsLeftAlone() throws {
        let image = try XCTUnwrap(fractionImage())
        let latex = #"\frac{\mathrm{d} y}{\mathrm{d} x}"#
        XCTAssertEqual(UprightWrap.wrap(latex: latex, around: image), latex)
    }

    func testFirstFractionIsFoundInsideALongerReading() {
        let fraction = try? XCTUnwrap(UprightWrap.firstFraction(#"a + \frac{d y}{d x} = 0"#))
        XCTAssertEqual(fraction?.numerator, "d y")
        XCTAssertEqual(fraction?.denominator, "d x")
        XCTAssertNil(UprightWrap.firstFraction(#"\frac{d y}{d x"#), "잘린 그룹은 다루지 않는다")
    }
}
