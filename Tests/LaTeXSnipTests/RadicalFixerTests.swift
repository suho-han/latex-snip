import XCTest
import CoreGraphics
@testable import LaTeXSnip

final class RadicalFixerTests: XCTestCase {

    func testPullsTrailingFactorOutOfTheRoot() {
        let latex = "N ( x _ { t } ; \\sqrt { 1 - \\beta _ { t } x _ { t - 1 } } , \\beta _ { t } )"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "\\overline{1 - \\beta _ { t }}")
        XCTAssertTrue(outcome.applied)
        XCTAssertTrue(outcome.latex.contains("\\sqrt{1 - \\beta _ { t }}x _ { t - 1 }"), outcome.latex)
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

    func testSeveralRootsCanBeFixedOneByOne() {
        // both roots pulled their following factor inside
        let latex = "\\sqrt { a + b c } + \\sqrt { x y }"
        let second = RadicalFixer.apply(latex: latex, radicand: "x", spanIndex: 1, spanCount: 2)
        XCTAssertTrue(second.applied, second.latex)
        XCTAssertEqual(second.latex, "\\sqrt { a + b c } + \\sqrt{x}y")

        let first = RadicalFixer.apply(latex: second.latex, radicand: "a + b", spanIndex: 0, spanCount: 2)
        XCTAssertTrue(first.applied, first.latex)
        XCTAssertEqual(first.latex, "\\sqrt{a + b}c + \\sqrt{x}y")
    }

    func testBarCountMustMatchRootCount() {
        let latex = "\\sqrt{a b} + \\sqrt{c d}"
        // one bar detected but two roots written: refuse, the pairing is unknown
        let outcome = RadicalFixer.apply(latex: latex, radicand: "a", spanIndex: 0, spanCount: 1)
        XCTAssertFalse(outcome.applied)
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
        // radical hook: a diagonal that joins the bar's left end, the way TeX
        // draws it (the detector requires that join to tell a root from a `\vec`
        // arrow, whose head sits inside the bar's own x range)
        for step in 0..<18 {
            context.fill(CGRect(x: 60 - CGFloat(step) * 0.8, y: 60 - CGFloat(step), width: 2, height: 2))
        }
        // radicand glyph runs below the bar
        for run in [(64, 10), (80, 12), (98, 9), (112, 14)] {
            context.fill(CGRect(x: CGFloat(run.0), y: 34, width: CGFloat(run.1), height: 18))
        }
        return context.makeImage()
    }

