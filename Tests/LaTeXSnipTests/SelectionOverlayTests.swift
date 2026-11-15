import XCTest
import AppKit
@testable import LaTeXSnip

final class SelectionOverlayTests: XCTestCase {

    private func makeImage(width: Int, height: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    func testSelectionViewDrawsDimmedScreenshot() throws {
        let image = try XCTUnwrap(makeImage(width: 120, height: 60))
        let view = SelectionView(image: image, viewSize: CGSize(width: 240, height: 120))
        view.frame = CGRect(x: 0, y: 0, width: 240, height: 120)

        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240, pixelsHigh: 120,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        view.draw(view.bounds)
        NSGraphicsContext.restoreGraphicsState()

        let color = try XCTUnwrap(rep.colorAt(x: 120, y: 60))
        // white screenshot painted under a 35% black dim layer
        XCTAssertLessThan(color.brightnessComponent, 0.95)
        XCTAssertGreaterThan(color.brightnessComponent, 0.5)
    }

    func testSelectionWindowIsBorderlessAndKeyable() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let window = SelectionWindow(screen: screen)
        XCTAssertFalse(window.styleMask.contains(.titled))
        XCTAssertTrue(window.canBecomeKey)
        XCTAssertEqual(window.level, .screenSaver)
        XCTAssertTrue(window.ignoresMouseEvents == false)
    }
}
