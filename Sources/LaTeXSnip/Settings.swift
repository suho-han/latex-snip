import Foundation
import CoreGraphics

public enum RecognizerBackend: String, CaseIterable {

    public static let version = "0.1.0"

    /// Default: Apple's on-device model. Nothing leaves the machine.
    case applemodel
    /// Pix2Text MFR 1.5, run on this Mac once its files are downloaded.
    case pix2text
    case codex
    /// Any OpenAI-compatible endpoint. The stored name is older than the wider
    /// meaning and stays, so saved settings keep working.
    case openai

    /// Name shown in the settings window, the menu and the first-run guide.
    public var shortTitle: String {
        switch self {
        case .applemodel: return "Apple Intelligence"
        case .pix2text: return "Pix2Text MFR 1.5"
        case .codex: return "Codex 구독"
        case .openai: return "Custom API"
        }
    }

    public var title: String {
        shortTitle + (usesExternalService ? " (외부 전송 가능)" : " (기기 내 처리)")
    }

    /// Default engine: Apple's on-device model (no network).
    public static var defaultBackend: RecognizerBackend { .applemodel }

    /// Every backend this build offers, in the order the settings show them.
    public static var allCases: [RecognizerBackend] { [.applemodel, .pix2text, .codex, .openai] }

    /// External AI calls are opt-in only.
    public var usesExternalService: Bool {
        switch self {
        case .applemodel, .pix2text: return false
        case .codex, .openai: return true
        }
    }
}

/// UserDefaults-backed configuration shared by the app and the CLI modes.
public final class SettingsStore {
    /// `swift test` links XCTest, and anything it reached through `.shared` used
    /// to read — and reset keys in — the real preferences of whoever ran the
    /// tests. A separate suite keeps the developer's own settings out of it.
    public static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    public static let testSuiteName = "LaTeXSnip.settings.tests"

