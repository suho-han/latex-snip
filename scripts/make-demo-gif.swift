// Builds a demo GIF (and a matching contact sheet PNG) for one recognition
// behavior. The frames carry real recogniser output, so the spec is data, not
// decoration: every string in the JSON was produced by an actual run.
//
//   swift scripts/make-demo-gif.swift spec.json
//
// spec:
// {
//   "out": "/tmp/scale.gif",
//   "width": 760, "height": 300, "delay": 1.6,
//   "frames": [
//     { "title": "읽기 전에 2배 확대 — 끔",
//       "subtitle": "작은 아래첨자가 뭉개진다",
//       "image": "/tmp/crop.png",        // optional: shows the pixels the model saw
//       "imageCaption": "모델이 보는 픽셀 (1×)",
//       "result": "\\mathbf{y}_i = ...",  // recogniser output (raw)
//       "verdict": "오답", "ok": false,
//       "note": "3회 중 1회 정답" }
//   ]
// }

import AppKit
import ImageIO
import UniformTypeIdentifiers

let bg = NSColor(srgbRed: 0.055, green: 0.086, blue: 0.149, alpha: 1)
let panel = NSColor(srgbRed: 0.082, green: 0.114, blue: 0.173, alpha: 1)
let mint = NSColor(srgbRed: 0.435, green: 0.890, blue: 0.714, alpha: 1)
let ink = NSColor(srgbRed: 0.910, green: 0.933, blue: 0.969, alpha: 1)
let faint = NSColor(srgbRed: 0.533, green: 0.573, blue: 0.651, alpha: 1)
let danger = NSColor(srgbRed: 1.0, green: 0.478, blue: 0.478, alpha: 1)

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
}

func loadJSON(_ path: String) -> [String: Any] {
    guard let data = FileManager.default.contents(atPath: path),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        FileHandle.standardError.write(("spec 을 읽을 수 없습니다: " + path + "\n").data(using: .utf8)!)
        exit(2)
    }
    return object
}

func rounded(_ rect: NSRect, radius: CGFloat, fill: NSColor, stroke: NSColor? = nil) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    fill.setFill()
    path.fill()
    if let stroke {
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

func drawText(_ string: String, in rect: NSRect, font: NSFont, color: NSColor,
              paragraph: NSParagraphStyle? = nil) -> CGFloat {
    let style = paragraph ?? NSMutableParagraphStyle()
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: color, .paragraphStyle: style,
    ]
    let attributed = NSAttributedString(string: string, attributes: attributes)
    let height = attributed.boundingRect(with: NSSize(width: rect.width, height: 10_000),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading]).height
    attributed.draw(with: NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: ceil(height)),
                    options: [.usesLineFragmentOrigin, .usesFontLeading])
    return ceil(height)
}

/// Draws `string` with its top edge at `top` (the bitmap context has its
/// origin at the bottom-left) and returns the next free top edge.
func drawTextTop(_ string: String, x: CGFloat, top: CGFloat, width: CGFloat,
                 font: NSFont, color: NSColor, spacing: CGFloat = 0) -> CGFloat {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    let attributed = NSAttributedString(string: string, attributes: [
        .font: font, .foregroundColor: color, .paragraphStyle: style,
    ])
    let measured = attributed.boundingRect(with: NSSize(width: width, height: 10_000),
                                           options: [.usesLineFragmentOrigin, .usesFontLeading])
    let height = ceil(measured.height)
    attributed.draw(with: NSRect(x: x, y: top - height, width: width, height: height),
                    options: [.usesLineFragmentOrigin, .usesFontLeading])
    return top - height - spacing
}

let wraps = NSMutableParagraphStyle()
wraps.lineBreakMode = .byCharWrapping

let spec = loadJSON(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "spec.json")
let width = CGFloat((spec["width"] as? Double) ?? 760)
let height = CGFloat((spec["height"] as? Double) ?? 300)
let delay = (spec["delay"] as? Double) ?? 1.6
let outPath = (spec["out"] as? String) ?? "/tmp/demo.gif"
let frames = (spec["frames"] as? [[String: Any]]) ?? []

guard !frames.isEmpty else {
    FileHandle.standardError.write("프레임이 없습니다\n".data(using: .utf8)!)
    exit(2)
}

var images: [CGImage] = []

