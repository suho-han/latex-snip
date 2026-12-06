import Foundation

/// How an update check ended.
public enum UpdateState: Equatable {
    /// The installed release is the newest one.
    case upToDate
    /// A newer release exists and this build can install it.
    case available
    /// Built from a checkout instead of a release: it must not chase releases
    /// (a developer rebuild is deliberate), so nothing is ever applied.
    case development(String)
    /// A newer release exists but cannot be installed automatically.
    case blocked(String)
    /// Could not answer (no network, no release yet, private repository).
    case failed(String)
}

/// Result of one anonymous check against the release feed.
public struct UpdateReport: Equatable {
    public var state: UpdateState = .failed("확인하지 않았습니다")
    public var currentVersion = ""
    public var currentTag = ""
    public var isReleaseBuild = false
    public var latestTag = ""
    public var latestVersion = ""
    public var assetURL = ""
    public var assetName = ""
    public var pageURL = ""
    public var checkedAt: Date?
    public var detail = ""

    public var canApply: Bool { state == .available }

    /// One line for the menu and the settings window: no URLs, no tags unless
    /// they are the only name the user has for the build.
    public var userSummary: String {
        switch state {
        case .upToDate:
            return "최신 버전입니다 (" + currentVersion + ")"
        case .available:
            let name = latestVersion.isEmpty ? "새 버전" : latestVersion
            return "새 버전 " + name + " 이 있습니다"
        case .development:
            return "개발 빌드입니다 — 자동 업데이트는 릴리스 빌드에서만 동작합니다"
        case .blocked:
            return "새 버전이 있지만 자동으로 설치할 수 없습니다"
        case .failed:
            return "버전을 확인하지 못했습니다"
        }
    }

    /// Technical line for the log and `--update-check`.
    public var summary: String {
        switch state {
        case .upToDate:
            return "최신 릴리스입니다 (" + describe(currentVersion, currentTag) + ")"
        case .available:
            return "새 릴리스 " + describe(latestVersion, latestTag) + " (설치본 " + describe(currentVersion, currentTag) + ")"
        case .development(let reason):
            return "적용 안 함: " + reason
        case .blocked(let reason):
            return "새 릴리스 " + describe(latestVersion, latestTag) + ", 자동 설치 불가: " + reason
        case .failed(let reason):
            return "업데이트 확인 실패: " + reason
        }
    }

    private func describe(_ version: String, _ tag: String) -> String {
        if !tag.isEmpty { return tag }
        return version.isEmpty ? "?" : version
    }

    public func json() -> String {
        let stateName: String
        switch state {
        case .upToDate: stateName = "up-to-date"
        case .available: stateName = "available"
        case .development: stateName = "development"
        case .blocked: stateName = "blocked"
        case .failed: stateName = "failed"
        }
        let fields: [String: String] = [
            "state": stateName,
            "currentVersion": currentVersion,
            "currentTag": currentTag,
            "isReleaseBuild": isReleaseBuild ? "true" : "false",
            "latestVersion": latestVersion,
            "latestTag": latestTag,
            "asset": assetName,
            "assetURL": assetURL,
            "canApply": canApply ? "true" : "false",
            "detail": detail,
            "summary": summary,
        ]
        let body = fields.keys.sorted().map { key -> String in
            let value = (fields[key] ?? "")
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: " ")
            return "  \"" + key + "\": \"" + value + "\""
        }
        return "{\n" + body.joined(separator: ",\n") + "\n}"
    }
}

/// The pure decision: which of the five states follows from the two versions.
public enum UpdateMath {

    public static func classify(current: ReleaseVersion?,
                                latest: ReleaseVersion?,
                                asset: ReleaseAsset?) -> UpdateState {
        guard let current else {
            return .development("릴리스 빌드가 아닙니다 (개발 체크아웃에서 빌드)")
        }
        guard let latest else {
            return .failed("릴리스 버전을 읽지 못했습니다")
        }
        if latest <= current { return .upToDate }
        guard asset != nil else {
            return .blocked("릴리스 " + latest.raw + " 에 설치 파일(zip)이 없습니다")
        }
        return .available
    }
}

