import XCTest
import CoreGraphics
@testable import LaTeXSnip

final class RadicalFixerTests: XCTestCase {

    func testPullsTrailingFactorOutOfTheRoot() {
        let latex = "N ( x _ { t } ; \\sqrt { 1 - \\beta _ { t } x _ { t - 1 } } , \\beta _ { t } )"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "\\overline{1 - \\beta _ { t }}")
        XCTAssertTrue(outcome.applied)
        XCTAssertTrue(outcome.latex.contains("\\sqrt{1 - \\beta _ { t }}x_{t-1}"), outcome.latex)
        XCTAssertEqual(outcome.note, "근호 범위를 원본에서 다시 읽어 교정했습니다")
    }

    func testCorrectRadicandIsLeftAlone() {
        let latex = "N ( x _ { t } ; \\sqrt { \\bar { \\alpha } _ { t } } x _ { 0 } )"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "\\overline{ \\alpha } _ { t }")
        XCTAssertFalse(outcome.applied)
        XCTAssertEqual(outcome.latex, latex)
        XCTAssertNil(outcome.note)
    }

    func testNeighbourPunctuationIsNotADisagreement() {
        let latex = "N ( x _ { t } ; \\sqrt { \\bar { \\alpha } _ { t } } x _ { 0 } )"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "\\bar { \\alpha } _ { t } :")
        XCTAssertFalse(outcome.applied)
        XCTAssertNil(outcome.note)
    }

    func testDisagreementOnlyWarns() {
        let latex = "\\sqrt{a b}"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "c + d")
        XCTAssertFalse(outcome.applied)
        XCTAssertEqual(outcome.latex, latex)
        XCTAssertNotNil(outcome.note)
    }

    func testSeveralRootsAreNotTouched() {
        let latex = "\\sqrt{a b} + \\sqrt{c d}"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "a")
        XCTAssertFalse(outcome.applied)
        XCTAssertEqual(outcome.latex, latex)
        XCTAssertNotNil(outcome.note)
    }

    func testEmptyRadicandReadingIsIgnored() {
        let outcome = RadicalFixer.apply(latex: "\\sqrt{ab}", radicand: "   ")
        XCTAssertFalse(outcome.applied)
        XCTAssertEqual(outcome.latex, "\\sqrt{ab}")
    }

    func testSpansKeepSpacesBeforeTheBrace() {
        let spans = RadicalFixer.sqrtSpans(in: "\\sqrt { x } + \\sqrt[3]{y}")
        XCTAssertEqual(spans.map { $0.argument }, [" x ", "y"])
    }

    func testNormalisationTreatsOverlineAndBarAlike() {
        XCTAssertEqual(RadicalFixer.normalize("\\overline{ \\alpha } _ { t }"),
                       RadicalFixer.normalize("\\bar{\\alpha}_t"))
    }
}

final class RadicalDetectorTests: XCTestCase {

    /// White canvas with a thin bar, a hook at its left end and glyph runs
    /// below it — the shape of a square root.
    private func makeRadicalImage() -> CGImage? {
        let width = 220, height = 90
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        // bar (CG origin is bottom-left, so y=60 is near the top)
        context.fill(CGRect(x: 60, y: 60, width: 90, height: 2))
        // radical hook: diagonal from below-left up to the bar's left end
        for step in 0..<18 {
            context.fill(CGRect(x: 46 + CGFloat(step) * 0.8, y: 60 - CGFloat(step), width: 2, height: 2))
        }
        // radicand glyph runs below the bar
        for run in [(64, 10), (80, 12), (98, 9), (112, 14)] {
            context.fill(CGRect(x: CGFloat(run.0), y: 34, width: CGFloat(run.1), height: 18))
        }
        return context.makeImage()
    }

    /// Same bar, but with ink above it: a fraction rule looks like this.
    private func makeFractionImage() -> CGImage? {
        let width = 220, height = 90
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 60, y: 45, width: 90, height: 2))
        context.fill(CGRect(x: 92, y: 54, width: 20, height: 18))   // numerator
        for run in [(64, 10), (80, 12), (98, 9), (112, 14)] as [(Int, Int)] {      // denominator
            context.fill(CGRect(x: CGFloat(run.0), y: 20, width: CGFloat(run.1), height: 18))
        }
        return context.makeImage()
    }

    func testFindsTheRadicalBar() throws {
        let image = try XCTUnwrap(makeRadicalImage())
        let bars = RadicalDetector.bars(in: image)
        XCTAssertEqual(bars.count, 1, "detected \(bars)")
        guard let bar = bars.first else { return }
        XCTAssertGreaterThanOrEqual(bar.length, 80)
        XCTAssertLessThanOrEqual(bar.thickness, 4)
    }

    func testIgnoresAFractionRule() throws {
        let image = try XCTUnwrap(makeFractionImage())
        XCTAssertTrue(RadicalDetector.bars(in: image).isEmpty)
    }

    func testRadicandRectStaysUnderTheBar() throws {
        let image = try XCTUnwrap(makeRadicalImage())
        let bar = try XCTUnwrap(RadicalDetector.bars(in: image).first)
        let rect = try XCTUnwrap(RadicalDetector.radicandRect(for: bar, in: image))
        XCTAssertGreaterThanOrEqual(rect.minX, CGFloat(bar.x0) - 4)
        XCTAssertLessThanOrEqual(rect.maxX, CGFloat(bar.x1) + 4)
        XCTAssertGreaterThan(rect.height, 5)
    }
}
