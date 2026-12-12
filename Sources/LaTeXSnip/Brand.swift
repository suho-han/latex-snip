import AppKit

/// The app's own visual language.
///
/// Nothing here is a stock AppKit surface: the menus and the settings window
/// are drawn from these tokens so the product reads as one piece — navy glass,
/// a mint accent taken from the app icon, and math-keycap chips for shortcuts.
/// Every colour and measurement lives in this file, so restyling the whole
/// product means editing only this file.
public enum Brand {

    // MARK: - Colour

    /// Panel base: a deep navy that matches the app icon, top to bottom.
    public static let navyTop = srgb(0x0E1626)
    public static let navyBottom = srgb(0x05080F)
    /// Raised surfaces inside a panel (cards, fields, menu rows).
    public static let surface = srgb(0x151D2C)
    public static let surfaceHigh = srgb(0x1C2637)
    public static let surfaceHover = srgb(0x223047)
    /// Hairlines: white at low alpha so they sit on any navy shade.
    public static let stroke = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.09)
    public static let strokeStrong = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.18)
    /// Type.
    public static let text = srgb(0xEDF2F9)
    public static let textMuted = srgb(0x94A1B6)
    public static let textFaint = srgb(0x606D80)
    /// Accent: the mint of the icon's braces.
    public static let accent = srgb(0x6FE3B6)
    public static let accentInk = srgb(0x04211A)
    public static let danger = srgb(0xFF7E7E)
    public static let warn = srgb(0xFFC65C)

    public static func accentAlpha(_ alpha: CGFloat) -> NSColor {
        NSColor(srgbRed: 0.435, green: 0.890, blue: 0.714, alpha: alpha)
    }

    private static func srgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1)
    }

    // MARK: - Type

    public enum Font {
        public static func title(_ size: CGFloat = 15) -> NSFont {
            .systemFont(ofSize: size, weight: .semibold)
        }
        public static func body(_ size: CGFloat = 13) -> NSFont {
            .systemFont(ofSize: size, weight: .regular)
        }
        public static func strong(_ size: CGFloat = 13) -> NSFont {
            .systemFont(ofSize: size, weight: .medium)
        }
        public static func caption(_ size: CGFloat = 11) -> NSFont {
            .systemFont(ofSize: size, weight: .regular)
        }
        public static func mono(_ size: CGFloat = 12) -> NSFont {
            .monospacedSystemFont(ofSize: size, weight: .medium)
        }
        /// Small uppercase section label ("인식", "업데이트").
        public static func section() -> NSFont {
            .systemFont(ofSize: 10.5, weight: .semibold)
        }
    }

    // MARK: - Metrics

    public enum Metric {
        public static let panelRadius: CGFloat = 18
        public static let cardRadius: CGFloat = 12
        public static let controlRadius: CGFloat = 8
        public static let panelPadding: CGFloat = 16
        public static let cardPadding: CGFloat = 14
        public static let rowSpacing: CGFloat = 10
        public static let controlHeight: CGFloat = 30
        public static let menuWidth: CGFloat = 316
        public static let menuRowHeight: CGFloat = 34
        public static let settingsWidth: CGFloat = 720
        public static let settingsHeight: CGFloat = 780
    }

    // MARK: - Appearance

    /// The brand is a dark surface; keeping it dark in both system themes is a
    /// deliberate choice (a light-mode navy panel looks washed out).
    public static func enforceDark(_ object: NSView) {
        object.appearance = NSAppearance(named: .darkAqua)
    }

    public static func enforceDark(_ window: NSWindow) {
        window.appearance = NSAppearance(named: .darkAqua)
    }

    // MARK: - Drawing helpers

    public static func rounded(_ rect: NSRect, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    /// Fills a panel: navy gradient plus a soft inner highlight along the top
    /// edge, which is what makes the surface read as glass rather than a slab.
    public static func drawPanel(in rect: NSRect, radius: CGFloat) {
        let path = rounded(rect, radius)
        if let gradient = NSGradient(colors: [navyTop, navyBottom]) {
            gradient.draw(in: path, angle: -90)
        } else {
            navyTop.setFill()
            path.fill()
        }
        strokeStrong.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    /// Fills a raised surface (card, field, menu row).
    public static func drawSurface(in rect: NSRect, radius: CGFloat, fill: NSColor = surface) {
        let path = rounded(rect, radius)
        fill.setFill()
        path.fill()
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    public static func textAttributes(_ font: NSFont, _ color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: color]
    }

    /// Draws one line of text inside `rect`, vertically centred.
    public static func draw(_ string: String,
                            font: NSFont,
                            color: NSColor,
                            in rect: NSRect,
                            alignment: NSTextAlignment = .left,
                            truncated: Bool = true) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = truncated ? .byTruncatingTail : .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        let size = (string as NSString).size(withAttributes: attributes)
        let y = rect.midY - size.height / 2
        (string as NSString).draw(with: NSRect(x: rect.minX, y: y, width: rect.width, height: size.height),
                                  options: [.usesLineFragmentOrigin],
                                  attributes: attributes)
    }

    /// A shortcut chip ("⌘ ⇧ X") drawn as one rounded keycap.
    public static func drawKeycap(_ label: String,
                                  in rect: NSRect,
                                  font: NSFont = Brand.Font.mono(11),
                                  fill: NSColor = surfaceHigh,
                                  textColor: NSColor = text,
                                  strokeColor: NSColor = strokeStrong) {
        let path = rounded(rect, 5)
        fill.setFill()
        path.fill()
        strokeColor.setStroke()
        path.lineWidth = 1
        path.stroke()
        draw(label, font: font, color: textColor, in: rect, alignment: .center)
    }

    public static func keycapWidth(_ label: String, font: NSFont = Brand.Font.mono(11)) -> CGFloat {
        let size = (label as NSString).size(withAttributes: [.font: font])
        return ceil(size.width) + 12
    }
}

