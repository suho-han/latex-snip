import XCTest
@testable import LaTeXSnip

final class LatexEnsembleTests: XCTestCase {

    func testIdenticalSamplesPassThrough() {
        let latex = "\\frac{a}{b} + 1"
        let result = LatexEnsemble.combine([latex, latex, latex])
        XCTAssertEqual(result.latex, latex)
        XCTAssertEqual(result.agreement, 1)
        XCTAssertEqual(result.variants, 1)
        XCTAssertEqual(result.method, "majority")
    }

    func testSingleSampleSkipsVoting() {
        let result = LatexEnsemble.combine(["x"])
        XCTAssertEqual(result.latex, "x")
        XCTAssertEqual(result.method, "single")
    }

    func testSpacingOnlyDifferencesCountAsAgreement() {
        let result = LatexEnsemble.combine([
            "\\frac { a } { b }",
            "\\frac{a}{b}",
            "\\frac{a}\\,{b}",
        ])
        XCTAssertEqual(result.variants, 1)
        XCTAssertEqual(result.agreement, 1)
        // the returned text is one of the raw samples, not a normalised one
        XCTAssertTrue(result.latex.contains("\\frac"))
    }

    func testMajorityWinsWhenTwoOfThreeAgree() {
        let result = LatexEnsemble.combine([
            "\\sqrt { 1 - \\beta _ { t } x _ { t - 1 } }",
            "\\sqrt{1-\\beta_t}\\,x_{t-1}",
            "\\sqrt{1-\\beta_t} x_{t-1}",
        ])
        XCTAssertEqual(result.method, "majority")
        XCTAssertEqual(result.agreement, 2.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(result.latex, "\\sqrt{1-\\beta_t}\\,x_{t-1}")
    }

    func testMedoidPicksTheSampleClosestToTheOthers() {
        let result = LatexEnsemble.combine([
            "abcdefgh",
            "abcdefgX",
            "zzz",
        ])
        XCTAssertEqual(result.method, "medoid")
        XCTAssertEqual(result.variants, 3)
        XCTAssertNotEqual(result.latex, "zzz")
    }

    func testEmptyInputIsSafe() {
        let result = LatexEnsemble.combine([])
        XCTAssertEqual(result.latex, "")
        XCTAssertEqual(result.method, "empty")
    }

    func testEditDistanceBasics() {
        XCTAssertEqual(LatexEnsemble.distance("abc", "abc"), 0)
        XCTAssertEqual(LatexEnsemble.distance("abc", "abd"), 1)
        XCTAssertEqual(LatexEnsemble.distance("", "abc"), 3)
    }

    func testNormalisationStripsSpacingCommands() {
        XCTAssertEqual(LatexEnsemble.normalize("a \\, b"), "ab")
        XCTAssertEqual(LatexEnsemble.normalize("a \\; b"), "ab")
        XCTAssertEqual(LatexEnsemble.normalize("x _ { t - 1 }"), "x_{t-1}")
    }
}
