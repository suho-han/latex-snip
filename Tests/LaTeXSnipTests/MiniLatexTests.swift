import XCTest
import CoreGraphics
@testable import LaTeXSnip

final class MiniLatexTests: XCTestCase {

    func testFraction() {
        let parsed = MiniLatex.parse("\\frac{a}{b}")
        XCTAssertEqual(parsed.root, .frac(.glyphs("a"), .glyphs("b")))
        XCTAssertTrue(parsed.unknownCommands.isEmpty)
    }

    func testSuperscriptAndSubscript() {
        XCTAssertEqual(MiniLatex.parse("x^{2}").root, .script(.glyphs("x"), sup: .glyphs("2"), sub: nil))
        XCTAssertEqual(MiniLatex.parse("a_{n}").root, .script(.glyphs("a"), sup: nil, sub: .glyphs("n")))
        XCTAssertEqual(MiniLatex.parse("x_{1}^{2}").root, .script(.glyphs("x"), sup: .glyphs("2"), sub: .glyphs("1")))
        XCTAssertEqual(MiniLatex.parse("x^{2}_{1}").root, .script(.glyphs("x"), sup: .glyphs("2"), sub: .glyphs("1")))
    }

    func testSqrtAndNestedFraction() {
        let parsed = MiniLatex.parse("\\sqrt{\\frac{1}{n}}")
        XCTAssertEqual(parsed.root, .sqrt(.frac(.glyphs("1"), .glyphs("n"))))
    }

    func testUnknownCommandIsReported() {
        let parsed = MiniLatex.parse("\\foo{x}")
        XCTAssertEqual(parsed.unknownCommands, ["foo"])
    }

    func testSpacingCommandsAreNotUnknown() {
        let parsed = MiniLatex.parse("a\\,b\\;c\\!d")
        XCTAssertTrue(parsed.unknownCommands.isEmpty, "\(parsed.unknownCommands)")
    }

