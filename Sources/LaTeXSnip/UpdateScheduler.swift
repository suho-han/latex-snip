import Foundation

/// Periodic update check for the menu bar app.
///
/// Policy:
/// - checking is on by default (every 6 hours, first check 20 s after launch);
/// - applying is opt-in: the toggle must be on, the checkout must be clean and
///   no snip may be in flight;
/// - the app never builds its own replacement: it hands over to
///   scripts/update.sh, which fast-forwards, rebuilds, installs and relaunches.
public final class UpdateScheduler {

    public static let shared = UpdateScheduler()

    /// Earliest first check after launch: the app is still warming the model
    /// and asking for the screen-recording permission at that point.
    public static let firstCheckDelay: TimeInterval = 20
    public static let minimumInterval: TimeInterval = 60

    private let settings: SettingsStore
    private let updater: Updater
    private var timer: Timer?
    private var firstCheck: DispatchWorkItem?

    public private(set) var lastReport: UpdateReport?
    public private(set) var isApplying = false
    private var isChecking = false
    /// Called on the main queue after every check (menu/settings refresh).
    public var onReport: ((UpdateReport) -> Void)?
    /// Set by the app so an in-flight snip is not replaced under the user.
    public var isIdle: () -> Bool = { true }

    public init(settings: SettingsStore = .shared, updater: Updater = Updater()) {
        self.settings = settings
        self.updater = updater
    }

    public var source: UpdateSource? {
        Updater.resolveSource(configuredPath: settings.updateRepoPath,
                              remote: settings.updateRemote,
                              branch: "")
    }

    public func start() {
        stop()
        guard settings.updateAutoCheck else {
            Log.shared.write("update: periodic check disabled in settings")
            return
        }
        let interval = max(UpdateScheduler.minimumInterval, Double(settings.updateIntervalMinutes) * 60)
        let first = DispatchWorkItem { [weak self] in self?.checkNow() }
        firstCheck = first
        DispatchQueue.main.asyncAfter(deadline: .now() + UpdateScheduler.firstCheckDelay, execute: first)
        // .common mode: the timer must also fire while a modal alert is up (the
        // first-run guide) or while a menu is tracking.
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.checkNow()
        }
        timer.tolerance = min(60, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Log.shared.write("update: scheduled check every \(Int(interval))s, first in \(Int(UpdateScheduler.firstCheckDelay))s, auto-apply=\(settings.updateAutoApply)")
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        firstCheck?.cancel()
        firstCheck = nil
    }

    /// One check. The argument, when given, overrides the saved auto-update
    /// toggle (the menu item "지금 업데이트" passes true).
    public func checkNow(autoApply: Bool? = nil) {
        // The check runs git (a fetch to a remote can take seconds), so it never
        // runs on the main thread; the timer fires there.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isChecking, !self.isApplying else { return }
            self.isChecking = true
            DispatchQueue.global(qos: .utility).async {
                self.performCheck(autoApply: autoApply)
                DispatchQueue.main.async { self.isChecking = false }
            }
        }
    }

    private func performCheck(autoApply: Bool?) {
        guard let source = source else {
            var missing = UpdateReport()
            missing.state = .failed("업데이트 소스를 찾지 못했습니다 — 설정에서 저장소 경로를 지정하세요")
            publish(missing)
            return
        }
        let report = updater.check(source: source)
        publish(report)

        let wantsApply = autoApply ?? settings.updateAutoApply
        var reason = ""
        if !wantsApply {
            reason = "자동 업데이트가 꺼져 있습니다"
        } else if !report.canApply {
            reason = "적용할 수 없는 상태입니다"
        } else if !isIdle() {
            reason = "캡처가 진행 중입니다"
        }
        if !reason.isEmpty {
            if report.canApply {
                Log.shared.write("update: check state=available behind=\(report.behind) auto-apply skipped (\(reason))")
            }
            return
        }
        apply(report: report, source: source)
    }

    /// Starts scripts/update.sh. The script rebuilds and replaces this app, so
    /// the current process is finished by install.sh.
    public func apply(report: UpdateReport, source: UpdateSource) {
        guard !isApplying else { return }
        guard report.canApply else {
            Log.shared.write("update: apply refused (state=\(report.summary))")
            return
        }
        let started = updater.applyInBackground(source: source)
        if started {
            // Latched until a later check no longer sees an applyable state:
            // with a one-minute interval a second build must not start while
            // scripts/update.sh is still running.
            isApplying = true
            settings.updateLastSummary = "적용 시작: " + report.summary
            Log.shared.write("update: applying \(report.summary) via scripts/update.sh (repo=\(source.repoPath) log=~/Library/Logs/LaTeXSnip-update.log)")
        } else {
            settings.updateLastSummary = "update.sh 를 실행하지 못했습니다: " + source.repoPath
            Log.shared.write("update: cannot start scripts/update.sh in \(source.repoPath)")
        }
    }

    private func publish(_ report: UpdateReport) {
        lastReport = report
        settings.updateLastSummary = report.summary
        settings.updateLastUserSummary = report.userSummary
        settings.updateLastCheckedAt = report.checkedAt ?? Date()
        Log.shared.write("update: check state=\(report.state) local=\(report.localCommit) remote=\(report.remoteCommit) behind=\(report.behind) ahead=\(report.ahead) dirty=\(report.dirtyFiles) installed=\(report.installedCommit)")
        let callback = onReport
        DispatchQueue.main.async { callback?(report) }
    }
}
