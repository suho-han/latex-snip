import Foundation
import CoreGraphics

public enum RecognizerBackend: String, CaseIterable {

    public static let version = "0.1.0"

    /// True when this binary was compiled without any AI backend.
    public static var isAIFreeBuild: Bool {
#if LATEXSNIP_NO_AI
        return true
#else
        return false
#endif
    }

    /// On-device default: Apple Vision text recognition, no network at all.
    case vision
    case applemodel
    case openai
    case codex

    public var title: String {
        switch self {
        case .vision: return "Apple Vision (온디바이스 OCR·비AI)"
        case .applemodel: return "Apple 온디바이스 모델 (기본·기기 내 AI)"
        case .openai: return "OpenAI API (키·선택)"
        case .codex: return "Codex CLI (구독·선택)"
        }
    }

    /// Default engine: Apple's on-device model (no network). The AI-free build
    /// falls back to the on-device OCR path.
    public static var defaultBackend: RecognizerBackend {
#if LATEXSNIP_NO_AI
        return .vision
#else
        return .applemodel
#endif
    }

    /// Every backend this build actually offers.
    /// An AI-free build (`LATEXSNIP_NO_AI`) ships only the on-device OCR path.
    public static var allCases: [RecognizerBackend] {
#if LATEXSNIP_NO_AI
        return [.vision]
#else
        return [.applemodel, .vision, .openai, .codex]
#endif
    }

    /// External AI calls are opt-in only.
    public var usesExternalService: Bool {
        switch self {
        case .vision, .applemodel: return false
        case .openai, .codex: return true
        }
    }
}

/// UserDefaults-backed configuration shared by the app and the CLI modes.
public final class SettingsStore {
    public static let shared = SettingsStore()

    /// Per-run overrides used by the CLI: they must never touch the saved
    /// settings of the running app.
    public enum Overrides {
        public static var prompt: String?
        public static var backend: RecognizerBackend?
        public static var sampleCount: Int?
    }

    private enum Key {
        static let backend = "backend"
        static let codexPath = "codexPath"
        static let openAIModel = "openAIModel"
        static let openAIBaseURL = "openAIBaseURL"
        static let openAIKey = "openAIKey"
        static let prompt = "prompt"
        static let hotKeyCode = "hotKeyCode"
        static let hotKeyModifiers = "hotKeyModifiers"
        static let history = "history"
        static let expandMargin = "expandMargin"
        static let sampleCount = "sampleCount"
    }

    public static let defaultPrompt = "You are a math OCR engine. Transcribe the formula in the image into a single LaTeX expression. Output ONLY the LaTeX, with no code fences, no dollar signs and no explanation."

    private let defaults: UserDefaults
    private let historyLimit = 8

    public static let suiteName = "LaTeXSnip.settings"

    public init(suite: String = SettingsStore.suiteName) {
        defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.register(defaults: [
            Key.backend: RecognizerBackend.defaultBackend.rawValue,
            Key.codexPath: SettingsStore.defaultCodexPath(),
            Key.openAIModel: "gpt-4.1-mini",
            Key.openAIBaseURL: "https://api.openai.com/v1",
            Key.openAIKey: "",
            Key.prompt: SettingsStore.defaultPrompt,
            Key.hotKeyCode: Int(37),
            Key.hotKeyModifiers: Int(256 + 2048 + 4096),
            Key.expandMargin: 6.0,
        ])
    }

    public static func defaultCodexPath() -> String {
        let candidates = [
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            NSHomeDirectory() + "/.local/bin/codex",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return candidates[0]
    }

    public var backend: RecognizerBackend {
        get {
            if let override = Overrides.backend { return override }
            return RecognizerBackend(rawValue: defaults.string(forKey: Key.backend) ?? "")
                ?? RecognizerBackend.defaultBackend
        }
        set { defaults.set(newValue.rawValue, forKey: Key.backend) }
    }

    public var codexPath: String {
        get { defaults.string(forKey: Key.codexPath) ?? SettingsStore.defaultCodexPath() }
        set { defaults.set(newValue, forKey: Key.codexPath) }
    }

    public var openAIModel: String {
        get { defaults.string(forKey: Key.openAIModel) ?? "gpt-4.1-mini" }
        set { defaults.set(newValue, forKey: Key.openAIModel) }
    }

    public var openAIBaseURL: String {
        get { defaults.string(forKey: Key.openAIBaseURL) ?? "https://api.openai.com/v1" }
        set { defaults.set(newValue, forKey: Key.openAIBaseURL) }
    }

    public var openAIKey: String {
        get { defaults.string(forKey: Key.openAIKey) ?? "" }
        set { defaults.set(newValue, forKey: Key.openAIKey) }
    }

    /// How many times the recogniser is polled per capture (1 = fastest).
    /// Several samples are combined by majority/medoid (LatexEnsemble).
    public var sampleCount: Int {
        get {
            if let override = Overrides.sampleCount { return max(1, min(override, 5)) }
            let stored = defaults.integer(forKey: Key.sampleCount)
            return stored <= 0 ? 1 : min(stored, 5)
        }
        set { defaults.set(max(1, min(newValue, 5)), forKey: Key.sampleCount) }
    }

    public var prompt: String {
        get { Overrides.prompt ?? defaults.string(forKey: Key.prompt) ?? SettingsStore.defaultPrompt }
        set { defaults.set(newValue, forKey: Key.prompt) }
    }

    public var hotKeyCode: UInt32 {
        get { UInt32(defaults.integer(forKey: Key.hotKeyCode)) }
        set { defaults.set(Int(newValue), forKey: Key.hotKeyCode) }
    }

    public var hotKeyModifiers: UInt32 {
        get { UInt32(defaults.integer(forKey: Key.hotKeyModifiers)) }
        set { defaults.set(Int(newValue), forKey: Key.hotKeyModifiers) }
    }

    public var expandMargin: Double {
        get { defaults.double(forKey: Key.expandMargin) }
        set { defaults.set(newValue, forKey: Key.expandMargin) }
    }

    public var history: [String] {
        get { defaults.stringArray(forKey: Key.history) ?? [] }
        set { defaults.set(Array(newValue.prefix(historyLimit)), forKey: Key.history) }
    }

    public func remember(_ latex: String) {
        var items = history
        items.removeAll { $0 == latex }
        items.insert(latex, at: 0)
        history = items
    }
}
