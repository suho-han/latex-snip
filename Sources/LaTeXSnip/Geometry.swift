import Foundation
import CoreGraphics

/// Pure geometry helpers for mapping a two-click selection onto captured pixels.
///
/// Coordinate conventions
///  - selection: view points, top-left origin (the overlay view is flipped)
///  - image:     pixels, top-left origin (same convention as CGImage.cropping)
public enum CropGeometry {

    /// Axis-aligned rectangle between two points, regardless of direction.
    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    /// Maps a selection in view points onto the captured image's pixel grid.
    /// The result is snapped outward to whole pixels and clamped to the image.
    public static func pixelRect(selection: CGRect, viewSize: CGSize, imageSize: CGSize) -> CGRect {
        guard viewSize.width > 0, viewSize.height > 0,
              imageSize.width > 0, imageSize.height > 0 else { return .zero }

        let scaleX = imageSize.width / viewSize.width
        let scaleY = imageSize.height / viewSize.height

        let minX = max(0, (selection.minX * scaleX).rounded(.down))
        let minY = max(0, (selection.minY * scaleY).rounded(.down))
        let maxX = min(imageSize.width, (selection.maxX * scaleX).rounded(.up))
        let maxY = min(imageSize.height, (selection.maxY * scaleY).rounded(.up))

        let w = maxX - minX
        let h = maxY - minY
        guard w >= 1, h >= 1 else { return .zero }
        return CGRect(x: minX, y: minY, width: w, height: h)
    }

    /// A selection is usable once it is at least minimum points wide and tall.
    public static func isUsable(_ rect: CGRect, minimum: CGFloat = 6) -> Bool {
        rect.width >= minimum && rect.height >= minimum
    }

    /// Expands a tight crop by a margin (helps OCR: keeps a little whitespace).
    public static func expanded(_ rect: CGRect, by margin: CGFloat, within imageSize: CGSize) -> CGRect {
        guard rect.width > 0, rect.height > 0, margin > 0 else { return rect }
        let bounds = CGRect(origin: .zero, size: imageSize)
        let grown = rect.insetBy(dx: -margin, dy: -margin)
        let clamped = grown.intersection(bounds)
        return clamped.isNull || clamped.isEmpty ? rect : clamped
    }
}
