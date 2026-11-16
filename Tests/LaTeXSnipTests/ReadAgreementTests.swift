import XCTest
@testable import LaTeXSnip

final class ReadAgreementTests: XCTestCase {

    func testSpacingDifferencesStillAgree() {
        XCTAssertTrue(ReadAgreement.agrees("\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx",
                                           "\\int_{-\\infty}^{\\infty} e^{-x^2} dx"))
        XCTAssertTrue(ReadAgreement.agrees("$a+b$", "a + b"))
        XCTAssertTrue(ReadAgreement.agrees("\\frac{1}{2}\\quad x", "\\frac{1}{2}x"))
    }

    func testTypesettingDifferencesAreForgiven() {
        // measured pairs whose two readings said the same thing differently
        XCTAssertTrue(ReadAgreement.agrees("\\operatorname*{lim}_{h \\rightarrow 0} \\frac{f(x+h)-f(x)}{h}",
                                           "\\lim_{h \\to 0} \\frac{f(x+h)-f(x)}{h}"))
        XCTAssertTrue(ReadAgreement.agrees("\\{x \\in \\mathbb{R} \\, | \\, x > 0\\}",
                                           "\\{x \\in \\mathbb{R} \\mid x > 0\\}"))
        XCTAssertTrue(ReadAgreement.agrees("\\sum_{k = 0}^{\\infty} \\frac{(-1)^{k}}{2k+1}",
                                           "\\sum_{k = 0}^{\\infty}{\\frac{(-1)^{k}}{2k+1}}"))
        XCTAssertTrue(ReadAgreement.agrees("\\left( 1 + \\frac{1}{n} \\right)^{n}",
                                           "(1+\\frac{1}{n})^{n}"))
        XCTAssertTrue(ReadAgreement.agrees("L = - \\sum_{i} y_{i} l o g p_{i}", "L = - \\sum_{i} y_{i} \\log p_{i}"))
        // style wrappers and grid specs are not formula content
        XCTAssertTrue(ReadAgreement.agrees("\\mathbf{y}_{i} = \\frac{1}{\\mathcal{C}(\\mathbf{x})} \\sum_{j} f(\\mathbf{x}_{i}, \\mathbf{x}_{j})",
                                           "y_{i} = \\frac{1}{C(\\mathbf{x})} \\sum_{j} f(\\mathbf{x}_{i}, \\mathbf{x}_{j})"))
        XCTAssertTrue(ReadAgreement.agrees("\\left\\{\\begin{array}{l}{C_{ba}} \\\\ {C_{am}}\\end{array}\\right.",
                                           "\\left\\{\\begin{array}{l l}{C_{ba}} \\\\ {C_{am}}\\end{array}\\right."))
        XCTAssertTrue(ReadAgreement.agrees("\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}",
                                           "\\left(\\begin{array}{c c}{a} &{b} \\\\{c} &{d} \\end{array}\\right)"))
    }

    func testRealDifferencesDisagree() {
        // the measured fabrication: the second reading of the inverted crop was right
        XCTAssertFalse(ReadAgreement.agrees("\\frac{a}{\\frac{b}{c}} = \\frac{c}{d}",
                                            "\\frac{\\frac{a}{b}}{\\frac{c}{d}}"))
        // case slips and symbol slips are exactly what the check is for
        XCTAssertFalse(ReadAgreement.agrees("C^{2}", "c^{2}"))
        XCTAssertFalse(ReadAgreement.agrees("a \\preceq b", "a \\leq b"))
        XCTAssertFalse(ReadAgreement.agrees("\\tilde{x}", "\\ddot{x}"))
    }

    func testInversionKeepsTheInk() throws {
        let url = URL(fileURLWithPath: "Examples/equations/diffusion-step.png")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path))
        let image = try ImageTools.loadImage(url)
        let inverted = try XCTUnwrap(ImageTools.inverted(image))
        XCTAssertEqual(inverted.width, image.width)
        XCTAssertEqual(inverted.height, image.height)
        XCTAssertTrue(ImageInk.hasContent(inverted))
    }

    func testVerifyCanBeTurnedOffPerRun() {
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        XCTAssertTrue(store.verifyRead, "the second read is on by default")
        SettingsStore.Overrides.verifyRead = false
        defer { SettingsStore.Overrides.verifyRead = nil }
        XCTAssertFalse(store.verifyRead)
    }
}
