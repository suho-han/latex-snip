import XCTest
import CoreGraphics
@testable import LaTeXSnip

final class ImageInkTests: XCTestCase {

    private func canvas(_ width: Int, _ height: Int, gray: CGFloat) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: gray, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private func canvasWithMark(covering fraction: Double) -> CGImage? {
        let width = 200, height = 100
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        let markHeight = CGFloat(Double(height) * fraction)
        context.fill(CGRect(x: 20, y: 40, width: CGFloat(width - 40),
                            height: max(1, markHeight)))
        return context.makeImage()
    }

    func testWhiteSelectionCountsAsEmpty() throws {
        let image = try XCTUnwrap(canvas(400, 120, gray: 1))
        XCTAssertEqual(ImageInk.coverage(image), 0, accuracy: 0.0001)
        XCTAssertFalse(ImageInk.hasContent(image))
    }

    func testBlackSelectionCountsAsEmptyToo() throws {
        // a solid dark crop has no text either, and the model invents content
        let image = try XCTUnwrap(canvas(400, 120, gray: 0))
        XCTAssertFalse(ImageInk.hasContent(image))
    }

    func testSingleStrayPixelIsNotContent() throws {
        guard let context = CGContext(data: nil, width: 700, height: 150,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return XCTFail("no context")
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 700, height: 150))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 300, y: 70, width: 6, height: 8))
        let image = try XCTUnwrap(context.makeImage())
        XCTAssertFalse(ImageInk.hasContent(image))
    }

    func testRealInkCountsAsContent() throws {
        let image = try XCTUnwrap(canvas(200, 100, gray: 1))
        XCTAssertFalse(ImageInk.hasContent(image))

        let marked = try XCTUnwrap(canvasWithMark(covering: 0.10))
        XCTAssertGreaterThan(ImageInk.coverage(marked), ImageInk.minimumCoverage)
        XCTAssertTrue(ImageInk.hasContent(marked))
    }

    func testCoverageMatchesThePaintedArea() throws {
        let marked = try XCTUnwrap(canvasWithMark(covering: 0.50))
        // 160 x 50 of a 200 x 100 canvas
        XCTAssertEqual(ImageInk.coverage(marked), 0.40, accuracy: 0.02)
    }
}
