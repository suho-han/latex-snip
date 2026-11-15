import Foundation
import CoreGraphics

public enum SnipError: LocalizedError {
    case emptySelection
    case cropFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptySelection: return "선택 영역이 너무 작습니다"
        case .cropFailed(let detail): return "크롭 실패: " + detail
        }
    }
}

/// The part of a snip that does not touch the UI: turn a captured screen plus a
/// two-click selection into LaTeX. Shared by the app and by the CLI
/// (--simulate-snip) so the integration test exercises the same code.
public enum SnipPipeline {

    public static func croppedImage(from image: CGImage,
                                    selectionInPoints: CGRect,
                                    viewSize: CGSize,
                                    margin: Double) throws -> CGImage {
        let imageSize = CGSize(width: image.width, height: image.height)
        var pixelRect = CropGeometry.pixelRect(selection: selectionInPoints,
                                               viewSize: viewSize,
                                               imageSize: imageSize)
        guard pixelRect.width >= 1, pixelRect.height >= 1 else {
            throw SnipError.emptySelection
        }
        let scale = viewSize.width > 0 ? imageSize.width / viewSize.width : 1
        let pixelMargin = CGFloat(max(margin, 0)) * max(scale, 1)
        pixelRect = CropGeometry.expanded(pixelRect, by: pixelMargin, within: imageSize)

        guard let cropped = image.cropping(to: pixelRect) else {
            throw SnipError.cropFailed("\(pixelRect) in \(imageSize)")
        }
        return cropped
    }

    public static func recognize(png: Data, recognizer: LatexRecognizing) async throws -> String {
        let latex = try await recognizer.recognize(png: png)
        guard !latex.isEmpty else { throw RecognizerError.empty("빈 결과") }
        return latex
    }

    public struct Transcription {
        public let latex: String
        public let note: String?
    }

    /// Recognises the crop and, when the image shows a single square root,
    /// re-reads the region under the bar to pin down the radical's extent.
    /// The on-device model reliably pulls the following factor into \sqrt{...};
    /// the radicand-only reading does not have that ambiguity.
    public static func transcribe(png: Data,
                                  image: CGImage,
                                  recognizer: LatexRecognizing) async throws -> Transcription {
        let latex = try await recognize(png: png, recognizer: recognizer)
        guard latex.contains("\\sqrt") else {
            return Transcription(latex: latex, note: nil)
        }
        let bars = RadicalDetector.bars(in: image)
        guard !bars.isEmpty else { return Transcription(latex: latex, note: nil) }
        guard bars.count == 1 else {
            Log.shared.write("radical: \(bars.count) bars detected, skipping automatic fix")
            return Transcription(latex: latex,
                                 note: "근호가 여러 개라 범위를 자동 교정하지 않았습니다")
        }
        guard let rect = RadicalDetector.radicandRect(for: bars[0], in: image),
              let crop = image.cropping(to: rect),
              let cropPNG = try? ImageTools.png(crop),
              let reading = try? await recognizer.recognize(png: cropPNG) else {
            return Transcription(latex: latex, note: nil)
        }
        let outcome = RadicalFixer.apply(latex: latex, radicand: reading)
        Log.shared.write("radical: bar=\(bars[0].x0)...\(bars[0].x1) radicand=\(reading) applied=\(outcome.applied)")
        return Transcription(latex: outcome.latex, note: outcome.note)
    }
}
