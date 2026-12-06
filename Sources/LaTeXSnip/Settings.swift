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
        /// CLI-only experiment: re-read the tail and adopt its script markers.
        public static var tailFix: Bool?
        /// CLI-only experiment: re-read the superscript block to recover nesting.
        public static var nestFix: Bool?
        /// CLI-only experiment: rebuild a nested fraction from its two halves.
        public static var fracFix: Bool?
        /// CLI-only: model deadline in seconds (`--deadline`).
        public static var modelTimeout: Double?
        /// CLI-only: force warmup off (`--no-warmup`).
        public static var warmup: Bool?
        /// CLI-only: print the second reading even when it agrees (`--show-alt`).
        public static var showAlternative: Bool?
        /// CLI-only: force the bold repair off (`--no-bold-fix`).
        public static var bold: Bool?
        /// CLI-only: force the accent check off (`--no-accent-fix`).
        public static var accent: Bool?
        /// CLI-only: point the release check at another feed (`--release-feed`).
        public static var updateFeedURL: String?
        /// CLI-only: `--update-apply` installs under this folder (`--install-dir`).
        public static var updateInstallDir: String?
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
        static let tailFix = "tailFix"
        static let nestFix = "nestFix"
        static let fracFix = "fracFix"
        static let modelTimeout = "modelTimeout"
        static let warmup = "warmup"
        static let boldFix = "boldFix"
        static let accentFix = "accentFix"
        static let hasOnboarded = "hasOnboarded"
        static let updateFeedURL = "updateFeedURL"
        static let updateChannel = "updateChannel"
        static let updateApplySchema = "updateApplySchema"
        static let updateAutoCheck = "updateAutoCheck"
        static let updateAutoApply = "updateAutoApply"
        static let updateIntervalMinutes = "updateIntervalMinutes"
        static let updateLastSummary = "updateLastSummary"
        static let updateLastUserSummary = "updateLastUserSummary"
        static let updateLastCheckedAt = "updateLastCheckedAt"
    }

    // Carbon virtual key code for X (7) with ⌘⇧ — the snip shortcut out of the box.
    public static let defaultHotKeyCode: UInt32 = 7
    public static let defaultHotKeyModifiers: UInt32 = HotKeyNames.cmd | HotKeyNames.shift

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
            Key.hotKeyCode: Int(SettingsStore.defaultHotKeyCode),
            Key.hotKeyModifiers: Int(SettingsStore.defaultHotKeyModifiers),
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

    /// Loads the on-device model right after launch so the first snip does not
    /// pay for it (measured 2.6 s cold vs 1.3 s warm).
    public var warmupModel: Bool {
        get { Overrides.warmup ?? (defaults.object(forKey: Key.warmup) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.warmup) }
    }

    /// Recover `\mathbf` the model dropped by measuring stroke thickness in the
    /// picture (default on: measured 64 -> 78 of 100 reads on the bold corpus).
    public var boldFix: Bool {
        get { Overrides.bold ?? (defaults.object(forKey: Key.boldFix) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.boldFix) }
    }

    /// Drop accent commands the picture does not show (default on).
    public var accentFix: Bool {
        get { Overrides.accent ?? (defaults.object(forKey: Key.accentFix) as? Bool ?? true) }
        set { defaults.set(newValue, forKey: Key.accentFix) }
    }

    /// Set after the first-launch explanation has been shown once.
    public var hasOnboarded: Bool {
        get { defaults.object(forKey: Key.hasOnboarded) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Key.hasOnboarded) }
    }

    /// How long a single model call may take before it is retried once and then
    /// reported as a failure. Generous: a healthy call is 1.3–2 s.
    public var modelTimeoutSeconds: Double {
        get {
            if let override = Overrides.modelTimeout { return override }
            let stored = defaults.double(forKey: Key.modelTimeout)
            return stored > 0 ? stored : 15
        }
        set { defaults.set(newValue, forKey: Key.modelTimeout) }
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

    // MARK: - release-based updates (see Updater.swift / ReleaseFeed.swift)

    /// Release feed the app asks anonymously. Empty means the GitHub
    /// "latest release" endpoint of the project.
    public var updateFeedURL: String {
        get {
            let stored = (defaults.string(forKey: Key.updateFeedURL) ?? "").trimmingCharacters(in: .whitespaces)
            return stored.isEmpty ? ReleaseFeed.defaultURL : stored
        }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: Key.updateFeedURL) }
    }

    /// Asking whether a release exists is one small anonymous HTTP request, so
    /// it is on by default.
    public var updateAutoCheck: Bool {
        get { defaults.object(forKey: Key.updateAutoCheck) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.updateAutoCheck) }
    }

    /// Applying installs a signed release zip and reopens the app. It only ever
    /// happens for release builds, and a capture in progress defers it, so it
    /// is on by default; the switch in settings turns it off.
    public var updateAutoApply: Bool {
        get {
            // The switch used to default to off ("rebuild from source" was a big
            // action). A value stored under the old channel is that default, not
            // a choice, so it is ignored once for the release channel.
            let migrated = defaults.string(forKey: Key.updateApplySchema) == SettingsStore.updateChannel
            guard migrated else { return true }
            return defaults.object(forKey: Key.updateAutoApply) as? Bool ?? true
        }
        set {
            defaults.set(SettingsStore.updateChannel, forKey: Key.updateApplySchema)
            defaults.set(newValue, forKey: Key.updateAutoApply)
        }
    }

    /// 6 hours: a source-level tool does not change often enough to poll more.
    public var updateIntervalMinutes: Int {
        get {
            let stored = defaults.object(forKey: Key.updateIntervalMinutes) as? Int ?? 0
            return stored > 0 ? stored : 360
        }
        set { defaults.set(newValue, forKey: Key.updateIntervalMinutes) }
    }

    public var updateLastSummary: String {
        get { defaults.string(forKey: Key.updateLastSummary) ?? "" }
        set { defaults.set(newValue, forKey: Key.updateLastSummary) }
    }

    /// Identifies the update channel that produced the stored summary: a
    /// result written by the old git-based channel ("새 버전이 있지만 자동으로
    /// 적용할 수 없습니다") must not be shown as if it were about releases.
    public static let updateChannel = "release-v1"

    /// The same check result phrased for the user (no hashes or paths).
    public var updateLastUserSummary: String {
        get {
            guard defaults.string(forKey: Key.updateChannel) == SettingsStore.updateChannel else { return "" }
            return defaults.string(forKey: Key.updateLastUserSummary) ?? ""
        }
        set {
            defaults.set(SettingsStore.updateChannel, forKey: Key.updateChannel)
            defaults.set(newValue, forKey: Key.updateLastUserSummary)
        }
    }

    public var updateLastCheckedAt: Date? {
        get {
            let stored = defaults.double(forKey: Key.updateLastCheckedAt)
            return stored > 0 ? Date(timeIntervalSince1970: stored) : nil
        }
        set { defaults.set(newValue?.timeIntervalSince1970 ?? 0, forKey: Key.updateLastCheckedAt) }
    }
}
