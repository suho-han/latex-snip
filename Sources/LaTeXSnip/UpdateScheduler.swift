import AppKit
import Foundation

/// Periodic release check for the menu bar app.
///
/// Policy:
/// - the channel is *releases only* (`/releases/latest`, anonymous): a build
///   made from a checkout is a development build and is never replaced;
/// - checking is on by default (every 6 hours, first check 20 s after launch);
/// - an available release is installed when the toggle is on and no snip is in
///   flight; the app stages the zip, verifies it, then lets a detached shell
///   swap the bundle and reopen it.
public final class UpdateScheduler {

    public static let shared = UpdateScheduler()

    /// Earliest first check after launch: the app is still warming the model
    /// and asking for the screen-recording permission at that point.
    public static let firstCheckDelay: TimeInterval = 20
    public static let minimumInterval: TimeInterval = 60
    /// A check that could not answer (no release yet, a release being replaced,
    /// the download cache still serving the previous file) is retried soon
    /// instead of leaving the app stale for the whole interval.
    public static let retryDelay: TimeInterval = 600

    private let settings: SettingsStore
    /// Built per check so a feed changed in settings takes effect immediately.
    private var updater: Updater
    private var timer: Timer?
    private var firstCheck: DispatchWorkItem?
    private var retry: DispatchWorkItem?
    private var failures = 0

    public private(set) var lastReport: UpdateReport?
    public private(set) var isApplying = false
    private var isChecking = false
    /// Called on the main queue after every check (menu/settings refresh).
    public var onReport: ((UpdateReport) -> Void)?
    /// Set by the app so an in-flight snip is not replaced under the user.
    public var isIdle: () -> Bool = { true }

    public init(settings: SettingsStore = .shared, updater: Updater? = nil) {
        self.settings = settings
        self.updater = updater ?? Updater(feedURL: settings.updateFeedURL)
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
        Log.shared.write("update: release check every \(Int(interval))s, first in \(Int(UpdateScheduler.firstCheckDelay))s, auto-apply=\(settings.updateAutoApply), feed=\(settings.updateFeedURL)")
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        firstCheck?.cancel()
        firstCheck = nil
        retry?.cancel()
        retry = nil
    }

    /// Called once at launch: if the previous run staged an update and the build
    /// stamp did not change, the swap did not happen, so the digest is forgotten
    /// and the next check offers the same release again.
    public func settlePendingInstall() {
        let pending = settings.updatePendingDigest
        guard !pending.isEmpty else { return }
        let expected = settings.updatePendingBuild
        let current = Updater.installedBuild
        settings.updatePendingDigest = ""
        settings.updatePendingBuild = ""
        if current != expected, !current.isEmpty {
            settings.updateInstalledDigest = pending
            Log.shared.write("update: installed digest recorded (\(pending.prefix(12))) build=\(current)")
        } else {
            Log.shared.write("update: previous update did not stick (build=\(current), pending=\(pending.prefix(12))) — will retry")
        }
    }

    /// One check. The argument, when given, overrides the saved auto-update
    /// toggle (the menu item "지금 확인" passes true).
    public func checkNow(autoApply: Bool? = nil) {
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
        updater = Updater(feedURL: settings.updateFeedURL)
        let report = updater.check()
        publish(report)
        if case .failed = report.state {
            failures += 1
            scheduleRetry()
        } else {
            failures = 0
        }

        let wantsApply = autoApply ?? settings.updateAutoApply
        var reason = ""
        if !wantsApply {
            reason = "자동 업데이트가 꺼져 있습니다"
        } else if !report.canApply {
            reason = "설치할 릴리스가 없습니다"
        } else if !isIdle() {
            reason = "캡처가 진행 중입니다"
        }
        if !reason.isEmpty {
            if report.canApply {
                Log.shared.write("update: check state=available tag=\(report.latestTag) auto-apply skipped (\(reason))")
            }
            return
        }
        apply(report: report)
    }

    private func scheduleRetry() {
        retry?.cancel()
        let delay = UpdateScheduler.retryDelay * Double(min(failures, 6))
        let work = DispatchWorkItem { [weak self] in self?.checkNow() }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        Log.shared.write("update: check could not answer — retrying in \(Int(delay))s")
    }

    /// Stages the release and starts the swap. The shell replaces this bundle
    /// and relaunches the app, which ends this process.
    public func apply(report: UpdateReport) {
        guard !isApplying else { return }
        guard report.canApply else {
            Log.shared.write("update: apply refused (state=\(report.summary))")
            return
        }
        isApplying = true
        settings.updateLastSummary = "적용 시작: " + report.summary
        Log.shared.write("update: applying \(report.summary) asset=\(report.assetName)")
        // Remember which artifact is going in, so the next launch can tell
        // whether the swap actually replaced the bundle.
        settings.updatePendingDigest = report.assetDigest
        settings.updatePendingBuild = Updater.installedBuild
        let started = updater.apply(report: report)
        if started {
            // apply() runs on a utility queue: every AppKit call belongs on main.
            DispatchQueue.main.async {
                HUD.shared.show("업데이트 " + report.latestVersion + " 설치 중 — 곧 다시 실행됩니다",
                                spinning: true, near: nil, duration: 20)
            }
            // Give the swap script a moment to start, then quit so the bundle
            // is not busy when it is replaced.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NSApplication.shared.terminate(nil)
            }
        } else {
            isApplying = false
            settings.updatePendingDigest = ""
            settings.updatePendingBuild = ""
            failures += 1
            scheduleRetry()
            settings.updateLastSummary = "업데이트를 준비하지 못했습니다 — 로그를 확인하세요"
            settings.updateLastUserSummary = "업데이트를 준비하지 못했습니다"
            DispatchQueue.main.async {
                HUD.shared.show("업데이트를 준비하지 못했습니다", spinning: false, near: nil, duration: 4)
            }
        }
    }

    private func publish(_ report: UpdateReport) {
        lastReport = report
        settings.updateLastSummary = report.summary
        settings.updateLastUserSummary = report.userSummary
        settings.updateLastNotes = report.latestNotes
        settings.updateLastCheckedAt = report.checkedAt ?? Date()
        Log.shared.write("update: check state=\(report.state) current=\(report.currentVersion)/\(report.currentTag.isEmpty ? "dev" : report.currentTag) latest=\(report.latestVersion) tag=\(report.latestTag) canApply=\(report.canApply) detail=\(report.detail)")
        let callback = onReport
        DispatchQueue.main.async { callback?(report) }
    }
}