/// Checks the newest published release and installs it.
///
/// The channel is releases only: a build made from a checkout carries no
/// release tag, is reported as a development build and is never replaced.
/// Everything here talks to the public release feed anonymously — no token is
/// stored in the app, and nothing is read from a git checkout.
public final class Updater {

    public static let plistReleaseTagKey = "LaTeXSnipReleaseTag"
    public static let plistCommitKey = "LaTeXSnipSourceCommit"

    /// Everything the installed app knows about itself.
    public static var installedVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    /// Non-empty only for a build made from a release tag.
    public static var installedTag: String {
        Bundle.main.object(forInfoDictionaryKey: plistReleaseTagKey) as? String ?? ""
    }

    public static var installedCommit: String {
        Bundle.main.object(forInfoDictionaryKey: plistCommitKey) as? String ?? ""
    }

    private let feed: ReleaseFeed

    public init(feed: ReleaseFeed = ReleaseFeed()) {
        self.feed = feed
    }

    public convenience init(feedURL: String) {
        self.init(feed: ReleaseFeed(url: feedURL))
    }

    /// Reads the feed and decides. Runs on a background queue in the app.
    public func check() -> UpdateReport {
        var report = UpdateReport()
        report.checkedAt = Date()
        report.currentVersion = Updater.installedVersion
        report.currentTag = Updater.installedTag
        report.isReleaseBuild = !report.currentTag.isEmpty
        report.pageURL = ""

        let latest: ReleaseInfo
        switch feed.fetch() {
        case .success(let info):
            latest = info
        case .failure(let error):
            report.state = .failed(error.message)
            report.detail = feed.url
            return report
        }

        report.latestTag = latest.tag
        report.latestVersion = latest.version.map { text(for: $0) } ?? latest.tag
        report.pageURL = latest.pageURL
        if let asset = latest.installerAsset {
            report.assetURL = asset.url
            report.assetName = asset.name
        }

        // A development build is not compared at all: it is newer or older by
        // accident, and replacing it would throw away the developer's work.
        guard report.isReleaseBuild else {
            report.state = .development("릴리스 빌드가 아닙니다 (개발 체크아웃에서 빌드)")
            return report
        }

        report.state = UpdateMath.classify(current: ReleaseVersion(report.currentTag),
                                           latest: latest.version,
                                           asset: latest.installerAsset)
        return report
    }

    private func text(for version: ReleaseVersion) -> String {
        version.components.map(String.init).joined(separator: ".")
    }

    /// Downloads and stages the release, then hands the swap to a detached
    /// shell so this process can quit before its bundle is replaced.
    @discardableResult
    public func apply(report: UpdateReport, installURL: URL = Updater.defaultInstallURL,
                      relaunch: Bool = true) -> Bool {
        guard report.canApply, let remote = URL(string: report.assetURL) else { return false }
        let installer = ReleaseInstaller()
        switch installer.stage(assetURL: remote, expectedVersion: report.latestVersion) {
        case .failure(let error):
            Log.shared.write("update: stage failed: " + error.message)
            return false
        case .success(let staged):
            Log.shared.write("update: staged \(report.latestTag) at \(staged.app.path)")
            return installer.install(staged: staged, to: installURL, relaunch: relaunch)
        }
    }

    /// Runs the whole thing in the foreground (CLI `--update-apply`).
    public func applySynchronously(report: UpdateReport, installURL: URL,
                                   relaunch: Bool) -> Int32 {
        guard report.canApply, let remote = URL(string: report.assetURL) else {
            FileHandle.standardError.write(Data(("적용할 수 없습니다: " + report.summary + "\n").utf8))
            return 3
        }
        let installer = ReleaseInstaller()
        switch installer.stage(assetURL: remote, expectedVersion: report.latestVersion) {
        case .failure(let error):
            FileHandle.standardError.write(Data(("내려받기 실패: " + error.message + "\n").utf8))
            return 1
        case .success(let staged):
            let ok = installer.install(staged: staged, to: installURL, relaunch: relaunch)
            return ok ? 0 : 1
        }
    }

    public static var defaultInstallURL: URL {
        URL(fileURLWithPath: "/Applications/LaTeXSnip.app")
    }
}
