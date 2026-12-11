import CoreGraphics
import XCTest
@testable import LaTeXSnip

final class GlyphStyleTests: XCTestCase {

    func testPrototypesDecode() {
        // 26글자 × 다섯 스타일 × 두 원형
        XCTAssertEqual(GlyphStyle.prototypes.count, 260)
        for prototype in GlyphStyle.prototypes {
            XCTAssertEqual(prototype.cells.count, GlyphStyle.grid * GlyphStyle.grid)
            XCTAssertTrue(prototype.cells.allSatisfy { $0 <= 2 })
        }
    }

    func testAVerdictFindsTheRoundTrippedStyle() throws {
        // 원형을 그대로 넣으면 그 스타일이 나온다: 판정 경로가 자기 표본을 알아본다
        var checked = 0
        for prototype in GlyphStyle.prototypes where ["C", "R", "L", "A"].contains(prototype.letter) {
            let verdict = try XCTUnwrap(GlyphStyle.verdict(prototype.cells, letter: prototype.letter))
            XCTAssertEqual(verdict.style, prototype.style)
            XCTAssertGreaterThanOrEqual(verdict.styleMargin, 0)
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 8)
    }

    func testTokensCountOneGlyphPerBlock() throws {
        let tokens = try XCTUnwrap(StyleRepair.visualTokens(#"f(x) \in \mathbb{C}"#))
        XCTAssertEqual(tokens.count, 6)
        XCTAssertEqual(tokens[5].letter, "C")
        XCTAssertEqual(tokens[5].wrapping, .bb)

        let set = try XCTUnwrap(StyleRepair.visualTokens(#"\mathcal{C} =\{x : x > 0\}"#))
        XCTAssertEqual(set.count, 9)
        XCTAssertEqual(set[0].wrapping, .cal)

        let inCommand = try XCTUnwrap(StyleRepair.visualTokens(#"x \in R"#))
        XCTAssertEqual(inCommand.count, 3)
    }

    func testTokensRejectStackedLayout() {
        // 위아래로 쌓이는 구조는 글리프 덩어리 개수와 토큰 개수가 맞지 않는다
        XCTAssertNil(StyleRepair.visualTokens(#"\frac{a}{b}"#))
        XCTAssertNil(StyleRepair.visualTokens(#"x^{2}"#))
        XCTAssertNil(StyleRepair.visualTokens(#"\sqrt{a + b}"#))
        XCTAssertNil(StyleRepair.visualTokens(#"\sum_{i} x_{i}"#))
        XCTAssertNil(StyleRepair.visualTokens(#"\left( a \right)"#))
    }

    func testColumnRunsSplitOnTwoBlankColumns() throws {
        let width = 60, height = 20
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 5, y: 5, width: 6, height: 10))
        context.fill(CGRect(x: 20, y: 4, width: 8, height: 12))
        context.fill(CGRect(x: 40, y: 5, width: 5, height: 10))
        let image = try XCTUnwrap(context.makeImage())
        let runs = ImageTools.columnRuns(image)
        XCTAssertEqual(runs.count, 3)
        XCTAssertEqual(runs.map { $0.x0 }, [5, 20, 40])
        // CG 는 아래에서 위로 그리므로 행 좌표는 그대로 뒤집혀 들어온다
        XCTAssertEqual(runs[1].y1 - runs[1].y0 + 1, 12)
    }

    func testCellsNormalizeAspectAndQuantize() throws {
        let width = 40, height = 40
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 10, y: 10, width: 20, height: 20))
        let image = try XCTUnwrap(context.makeImage())
        let cells = try XCTUnwrap(ImageTools.glyphCells(image, box: (x0: 10, x1: 29, y0: 10, y1: 29)))
        XCTAssertEqual(cells.count, GlyphStyle.grid * GlyphStyle.grid)
        XCTAssertTrue(cells.allSatisfy { $0 == 2 }, "가득 찬 정사각형은 모든 칸이 잉크다")
    }

    func testApplyNeedsTheSameNumberOfBlocksAndTokens() throws {
        // 블록 2개짜리 그림에 토큰 3개 읽기를 주면 손대지 않는다
        let image = try twoBlockImage()
        XCTAssertNil(StyleRepair.apply(latex: "A + B", around: image))
    }

    func testApplyNeedsExactlyOneCapital() throws {
        let image = try twoBlockImage()
        XCTAssertNil(StyleRepair.apply(latex: "A B", around: image))
    }

    func testApplyIsOffForStackedReads() throws {
        let image = try twoBlockImage()
        XCTAssertNil(StyleRepair.apply(latex: "A^{2}", around: image))
    }

    /// 두 덩어리짜리 그림 (블록 개수 정렬만 확인하는 데 쓴다)
    private func twoBlockImage() throws -> CGImage {
        let width = 40, height = 20
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 4, y: 4, width: 6, height: 12))
        context.fill(CGRect(x: 26, y: 4, width: 6, height: 12))
        return try XCTUnwrap(context.makeImage())
    }

    /// 실측 코퍼스(있다면): 스타일을 잃은 두 경우를 그림에서 되살린다
    func testCorpusRestoresDroppedStyle() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent(".build/control/control")
        let cases: [(String, String)] = [
            ("cal_c.png", #"f(x) \in \mathbb{C}"#),   // 모델이 자주 \mathbb 로 쓴다
            ("cal_set.png", #"C =\{x : x > 0\}"#),      // 스타일을 통째로 버린 읽기
        ]
        var checked = 0
        for (name, read) in cases {
            let url = folder.appendingPathComponent(name)
            try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "코퍼스 PNG 없음")
            let image = try XCTUnwrap(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let outcome = try XCTUnwrap(StyleRepair.apply(latex: read, around: image), name)
            XCTAssertTrue(outcome.applied, name)
            XCTAssertTrue(outcome.latex.contains(#"\mathcal{C}"#), "\(name): \(outcome.latex)")
            checked += 1
        }
        XCTAssertEqual(checked, 2)
    }

    func testCorpusKeepsPlainLetters() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent(".build/control/control")
        for name in ["in_plainC.png", "plainC.png", "plainL.png"] {
            let url = folder.appendingPathComponent(name)
            try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "코퍼스 PNG 없음")
            let image = try XCTUnwrap(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let read = name.hasPrefix("in_") ? #"C x + d"# : "C"
            let outcome = StyleRepair.apply(latex: read, around: image)
            XCTAssertNil(outcome, "\(name) 는 스타일이 없어야 한다")
        }
    }
}
