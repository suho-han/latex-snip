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
    /// Polls the recogniser N times and combines the answers.
    /// Cost grows linearly, so the default stays at one sample; combining only
    /// helps the inputs where the model actually wavers.
    public static func recognize(png: Data,
                                 recognizer: LatexRecognizing,
                                 samples: Int) async throws -> String {
        let count = max(1, min(samples, 5))
        guard count > 1 else {
            return try await recognize(png: png, recognizer: recognizer)
        }
        var answers: [String] = []
        for _ in 0..<count {
            if let latex = try? await recognizer.recognize(png: png), !latex.isEmpty {
                answers.append(latex)
            }
        }
        guard !answers.isEmpty else { throw RecognizerError.empty("빈 결과") }
        let combined = LatexEnsemble.combine(answers)
        let rate = String(format: "%.2f", combined.agreement)
        Log.shared.write("ensemble: samples=\(answers.count) method=\(combined.method) agreement=\(rate) variants=\(combined.variants)")
        return combined.latex
    }
}
