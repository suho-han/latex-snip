import XCTest
@testable import LaTeXSnip

final class GeometryTests: XCTestCase {

    func testPixelRectScalesWithBackingScale() {
        let rect = CropGeometry.pixelRect(selection: CGRect(x: 10, y: 10, width: 100, height: 50),
                                          viewSize: CGSize(width: 1440, height: 900),
                                          imageSize: CGSize(width: 2880, height: 1800))
        XCTAssertEqual(rect, CGRect(x: 20, y: 20, width: 200, height: 100))
    }

    func testRectNormalizesReversedDrag() {
        let rect = CropGeometry.rect(from: CGPoint(x: 120, y: 80), to: CGPoint(x: 20, y: 30))
        XCTAssertEqual(rect, CGRect(x: 20, y: 30, width: 100, height: 50))
    }

    func testPixelRectClampsToImageBounds() {
        let rect = CropGeometry.pixelRect(selection: CGRect(x: -50, y: -50, width: 300, height: 300),
                                          viewSize: CGSize(width: 100, height: 100),
                                          imageSize: CGSize(width: 100, height: 100))
        XCTAssertEqual(rect, CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    func testPixelRectRejectsDegenerateInput() {
        XCTAssertEqual(CropGeometry.pixelRect(selection: CGRect(x: 5, y: 5, width: 10, height: 10),
                                              viewSize: .zero,
                                              imageSize: CGSize(width: 10, height: 10)), .zero)
        XCTAssertEqual(CropGeometry.pixelRect(selection: CGRect(x: 1000, y: 1000, width: 10, height: 10),
                                              viewSize: CGSize(width: 100, height: 100),
                                              imageSize: CGSize(width: 100, height: 100)), .zero)
    }

    func testUsabilityThreshold() {
        XCTAssertFalse(CropGeometry.isUsable(CGRect(x: 0, y: 0, width: 5, height: 5)))
        XCTAssertTrue(CropGeometry.isUsable(CGRect(x: 0, y: 0, width: 6, height: 6)))
        XCTAssertTrue(CropGeometry.isUsable(CGRect(x: 0, y: 0, width: 400, height: 90)))
    }

    func testExpandedStaysInsideImage() {
        let rect = CropGeometry.expanded(CGRect(x: 2, y: 2, width: 10, height: 10), by: 6,
                                         within: CGSize(width: 20, height: 20))
        XCTAssertEqual(rect, CGRect(x: 0, y: 0, width: 18, height: 18))
    }
}

final class LatexSanitizerTests: XCTestCase {

    func testProseIsRecognised() {
        XCTAssertTrue(LatexSanitizer.looksLikeProse("In this section we describe the dataset and the evaluation protocol"))
        XCTAssertTrue(LatexSanitizer.looksLikeProse("\\text{We propose a new architecture that improves accuracy}"))
        XCTAssertTrue(LatexSanitizer.looksLikeProse("\\mathrm{Table ~ 2 ~ reports ~ the ~ results}"))
    }

    func testFormulasAreNotMistakenForProse() {
        // the one inline-text formula in the benchmark must stay accepted
        XCTAssertFalse(LatexSanitizer.looksLikeProse("\\lambda_{t} = 1 - \\beta_{t} \\; \\mathrm{for ~ all} \\; t"))
        XCTAssertFalse(LatexSanitizer.looksLikeProse("x = y + 1"))
        XCTAssertFalse(LatexSanitizer.looksLikeProse("\\frac{a}{b}"))
        XCTAssertFalse(LatexSanitizer.looksLikeProse("10\\,000"))
        XCTAssertFalse(LatexSanitizer.looksLikeProse("\\hat{y} = \\frac{1}{n}\\sum_{i} y_{i}"))
    }

    /// The exact shape that was misread as a sentence in a real run: an array
    /// of equations whose upright labels are two letters. Treating it as prose
    /// skipped the clipboard write and a paste brought up the previous text.
    func testLabeledMatrixEquationIsNotProse() {
        let latex = "\\begin{array}{r l} &{\\mathbf{z}_{\\ell}^{\\prime} = \\mathrm{MS}(\\mathbf{x})} \\\\ &{\\mathbf{z}_{\\ell}^{\\prime\\prime} = \\mathrm{MS}(\\mathbf{y})} \\end{array}"
        XCTAssertFalse(LatexSanitizer.looksLikeProse(latex))
        XCTAssertFalse(LatexSanitizer.looksLikeProse("\\mathrm{MS}(\\mathbf{x}) = \\mathrm{ID}"))
        XCTAssertFalse(LatexSanitizer.looksLikeProse("y = \\mathrm{ReLU}(\\mathbf{x})"))
    }

    func testMathSpacingIsCompacted() {
        let raw = "\\mathbf{P} _ { i } ^ { \\{ p o s \\} } , \\mathbf{B} _ { i } ^ { \\{ p o s \\} } , \\mathbf{P} _ { i } ^ { \\{ n e g \\} } = \\mathcal{A} _ { i } ( \\hat { \\mathbf{P} } _ { i } , G ) ,"
        XCTAssertEqual(LatexSanitizer.sanitize(raw),
                       "\\mathbf{P}_{i}^{\\{p o s\\}}, \\mathbf{B}_{i}^{\\{p o s\\}}, \\mathbf{P}_{i}^{\\{n e g\\}} = \\mathcal{A}_{i}(\\hat{\\mathbf{P}}_{i}, G),")
    }

    func testMathSpacingKeepsTextSpaces() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\text{ where } x > 0"), "\\text{ where } x > 0")
        XCTAssertEqual(LatexSanitizer.sanitize("x \\text{ for all } y"), "x \\text{ for all } y")
    }

    func testMathSpacingKeepsOperatorSpaces() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\sqrt { 1 - \\beta _ { t } }"),
                       "\\sqrt{1 - \\beta_{t}}")
        XCTAssertEqual(LatexSanitizer.sanitize("a + b = c"), "a + b = c")
        XCTAssertEqual(LatexSanitizer.sanitize("x \\, d x"), "x \\, d x")
    }

    func testDuplicateAccentIsCollapsed() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\hat { \\hat { y } } = a"), "\\hat{y} = a")
        XCTAssertEqual(LatexSanitizer.sanitize("\\bar{\\bar{x}}"), "\\bar{x}")
        XCTAssertEqual(LatexSanitizer.sanitize("\\hat{\\hat{y}}_i"), "\\hat{y}_i")
    }

    func testDifferentAccentsStayNested() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\hat{\\bar{y}}"), "\\hat{\\bar{y}}")
        XCTAssertEqual(LatexSanitizer.sanitize("\\vec{\\dot{x}}"), "\\vec{\\dot{x}}")
    }

    func testSingleAccentIsUntouched() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\hat{y}"), "\\hat{y}")
        XCTAssertEqual(LatexSanitizer.sanitize("\\overline{\\alpha}_t"), "\\overline{\\alpha}_t")
    }

    func testStripsCodeFenceAndDollarDelimiters() {
        let fence = String(repeating: "`", count: 3)
        let raw = fence + "latex\n$$ \\frac{a}{b} $$\n" + fence
        XCTAssertEqual(LatexSanitizer.sanitize(raw), "\\frac{a}{b}")
    }

    func testStripsInlineDelimiters() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\( x^2 + y^2 \\)"), "x^2 + y^2")
        XCTAssertEqual(LatexSanitizer.sanitize("\\[ \\int_0^1 f(x)\\,dx \\]"), "\\int_0^1 f(x)\\,dx")
    }

    func testStripsDocumentWrapper() {
        let raw = "\\documentclass{article}\n\\usepackage{amsmath}\n\\begin{document}\n$E = mc^2$\n\\end{document}"
        XCTAssertEqual(LatexSanitizer.sanitize(raw), "E = mc^2")
    }

    func testCollapsesNewlines() {
        XCTAssertEqual(LatexSanitizer.sanitize("a + b\n\n  =  c"), "a + b = c")
    }

    func testEmptyInput() {
        XCTAssertEqual(LatexSanitizer.sanitize("   \n "), "")
    }

    func testUnicodeFallback() {
        let out = LatexSanitizer.fromUnicode("\u{222B}\u{2080}\u{221E} \u{221A}\u{03C0} dx")
        XCTAssertTrue(out.contains("\\int"))
        XCTAssertTrue(out.contains("\\sqrt"))
        XCTAssertTrue(out.contains("\\pi"))
        XCTAssertTrue(out.contains("\\infty"))
    }

    func testUprightLabelsAreCompacted() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\mathrm { p o s }"), "\\mathrm{pos}")
        XCTAssertEqual(LatexSanitizer.sanitize("\\operatorname* { d e t } A = a d - b c"),
                       "\\operatorname*{det} A = a d - b c")
        XCTAssertEqual(LatexSanitizer.sanitize("\\mathbf{ P }"), "\\mathbf{P}")
    }

    func testTextCommandKeepsRealSpaces() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\text{hello world}"), "\\text{hello world}")
    }

    func testCompactionKeepsRealWorldFormulaReadable() {
        let raw = "\\mathbf { P } _ { i } ^ { \\{ \\mathrm { p o s } \\} } , \\mathcal { A } _ { i }"
        XCTAssertEqual(LatexSanitizer.sanitize(raw),
                       "\\mathbf{P}_{i}^{\\{\\mathrm{pos}\\}}, \\mathcal{A}_{i}")
    }

    func testCompactionLeavesUnbalancedInputAlone() {
        XCTAssertEqual(LatexSanitizer.sanitize("\\mathrm{p o s"), "\\mathrm{p o s")
    }

    func testBraceBalance() {
        XCTAssertTrue(LatexSanitizer.hasBalancedBraces("\\frac{a}{b}"))
        XCTAssertFalse(LatexSanitizer.hasBalancedBraces("\\frac{a}{b"))
        XCTAssertFalse(LatexSanitizer.hasBalancedBraces("a}"))
    }
}

