import AppKit
import CoreGraphics

/// Two-click rectangle selection drawn on top of a frozen screenshot.
///
/// Flow: first click anchors one corner, the rubber band follows the pointer,
/// the second click selects. Escape cancels. A press-drag-release also works.
/// After a selection the overlay stays on screen (frozen) so the caller can put
/// a Proceed/Retake/Cancel bar on top of it; dismiss() closes everything.
public final class SelectionOverlayController {

    public struct Outcome {
        public let image: CGImage
        public let selectionInPoints: CGRect
        public let screenFrame: CGRect
    }

    private var windows: [SelectionWindow] = []
    private var onSelectClosure: ((Outcome) -> Void)?
    private var onCancelClosure: (() -> Void)?
    private var settled = false

    public init() {}

    public func begin(captures: [CGDirectDisplayID: CGImage],
                      onSelect: @escaping (Outcome) -> Void,
                      onCancel: @escaping () -> Void) {
        self.onSelectClosure = onSelect
        self.onCancelClosure = onCancel
        settled = false

        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let displayID = CGDirectDisplayID(number.uint32Value)
            guard let image = captures[displayID] else { continue }

            let window = SelectionWindow(screen: screen)
            let view = SelectionView(image: image, viewSize: screen.frame.size)
            view.onFinish = { [weak self] rect in
                guard let self else { return }
                self.settle(Outcome(image: image, selectionInPoints: rect, screenFrame: screen.frame))
            }
            view.onCancel = { [weak self] in self?.settle(nil) }
            window.contentView = view
            window.setFrame(screen.frame, display: true)
            windows.append(window)
        }

        guard !windows.isEmpty else {
            settle(nil)
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        for window in windows {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(window.contentView)
        }
        Log.shared.write("overlay: opened \(windows.count) selection window(s)")
    }

    /// Closes every overlay window (call after Proceed/Retake/Cancel).
    public func dismiss() {
        for window in windows {
            window.orderOut(nil)
        }
        windows.removeAll()
        onSelectClosure = nil
        onCancelClosure = nil
    }

    private func settle(_ outcome: Outcome?) {
        guard !settled else { return }
        settled = true

        // Freeze the picture: keep the frozen screenshot + selection visible but
        // stop accepting clicks so the action bar is usable.
        for window in windows {
            window.ignoresMouseEvents = true
            if let view = window.contentView as? SelectionView {
                view.isLocked = true
                view.needsDisplay = true
            }
        }

        if let outcome {
            Log.shared.write("selection: \(Int(outcome.selectionInPoints.width))x\(Int(outcome.selectionInPoints.height))pt ready for action")
            onSelectClosure?(outcome)
        } else {
            Log.shared.write("selection: cancelled")
            let closure = onCancelClosure
            dismiss()
            closure?()
        }
    }
}

final class SelectionWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class SelectionView: NSView {
    var onFinish: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    var isLocked = false

    private let image: CGImage
    private let viewSize: CGSize
    private var anchor: CGPoint?
    private var cursor: CGPoint = .zero
    private var trackingArea: NSTrackingArea?
    private var dragOrigin: CGPoint?
    private var lockedSelection: CGRect?

    init(image: CGImage, viewSize: CGSize) {
        self.image = image
        self.viewSize = viewSize
        super.init(frame: CGRect(origin: .zero, size: viewSize))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    private var selectionRect: CGRect? {
        if let lockedSelection { return lockedSelection }
        guard let anchor else { return nil }
        return CropGeometry.rect(from: anchor, to: cursor)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: bounds.size))
        context.restoreGState()

        NSColor.black.withAlphaComponent(0.35).setFill()
        NSBezierPath(rect: bounds).fill()

        if let rect = selectionRect, rect.width > 0, rect.height > 0 {
            if let context = NSGraphicsContext.current?.cgContext {
                context.saveGState()
                context.setBlendMode(.copy)
                context.clear(rect)
                context.restoreGState()
            }

            NSColor.controlAccentColor.setStroke()
            let path = NSBezierPath(rect: rect)
            path.lineWidth = 1.5
            path.stroke()

            drawSizeBadge(for: rect)
            if !isLocked { drawHint("한 번 더 클릭해 확정 · Esc 취소") }
        } else if let anchor {
            NSColor.systemYellow.withAlphaComponent(0.9).setStroke()
            let path = NSBezierPath()
            path.move(to: CGPoint(x: 0, y: anchor.y))
            path.line(to: CGPoint(x: bounds.width, y: anchor.y))
            path.move(to: CGPoint(x: anchor.x, y: 0))
            path.line(to: CGPoint(x: anchor.x, y: bounds.height))
            path.lineWidth = 0.5
            path.stroke()
            drawHint("반대쪽 모서리를 클릭하면 선택 완료 · Esc 취소")
        } else if !isLocked {
            drawHint("수식이 보이는 부분을 두 번 클릭해서 선택하세요 · Esc 취소")
        }
    }

    /// A short instruction at the top of the screen: the overlay used to show a
    /// dimmed desktop with no words at all, so the click-drag-release vs
    /// two-click choice was invisible.
    private func drawHint(_ text: String) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        let padding = CGSize(width: 12, height: 7)
        let badge = CGRect(x: (bounds.width - size.width) / 2 - padding.width,
                           y: 24,
                           width: size.width + padding.width * 2,
                           height: size.height + padding.height * 2)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 8, yRadius: 8).fill()
        text.draw(at: CGPoint(x: badge.minX + padding.width, y: badge.minY + padding.height),
                  withAttributes: attributes)
    }

    private func drawSizeBadge(for rect: CGRect) {
        let text = "\(Int(rect.width)) x \(Int(rect.height))"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        let padding = CGSize(width: 6, height: 3)
        var origin = CGPoint(x: rect.minX, y: rect.maxY + 6)
        if origin.y + size.height + padding.height * 2 > bounds.height {
            origin.y = max(0, rect.minY - size.height - padding.height * 2 - 6)
        }
        let badge = CGRect(x: origin.x, y: origin.y,
                           width: size.width + padding.width * 2,
                           height: size.height + padding.height * 2)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: badge.minX + padding.width, y: badge.minY + padding.height),
                  withAttributes: attributes)
    }

    // MARK: - Mouse

    override func mouseMoved(with event: NSEvent) {
        guard !isLocked, anchor != nil else { return }
        cursor = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard !isLocked else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let anchor {
            cursor = point
            finish(with: CropGeometry.rect(from: anchor, to: point))
            return
        }
        anchor = point
        cursor = point
        dragOrigin = point
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isLocked, anchor != nil else { return }
        cursor = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard !isLocked, let anchor, let dragOrigin else { return }
        let point = convert(event.locationInWindow, from: nil)
        let distance = hypot(point.x - dragOrigin.x, point.y - dragOrigin.y)
        if distance > 4 {
            finish(with: CropGeometry.rect(from: anchor, to: point))
        }
        self.dragOrigin = nil
    }

    override func keyDown(with event: NSEvent) {
        guard !isLocked else { return }
        if event.keyCode == 53 {
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }

    private func finish(with rect: CGRect) {
        guard CGRect(origin: .zero, size: bounds.size).contains(rect.origin) else { onCancel?(); return }
        guard CropGeometry.isUsable(rect) else {
            NSSound.beep()
            return
        }
        lockedSelection = rect
        needsDisplay = true
        onFinish?(rect)
    }
}
