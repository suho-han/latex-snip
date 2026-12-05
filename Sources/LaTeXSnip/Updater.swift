import Foundation

/// One git-based update channel: the checkout that builds this app plus the
/// remote branch it should follow.
public struct UpdateSource: Equatable {

    public var repoPath: String
    public var remote: String
    /// Empty means "whatever branch the checkout is on".
    public var branch: String

    public init(repoPath: String, remote: String = "origin", branch: String = "") {
        self.repoPath = repoPath
        self.remote = remote.isEmpty ? "origin" : remote
        self.branch = branch
    }

    /// The first candidate that is (inside) a git checkout wins. Candidates are
    /// tried in order and each one is also walked upwards a few levels, so a
    /// path like <checkout>/dist/LaTeXSnip.app still finds its repository.
    public static func discover(_ candidates: [String], fileManager: FileManager = .default) -> String? {
        for candidate in candidates where !candidate.isEmpty {
            var directory = (candidate as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: directory, isDirectory: &isDirectory) {
                var hops = 0
                if isDirectory.boolValue == false {
                    directory = (directory as NSString).deletingLastPathComponent
                }
                while hops < 8 {
                    if fileManager.fileExists(atPath: directory + "/.git") { return directory }
                    let parent = (directory as NSString).deletingLastPathComponent
                    if parent.isEmpty || parent == directory { break }
                    directory = parent
                    hops += 1
                }
            }
        }
        return nil
    }
}

/// Three-way answer to "is there something to update?".
public enum UpdateState: Equatable {
    /// Nothing behind the remote branch.
    case upToDate
    /// Behind the remote (or the installed build is older than the checkout)
    /// and the checkout is clean, so an update can be applied.
    case available
    /// Behind, but a local commit or an uncommitted change would be touched.
    case blocked(String)
    /// Could not answer: not a repository, no network, no remote branch.
    case failed(String)
}

public struct UpdateReport: Equatable {
    public var state: UpdateState = .failed("확인하지 않았습니다")
    public var repoPath = ""
    public var remote = "origin"
    public var branch = ""
    public var localCommit = ""
    public var remoteCommit = ""
    public var installedCommit = ""
    public var ahead = 0
    public var behind = 0
    public var dirtyFiles = 0
    public var checkedAt: Date?
    public var detail = ""

    public var canApply: Bool { state == .available }

    /// User-facing line: no commit hashes, no git jargon, no repository paths.
    /// The detailed `summary` stays for the CLI and the log.
    public var userSummary: String {
        switch state {
        case .upToDate:
            return "최신 버전을 쓰고 있습니다"
        case .available:
            if behind > 0 { return "새 버전이 있습니다 — 메뉴에서 업데이트를 적용하세요" }
            return "설치본을 다시 빌드하면 새 버전이 반영됩니다"
        case .blocked:
            return "새 버전이 있지만 지금은 자동으로 적용할 수 없습니다"
        case .failed:
            return "버전을 확인하지 못했습니다"
        }
    }

    /// Short technical line for the CLI and the log.
    public var summary: String {
        switch state {
        case .upToDate:
            return "최신 상태입니다 (" + (localCommit.isEmpty ? "?" : localCommit) + ")"
        case .available:
            if behind > 0 {
                return "업데이트 \(behind)개 커밋 — " + (localCommit.isEmpty ? "?" : localCommit) + " → " + (remoteCommit.isEmpty ? "?" : remoteCommit)
            }
            return "설치본이 이전 빌드입니다 — 다시 빌드하면 반영됩니다 (" + (installedCommit.isEmpty ? "?" : installedCommit) + " → " + (localCommit.isEmpty ? "?" : localCommit) + ")"
        case .blocked(let reason):
            return "업데이트 \(behind)개 커밋, 자동 적용 불가: " + reason
        case .failed(let reason):
            return "업데이트 확인 실패: " + reason
        }
    }

