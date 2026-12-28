import Foundation
import AppKit
import CoreGraphics

/// Orchestrates the snips:
/// hotkey -> freeze capture -> two-click selection -> Proceed/Retake/Cancel
/// -> queue -> recognise -> clipboard + rendered LaTeX preview.
///
/// Only the selection is exclusive. Once a selection is confirmed it waits in
/// `SnipQueue`, and the next capture can start while the model is still reading.
public final class SnipController {
    public static let shared = SnipController()

    public private(set) var lastLatex: String?
    public private(set) var lastError: String?
    public private(set) var lastSelectionScreenRect: CGRect?
    public private(set) var lastScreenFrame: CGRect?

    private let actionBar = SelectionActionBar()
    private let preview = PreviewPanel()
    private let list = SnipListPanel()
    private let queue = SnipQueue(convert: { try await SnipController.convert(png: $0, engine: $1) },
                                  copy: { Clipboard.copy($0) })
    private var overlay: SelectionOverlayController?
    /// The frozen screen is up, or about to be.
    private var selecting = false
    /// The queue changed since the UI last showed it.
    private var hasNews = false
    /// The user closed the list: leave it closed until the next capture.
    private var listClosed = false

    private init() {
        queue.onFinish = { [weak self] in self?.record($0) }
        queue.onChange = { [weak self] in
            self?.hasNews = true
            self?.presentQueue()
        }
        list.onPick = { [weak self] in self?.queue.pick($0) }
        list.onPickAll = { [weak self] in self?.queue.pickAll() }
        list.onClose = { [weak self] in self?.listClosed = true }
    }

    /// The update check refuses to replace the app while a capture is open or
    /// still waiting to be read.
    public var isCapturing: Bool { selecting || queue.hasUnfinished }

    public func beginSnipping() {
        // The frozen screen already covers everything and says what to do.
        guard !selecting else { return }
        selecting = true
        startCapture()
    }

    public func showLastPreview() {
        guard let latex = lastLatex else {
            HUD.shared.show("아직 변환한 수식이 없습니다", spinning: false, near: nil, duration: 1.5)
            return
        }
        list.hide()
        preview.show(latex: latex, near: lastSelectionScreenRect, on: lastScreenFrame)
    }

    // MARK: - Flow

    private func startCapture() {
        guard ScreenCapture.isTrusted else {
            endSelection()
            let granted = ScreenCapture.requestPermission()
            Log.shared.write("capture: screen permission missing (request returned \(granted))")
            HUD.shared.show(granted ? "권한 허용됨 — 메뉴에서 ‘권한 확인 후 재시작’" : "화면 기록 권한을 켜야 합니다 (메뉴 ▸ 권한 요청…)",
                            spinning: false, near: nil, duration: 4)
            return
        }

        // The status of an earlier capture must not cover the next formula. The
        // window server may still have it on screen, so it is also left out by id.
        let ownPanels = [HUD.shared.windowNumber, preview.windowNumber, list.windowNumber]
            .compactMap { $0 }.filter { $0 > 0 }.map { CGWindowID($0) }
        HUD.shared.hide()
        preview.hideIfVisible()
        list.hide()

        Task { @MainActor in
            let captures = await ScreenCapture.captureAllDisplays(excluding: Set(ownPanels))
            guard !captures.isEmpty else {
                self.endSelection()
                self.lastError = "화면을 캡처할 수 없습니다"
                HUD.shared.show("화면 캡처 실패 (권한 확인)", spinning: false, near: nil, duration: 3)
                return
            }

            let overlay = SelectionOverlayController()
            self.overlay = overlay
            let controller = self
            overlay.begin(captures: captures,
                          onSelect: { outcome in controller.awaitAction(outcome) },
                          onCancel: {
                              controller.overlay = nil
                              controller.endSelection()
                          })
        }
    }

