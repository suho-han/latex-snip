import Foundation
import CoreGraphics

/// The first on-device call pays for loading the model: measured inside one
/// process, ~2.6 s cold against ~1.3 s once warm. The app can pay that at launch
/// instead of on the user's first snip.
public enum Warmup {

    /// A tiny picture with something to read, so the vision path is exercised
    /// rather than just the text path. The answer is thrown away.
    static func sampleImage() -> CGImage? {
        let width = 120
        let height = 40
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.setLineWidth(3)
        context.move(to: CGPoint(x: 20, y: 10))
        context.addLine(to: CGPoint(x: 44, y: 30))
        context.move(to: CGPoint(x: 44, y: 10))
        context.addLine(to: CGPoint(x: 20, y: 30))
        context.strokePath()
        return context.makeImage()
    }

    /// Runs one throwaway recognition. Returns the elapsed seconds, or nil when
    /// the model is not available (nothing to warm).
    @discardableResult
    public static func run(recognizer: LatexRecognizing) async -> Double? {
        guard let image = sampleImage(),
              let png = try? ImageTools.png(image) else { return nil }
        let started = Date()
        _ = try? await recognizer.recognize(png: png)
        let elapsed = Date().timeIntervalSince(started)
        Log.shared.write("warmup: \(String(format: "%.2f", elapsed))s")
        return elapsed
    }

    /// Only the engines that load a model on this Mac: warming an external one
    /// would send a picture (and spend the user's quota) at every launch.
    static func canWarm(_ backend: RecognizerBackend) -> Bool {
        switch backend {
        case .applemodel: return AppleModelStatus.isAvailable
        case .pix2text: return Pix2TextModelStore.shared.isInstalled
        case .codex, .openai: return false
        }
    }

    /// Fire-and-forget warmup used at launch.
    public static func schedule(settings: SettingsStore) {
        guard settings.warmupModel, canWarm(settings.backend) else { return }
        let recognizer = RecognizerFactory.make(settings: settings)
        Task.detached(priority: .utility) {
            _ = await run(recognizer: recognizer)
        }
    }
}