final class ClipboardTests: XCTestCase {

    private func restorePasteboard(_ previous: String?) {
        if let previous {
            Clipboard.copy(previous)
        } else {
            NSPasteboard.general.clearContents()
        }
    }

    func testCopyAndRead() {
        let payload = "\\frac{1}{2} " + UUID().uuidString
        XCTAssertTrue(Clipboard.copy(payload))
        XCTAssertEqual(Clipboard.read(), payload)
    }

    func testEmptyStringIsRejected() {
        XCTAssertFalse(Clipboard.copy(""))
    }

    /// A sentence-looking result still replaces the clipboard. Skipping the
    /// write left the previous content in place, so a paste produced an
    /// unrelated value — the bug a user reported as "다른 값이 복사됨".
    func testProseLookingResultStillReplacesTheClipboard() {
        let previous = Clipboard.read()
        addTeardownBlock { self.restorePasteboard(previous) }
        Clipboard.copy("previous value that must not survive")

        let prose = "In this section we describe the dataset and the evaluation protocol"
        XCTAssertTrue(LatexSanitizer.looksLikeProse(prose), "the fixture must still look like prose")
        XCTAssertTrue(Clipboard.copy(prose))
        XCTAssertEqual(Clipboard.read(), prose, "stale clipboard content survived the copy")
    }
}