for frame in frames {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(width), pixelsHigh: Int(height),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    bg.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()

    let pad: CGFloat = 22
    let card = NSRect(x: pad, y: pad, width: width - pad * 2, height: height - pad * 2)

    // A full-window screenshot (settings / menu) is drawn as-is, scaled to fit.
    if let path = frame["fullImage"] as? String, let shot = NSImage(contentsOfFile: path) {
        let target = card.insetBy(dx: 4, dy: 4)
        let scale = min(target.width / max(shot.size.width, 1), target.height / max(shot.size.height, 1))
        let size = NSSize(width: shot.size.width * scale, height: shot.size.height * scale)
        let origin = NSPoint(x: target.midX - size.width / 2, y: target.midY - size.height / 2)
        shot.draw(in: NSRect(origin: origin, size: size))
        if let label = frame["label"] as? String, !label.isEmpty {
            let text = NSAttributedString(string: label, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: mint,
            ])
            let chip = NSSize(width: text.size().width + 20, height: 24)
            let rect = NSRect(x: origin.x + size.width - chip.width - 14, y: origin.y + 10,
                              width: chip.width, height: chip.height)
            rounded(rect, radius: 12, fill: mint.withAlphaComponent(0.16))
            text.draw(at: NSPoint(x: rect.minX + 10, y: rect.midY - text.size().height / 2))
        }
        NSGraphicsContext.restoreGraphicsState()
        if let cg = rep.cgImage { images.append(cg) }
        continue
    }

    rounded(card, radius: 18, fill: panel, stroke: color(0x233047))

    // Header: mint dot + item title, state in the subtitle.
    let dotRect = NSRect(x: card.minX + 20, y: card.maxY - 34, width: 8, height: 8)
    mint.setFill()
    NSBezierPath(ovalIn: dotRect).fill()
    let title = (frame["title"] as? String) ?? ""
    _ = drawText(title, in: NSRect(x: dotRect.maxX + 8, y: card.maxY - 42,
                                   width: card.width - 80, height: 24),
                 font: .systemFont(ofSize: 17, weight: .semibold), color: ink)
    let subtitle = (frame["subtitle"] as? String) ?? ""
    var y = card.maxY - 66
    if !subtitle.isEmpty {
        y -= drawText(subtitle, in: NSRect(x: card.minX + 20, y: y - 16,
                                           width: card.width - 40, height: 18),
                      font: .systemFont(ofSize: 12), color: faint)
    }

    // Left: the pixels the recogniser actually received.
    var textX = card.minX + 20
    if let imagePath = frame["image"] as? String,
       let nsimage = NSImage(contentsOfFile: imagePath) {
        let box = NSRect(x: card.minX + 20, y: card.minY + 28, width: 520, height: card.height - 130)
        rounded(box, radius: 12, fill: .white)
        let inset = box.insetBy(dx: 12, dy: 12)
        let size = nsimage.size
        // A frame can pin the pixel scale it was captured at: "zoom" draws at
        // that multiple (nearest-neighbour when asked) so two frames can show
        // "same region, fewer pixels" vs "same region, more pixels".
        let zoom = (frame["zoom"] as? Double).map { CGFloat($0) }
        let scale = zoom ?? min(inset.width / max(size.width, 1), inset.height / max(size.height, 1))
        let drawSize = NSSize(width: size.width * scale, height: size.height * scale)
        let origin = NSPoint(x: inset.midX - drawSize.width / 2, y: inset.midY - drawSize.height / 2)
        if (frame["debug"] as? Bool) == true {
            print("debug frame=\(title) image=\(size) zoom=\(String(describing: zoom)) scale=\(scale) draw=\(drawSize) inset=\(inset) box=\(box)")
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: inset, xRadius: 6, yRadius: 6).addClip()
        if (frame["nearest"] as? Bool) == true {
            NSGraphicsContext.current?.imageInterpolation = .none
        }
        nsimage.draw(in: NSRect(origin: origin, size: drawSize))
        NSGraphicsContext.restoreGraphicsState()
        let caption = (frame["imageCaption"] as? String) ?? ""
        if !caption.isEmpty {
            _ = drawText(caption, in: NSRect(x: box.minX, y: card.minY + 6, width: box.width, height: 16),
                         font: .systemFont(ofSize: 11), color: faint)
        }
        textX = box.maxX + 20
    }

    // Right: recogniser output in its own code card, plus the verdict badge.
    let textWidth = card.maxX - 24 - textX
    let panelRect = NSRect(x: textX - 14, y: card.minY + 24,
                           width: textWidth + 28, height: card.height - 126)
    rounded(panelRect, radius: 12, fill: color(0x0F1622), stroke: color(0x1E2A3D))
    let innerX = panelRect.minX + 14
    let innerW = panelRect.width - 28
    var cursor = panelRect.maxY - 12
    cursor = drawTextTop("결과 (인식된 LaTeX)", x: innerX, top: cursor, width: innerW,
                         font: .systemFont(ofSize: 11, weight: .semibold), color: faint, spacing: 8)
    let result = (frame["result"] as? String) ?? ""
    cursor = drawTextTop(result, x: innerX, top: cursor, width: innerW,
                         font: .monospacedSystemFont(ofSize: 12, weight: .regular),
                         color: ink, spacing: 12)
    let verdict = (frame["verdict"] as? String) ?? ""
    if !verdict.isEmpty {
        let ok = (frame["ok"] as? Bool) ?? false
        let tint = ok ? mint : danger
        let label = NSAttributedString(string: verdict, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: tint,
        ])
        let badge = NSSize(width: label.size().width + 18, height: 20)
        let badgeRect = NSRect(x: innerX, y: cursor - badge.height, width: badge.width, height: badge.height)
        rounded(badgeRect, radius: 10, fill: tint.withAlphaComponent(0.14))
        label.draw(at: NSPoint(x: badgeRect.minX + 9, y: badgeRect.midY - label.size().height / 2))
        cursor = badgeRect.minY
    }
    let note = (frame["note"] as? String) ?? ""
    if !note.isEmpty {
        _ = drawText(note, in: NSRect(x: textX, y: card.minY + 30, width: textWidth, height: 18),
                     font: .systemFont(ofSize: 11), color: faint)
    }

    // Footer wordmark, same as the app's panels.
    _ = drawText("LaTeXSnip", in: NSRect(x: card.minX + 20, y: card.minY + 8, width: 200, height: 14),
                 font: .systemFont(ofSize: 10), color: color(0x3B4A63))

    NSGraphicsContext.restoreGraphicsState()
    guard let cg = rep.cgImage else { continue }
    images.append(cg)
}

