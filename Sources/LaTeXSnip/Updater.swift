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
    public var assetDigest = ""
    /// `…zip.sha256` 자산 주소 (API digest 가 없을 때 체크섬 출처)
    public var checksumURL = ""
    /// 지난번에 설치를 마친 자산의 sha256 (설정에 저장). 배포가 캐시 때문에
    /// 같은 파일을 다시 내려 주는 것을 구분하는 데 쓴다.
    public var installedDigest = ""
    /// "api" 또는 "atom" — 어느 피드가 답했는지(진단용)
    public var feedSource = ""
    public var pageURL = ""
    /// 릴리스가 게시한 릴리스 노트. 설정 창이 읽기 전용으로 보여 주기만 한다.
    public var latestNotes = ""
    /// 「GitHub 저장소」 버튼이 여는 주소(피드가 말하는 저장소, 없으면 이 프로젝트).
    public var repositoryURL = ReleaseFeed.defaultRepositoryURL
    public var latestPublishedAt: Date?
    public var builtAt: Date?
    public var checkedAt: Date?
    public var detail = ""

    /// 같은 버전 번호의 새 빌드(재배포)인가. 버전은 그대로 두고 릴리스만 다시
    /// 올리는 개발 방식을 쓰므로, 이 경우는 시각으로 판단한다.
    public var isRebuild: Bool {
        guard case .available = state else { return false }
        return !latestVersion.isEmpty && latestVersion == currentVersion
    }

    public var canApply: Bool { state == .available }

    /// One line for the menu and the settings window: no URLs, no tags unless
    /// they are the only name the user has for the build.
    public var userSummary: String {
        switch state {
        case .upToDate:
            return "최신 버전입니다 (" + currentVersion + ")"
        case .available:
            if isRebuild { return "같은 버전(" + latestVersion + ")의 새 빌드가 있습니다" }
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
            let head = isRebuild ? "새 빌드 " : "새 릴리스 "
            var line = head + describe(latestVersion, latestTag) + " (설치본 " + describe(currentVersion, currentTag)
            if let published = latestPublishedAt, let built = builtAt, isRebuild {
                let formatter = DateFormatter()
                formatter.dateFormat = "MM-dd HH:mm"
                line += " · 릴리스 " + formatter.string(from: published) + " / 빌드 " + formatter.string(from: built)
            }
            return line + ")"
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
            "isRebuild": isRebuild ? "true" : "false",
            "published": latestPublishedAt.map { ISO8601DateFormatter().string(from: $0) } ?? "",
            "builtAt": builtAt.map { ISO8601DateFormatter().string(from: $0) } ?? "",
            "assetDigest": assetDigest,
            "checksumURL": checksumURL,
            "feedSource": feedSource,
            "installedDigest": installedDigest,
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

    /// 같은 번호를 다시 배포할 때의 판단 여유: 빌드 시각은 분 단위이고 릴리스
    /// 게시는 그 뒤이므로, 90초 이상 늦게 게시된 릴리스만 "새 빌드"로 본다.
    public static let republishGrace: TimeInterval = 90

    public static func classify(current: ReleaseVersion?,
                                latest: ReleaseVersion?,
                                asset: ReleaseAsset?,
                                publishedAt: Date? = nil,
                                installedBuiltAt: Date? = nil,
                                installedDigest: String = "") -> UpdateState {
        guard let current else {
            return .development("릴리스 빌드가 아닙니다 (개발 체크아웃에서 빌드)")
        }
        guard let latest else {
            return .failed("릴리스 버전을 읽지 못했습니다")
        }
        if latest > current {
            guard asset != nil else {
                return .blocked("릴리스 " + latest.raw + " 에 설치 파일(zip)이 없습니다")
            }
            return .available
        }
        if latest < current { return .upToDate }
        // 같은 버전: 버전 번호를 유지한 채 릴리스 자산만 다시 올리는 방식을 쓴다.
        // 체크섬을 알면 그걸로(같은 파일을 다시 내려 주는 캐시를 걸러낸다),
        // 모르면 설치본 빌드 시각과 릴리스 게시 시각을 비교한다.
        if !installedDigest.isEmpty, let asset, !asset.sha256.isEmpty {
            guard asset.sha256 != installedDigest.lowercased() else { return .upToDate }
            return .available
        }
        guard let publishedAt, let installedBuiltAt else { return .upToDate }
        guard publishedAt.timeIntervalSince(installedBuiltAt) > republishGrace else { return .upToDate }
        guard asset != nil else { return .blocked("릴리스 " + latest.raw + " 에 설치 파일(zip)이 없습니다") }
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

    /// `CFBundleVersion` is the build stamp (`yyyyMMddHHmm`), which is what makes
    /// "same version, newer build" detectable.
    public static var installedBuild: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? ""
    }

    public static func parseBuildStamp(_ stamp: String) -> Date? {
        let digits = stamp.trimmingCharacters(in: .whitespaces)
        guard digits.count == 12, digits.allSatisfy({ $0.isNumber }) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMddHHmm"
        return formatter.date(from: digits)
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
        report.builtAt = Updater.parseBuildStamp(Updater.installedBuild)
        report.pageURL = ""

        let latest: ReleaseInfo
        var answered = feed.fetch()
        var usedURL = feed.url
        if case .failure(let primary) = answered, let atom = feed.atomURL {
            // 익명 API 한도(시간당 60회/IP)·일시 장애에도 확인이 멈추지 않도록,
            // 웹 프런트가 주는 Atom 피드로 한 번 더 물어본다(같은 한도 아님).
            Log.shared.write("update: api answered \"\(primary.message)\" — trying the atom feed")
            let retry = ReleaseFeed(url: atom, atomURL: nil).fetch()
            if case .success = retry { answered = retry; usedURL = atom }
        }
        switch answered {
        case .success(let info):
            latest = info
            report.feedSource = info.source.rawValue
        case .failure(let error):
            report.state = .failed(error.message)
            report.detail = usedURL
            return report
        }

        report.latestTag = latest.tag
        report.latestVersion = latest.version.map { text(for: $0) } ?? latest.tag
        report.pageURL = latest.pageURL
        report.latestNotes = Updater.clipNotes(latest.notes)
        report.repositoryURL = Updater.repositoryURL(for: latest, feed: feed.url)
        if let asset = latest.installerAsset {
            report.assetURL = asset.url
            report.assetName = asset.name
            report.assetDigest = asset.sha256
        }
        if let checksum = latest.checksumAsset {
            report.checksumURL = checksum.url
        } else if report.feedSource == ReleaseInfo.Source.atom.rawValue, !report.assetURL.isEmpty {
            // Atom 피드는 파일 목록을 주지 않는다 — 릴리스 규칙상 같은 이름 뒤에 .sha256
            report.checksumURL = report.assetURL + ".sha256"
        }

        // A development build is not compared at all: it is newer or older by
        // accident, and replacing it would throw away the developer's work.
        guard report.isReleaseBuild else {
            report.state = .development("릴리스 빌드가 아닙니다 (개발 체크아웃에서 빌드)")
            return report
        }

        report.latestPublishedAt = latest.publishedAt
        report.installedDigest = settingsDigest()

        report.state = UpdateMath.classify(current: ReleaseVersion(report.currentTag),
                                           latest: latest.version,
                                           asset: latest.installerAsset,
                                           publishedAt: latest.publishedAt,
                                           installedBuiltAt: report.builtAt,
                                           installedDigest: report.installedDigest)
        return report
    }

    /// Notes are shown in a small read-only box: a runaway body (hundreds of
    /// commit lines) is cut there, the release page keeps the whole text.
    public static let notesLimit = 4000

    static func clipNotes(_ notes: String) -> String {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > notesLimit else { return trimmed }
        return String(trimmed.prefix(notesLimit)) + "\n… (릴리스 페이지에서 전문을 볼 수 있습니다)"
    }

    /// The repository the release belongs to: what the feed said, then the feed
    /// address itself (`api.github.com/repos/<owner>/<repo>`), then the project.
    static func repositoryURL(for latest: ReleaseInfo, feed url: String) -> String {
        if !latest.repositoryURL.isEmpty { return latest.repositoryURL }
        let fromFeed = ReleaseFeed.repositoryURL(forAPI: url)
        return fromFeed.isEmpty ? ReleaseFeed.defaultRepositoryURL : fromFeed
    }

    /// Digest of the asset this build was installed from, if it was installed
    /// by the updater (a first manual install has none).
    private func settingsDigest() -> String {
        SettingsStore.shared.updateInstalledDigest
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
        switch installer.stage(assetURL: remote, expectedVersion: report.latestVersion,
                               expectedSHA256: report.assetDigest,
                               checksumURL: report.checksumURL.isEmpty ? nil : URL(string: report.checksumURL)) {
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
        switch installer.stage(assetURL: remote, expectedVersion: report.latestVersion,
                               expectedSHA256: report.assetDigest,
                               checksumURL: report.checksumURL.isEmpty ? nil : URL(string: report.checksumURL)) {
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
