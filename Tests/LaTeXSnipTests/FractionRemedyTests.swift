import XCTest
@testable import LaTeXSnip

final class FractionRemedyTests: XCTestCase {

    func testTokensIgnoreLayoutOnly() {
        XCTAssertEqual(FractionRemedy.tokens("\\frac{a}{b}"), FractionRemedy.tokens("\\frac { a } { b }"))
        XCTAssertNotEqual(FractionRemedy.tokens("C^{2}"), FractionRemedy.tokens("c^{2}"))
    }

    func testRebuiltFractionMustExplainMostOfTheFormula() {
        // measured: on \frac{1}{\sqrt{2\pi}}e^{-...} a bar is also found, and the
        // rebuild keeps 12 of 40 tokens - that would delete the rest of the line
        XCTAssertFalse(FractionRemedy.shouldAdopt(rebuilt: "\\frac{1}{\\sqrt{2 \\pi}}",
                                                  whole: "\\frac{1}{\\sqrt{2 \\pi \\sigma^{2}}} e^{-\\frac{(x - \\mu)^{2}}{2 \\sigma^{2}}}"))
        XCTAssertTrue(FractionRemedy.shouldAdopt(rebuilt: "\\frac{\\frac{a}{b}}{\\frac{c}{d}}",
                                                 whole: "\\frac{a}{\\frac{b}{c}} = \\frac{d}{c}"))
        XCTAssertFalse(FractionRemedy.shouldAdopt(rebuilt: "\\frac{a}{h}",
                                                  whole: "\\frac{a}{\\frac{b}{c}}"),
                       "an unknown symbol means the half was misread")
    }

    func testBarsImagesAndOuterBar() throws {
        let url = URL(fileURLWithPath: "/tmp/fracbench/paper/nested-simple.png")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path))
        let image = try ImageTools.loadImage(url)
        let bars = FractionRemedy.bars(in: image)
        XCTAssertEqual(bars.count, 3, "outer bar plus the two inner ones")
        let outer = try XCTUnwrap(FractionRemedy.outerBar(of: bars))
        XCTAssertEqual(bars.filter { $0.length < outer.length }.count, 2)
        let regions = try XCTUnwrap(FractionRemedy.regions(for: outer, in: image))
        XCTAssertLessThan(regions.numerator.maxY, regions.denominator.minY)
        XCTAssertTrue(ImageInk.hasContent(try XCTUnwrap(image.cropping(to: regions.numerator))))
        XCTAssertTrue(ImageInk.hasContent(try XCTUnwrap(image.cropping(to: regions.denominator))))
    }

    func testSqrtOverFractionHasNoNestedBar() throws {
        let url = URL(fileURLWithPath: "/tmp/fracbench/paper/sqrt-over-frac.png")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path))
        let image = try ImageTools.loadImage(url)
        // the radical bar has nothing above it, so it is not a fraction bar
        XCTAssertNil(FractionRemedy.outerBar(of: FractionRemedy.bars(in: image)))
    }
}