    /// A root over a fraction: the numerator touches the bar, and the fraction's
    /// own narrow rule sits below it. That pair is what tells it from an operator.
    private func makeRootOverFractionImage() -> CGImage? {
        let width = 220, height = 110
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 60, y: 86, width: 90, height: 2))        // root bar
        for step in 0..<18 {                                           // its tail, joined
            context.fill(CGRect(x: 60 - CGFloat(step) * 0.8, y: 86 - CGFloat(step), width: 2, height: 2))
        }
        context.fill(CGRect(x: 76, y: 70, width: 58, height: 2))       // fraction rule, indented
        context.fill(CGRect(x: 88, y: 76, width: 22, height: 12))      // numerator, touching
        for run in [(78, 10), (94, 12), (112, 9)] as [(Int, Int)] {    // denominator
            context.fill(CGRect(x: CGFloat(run.0), y: 50, width: CGFloat(run.1), height: 14))
        }
        return context.makeImage()
    }

    /// The model pulls the root inward around one term: the bar covers the whole
    /// formula, so the crop reading of it replaces the formula.
    func testWholeRootRebuildsFromTheBarReading() {
        let outcome = RadicalFixer.wholeRoot(latex: #"\frac{\sqrt{a + b}}{c}"#, reading: #"\frac{a + b}{c}"#)
        XCTAssertEqual(outcome?.latex, #"\sqrt{\frac{a + b}{c}}"#)
        XCTAssertEqual(outcome?.applied, true)
    }

    func testWholeRootRefusesWhenAnAtomWouldVanish() {
        // 크롭 읽기가 b 를 잃으면 근호 전체를 그 읽기로 바꾸지 않는다
        XCTAssertNil(RadicalFixer.wholeRoot(latex: #"\sqrt{a + b}"#, reading: #"a + c"#))
        // 이미 같은 수식이면 바꿀 것이 없다
        XCTAssertNil(RadicalFixer.wholeRoot(latex: #"\sqrt{a + b}"#, reading: #"a + b"#))
        // 근호가 여러 개면 어느 막대인지 알 수 없다
        XCTAssertNil(RadicalFixer.wholeRoot(latex: #"\sqrt{a} + \sqrt{b}"#, reading: #"a"#))
    }

    func testAWiderRuleBelowMeansTheRootSitsInsideAFraction() throws {
        let width = 220, height = 120
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 60, y: 90, width: 40, height: 2))        // root bar
        context.fill(CGRect(x: 30, y: 60, width: 160, height: 2))       // outer fraction line, wider
        let image = try XCTUnwrap(context.makeImage())
        // CG origin is bottom-left: the root bar at y=90 sits at rows 28...29
        let bar = RadicalBar(x0: 60, x1: 99, y0: 28, y1: 29)
        XCTAssertTrue(RadicalDetector.hasWiderRuleBelow(image, bar: bar))

        // 같은 그림에서 넓은 선을 지우면 근호는 바깥 분수의 일부가 아니다
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 30, y: 60, width: 160, height: 2))
        let plain = try XCTUnwrap(context.makeImage())
        XCTAssertFalse(RadicalDetector.hasWiderRuleBelow(plain, bar: bar))
    }

    func testFindsTheBarOverAFraction() throws {
        let image = try XCTUnwrap(makeRootOverFractionImage())
        XCTAssertEqual(RadicalDetector.bars(in: image).count, 1)
    }

    func testIgnoresAnOverlineOverAnOperator() throws {
        // 굵은 연산자(∑) 위의 가로선은 근호가 아니다 — 안쪽에 분수선도 없다
        let width = 200, height = 100
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 50, y: 80, width: 100, height: 2))       // the rule
        for step in 0..<18 {
            context.fill(CGRect(x: 50 - CGFloat(step) * 0.8, y: 80 - CGFloat(step), width: 2, height: 2))
        }
        context.fill(CGRect(x: 52, y: 66, width: 96, height: 12))       // operator rail, wide
        context.fill(CGRect(x: 70, y: 30, width: 60, height: 34))
        let image = try XCTUnwrap(context.makeImage())
        XCTAssertTrue(RadicalDetector.bars(in: image).isEmpty)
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

    // MARK: - the second reading is a tight crop: tolerate its noise

    func testAccentNoiseInTheCropIsNotADisagreement() {
        // the crop catches the overline as a stray accent
        let latex = "\\sqrt { \\bar { \\alpha } _ { t } } x _ { 0 }"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "\\bar { \\ddot { \\alpha } } _ { t }")
        XCTAssertFalse(outcome.applied, outcome.latex)
        XCTAssertEqual(outcome.latex, latex)
        XCTAssertNil(outcome.note)
    }

    func testWrapperParenthesesFromTheCropAreDropped() {
        let latex = "\\sqrt { ( x _ { 1 } - \\mu _ { 1 } ) ^ { 2 } + ( x _ { 2 } - \\mu _ { 2 } ) ^ { 2 } w }"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "((x_1-\\mu_1)^2+(x_2-\\mu_2)^2)")
        XCTAssertTrue(outcome.applied, outcome.latex)
        XCTAssertTrue(outcome.latex.hasSuffix("}w"), outcome.latex)
    }

    func testBoundarySurvivesSwallowedSubscripts() {
        // first reading groups the subscript inside the bar: \\bar{{\\alpha_t}}
        let latex = "\\sqrt { 1 - \\bar { { \\alpha _ { t } } } x _ { t } }"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "1-\\bar{\\alpha}_t")
        XCTAssertTrue(outcome.applied, outcome.latex)
        XCTAssertTrue(outcome.latex.contains("x _ { t }"), outcome.latex)
        XCTAssertFalse(outcome.latex.contains("} x _ { t } }"), outcome.latex)
    }

    func testKeepsTheFirstReadingSpellingOfTheRadicand() {
        let latex = "\\sqrt { 1 - \\beta _ { t } x _ { t - 1 } }"
        let outcome = RadicalFixer.apply(latex: latex, radicand: "1-\\beta_t")
        XCTAssertEqual(outcome.latex, "\\sqrt{1 - \\beta _ { t }}x _ { t - 1 }")
    }

    func testRefusesToCutInsideAGroup() {
        let outcome = RadicalFixer.apply(latex: "\\sqrt{a{b}}", radicand: "a")
        XCTAssertFalse(outcome.applied)
        XCTAssertEqual(outcome.latex, "\\sqrt{a{b}}")
    }

    func testAtomsIgnoreBracesAccentsAndSpacing() {
        XCTAssertEqual(RadicalFixer.comparableAtoms("\\overline{ \\alpha } _ { t }").map(\.text),
                       RadicalFixer.comparableAtoms("\\ddot{\\alpha}_t").map(\.text))
    }
}