    public static let shared = SettingsStore(suite: isRunningTests ? testSuiteName : suiteName)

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
        /// CLI-only: force the upright (`\mathrm`) repair off (`--no-upright-fix`).
        public static var upright: Bool?
        /// CLI-only: force the style (`\mathcal`/`\mathbb`) repair off (`--no-style-fix`).
        public static var style: Bool?
        /// CLI-only: force the invented-bar removal off (`--no-delim-fix`).
        public static var delim: Bool?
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
        static let modelTimeout = "modelTimeout"
        static let hasOnboarded = "hasOnboarded"
        static let updateFeedURL = "updateFeedURL"
        static let updateChannel = "updateChannel"
        static let updateApplySchema = "updateApplySchema"
        static let updateInstalledDigest = "updateInstalledDigest"
        static let updatePendingDigest = "updatePendingDigest"
        static let updatePendingBuild = "updatePendingBuild"
        static let updateAutoCheck = "updateAutoCheck"
        static let updateAutoApply = "updateAutoApply"
        static let updateIntervalMinutes = "updateIntervalMinutes"
        static let updateLastSummary = "updateLastSummary"
        static let updateLastUserSummary = "updateLastUserSummary"
        static let updateLastNotes = "updateLastNotes"
        static let updateLastCheckedAt = "updateLastCheckedAt"
    }

    // Carbon virtual key code for X (7) with ⌘⇧ — the snip shortcut out of the box.
    public static let defaultHotKeyCode: UInt32 = 7
    public static let defaultHotKeyModifiers: UInt32 = HotKeyNames.cmd | HotKeyNames.shift

    public static let defaultPrompt = "You are a math OCR engine. Transcribe the formula in the image into a single LaTeX expression. Output ONLY the LaTeX, with no code fences, no dollar signs and no explanation."

    private let defaults: UserDefaults
    /// Which defaults suite this store reads — the real one in the app, a test
    /// suite while `swift test` runs.
    public let suite: String
    private let historyLimit = 8

    public static let suiteName = "LaTeXSnip.settings"

    public init(suite: String = SettingsStore.suiteName) {
        self.suite = suite
        defaults = UserDefaults(suiteName: suite) ?? .standard
        // 인식 동작은 더 이상 설정이 아니다: 예전에 저장된 on/off 값을 지운다
        // (남겨 두면 나중에 그 키를 다시 읽는 코드가 조용히 되살린다).
        for stale in ["verifyRead", "recognizeScale", "tailFix", "nestFix",
                      "fracFix", "warmup", "boldFix", "accentFix"] {
            defaults.removeObject(forKey: stale)
        }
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

    // MARK: - 인식 동작 (사용자가 끄는 옵션이 아니다)
    //
    // 모든 보정은 측정으로 이득이 확인된 기본값이라 설정에 스위치를 두지 않는다.
    // 벤치마크만 `Overrides`(CLI `--no-verify` 등)로 이 실행에서만 끌 수 있다.

    /// Reads the crop a second time (inverted) and reports when the two
    /// disagree. Costs one extra model call; a silently invented clause is worse
    /// than a slower snip.
    public var verifyRead: Bool { Overrides.verifyRead ?? true }

    /// Loads the on-device model right after launch so the first snip does not
    /// pay for it (measured 2.6 s cold vs 1.3 s warm).
    public var warmupModel: Bool { Overrides.warmup ?? true }

    /// Recover `\mathbf` the model dropped by measuring stroke thickness in the
    /// picture (measured 64 -> 78 of 100 reads on the bold corpus).
    public var boldFix: Bool { Overrides.bold ?? true }

    /// Drop accent commands the picture does not show.
    public var accentFix: Bool { Overrides.accent ?? true }

    /// Put `\mathrm` back on a differential whose `d` stands upright in the
    /// picture (measured: the model dropped it in 2 of 5 reads of `\frac{dy}{dx}`).
    public var uprightFix: Bool { Overrides.upright ?? true }

    /// 그림에서 잃은 스타일(`\mathcal`/`\mathbb`)을 되살린다.
    public var styleFix: Bool { Overrides.style ?? true }

    /// Drop a `\left| … \right|` pair the picture does not show.
    public var delimFix: Bool { Overrides.delim ?? true }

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
    public var fracFix: Bool { Overrides.fracFix ?? true }

    /// Re-reads the superscript block on its own to recover a flattened nesting.
    public var nestFix: Bool { Overrides.nestFix ?? true }

    /// Re-reads the tail of the line on its own and adopts its `^`/`_` markers
    /// when nothing else differs (see `ScriptTail`).
    public var tailFix: Bool { Overrides.tailFix ?? true }

    /// How much the crop is enlarged before it reaches the model. 2 is measured
    /// better on 10pt/200dpi PDF crops (33/40 -> 37/40), slides and dark mode;
    /// 1 is better on already crisp 300dpi renders (38/40 -> 35/40).
    public var recognizeScale: Int { Overrides.scale ?? 2 }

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

    /// sha256 of the release asset this app was installed from (empty when it
    /// was installed by hand). Lets a replaced release be recognised even if the
    /// download cache still serves the previous file.
    public var updateInstalledDigest: String {
        get { defaults.string(forKey: Key.updateInstalledDigest) ?? "" }
        set { defaults.set(newValue, forKey: Key.updateInstalledDigest) }
    }

    /// Written right before the swap and confirmed after the relaunch: if the
    /// running build is the one recorded here, the swap happened.
    public var updatePendingDigest: String {
        get { defaults.string(forKey: Key.updatePendingDigest) ?? "" }
        set { defaults.set(newValue, forKey: Key.updatePendingDigest) }
    }

    public var updatePendingBuild: String {
        get { defaults.string(forKey: Key.updatePendingBuild) ?? "" }
        set { defaults.set(newValue, forKey: Key.updatePendingBuild) }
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

    /// The newest release's notes as the release published them. Shown
    /// read-only in settings; nothing in the app ever edits this text.
    public var updateLastNotes: String {
        get { defaults.string(forKey: Key.updateLastNotes) ?? "" }
        set { defaults.set(newValue, forKey: Key.updateLastNotes) }
    }

    public var updateLastCheckedAt: Date? {
        get {
            let stored = defaults.double(forKey: Key.updateLastCheckedAt)
            return stored > 0 ? Date(timeIntervalSince1970: stored) : nil
        }
        set { defaults.set(newValue?.timeIntervalSince1970 ?? 0, forKey: Key.updateLastCheckedAt) }
    }
}
