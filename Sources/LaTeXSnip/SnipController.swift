import Foundation
import AppKit
import CoreGraphics

/// Orchestrates one snip:
/// hotkey -> freeze capture -> two-click selection -> Proceed/Retake/Cancel
/// -> recognise -> clipboard + rendered LaTeX preview.
public final class SnipController {
    public static let shared = SnipController()

    public private(set) var lastLatex: String?
    public private(set) var lastError: String?
    public private(set) var lastSelectionScreenRect: CGRect?
    public private(set) var lastScreenFrame: CGRect?

    private let actionBar = SelectionActionBar()
    private let preview = PreviewPanel()
    private var overlay: SelectionOverlayController?
    private var busy = false

    private init() {}

    /// The update check refuses to replace the app while a capture is open.
    public var isCapturing: Bool { busy }

    public func beginSnipping() {
        guard !busy else {
            HUD.shared.show("이미 진행 중입니다", spinning: false, near: nil, duration: 1.2)
            return
        }
        busy = true
        startCapture()
    }

    public func showLastPreview() {
        guard let latex = lastLatex else {
            HUD.shared.show("아직 변환한 수식이 없습니다", spinning: false, near: nil, duration: 1.5)
            return
        }
        preview.show(latex: latex, near: lastSelectionScreenRect, on: lastScreenFrame)
    }

    // MARK: - Flow

    private func startCapture() {
        guard ScreenCapture.isTrusted else {
            busy = false
            let granted = ScreenCapture.requestPermission()
            Log.shared.write("capture: screen permission missing (request returned \(granted))")
            HUD.shared.show(granted ? "권한 허용됨 — 메뉴에서 ‘권한 확인 후 재시작’" : "화면 기록 권한을 켜야 합니다 (메뉴 ▸ 권한 요청…)",
                            spinning: false, near: nil, duration: 4)
            return
        }

        Task { @MainActor in
            let captures = await ScreenCapture.captureAllDisplays()
            guard !captures.isEmpty else {
                self.busy = false
                self.lastError = "화면을 캡처할 수 없습니다"
                HUD.shared.show("화면 캡처 실패 (권한 확인)", spinning: false, near: nil, duration: 3)
                return
            }

            self.preview.hideIfVisible()
            let overlay = SelectionOverlayController()
            self.overlay = overlay
            let controller = self
            overlay.begin(captures: captures,
                          onSelect: { outcome in controller.awaitAction(outcome) },
                          onCancel: {
                              controller.overlay = nil
                              controller.finishFlow()
                          })
        }
    }

    private func awaitAction(_ outcome: SelectionOverlayController.Outcome) {
        let rect = screenRect(for: outcome)
        actionBar.show(near: rect, on: outcome.screenFrame) { [weak self] action in
            guard let self else { return }
            switch action {
            case .proceed:
                self.closeOverlay()
                self.recognize(outcome)
            case .retake:
                self.closeOverlay()
                Log.shared.write("action: retake")
                self.startCapture()
            case .cancel:
                self.closeOverlay()
                HUD.shared.hide()
                Log.shared.write("action: cancel")
                self.finishFlow()
            }
        }
    }

    private func closeOverlay() {
        overlay?.dismiss()
        overlay = nil
    }

    private func screenRect(for outcome: SelectionOverlayController.Outcome) -> CGRect {
        CGRect(x: outcome.screenFrame.minX + outcome.selectionInPoints.minX,
               y: outcome.screenFrame.maxY - outcome.selectionInPoints.maxY,
               width: outcome.selectionInPoints.width,
               height: outcome.selectionInPoints.height)
    }

    private func recognize(_ outcome: SelectionOverlayController.Outcome) {
        let rect = screenRect(for: outcome)
        lastSelectionScreenRect = rect
        lastScreenFrame = outcome.screenFrame

        let cropped: CGImage
        let png: Data
        do {
            cropped = try SnipPipeline.croppedImage(from: outcome.image,
                                                    selectionInPoints: outcome.selectionInPoints,
                                                    viewSize: outcome.screenFrame.size,
                                                    margin: SettingsStore.shared.expandMargin)
            png = try ImageTools.png(cropped)
        } catch {
            lastError = error.localizedDescription
            HUD.shared.show(error.localizedDescription, spinning: false, near: rect, duration: 2.5)
            finishFlow()
            return
        }

        Log.shared.write("selection: \(Int(outcome.selectionInPoints.width))x\(Int(outcome.selectionInPoints.height))pt -> crop \(cropped.width)x\(cropped.height)px")
        HUD.shared.show("수식 인식 중…", spinning: true, near: rect)

        let recognizer = RecognizerFactory.make()
        Task { @MainActor in
            let started = Date()
            do {
                let transcription = try await SnipPipeline.transcribe(png: png, image: cropped, recognizer: recognizer)
                let latex = transcription.latex
                let prose = transcription.looksLikeProse
                // Always write the result. Skipping the copy for something that
                // looked like a sentence left the previous clipboard content in
                // place, so a paste produced an unrelated value — the recognised
                // text is what the user asked for, and the preview says how it
                // looks. A write that did not stick is reported, not assumed.
                let copied = Clipboard.copy(latex)
                SettingsStore.shared.remember(latex)
                self.lastLatex = latex
                self.lastError = copied ? nil : "클립보드에 복사하지 못했습니다"
                let elapsed = String(format: "%.1f", Date().timeIntervalSince(started))
                let alt = transcription.alternative.map { " alt=\($0)" } ?? ""
                Log.shared.write("recognize ok backend=\(recognizer.displayName) elapsed=\(elapsed)s copy=\(copied) prose=\(prose) latex=\(Log.preview(latex))\(alt)")
                HUD.shared.hide()
                let note = prose ? transcription.proseNote : transcription.note
                self.preview.show(latex: latex, near: rect, on: outcome.screenFrame,
                                  note: note, alternative: transcription.alternative,
                                  copyState: copied ? .copied : .failed)
            } catch {
                self.lastError = error.localizedDescription
                Log.shared.write("recognize failed backend=\(recognizer.displayName): \(error.localizedDescription)")
                let short = error.localizedDescription.count > 80
                    ? String(error.localizedDescription.prefix(80)) + "…"
                    : error.localizedDescription
                HUD.shared.show("실패: " + short, spinning: false, near: rect, duration: 4)
            }
            self.finishFlow()
        }
    }

    private func finishFlow() {
        busy = false
    }
}
