import AppKit
import XCTest
@testable import LaTeXSnip

/// The settings demo cards show the picture the recogniser worked on. The ink
/// (formula) has to land inside the visible box: a picture that is mostly white
/// padding used to be magnified on its ink and slide out of view, leaving an
/// apparently blank card.
final class RecognitionDemosTests: XCTestCase {
    /// A synthetic picture: white page with a small dark formula in the lower
    /// right corner — the shape that used to disappear.
    private func paddedPicture(width: Int, height: Int,
                               ink: (x: Int, y: Int, w: Int, h: Int)) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSColor.black.setFill()
        NSRect(x: CGFloat(ink.x), y: CGFloat(ink.y), width: CGFloat(ink.w), height: CGFloat(ink.h)).fill()
        image.unlockFocus()
        return image
    }

    private func darkFraction(in image: NSImage, box: CGRect) -> CGFloat {
        // Unused placeholder kept out: the ink-centre check snapshots the view
        // directly instead of reasoning about a second copy of its drawing code.
        return 0
    }

    /// The input picture drawn by CenteredImageView must put visible ink in the
    /// middle of the box, not pin it to the top or push it out of view.
    func testInkCentresInTheBox() throws {
        _ = NSApplication.shared
        // Mirror the real geometry: paper 100pt tall, view inset 9 → 82pt.
        let view = CenteredImageView(frame: NSRect(x: 0, y: 0, width: 590, height: 82))
        let picture = paddedPicture(width: 580, height: 152,
                                    ink: (x: 46, y: 50, w: 483, h: 64))
        view.image = picture
        view.layoutSubtreeIfNeeded()

        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let pixels = rep
        var darkRows: [Int] = []
        for y in 0..<pixels.pixelsHigh {
            var darkInRow = 0
            for x in 0..<pixels.pixelsWide {
                guard let color = pixels.colorAt(x: x, y: y) else { continue }
                if (color.redComponent + color.greenComponent + color.blueComponent) / 3 < 0.6 { darkInRow += 1 }
            }
            if darkInRow > 5 { darkRows.append(y) }
        }
        XCTAssertFalse(darkRows.isEmpty, "the drawn picture has no ink at all — view bounds \(view.bounds)")
        // The ink band must sit inside the middle of the view, not pinned to one
        // edge: both margins need real room (≥1pt of the box on each side).
        let top = Double(darkRows.first!)
        let bottom = Double(darkRows.last!)
        let height = Double(pixels.pixelsHigh)
        XCTAssertGreaterThan(top, 1.0, "ink hugs the top edge (y=\(top))")
        XCTAssertLessThan(bottom, height - 1.0, "ink spills past the bottom edge (y=\(bottom))")
        let span = (bottom - top) / height
        XCTAssertGreaterThan(span, 0.3, "ink fills only \(span) of the box — too small")
    }

    /// The bundled paper crops must be findable outside an .app bundle too, so
    /// the demo modes and tests can render them.
    func testBundledCropsResolveFromTheCheckout() {
        XCTAssertNotNil(RecognitionDemo.resource(named: "verify"), "candidate URLs: debug")
        XCTAssertNotNil(RecognitionDemo.resource(named: "scale"))
        XCTAssertNil(RecognitionDemo.resource(named: "missing"))
    }
}