    public func json() -> String {
        let stateName: String
        switch self.state {
        case .upToDate: stateName = "up-to-date"
        case .available: stateName = "available"
        case .blocked: stateName = "blocked"
        case .failed: stateName = "failed"
        }
        let fields: [String: String] = [
            "state": stateName,
            "repo": repoPath,
            "remote": remote,
            "branch": branch,
            "installedCommit": installedCommit,
            "localCommit": localCommit,
            "remoteCommit": remoteCommit,
            "ahead": "\(ahead)",
            "behind": "\(behind)",
            "dirtyFiles": "\(dirtyFiles)",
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

/// Runs git without ever blocking on a credential or host-key prompt.
public struct GitRunner {

    public struct Result {
        public let status: Int32
        public let output: String
        public let timedOut: Bool
        public var ok: Bool { status == 0 && !timedOut }
        public var trimmed: String { output.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    public let executable: String
    public let extraEnvironment: [String: String]

    public init(executable: String = "/usr/bin/git", extraEnvironment: [String: String] = [:]) {
        self.executable = executable
        self.extraEnvironment = extraEnvironment
    }

    public func run(_ arguments: [String], in directory: String, timeout: TimeInterval = 60) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
        environment["GIT_MERGE_AUTOEDIT"] = "no"
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        for (key, value) in extraEnvironment { environment[key] = value }
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return Result(status: -1, output: "git 실행 실패: \(error.localizedDescription)", timedOut: false)
        }

        let readQueue = DispatchQueue(label: "latexsnip.git.read")
        let group = DispatchGroup()
        var collected = Data()
        group.enter()
        readQueue.async {
            collected = pipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            usleep(20_000)
        }
        var timedOut = false
        if process.isRunning {
            timedOut = true
            process.terminate()
            let killDeadline = Date().addingTimeInterval(2)
            while process.isRunning && Date() < killDeadline { usleep(20_000) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        process.waitUntilExit()
        if group.wait(timeout: .now() + 5) == .timedOut {
            return Result(status: process.terminationStatus, output: String(data: collected, encoding: .utf8) ?? "", timedOut: true)
        }
        let text = String(data: collected, encoding: .utf8) ?? ""
        if timedOut {
            return Result(status: process.terminationStatus, output: text + "\n(시간 초과 \(Int(timeout))초)", timedOut: true)
        }
        return Result(status: process.terminationStatus, output: text, timedOut: false)
    }
}

/// The decisions, kept apart from process execution so they can be tested.
public enum UpdateMath {

    /// git rev-list --left-right --count HEAD...origin/main prints
    /// "<ahead>\t<behind>" — left of the ... first, right second.
    public static func parseAheadBehind(_ output: String) -> (ahead: Int, behind: Int)? {
        let parts = output.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return (ahead: parts[0], behind: parts[1])
    }

    /// Nothing is applied when the working tree has changes or the branch has
    /// local commits: a fast-forward would either fail or lose work.
    public static func classify(ahead: Int, behind: Int, dirtyFiles: Int,
                                installedCommit: String = "", localCommit: String = "") -> UpdateState {
        if ahead > 0 {
            return .blocked("로컬 커밋이 원격에 없습니다 (\(ahead)개)")
        }
        if behind > 0 {
            if dirtyFiles > 0 {
                return .blocked("커밋하지 않은 수정 \(dirtyFiles)개")
            }
            return .available
        }
        let installedKnown = installedCommit.count >= 7 && !installedCommit.hasPrefix("unknown")
        if installedKnown, !localCommit.isEmpty, installedCommit != localCommit {
            return .available
        }
        return .upToDate
    }

    /// Lines of git status --porcelain that are real modifications, i.e. not
    /// untracked files (build output lives in ignored directories anyway).
    public static func countTrackedChanges(_ porcelain: String) -> Int {
        porcelain.split(separator: "\n").filter { line in
            guard let first = line.first else { return false }
            return first != "?"
        }.count
    }
}

/// Checks one checkout against its remote branch and can hand off to
/// scripts/update.sh, which fast-forwards, rebuilds, installs and relaunches.
public final class Updater {

    public static let plistRepoPathKey = "LaTeXSnipRepoPath"
    public static let plistCommitKey = "LaTeXSnipSourceCommit"

    private let runner: GitRunner
    private let fileManager: FileManager

    public init(runner: GitRunner = GitRunner(), fileManager: FileManager = .default) {
        self.runner = runner
        self.fileManager = fileManager
    }

    public static var installedCommit: String {
        let value = Bundle.main.object(forInfoDictionaryKey: plistCommitKey) as? String ?? ""
        return value.count >= 7 ? value : ""
    }

    public static var bundledRepoPath: String {
        Bundle.main.object(forInfoDictionaryKey: plistRepoPathKey) as? String ?? ""
    }

    /// Settings win over what the build embedded, so a moved checkout can be
    /// fixed without rebuilding.
    public static func resolveSource(configuredPath: String,
                                     remote: String,
                                     branch: String,
                                     bundleRepoPath: String = Updater.bundledRepoPath,
                                     currentDirectory: String = FileManager.default.currentDirectoryPath) -> UpdateSource? {
        let candidates = [configuredPath, bundleRepoPath, currentDirectory]
        guard let path = UpdateSource.discover(candidates) else { return nil }
        return UpdateSource(repoPath: path, remote: remote, branch: branch)
    }

    public func check(source: UpdateSource) -> UpdateReport {
        var report = UpdateReport()
        report.repoPath = source.repoPath
        report.remote = source.remote
        report.checkedAt = Date()
        report.installedCommit = Updater.installedCommit

        guard fileManager.fileExists(atPath: source.repoPath + "/.git") else {
            report.state = .failed("git 저장소가 아닙니다: " + source.repoPath)
            return report
        }

        let inside = runner.run(["rev-parse", "--is-inside-work-tree"], in: source.repoPath)
        guard inside.ok, inside.trimmed == "true" else {
            report.state = .failed("git 저장소를 읽을 수 없습니다")
            report.detail = inside.trimmed
            return report
        }

        var branch = source.branch
        if branch.isEmpty {
            let current = runner.run(["rev-parse", "--abbrev-ref", "HEAD"], in: source.repoPath)
            branch = current.trimmed
        }
        guard !branch.isEmpty, branch != "HEAD" else {
            report.state = .failed("브랜치를 알 수 없습니다 (detached HEAD?)")
            return report
        }
        report.branch = branch

        let local = runner.run(["rev-parse", "--short", "HEAD"], in: source.repoPath)
        report.localCommit = local.trimmed

        let status = runner.run(["status", "--porcelain", "--untracked-files=no"], in: source.repoPath)
        report.dirtyFiles = UpdateMath.countTrackedChanges(status.output)

        let remotes = runner.run(["remote"], in: source.repoPath)
        let knownRemotes = remotes.output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard knownRemotes.contains(source.remote) else {
            report.state = .failed("원격이 없습니다: " + source.remote + " (git remote add " + source.remote + " <url>)")
            report.detail = knownRemotes.joined(separator: ", ")
            return report
        }

        let fetch = runner.run(["fetch", "--quiet", "--prune", source.remote], in: source.repoPath, timeout: 45)
        guard fetch.ok else {
            report.state = .failed("git fetch 실패: " + String(fetch.output.suffix(300)))
            return report
        }

        let upstream = source.remote + "/" + branch
        let counts = runner.run(["rev-list", "--left-right", "--count", "HEAD..." + upstream], in: source.repoPath)
        guard let parsed = UpdateMath.parseAheadBehind(counts.output) else {
            report.state = .failed("원격 브랜치를 찾을 수 없습니다: " + upstream)
            report.detail = counts.trimmed
            return report
        }
        report.ahead = parsed.ahead
        report.behind = parsed.behind
        let tip = runner.run(["rev-parse", "--short", upstream], in: source.repoPath)
        report.remoteCommit = tip.trimmed
        report.state = UpdateMath.classify(ahead: report.ahead, behind: report.behind,
                                           dirtyFiles: report.dirtyFiles,
                                           installedCommit: report.installedCommit,
                                           localCommit: report.localCommit)
        return report
    }

    /// Hands the work to scripts/update.sh so this process can exit: the script
    /// fast-forwards, rebuilds, replaces /Applications/LaTeXSnip.app and
    /// relaunches it. Returns false when the script is missing.
    @discardableResult
    public func applyInBackground(source: UpdateSource) -> Bool {
        let script = source.repoPath + "/scripts/update.sh"
        guard fileManager.isExecutableFile(atPath: script) else { return false }

        let logURL = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/LaTeXSnip-update.log")
        fileManager.createFile(atPath: logURL.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: logURL) else { return false }
        _ = try? handle.seekToEnd()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script, source.repoPath, source.remote, source.branch]
        process.standardOutput = handle
        process.standardError = handle
        process.standardInput = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["LATEXSNIP_UPDATE_INTERACTIVE"] = "0"
        process.environment = environment
        do {
            try process.run()
        } catch {
            return false
        }
        return true
    }

    /// Runs the same script in the foreground and returns its exit status, so a
    /// terminal update shows the build output (CLI --update-apply).
    public func applyInForeground(source: UpdateSource) -> Int32 {
        let script = source.repoPath + "/scripts/update.sh"
        guard fileManager.isExecutableFile(atPath: script) else {
            FileHandle.standardError.write(Data("update.sh 를 찾을 수 없습니다: \(script)\n".utf8))
            return 2
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script, source.repoPath, source.remote, source.branch]
        var environment = ProcessInfo.processInfo.environment
        environment["LATEXSNIP_UPDATE_INTERACTIVE"] = "1"
        process.environment = environment
        do {
            try process.run()
        } catch {
            FileHandle.standardError.write(Data("update.sh 실행 실패: \(error.localizedDescription)\n".utf8))
            return 2
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