// Contact sheet: a grid of every frame (up to four per row).
let columns = min(images.count, 4)
let rows = (images.count + columns - 1) / columns
let sheetWidth = width * CGFloat(columns)
let sheetHeight = height * CGFloat(rows)
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil,
                             pixelsWide: Int(sheetWidth), pixelsHigh: Int(sheetHeight),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                             isPlanar: false, colorSpaceName: .deviceRGB,
                             bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
bg.setFill()
NSRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight).fill()
for (index, image) in images.enumerated() {
    let column = index % columns
    let row = index / columns
    let rect = NSRect(x: CGFloat(column) * width,
                      y: sheetHeight - CGFloat(row + 1) * height,
                      width: width, height: height)
    NSImage(cgImage: image, size: NSSize(width: width, height: height)).draw(in: rect)
}
NSGraphicsContext.restoreGraphicsState()
let sheetPath = (outPath as NSString).deletingPathExtension + "-frames.png"
if let png = sheet.representation(using: .png, properties: [:]) {
    try? png.write(to: URL(fileURLWithPath: sheetPath))
}

guard let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL,
                                                        UTType.gif.identifier as CFString,
                                                        images.count, nil) else {
    FileHandle.standardError.write("GIF 를 쓸 수 없습니다: \(outPath)\n".data(using: .utf8)!)
    exit(2)
}
let frameDelays = frames.map { (frame: [String: Any]) -> Double in
    (frame["delay"] as? Double) ?? delay
}
let loopProperties: [String: Any] = [
    kCGImagePropertyGIFDictionary as String: [
        kCGImagePropertyGIFLoopCount as String: 0,
    ],
]
CGImageDestinationSetProperties(destination, loopProperties as CFDictionary)
for (index, image) in images.enumerated() {
    let properties: [String: Any] = [
        kCGImagePropertyGIFDictionary as String: [
            kCGImagePropertyGIFDelayTime as String: frameDelays[index],
            kCGImagePropertyGIFUnclampedDelayTime as String: frameDelays[index],
        ],
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
}
if CGImageDestinationFinalize(destination) {
    print("gif: \(outPath) \(Int(width))x\(Int(height)) frames=\(images.count) delay=\(delay)s")
    print("sheet: \(sheetPath)")
} else {
    FileHandle.standardError.write("GIF 저장 실패\n".data(using: .utf8)!)
    exit(2)
}
