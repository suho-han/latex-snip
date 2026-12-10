import XCTest
@testable import LaTeXSnip

final class ScriptTailTests: XCTestCase {

    /// `p_{i j_{k}}`, `p_{i j k}` and the already-nested form, all with the same
    /// letters: only the first two are candidates.
    func testStaircaseCandidatesReadTheGroup() {
        let partial = ScriptTail.staircaseCandidates(#"p_{i j_{k}}"#)
        XCTAssertEqual(partial.count, 1)
        XCTAssertEqual(partial.first?.letters, ["i", "j", "k"])
        XCTAssertEqual(partial.first?.nested, #"i_{j_{k}}"#)

        let flat = ScriptTail.staircaseCandidates(#"p_{i j k}"#)
        XCTAssertEqual(flat.first?.nested, #"i_{j_{k}}"#)

        // already nested, not at the end, or containing anything but letters
        XCTAssertTrue(ScriptTail.staircaseCandidates(#"p_{i_{j_{k}}}"#).isEmpty)
        XCTAssertTrue(ScriptTail.staircaseCandidates(#"T_{i j}^{k l}"#).isEmpty)
        XCTAssertTrue(ScriptTail.staircaseCandidates(#"x_{i 2}"#).isEmpty)
        XCTAssertTrue(ScriptTail.staircaseCandidates(#"x_{i}"#).isEmpty)
    }

    /// A staircase in the picture nests the group; a flat baseline does not.
    func testDescendingInkNestsTheGroup() throws {
        func image(stepDown: Bool) throws -> CGImage {
            let width = 70, height = 46
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                                  bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(x: 8, y: 6, width: 7, height: 17))   // base glyph
            let tops: [CGFloat] = stepDown ? [22, 17, 12] : [22, 22, 22]
            for (index, top) in tops.enumerated() {
                context.fill(CGRect(x: CGFloat(20 + index * 12), y: top, width: 6, height: 8))
            }
            return try XCTUnwrap(context.makeImage())
        }
        // CG origin is bottom-left: a smaller y is lower on the page
        XCTAssertEqual(ScriptTail.descendingStaircase("p_{i j k}", around: try image(stepDown: true)),
                       #"p_{i_{j_{k}}}"#)
        XCTAssertNil(ScriptTail.descendingStaircase("p_{i j k}", around: try image(stepDown: false)))
    }

    func testFlippedTailIsRepaired() {
        // measured: the full crop reads the last script as a subscript 8/8 times
        let repair = ScriptTail.reconcile(whole: "a_{b_{c}} + d^{e_{f}}",
                                          tailRead: "- d^{e^{f}}")
        XCTAssertEqual(repair?.latex, "a_{b_{c}} + d^{e^{f}}")
        XCTAssertEqual(repair?.flips, 1)
    }

    func testNoRepairWithoutAScriptDifference() {
        XCTAssertNil(ScriptTail.reconcile(whole: "a + b", tailRead: "+ b"))
        XCTAssertNil(ScriptTail.reconcile(whole: "x^{2} + y", tailRead: "- y"))
        // too short a common tail to be sure
        XCTAssertNil(ScriptTail.reconcile(whole: "a_b", tailRead: "a^b"))
    }

    func testRepairNeverDropsAScriptLevel() {
        // measured: p_{i j_{k}} came back as p_{i j k} from the tail read, which
        // is less complete than what the whole line already had
        XCTAssertNil(ScriptTail.reconcile(whole: "p_{i j_{k}}", tailRead: "p_{i j k}"))
    }

    func testFlatScriptGroupsFindOnlySuperscripts() {
        // T_{ij}^{k^{l}} came back as T_{i j}^{k l}: the ^{k l} is the group that
        // lost its nesting. Subscripts are never rewritten from the picture.
        let latex = "T_{i j}^{k l}"
        let groups = ScriptTail.flatScriptGroups(latex).map { String(latex[$0]) }
        XCTAssertEqual(groups, ["k l"])
        XCTAssertEqual(ScriptTail.flatScriptGroups("p_{i j k}").count, 0, "a flattened subscript is not repairable from the picture")
        XCTAssertTrue(ScriptTail.flatScriptGroups("d^{e^{f}}").isEmpty, "already nested")
        XCTAssertTrue(ScriptTail.flatScriptGroups(#"\frac{a}{b}"#).isEmpty)
    }

    func testRegionReadingIsAdoptedOnlyWhenItAddsNesting() {
        XCTAssertEqual(ScriptTail.adoptable(groupContent: "k l", reading: "k^{l}"), "k^{l}")
        XCTAssertNil(ScriptTail.adoptable(groupContent: "k l", reading: "k l"), "nothing added")
        XCTAssertNil(ScriptTail.adoptable(groupContent: "k l", reading: "k^{2}"), "invents a symbol")
        XCTAssertNil(ScriptTail.adoptable(groupContent: "2 n", reading: "n^{2}"), "reorders the symbols")
        XCTAssertNil(ScriptTail.adoptable(groupContent: "k l", reading: ""))
    }

    func testNestedScriptDetection() {
        XCTAssertTrue(ScriptTail.hasNestedScript("d^{e_{f}}"))
        XCTAssertTrue(ScriptTail.hasNestedScript("x_{a^{b}}"))
        XCTAssertTrue(ScriptTail.hasNestedScript("a_{b_{c}}"))
        XCTAssertFalse(ScriptTail.hasNestedScript("x_{i}^{2} + y_{j}^{3}"))
        XCTAssertFalse(ScriptTail.hasNestedScript("\\frac{a}{b}"))
        XCTAssertFalse(ScriptTail.hasNestedScript("\\sum_{i=1}^{n} x_{i}"))
    }
}
