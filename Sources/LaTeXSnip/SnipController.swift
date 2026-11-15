import Foundation
import AppKit
import CoreGraphics

/// Orchestrates one snip: freeze the screens, let the user pick a rectangle,
/// recognise the formula and put the LaTeX on the clipboard.
public final class SnipController {
    public static let shared = SnipController()

    public private(set) var lastLatex: String?
    public private(set) var lastError: String?

    private var busy = false
    private var overlay: SelectionOverlayController?

    private init() {}

    public func beginSnipping() {
        guard !busy else {
            HUD.shared.show("이미 진행 중입니다", spinning: false, near: nil, duration: 1.2)
            return
        }
        guard ScreenCapture.isTrusted else {
            let granted = ScreenCapture.requestPermission()
            Log.shared.write("capture: screen permission missing (request returned \(granted))")
            HUD.shared.show(granted ? "권한 허용됨 — 메뉴에서 ‘권한 확인 후 재시작’" : "화면 기록 권한을 켜야 합니다 (메뉴 ▸ 권한 요청…)",
                            spinning: false, near: nil, duration: 4)
            return
        }

        busy = true
        Task { @MainActor in
            let captures = await ScreenCapture.captureAllDisplays()
            guard !captures.isEmpty else {
                self.busy = false
                self.lastError = "화면을 캡처할 수 없습니다"
                HUD.shared.show("화면 캡처 실패 (권한 확인)", spinning: false, near: nil, duration: 3)
                return
            }

            let overlay = SelectionOverlayController()
            self.overlay = overlay
            overlay.begin(captures: captures) { [weak self] outcome in
                guard let self else { return }
                self.overlay = nil
                guard let outcome else {
                    self.busy = false
                    HUD.shared.hide()
                    Log.shared.write("selection: cancelled")
                    return
                }
                self.process(outcome)
            }
        }
    }

    private func process(_ outcome: SelectionOverlayController.Outcome) {
        let hudRect = CGRect(x: outcome.screenFrame.minX + outcome.selectionInPoints.minX,
                             y: outcome.screenFrame.maxY - outcome.selectionInPoints.maxY,
                             width: outcome.selectionInPoints.width,
                             height: outcome.selectionInPoints.height)

        let cropped: CGImage
        let png: Data
        do {
            cropped = try SnipPipeline.croppedImage(from: outcome.image,
                                                    selectionInPoints: outcome.selectionInPoints,
                                                    viewSize: outcome.screenFrame.size,
                                                    margin: SettingsStore.shared.expandMargin)
            png = try ImageTools.png(cropped)
        } catch {
            busy = false
            lastError = error.localizedDescription
            HUD.shared.show(error.localizedDescription, spinning: false, near: hudRect, duration: 2.5)
            return
        }

        Log.shared.write("selection: \(Int(outcome.selectionInPoints.width))x\(Int(outcome.selectionInPoints.height))pt -> crop \(cropped.width)x\(cropped.height)px")
        HUD.shared.show("수식 인식 중…", spinning: true, near: hudRect)

        let recognizer = RecognizerFactory.make()
        Task { @MainActor in
            let started = Date()
            do {
                let latex = try await SnipPipeline.recognize(png: png, recognizer: recognizer)
                let copied = Clipboard.copy(latex)
                SettingsStore.shared.remember(latex)
                self.lastLatex = latex
                self.lastError = nil
                let elapsed = String(format: "%.1f", Date().timeIntervalSince(started))
                Log.shared.write("recognize ok backend=\(recognizer.displayName) elapsed=\(elapsed)s copy=\(copied) latex=\(latex)")
                HUD.shared.show(copied ? "LaTeX 복사됨" : "복사 실패", spinning: false, near: hudRect, duration: 1.4)
            } catch {
                self.lastError = error.localizedDescription
                Log.shared.write("recognize failed backend=\(recognizer.displayName): \(error.localizedDescription)")
                let short = error.localizedDescription.count > 80
                    ? String(error.localizedDescription.prefix(80)) + "…"
                    : error.localizedDescription
                HUD.shared.show("실패: " + short, spinning: false, near: hudRect, duration: 4)
            }
            self.busy = false
        }
    }
}