final class SettingsStoreTests: XCTestCase {

    /// A scratch defaults suite that is removed even when an assertion fails,
    /// so repeated test runs do not leave domains behind on the machine.
    private func scratchStore() -> SettingsStore {
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return SettingsStore(suite: suite)
    }

    func testDefaultsAndRoundTrip() throws {
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        XCTAssertEqual(store.backend, RecognizerBackend.defaultBackend)
        XCTAssertFalse(store.prompt.isEmpty)
        XCTAssertEqual(store.hotKeyCode, 7)                      // X
        XCTAssertEqual(store.hotKeyModifiers, 768)               // ⌘⇧ (cmd 256 + shift 512)

        store.backend = .openai
        store.hotKeyCode = 40
        store.hotKeyModifiers = 512

        let reopened = SettingsStore(suite: suite)
        XCTAssertEqual(reopened.backend, .openai)
        XCTAssertEqual(reopened.hotKeyCode, 40)
        XCTAssertEqual(reopened.hotKeyModifiers, 512)
    }

    func testOnDeviceIsTheDefaultAndTwoBackendsAreNetworkFree() {
        let store = scratchStore()
        XCTAssertEqual(store.backend, RecognizerBackend.defaultBackend)
        XCTAssertFalse(store.backend.usesExternalService)
        XCTAssertFalse(RecognizerBackend.pix2text.usesExternalService)
        XCTAssertTrue(RecognizerBackend.codex.usesExternalService)
        XCTAssertTrue(RecognizerBackend.openai.usesExternalService)
        XCTAssertEqual(RecognizerBackend.allCases.first, RecognizerBackend.defaultBackend)
    }

    func testHistoryDeduplicatesAndKeepsOrder() {
        let store = scratchStore()
        store.remember("a")
        store.remember("b")
        store.remember("a")
        XCTAssertEqual(store.history, ["a", "b"])
        XCTAssertEqual(store.history.count, 2, "the newest entry wins, no duplicates")
    }
}

final class SelfTestTests: XCTestCase {
    func testBuiltInSelfTest() {
        XCTAssertTrue(SelfTest.run(verbose: false))
    }
}

final class HotKeyNameTests: XCTestCase {
    func testDescribeUsesCarbonModifierMasks() {
        let text = HotKeyNames.describe(keyCode: 37,
                                        modifiers: HotKeyNames.cmd | HotKeyNames.option | HotKeyNames.control)
        XCTAssertEqual(text, "\u{2303}\u{2325}\u{2318}L")
    }
}