    func testMatrixTwoByTwo() {
        let parsed = MiniLatex.parse("\\begin{array} { l l } a & b \\\\ c & d \\end{array}")
        guard case .matrix(let rows) = parsed.root else {
            return XCTFail("expected matrix, got \(parsed.root)")
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].count, 2)
        XCTAssertEqual(rows[1].count, 2)
        XCTAssertEqual(rows[0][0], .glyphs("a"))
        XCTAssertEqual(rows[1][1], .glyphs("d"))
    }

    func testLeftRightDelimitersBecomeDelimitedNode() {
        let parsed = MiniLatex.parse("\\left( x \\right)")
        XCTAssertTrue(parsed.unknownCommands.isEmpty, "\(parsed.unknownCommands)")
        XCTAssertEqual(parsed.root, .delimited(.glyphs("("), .glyphs("x"), .glyphs(")")))
    }

    func testPMatrixCarriesItsOwnDelimiters() {
        let parsed = MiniLatex.parse("\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}")
        guard case .delimited(let open, .matrix(let rows), let close) = parsed.root else {
            return XCTFail("expected delimited matrix, got \(parsed.root)")
        }
        XCTAssertEqual(open, .glyphs("("))
        XCTAssertEqual(close, .glyphs(")"))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[1][1], .glyphs("d"))
    }

    /// Real papers write systems as \left\{ \begin{array}{rl} ... \right.
    func testEscapedBracesAndMidRender() {
        let latex = "\\left\\{ \\begin{array} { r l } & { C _ { b a } = \\{ ( i , j ) \\mid F ^ { a v g } < T _ { b a } \\} } \\\\ & { C _ { a m } } \\end{array} \\right."
        let output = MiniLatexRenderer.render(latex)
        XCTAssertTrue(output.unknownCommands.isEmpty, "\(output.unknownCommands)")
        XCTAssertNotNil(output.image)
    }

    func testTextCommandKeepsText() {
        let parsed = MiniLatex.parse("\\text{max}")
        XCTAssertEqual(parsed.root, .style(.roman, .glyphs("max")))
    }

    /// 미리보기가 직립/이탤릭을 구분하지 못하면 `dy`와 `\mathrm{d}y`가 같은 그림이
    /// 된다 — 실제 TeX는 이탤릭 변수와 직립 함수 이름을 다르게 조판한다.
    func testRendererDistinguishesItalicFromUpright() throws {
        // 글자 하나를 그려 잉크의 기울기로 확인한다: 이탤릭 d는 기둥이 기울고,
        // \mathrm{d}는 곧게 선다 (그림 자체가 증거).
        let italic = try XCTUnwrap(MiniLatexRenderer.render(#"d"#, baseSize: 44, maxWidth: 400).image)
        let upright = try XCTUnwrap(MiniLatexRenderer.render(#"\mathrm{d}"#, baseSize: 44, maxWidth: 400).image)
        let italicLean = try XCTUnwrap(BoldInk.glyphs(in: italic).max { $0.height < $1.height }).lean
        let uprightLean = try XCTUnwrap(BoldInk.glyphs(in: upright).max { $0.height < $1.height }).lean
        // lean의 부호는 방향, 크기가 기울기다 (직립 d도 그릇 모양 때문에 0.2 남짓)
        XCTAssertGreaterThan(abs(italicLean), abs(uprightLean) + 0.05,
                             "이탤릭 d(기울기 \(italicLean))가 \\mathrm{d}(\(uprightLean))보다 기울어야 한다")
    }

    func testRendererProducesImage() {
        let output = MiniLatexRenderer.render("\\frac{\\pi^{2}}{6}", baseSize: 28, maxWidth: 600, scale: 2)
        let image = try? XCTUnwrap(output.image)
        XCTAssertNotNil(image, "renderer returned no image")
        if let image {
            XCTAssertGreaterThan(image.width, 20)
            XCTAssertGreaterThan(image.height, 20)
        }
    }

    func testMathcalMapsToScriptLetters() {
        XCTAssertEqual(MiniLatex.scriptVariant("ABceg"), "\u{1D49C}\u{212C}\u{1D4B8}\u{212F}\u{210A}")
        XCTAssertEqual(MiniLatex.parse("\\mathcal{A}").root, .style(.script, .glyphs("A")))
    }

    func testAccentsParse() {
        XCTAssertEqual(MiniLatex.parse("\\hat{x}").root, .accent(.hat, .glyphs("x")))
        XCTAssertEqual(MiniLatex.parse("\\tilde{y}").root, .accent(.tilde, .glyphs("y")))
        XCTAssertEqual(MiniLatex.parse("\\overline{AB}").root, .accent(.overline, .glyphs("AB")))
        XCTAssertEqual(MiniLatex.parse("\\hat{\\mathbf{P}}_{i}").root,
                       .script(.accent(.hat, .style(.bold, .glyphs("P"))), sup: nil, sub: .glyphs("i")))
    }

    func testTextAndMathrmKeepTheirBody() {
        XCTAssertEqual(MiniLatex.parse("\\mathrm{pos}").root, .style(.roman, .glyphs("pos")))
        XCTAssertEqual(MiniLatex.parse("\\mathbf{G}").root, .style(.bold, .glyphs("G")))
    }

    /// The formula from a real capture: everything here must render, not fall
    /// back to the red "unknown command" marker.
    func testRealWorldFormulaHasNoUnknownCommands() {
        let latex = "\\mathbf { P } _ { i } ^ { \\{ \\mathrm { p o s } \\} } , \\mathbf { B } _ { i } ^ { \\{ \\mathrm { p o s } \\} } , "
            + "\\mathbf { P } _ { i } ^ { \\{ \\mathrm { n e g } \\} } = \\mathcal { A } _ { i } ( \\hat { \\mathbf { P } } _ { i } , \\mathbf { G } ) ,"
        let output = MiniLatexRenderer.render(latex)
        XCTAssertTrue(output.unknownCommands.isEmpty, "\(output.unknownCommands)")
        let image = try? XCTUnwrap(output.image)
        XCTAssertNotNil(image)
        if let image {
            XCTAssertGreaterThan(image.width, 200)
            XCTAssertGreaterThan(image.height, 20)
        }
    }

    func testRendererReportsUnknownCommands() {
        let output = MiniLatexRenderer.render("\\foo{1} + 2")
        XCTAssertEqual(output.unknownCommands, ["foo"])
    }

    func testRendererScalesDownToMaxWidth() {
        let long = String(repeating: "x + ", count: 60) + "y"
        let output = MiniLatexRenderer.render(long, baseSize: 28, maxWidth: 400, scale: 1)
        if let image = output.image {
            XCTAssertLessThanOrEqual(image.width, 460)
        } else {
            XCTFail("no image")
        }
    }

    /// 배경을 생략하면 투명 배경에 글리프만 남는다 — 다크 패널에서 색을 덧칠해
    /// 쓰기 위한 형태다.
    func testTransparentBackgroundKeepsAlpha() {
        let output = MiniLatexRenderer.render("x + y", background: nil)
        let image = try? XCTUnwrap(output.image)
        guard let image else { return }
        var transparentPixels = 0
        var inkedPixels = 0
        guard let data = image.dataProvider?.data as Data?,
              let bytes = data.withUnsafeBytes({ $0.bindMemory(to: UInt8.self).baseAddress }) else {
            XCTFail("픽셀을 읽을 수 없다")
            return
        }
        let count = data.count
        for offset in stride(from: 0, to: count - 3, by: 4) {
            let alpha = bytes[offset + 3]
            if alpha == 0 { transparentPixels += 1 } else { inkedPixels += 1 }
        }
        XCTAssertGreaterThan(inkedPixels, 0, "글리프가 그려져야 한다")
        XCTAssertGreaterThan(transparentPixels, 0, "배경은 투명해야 한다")
    }

    /// A real recognition result used to render with red "unknown command"
    /// markers for \ell and \prime; the preview is supposed to show the
    /// formula, not an error report.
    func testRealRecognitionResultRendersWithoutUnknownCommands() {
        let latex = "\\begin{array}{r l} &{\\mathbf{z}_{\\ell}^{\\prime} = \\mathrm{MS}(\\mathbf{x})} \\\\ "
            + "&{\\mathbf{z}_{\\ell}^{\\prime\\prime} = \\mathrm{MS}(\\mathbf{y})} \\end{array}"
        let output = MiniLatexRenderer.render(latex)
        XCTAssertTrue(output.unknownCommands.isEmpty, "\(output.unknownCommands)")
        XCTAssertNotNil(output.image)
    }

    /// Symbols a paper uses constantly: blackboard bold sets, the calligraphic
    /// phi, transposes and compositions.
    func testCommonSymbolsAreSupported() {
        for latex in ["\\mathbb{R}^{n}", "\\mathbb{N} \\subset \\mathbb{Z}",
                      "\\varphi \\circ \\psi", "A^{\\top}", "\\ell_{t}",
                      "f^{\\prime}(x)", "\\hbar \\omega", "\\triangle \\square"] {
            let output = MiniLatexRenderer.render(latex)
            XCTAssertTrue(output.unknownCommands.isEmpty,
                          "\(latex) -> \(output.unknownCommands)")
        }
    }

    func testBlackboardLettersMapToDoubleStruck() {
        // R sits in the letterlike block, A in the supplementary plane
        XCTAssertEqual(MiniLatex.blackboardVariant("R"), "\u{211D}")
        XCTAssertEqual(MiniLatex.blackboardVariant("A"), "\u{1D538}")
        XCTAssertEqual(MiniLatex.blackboardVariant("x"), "\u{1D569}")
        // digits keep their own double-struck forms
        XCTAssertEqual(MiniLatex.blackboardVariant("1"), "\u{1D7D9}")
    }
}
