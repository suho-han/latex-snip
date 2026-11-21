import XCTest
@testable import LaTeXSnip

final class ScriptTailTests: XCTestCase {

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

    func testNestedScriptDetection() {
        XCTAssertTrue(ScriptTail.hasNestedScript("d^{e_{f}}"))
        XCTAssertTrue(ScriptTail.hasNestedScript("x_{a^{b}}"))
        XCTAssertTrue(ScriptTail.hasNestedScript("a_{b_{c}}"))
        XCTAssertFalse(ScriptTail.hasNestedScript("x_{i}^{2} + y_{j}^{3}"))
        XCTAssertFalse(ScriptTail.hasNestedScript("\\frac{a}{b}"))
        XCTAssertFalse(ScriptTail.hasNestedScript("\\sum_{i=1}^{n} x_{i}"))
    }
}
