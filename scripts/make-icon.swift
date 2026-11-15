import AppKit
import Foundation

// Draws the LaTeXSnip app icon at several sizes and writes an .iconset folder.
// Usage: swift make-icon.swift <output.iconset>

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "./AppIcon.iconset"
let fileManager = FileManager.default
try? fileManager.createDirectory(atPath: outputPath, withIntermediateDirectories: true)

func render(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                     pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    let size = CGFloat(pixels)
    rep.size = NSSize(width: size, height: size)
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let inset = size * 0.045
    let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = size * 0.225
    let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    let top = NSColor(calibratedRed: 0.13, green: 0.20, blue: 0.34, alpha: 1.0)
    let bottom = NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.12, alpha: 1.0)
    if let gradient = NSGradient(colors: [top, bottom]) {
        gradient.draw(in: squircle, angle: -90)
    } else {
        top.setFill()
        squircle.fill()
    }

    NSColor(calibratedWhite: 1.0, alpha: 0.06).setStroke()
    squircle.lineWidth = max(1, size * 0.006)
    squircle.stroke()

    let glyphSize = size * 0.56
    let mathFont = NSFont(name: "STIXTwoMath-Regular", size: glyphSize)
        ?? NSFont(name: "STIXGeneral", size: glyphSize)
        ?? NSFont.systemFont(ofSize: glyphSize, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: mathFont,
        .foregroundColor: NSColor(calibratedWhite: 1.0, alpha: 0.97),
    ]
    let glyph = "\u{222B}" as NSString
    let glyphBounds = glyph.size(withAttributes: attributes)
    glyph.draw(at: NSPoint(x: (size - glyphBounds.width) / 2,
                           y: (size - glyphBounds.height) / 2 + size * 0.01),
               withAttributes: attributes)

    let bracketFont = NSFont.monospacedSystemFont(ofSize: size * 0.20, weight: .semibold)
    let bracketAttributes: [NSAttributedString.Key: Any] = [
        .font: bracketFont,
        .foregroundColor: NSColor(calibratedRed: 0.45, green: 0.88, blue: 0.72, alpha: 0.95),
    ]
    let open = "{" as NSString
    let close = "}" as NSString
    let closeSize = close.size(withAttributes: bracketAttributes)
    open.draw(at: NSPoint(x: size * 0.13, y: size * 0.17), withAttributes: bracketAttributes)
    close.draw(at: NSPoint(x: size - size * 0.13 - closeSize.width, y: size * 0.17), withAttributes: bracketAttributes)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let variants: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

var written = 0
for (name, pixels) in variants {
    guard let data = render(pixels: pixels) else {
        FileHandle.standardError.write(Data("failed to render \(name)\n".utf8))
        continue
    }
    let url = URL(fileURLWithPath: outputPath).appendingPathComponent(name)
    do {
        try data.write(to: url)
        written += 1
    } catch {
        FileHandle.standardError.write(Data("write failed for \(name): \(error)\n".utf8))
    }
}
print("wrote \(written) icon files to \(outputPath)")