// MARK: - Panels and cards

/// Rounded navy surface with the brand gradient. Used as the backing view of
/// both the status menu and the settings window.
public final class BrandPanelBackground: NSView {
    public var cornerRadius: CGFloat = Brand.Metric.panelRadius { didSet { needsDisplay = true } }

    public override var isFlipped: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        Brand.drawPanel(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: cornerRadius)
    }
}

/// A raised card that groups related settings or menu rows.
public final class BrandCard: NSView {
    public var radius: CGFloat = Brand.Metric.cardRadius { didSet { needsDisplay = true } }
    public var fill: NSColor = Brand.surface { didSet { needsDisplay = true } }

    public override var isFlipped: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        Brand.drawSurface(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: radius, fill: fill)
    }
}

/// A flipped container: scroll views anchor an unflipped document view at the
/// bottom, which would open the settings window scrolled to the end.
public final class FlippedContainer: NSView {
    public override var isFlipped: Bool { true }
}

/// 투명 창 안에 그리는 브랜드 패널 배경(첫 실행 안내·권한 안내가 같이 쓴다).
/// 창은 투명하고 모서리는 여기서 그리므로, 어떤 배경 위에도 같은 모양으로 뜼다.
public final class BrandPanelView: NSView {
    public override var isFlipped: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        Brand.drawPanel(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: Brand.Metric.panelRadius)
    }
}

/// 1-pixel separator that stays visible on the navy surface.
public final class BrandHairline: NSView {
    public override var isFlipped: Bool { true }
    public override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    public override func draw(_ dirtyRect: NSRect) {
        Brand.stroke.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}

/// Small round status light (permission granted / missing).
public final class BrandDot: NSView {
    public var color: NSColor = Brand.accent { didSet { needsDisplay = true } }
    public var diameter: CGFloat = 7 { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }

    public override var intrinsicContentSize: NSSize { NSSize(width: diameter, height: diameter) }
    public override var isFlipped: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = NSRect(x: (bounds.width - diameter) / 2, y: (bounds.height - diameter) / 2,
                          width: diameter, height: diameter)
        color.withAlphaComponent(0.28).setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: -3, dy: -3)).fill()
        color.setFill()
        NSBezierPath(ovalIn: rect).fill()
    }
}

/// The app mark: navy squircle, white integral, mint braces — the same drawing
/// as the .icns icon, so the window header and the icon agree.
public final class BrandMarkView: NSView {
    public override var isFlipped: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        let side = min(bounds.width, bounds.height)
        let rect = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let squircle = Brand.rounded(rect, side * 0.225)
        if let gradient = NSGradient(colors: [NSColor(srgbRed: 0.13, green: 0.20, blue: 0.34, alpha: 1),
                                              NSColor(srgbRed: 0.05, green: 0.07, blue: 0.12, alpha: 1)]) {
            gradient.draw(in: squircle, angle: -90)
        } else {
            Brand.navyTop.setFill()
            squircle.fill()
        }
        NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10).setStroke()
        squircle.lineWidth = 1
        squircle.stroke()

        let mathFont = NSFont(name: "STIXTwoMath-Regular", size: side * 0.56)
            ?? NSFont.systemFont(ofSize: side * 0.56, weight: .medium)
        let glyph = "\u{222B}" as NSString
        let glyphSize = glyph.size(withAttributes: [.font: mathFont])
        glyph.draw(at: NSPoint(x: (side - glyphSize.width) / 2, y: (side - glyphSize.height) / 2),
                   withAttributes: [.font: mathFont,
                                    .foregroundColor: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.97)])

        let braceFont = NSFont.monospacedSystemFont(ofSize: side * 0.22, weight: .semibold)
        let braceAttributes: [NSAttributedString.Key: Any] = [
            .font: braceFont,
            .foregroundColor: Brand.accent,
        ]
        ("{" as NSString).draw(at: NSPoint(x: side * 0.10, y: side * 0.62), withAttributes: braceAttributes)
        let close = "}" as NSString
        let closeSize = close.size(withAttributes: braceAttributes)
        close.draw(at: NSPoint(x: side - side * 0.10 - closeSize.width, y: side * 0.62),
                   withAttributes: braceAttributes)
    }
}

// MARK: - Menu bar icon

public enum BrandIcon {
    /// A template image (alpha only) for the menu bar: the integral with two
    /// mint-brace strokes, drawn thin enough to survive an 18 pt bar.
    public static func statusBarImage(height: CGFloat = 17) -> NSImage {
        let width = ceil(height * 0.86)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            NSColor.black.setStroke()
            let glyphFont = NSFont(name: "STIXTwoMath-Regular", size: rect.height * 0.92)
                ?? NSFont.systemFont(ofSize: rect.height * 0.92, weight: .regular)
            let glyph = "\u{222B}" as NSString
            let size = glyph.size(withAttributes: [.font: glyphFont])
            glyph.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                       withAttributes: [.font: glyphFont, .foregroundColor: NSColor.black])
            let tick = max(1.6, rect.width * 0.13)
            for x in [rect.minX + tick / 2, rect.maxX - tick / 2] {
                let path = NSBezierPath()
                path.lineWidth = tick
                path.lineCapStyle = .round
                path.move(to: NSPoint(x: x, y: rect.minY + rect.height * 0.30))
                path.line(to: NSPoint(x: x, y: rect.maxY - rect.height * 0.30))
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