    private func awaitAction(_ outcome: SelectionOverlayController.Outcome) {
        let rect = screenRect(for: outcome)
        actionBar.show(near: rect, on: outcome.screenFrame) { [weak self] action in
            guard let self else { return }
            self.closeOverlay()
            switch action {
            case .proceed:
                self.enqueue(outcome)
            case .retake:
                Log.shared.write("action: retake")
                self.startCapture()
            case .cancel:
                Log.shared.write("action: cancel")
                self.endSelection()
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

    private func enqueue(_ outcome: SelectionOverlayController.Outcome) {
        let rect = screenRect(for: outcome)
        // Only the PNG of the crop is queued: a cropped CGImage keeps the whole
        // screenshot alive.
        let png: Data
        do {
            let cropped = try SnipPipeline.croppedImage(from: outcome.image,
                                                        selectionInPoints: outcome.selectionInPoints,
                                                        viewSize: outcome.screenFrame.size,
                                                        margin: SettingsStore.shared.expandMargin)
            png = try ImageTools.png(cropped)
            Log.shared.write("selection: \(Int(outcome.selectionInPoints.width))x\(Int(outcome.selectionInPoints.height))pt -> crop \(cropped.width)x\(cropped.height)px")
        } catch {
            lastError = error.localizedDescription
            endSelection()
            HUD.shared.show(error.localizedDescription, spinning: false, near: rect, duration: 2.5)
            return
        }
        listClosed = false
        selecting = false
        queue.enqueue(png: png, engine: QueuedEngine(), rect: rect, screen: outcome.screenFrame)
    }

    private func endSelection() {
        selecting = false
        // what finished or is still converting behind the frozen screen
        if hasNews || queue.hasUnfinished { presentQueue() }
    }

    /// One queued crop through the model. Runs off the main thread, so the
    /// hotkey and the next selection stay responsive.
    static func convert(png: Data, engine: QueuedEngine,
                        settings: SettingsStore = .shared) async throws -> SnipQueue.Reading {
        let recognizer = engine.whenRead(settings: settings).recognizer
        let started = Date()
        do {
            let transcription = try await SnipPipeline.transcribe(png: png,
                                                                  image: try ImageTools.decoded(png),
                                                                  recognizer: recognizer)
            let elapsed = String(format: "%.1f", Date().timeIntervalSince(started))
            let prose = transcription.looksLikeProse
            let alt = transcription.alternative.map { " alt=\($0)" } ?? ""
            Log.shared.write("recognize ok backend=\(recognizer.displayName) elapsed=\(elapsed)s prose=\(prose) latex=\(Log.preview(transcription.latex))\(alt)")
            return SnipQueue.Reading(latex: transcription.latex,
                                     note: prose ? transcription.proseNote : transcription.note,
                                     alternative: transcription.alternative)
        } catch {
            Log.shared.write("recognize failed backend=\(recognizer.displayName): \(error.localizedDescription)")
            throw error
        }
    }

    private func record(_ item: SnipQueue.Item) {
        switch item.state {
        case .done(let reading):
            SettingsStore.shared.remember(reading.latex)
            lastLatex = reading.latex
            lastSelectionScreenRect = item.rect
            lastScreenFrame = item.screen
            lastError = item.copyFailed ? "클립보드에 복사하지 못했습니다" : nil
            Log.shared.write("queue: item \(item.id) done copied=\(queue.copied.contains(item.id)) of \(queue.items.count)")
        case .failed(let message):
            lastError = message
        case .waiting, .converting:
            break
        }
    }

    // MARK: - Showing the queue

    /// One capture: the status bubble, then the preview beside the selection.
    /// Two or more close together: the list.
    private func presentQueue() {
        // Results that arrive under the frozen screen wait until it closes.
        guard !selecting, let last = queue.items.last else { return }
        hasNews = false
        guard queue.items.count > 1 else { return presentSingle(last) }

        HUD.shared.hide()
        preview.hideIfVisible()
        guard !listClosed else { return }
        list.show(items: queue.items, copied: queue.copied, on: last.screen,
                  autoHideAfter: queue.hasUnfinished ? nil : 12)
    }

    private func presentSingle(_ item: SnipQueue.Item) {
        list.hide()
        switch item.state {
        case .waiting, .converting:
            HUD.shared.show("수식 인식 중…", spinning: true, near: item.rect)
        case .done(let reading):
            HUD.shared.hide()
            preview.show(latex: reading.latex, near: item.rect, on: item.screen,
                         note: reading.note, alternative: reading.alternative,
                         copyState: item.copyFailed ? .failed : .copied)
        case .failed(let message):
            let short = message.count > 80 ? String(message.prefix(80)) + "…" : message
            HUD.shared.show("실패: " + short, spinning: false, near: item.rect, duration: 4)
        }
    }
}
