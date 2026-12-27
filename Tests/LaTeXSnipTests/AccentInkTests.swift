import CoreGraphics
import XCTest
@testable import LaTeXSnip

final class AccentInkTests: XCTestCase {

    /// A letter with one wide mark above it (a hat) and nothing else.
    private func hattedLetter() -> CGImage? {
        let width = 48, height = 40
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 16, y: 6, width: 3, height: 18))       // the letter's stem
        context.fill(CGRect(x: 12, y: 31, width: 14, height: 3))      // one wide mark above it
        return context.makeImage()
    }

    func testFindsTheClaimedMarks() {
        let claims = AccentInk.claims(in: #"\hat{y} + \dot{z}"#)
        XCTAssertEqual(claims.map { $0.command }, ["hat", "dot"])
    }

    func testSeesNestedClaims() {
        // the outer hat hides the inner dot unless the scan goes inside
        let claims = AccentInk.claims(in: #"\hat{\mathbf{\dot{y}}}"#)
        XCTAssertEqual(claims.map { $0.command }, ["hat", "dot"])
    }

    func testInkCountsOneWideMark() throws {
        let image = try XCTUnwrap(hattedLetter())
        let marks = AccentInk.marks(in: image)
        XCTAssertEqual(marks.wide, 1, "one wide mark above the letter")
        XCTAssertEqual(marks.dot, 0, "there is no dot in the picture")
    }

    func testDropsTheExtraMark() throws {
        let image = try XCTUnwrap(hattedLetter())
        let repaired = AccentInk.verify(latex: #"\hat{\mathbf{\dot{y}}}"#, around: image)
        XCTAssertEqual(repaired, #"\hat{\mathbf{y}}"#, "the dot is not in the picture")
    }

    /// A stroke one pixel thick, drawn column by column. `profile` is the row
    /// index of the ink in each column (counted from the top), so the top edge
    /// is exactly what the classifier measures.
    private func mark(profile: [Int]) -> CGImage? {
        let imageWidth = profile.count + 8
        let imageHeight = 16
        guard let context = CGContext(data: nil, width: imageWidth, height: imageHeight,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for (index, top) in profile.enumerated() {
            let rect = CGRect(x: index + 4, y: imageHeight - 2 - top, width: 1, height: 1)
            context.fill(rect)
        }
        return context.makeImage()
    }

    func testMarkShapesComeFromTheEndsAndTheMiddle() throws {
        // \tilde at 10 pt: low end, crest, trough, high end
        let tilde = try XCTUnwrap(mark(profile: [1, 0, 0, 0, 0, 1, 1, 1, 0]))
        let tildeComponents = try XCTUnwrap(AccentAdd.components(of: tilde))
        XCTAssertEqual(AccentAdd.shape(of: try XCTUnwrap(tildeComponents.first)), .tilde)
        // \hat: both ends low, the middle high
        let hat = try XCTUnwrap(mark(profile: [2, 1, 0, 0, 0, 1, 2]))
        let hatComponents = try XCTUnwrap(AccentAdd.components(of: hat))
        XCTAssertEqual(AccentAdd.shape(of: try XCTUnwrap(hatComponents.first)), .hat)
    }

    /// Letters and a pair of tall thin rules, the way `\|x\|_2` renders.
    private func normBars() -> CGImage? {
        let width = 64, height = 40
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for x in [8, 11, 40, 43] { context.fill(CGRect(x: x, y: 4, width: 1, height: 30)) }
        context.fill(CGRect(x: 20, y: 12, width: 12, height: 14))     // a letter body
        return context.makeImage()
    }

    func testOnlyThePictureDecidesWhetherABarPairExists() throws {
        // a plain run of letters: no tall thin component, so an invented \left| pair goes
        let letters = try XCTUnwrap(hattedLetter())
        XCTAssertFalse(DelimiterInk.hasRule(in: letters))
        XCTAssertEqual(DelimiterInk.drop(latex: #"\left| y \right|"#, around: letters), "y")
        // the same call leaves a formula that has no pair alone
        XCTAssertNil(DelimiterInk.drop(latex: #"y = x"#, around: letters))
        // a real norm keeps its bars: the rules are taller than the letters, and
        // they must not inflate the reference height (measured on \(\|\mathbf{x}\|_2\))
        let bars = try XCTUnwrap(normBars())
        XCTAssertTrue(DelimiterInk.hasRule(in: bars))
        XCTAssertNil(DelimiterInk.drop(latex: #"\left\vert x \right\vert_{2}"#, around: bars))
    }

    func testKeepsMarksThatAreThere() throws {
        let image = try XCTUnwrap(hattedLetter())
        XCTAssertEqual(AccentInk.verify(latex: #"\hat{y}"#, around: image), #"\hat{y}"#)
        XCTAssertEqual(AccentInk.verify(latex: #"y = x + 1"#, around: image), #"y = x + 1"#)
    }

    // MARK: - marks at other sizes (pixel maps of real TeX renders, 200 dpi)

    private static let bar18 = [
        "###############",
        "###############",
    ]
    private static let hat18 = [
        ".....#.....",
        "....###....",
        "...##.##...",
        "..##...##..",
        ".##.....##.",
        "##.......##",
        "#.........#",
    ]
    private static let tilde18 = [
        "..####.......#",
        ".#..####...##.",
        "#.....######..",
        "........##....",
    ]
    private static let vec18 = [
        ".................#...",
        ".................#...",
        ".................##..",
        ".................###.",
        "#####################",
        "................####.",
        "................##...",
        "...............##....",
        "...............#.....",
    ]
    private static let vec10 = [
        ".........#.",
        ".........##",
        "###########",
        "###########",
        "........##.",
        "........#..",
    ]

    /// The mark, and under it (when asked) a solid block standing in for the letter.
    private func picture(_ rows: [String], letter: (width: Int, height: Int)? = nil) -> CGImage? {
        let markWidth = rows[0].count
        let width = max(markWidth, letter?.width ?? 0) + 16
        let height = rows.count + 3 + (letter?.height ?? 0) + 8
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for (row, line) in rows.enumerated() {
            for (column, pixel) in line.enumerated() where pixel == "#" {
                context.fill(CGRect(x: 8 + column, y: height - 5 - row, width: 1, height: 1))
            }
        }
        if let letter {
            context.fill(CGRect(x: 8, y: 4, width: letter.width, height: letter.height))
        }
        return context.makeImage()
    }

    private func shape(_ rows: [String]) throws -> AccentAdd.Mark? {
        let image = try XCTUnwrap(picture(rows))
        let components = try XCTUnwrap(AccentAdd.components(of: image))
        XCTAssertEqual(components.count, 1, "the mark is one piece of ink")
        return AccentAdd.shape(of: try XCTUnwrap(components.first))
    }

    /// The same mark is 1 px tall at 10 pt and 14 px at 24 pt, so the shape has
    /// to come from proportions. A two-row `\bar` used to be taken for a `\vec`.
    func testMarkShapesHoldOnLargeText() throws {
        XCTAssertEqual(try shape(Self.bar18), .bar)
        XCTAssertEqual(try shape(Self.hat18), .hat)
        XCTAssertEqual(try shape(Self.tilde18), .tilde)
        XCTAssertEqual(try shape(Self.vec18), .vec)
        XCTAssertEqual(try shape(Self.vec10), .vec)
    }

    /// Antialiasing lifts one foot of a small hat by a pixel; that is no tilde.
    func testAnUnevenHatIsStillAHat() throws {
        XCTAssertEqual(try shape(["...##..", "..#.##.", ".#...##", "#......"]), .hat)
    }

    func testMarksWeDoNotRestoreHaveNoShape() throws {
        XCTAssertNil(try shape(Array(Self.hat18.reversed())), "a \\check is not a hat")
        XCTAssertNil(try shape(Self.vec18.map { String($0.reversed()) }), "an arrow to the left is not \\vec")
        XCTAssertNil(try shape(["####", "####", "####", "####", "####"]), "a dot")
    }

    func testRestoresADroppedMarkOnLargeText() throws {
        for (rows, expected) in [(Self.bar18, #"\bar{x}"#), (Self.hat18, #"\hat{x}"#),
                                 (Self.tilde18, #"\tilde{x}"#), (Self.vec18, #"\vec{x}"#)] {
            let image = try XCTUnwrap(picture(rows, letter: (22, 22)))
            XCTAssertEqual(AccentAdd.apply(latex: "x", around: image), expected)
        }
    }

    /// The arrow reaches almost half the letter height, so a tight limit missed it
    /// and a `\vec` the model had read correctly was stripped.
    func testKeepsACorrectVecOnLargeText() throws {
        let image = try XCTUnwrap(picture(Self.vec18, letter: (22, 22)))
        XCTAssertEqual(AccentInk.verify(latex: #"\vec{x}"#, around: image), #"\vec{x}"#)
    }

    /// At 8 pt or on a low-resolution capture these marks are 3 px wide and look
    /// like a dot; a correct reading must survive that.
    func testKeepsASmallCheckAndBreve() throws {
        let image = try XCTUnwrap(picture(["#.#", ".#."], letter: (9, 9)))
        XCTAssertEqual(AccentInk.verify(latex: #"\check{x}"#, around: image), #"\check{x}"#)
        XCTAssertEqual(AccentInk.verify(latex: #"\breve{x}"#, around: image), #"\breve{x}"#)
        XCTAssertEqual(AccentInk.verify(latex: #"\hat{\check{x}}"#, around: image), #"\check{x}"#,
                       "one mark in the picture, so the invented hat goes")
    }

    func testStripsACheckThePictureDoesNotHave() throws {
        let image = try XCTUnwrap(picture(["...", "..."], letter: (9, 9)))
        XCTAssertEqual(AccentInk.verify(latex: #"\check{x}"#, around: image), "x")
    }

    /// `\frac{1}{n}` misread as `n`: the rule above the letter has ink over it.
    func testAFractionBarIsNotAnAccent() throws {
        let numerator = Array(repeating: "....#######....", count: 12)
        let rows = numerator + Array(repeating: "...............", count: 4) + Self.bar18
        let image = try XCTUnwrap(picture(rows, letter: (16, 22)))
        XCTAssertNil(AccentAdd.apply(latex: "n", around: image))
    }

    func testAnOverlineOverSeveralLettersIsNotABarOnOne() throws {
        let image = try XCTUnwrap(picture([String(repeating: "#", count: 28),
                                           String(repeating: "#", count: 28)], letter: (22, 22)))
        XCTAssertNil(AccentAdd.apply(latex: "x", around: image))
    }

    /// A letter with a one-pixel stroke above it, `gray` as anti-aliasing leaves it.
    private func faintBar(gray: CGFloat) -> CGImage? {
        guard let context = CGContext(data: nil, width: 40, height: 32,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 32))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 14, y: 6, width: 12, height: 14))
        context.setFillColor(CGColor(gray: gray, alpha: 1))
        context.fill(CGRect(x: 15, y: 23, width: 10, height: 1))
        return context.makeImage()
    }

    /// Captured on the MacBook Air: `\bar{x} + y` was read right and then stripped,
    /// because the bar was a gray row lighter than the ink threshold.
    func testKeepsABarThatAntiAliasingMadeFaint() throws {
        for gray in [0.6, 0.75] {
            let image = try XCTUnwrap(faintBar(gray: gray))
            XCTAssertEqual(AccentInk.verify(latex: #"\bar{x} + y"#, around: image), #"\bar{x} + y"#, "gray \(gray)")
            XCTAssertEqual(AccentInk.verify(latex: #"\bar{\dot{x}}"#, around: image), #"\bar{x}"#,
                           "the invented dot still goes")
        }
    }

    func testAnAlmostWhiteTraceIsNotAnAccent() throws {
        let image = try XCTUnwrap(faintBar(gray: 0.93))
        XCTAssertEqual(AccentInk.verify(latex: #"\bar{x}"#, around: image), "x")
    }
}
