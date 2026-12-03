import Foundation
import CoreGraphics

public enum RecognizerBackend: String, CaseIterable {

    public static let version = "0.1.0"

    /// Default: Apple's on-device model. Nothing leaves the machine.
    case applemodel
    case openai
    case codex

    public var title: String {
        switch self {
        case .applemodel: return "Apple 온디바이스 모델 (기본·기기 내 AI)"
        case .openai: return "OpenAI API (키·선택)"
        case .codex: return "Codex CLI (구독·선택)"
        }
    }

    /// Default engine: Apple's on-device model (no network).
    public static var defaultBackend: RecognizerBackend { .applemodel }

    /// Every backend this build offers.
    public static var allCases: [RecognizerBackend] { [.applemodel, .openai, .codex] }

    /// External AI calls are opt-in only.
    public var usesExternalService: Bool {
        switch self {
        case .applemodel: return false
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
        public static var radicalFix: Bool?
        /// CLI-only switch: `--no-verify` turns the second read off for one run.
        public static var verifyRead: Bool?
        /// CLI-only experiment: enlarge the crop before reading (`--scale N`).
        public static var scale: Int?
        /// CLI-only experiment: read the crop in segments split at empty strips.
        public static var segments: Bool?
        /// CLI-only experiment: re-read the tail and adopt its script markers.
        public static var tailFix: Bool?
        /// CLI-only experiment: re-read the superscript block to recover nesting.
        public static var nestFix: Bool?
        /// CLI-only experiment: rebuild a nested fraction from its two halves.
        public static var fracFix: Bool?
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
        static let radicalFix = "radicalFix"
        static let verifyRead = "verifyRead"
        static let recognizeScale = "recognizeScale"
        static let segmentedRead = "segmentedRead"
        static let tailFix = "tailFix"
        static let nestFix = "nestFix"
        static let fracFix = "fracFix"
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

    /// Re-read the band under a square-root bar to pin down its extent.
    public var radicalFix: Bool {
        get { Overrides.radicalFix ?? (defaults.object(forKey: Key.radicalFix) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.radicalFix) }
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

    /// Reads the crop a second time (inverted) and reports when the two
    /// disagree. Costs one extra model call; on by default because a silently
    /// invented clause is worse than a slower snip.
    public var verifyRead: Bool {
        get { Overrides.verifyRead ?? (defaults.object(forKey: Key.verifyRead) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.verifyRead) }
    }

    /// Rebuilds a nested fraction from the picture instead of trusting the
    /// whole-line reading, which invents a clause on this shape.
    public var fracFix: Bool {
        get { Overrides.fracFix ?? (defaults.object(forKey: Key.fracFix) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.fracFix) }
    }

    /// Re-reads the superscript block on its own to recover a flattened nesting.
    public var nestFix: Bool {
        get { Overrides.nestFix ?? (defaults.object(forKey: Key.nestFix) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.nestFix) }
    }

    /// Re-reads the tail of the line on its own and adopts its `^`/`_` markers
    /// when nothing else differs (see `ScriptTail`).
    public var tailFix: Bool {
        get { Overrides.tailFix ?? (defaults.object(forKey: Key.tailFix) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.tailFix) }
    }

    /// Reads the crop as separate segments split at empty vertical strips.
    /// Experimental: the model sometimes carries the script level from one part
    /// of a line into the next (`a_{b_{c}} + d^{e^{f}}` came back with the last
    /// script flipped); a segment read does not see the earlier part.
    public var segmentedRead: Bool {
        get { Overrides.segments ?? (defaults.object(forKey: Key.segmentedRead) as? Bool ?? false) }
        set { defaults.set(newValue, forKey: Key.segmentedRead) }
    }

    /// How much the crop is enlarged before it reaches the model. 2 is measured
    /// better on 10pt/200dpi PDF crops (33/40 -> 37/40), slides and dark mode;
    /// 1 is better on already crisp 300dpi renders (38/40 -> 35/40).
    public var recognizeScale: Int {
        get { Overrides.scale ?? (defaults.object(forKey: Key.recognizeScale) as? Int ?? 2) }
        set { defaults.set(newValue, forKey: Key.recognizeScale) }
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
