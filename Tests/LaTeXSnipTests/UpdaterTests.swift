import XCTest
@testable import LaTeXSnip

final class UpdaterTests: XCTestCase {

    // MARK: - pure decisions

    func testParseAheadBehindReadsLeftRightCounts() {
        XCTAssertEqual(UpdateMath.parseAheadBehind("3\t7\n")?.ahead, 3)
        XCTAssertEqual(UpdateMath.parseAheadBehind("3\t7\n")?.behind, 7)
        XCTAssertEqual(UpdateMath.parseAheadBehind("0 4")?.behind, 4)
        XCTAssertNil(UpdateMath.parseAheadBehind(""))
        XCTAssertNil(UpdateMath.parseAheadBehind("fatal: bad revision 'HEAD...origin/main'"))
    }

    func testClassifyKeepsLocalWorkSafe() {
        XCTAssertEqual(UpdateMath.classify(ahead: 0, behind: 0, dirtyFiles: 0), .upToDate)
        XCTAssertEqual(UpdateMath.classify(ahead: 0, behind: 2, dirtyFiles: 0), .available)
        XCTAssertEqual(UpdateMath.classify(ahead: 0, behind: 2, dirtyFiles: 1), .blocked("커밋하지 않은 수정 1개"))
        if case .blocked = UpdateMath.classify(ahead: 1, behind: 0, dirtyFiles: 0) {
        } else {
            XCTFail("a local commit must block the fast-forward")
        }
        // checkout is current but the installed build is an older commit
        XCTAssertEqual(UpdateMath.classify(ahead: 0, behind: 0, dirtyFiles: 0,
                                           installedCommit: "aaaaaaa", localCommit: "bbbbbbb"), .available)
        XCTAssertEqual(UpdateMath.classify(ahead: 0, behind: 0, dirtyFiles: 0,
                                           installedCommit: "aaaaaaa", localCommit: "aaaaaaa"), .upToDate)
        XCTAssertEqual(UpdateMath.classify(ahead: 0, behind: 0, dirtyFiles: 0,
                                           installedCommit: "unknown", localCommit: "bbbbbbb"), .upToDate)
    }

    func testCountTrackedChangesIgnoresUntrackedFiles() {
        let porcelain = " M Sources/LaTeXSnip/Settings.swift\n?? stray.txt\nA  added.swift\n"
        XCTAssertEqual(UpdateMath.countTrackedChanges(porcelain), 2)
        XCTAssertEqual(UpdateMath.countTrackedChanges(""), 0)
    }

    func testDiscoverWalksUpToTheRepositoryRoot() throws {
        let root = try makeTempDirectory("discover")
        let repo = root.appendingPathComponent("latex-snip")
        let nested = repo.appendingPathComponent("dist/LaTeXSnip.app/Contents/MacOS")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)

        XCTAssertEqual(UpdateSource.discover([nested.path]), repo.path)
        XCTAssertEqual(UpdateSource.discover(["", nested.path]), repo.path)
        XCTAssertNil(UpdateSource.discover([root.path]))
    }

    func testResolveSourcePrefersTheConfiguredPath() throws {
        let configured = try makeTempDirectory("configured")
        let bundled = try makeTempDirectory("bundled")
        for url in [configured, bundled] {
            try FileManager.default.createDirectory(at: url.appendingPathComponent(".git"), withIntermediateDirectories: true)
        }
        let source = Updater.resolveSource(configuredPath: configured.path, remote: "upstream", branch: "dev",
                                           bundleRepoPath: bundled.path, currentDirectory: bundled.path)
        XCTAssertEqual(source?.repoPath, configured.path)
        XCTAssertEqual(source?.remote, "upstream")
        XCTAssertEqual(source?.branch, "dev")
    }

    // MARK: - real git

    func testCheckReportsBehindAndBlocksADirtyCheckout() throws {
        let root = try makeTempDirectory("repos")
        let origin = root.appendingPathComponent("origin.git")
        let work = root.appendingPathComponent("work")
        let clone = root.appendingPathComponent("clone")

        git(["init", "--bare", "-b", "main", origin.path], in: root.path)
        git(["clone", origin.path, work.path], in: root.path)
        try commit(file: "a.txt", text: "one", in: work.path, message: "first")
        git(["push", "-u", "origin", "main"], in: work.path)
        git(["clone", origin.path, clone.path], in: root.path)

        let updater = Updater()
        let source = UpdateSource(repoPath: clone.path, remote: "origin", branch: "main")

        var report = updater.check(source: source)
        XCTAssertEqual(report.state, .upToDate, report.summary)
        XCTAssertEqual(report.behind, 0)
        XCTAssertEqual(report.branch, "main")
        XCTAssertEqual(report.localCommit.count, 7)
        XCTAssertFalse(report.canApply)

        try commit(file: "b.txt", text: "two", in: work.path, message: "second")
        git(["push", "origin", "main"], in: work.path)

        report = updater.check(source: source)
        XCTAssertEqual(report.state, .available, report.summary)
        XCTAssertEqual(report.behind, 1)
        XCTAssertEqual(report.ahead, 0)
        XCTAssertEqual(report.remoteCommit.count, 7)
        XCTAssertNotEqual(report.remoteCommit, report.localCommit)
        XCTAssertTrue(report.summary.contains("업데이트 1개 커밋"), report.summary)
        XCTAssertTrue(report.json().contains("\"state\": \"available\""), report.json())
        XCTAssertTrue(report.json().contains("\"behind\": \"1\""), report.json())
        XCTAssertTrue(report.canApply)

        // an uncommitted change must stop the automatic apply
        try "local edit".write(to: clone.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        report = updater.check(source: source)
        XCTAssertEqual(report.state, .blocked("커밋하지 않은 수정 1개"), report.summary)
        XCTAssertFalse(report.canApply)
    }

    func testCheckFailsWithoutARemote() throws {
        let root = try makeTempDirectory("noremote")
        git(["init", "-b", "main", root.path], in: root.path)
        let report = Updater().check(source: UpdateSource(repoPath: root.path))
        if case .failed(let reason) = report.state {
            XCTAssertTrue(reason.contains("원격이 없습니다"), reason)
        } else {
            XCTFail("expected a failure, got " + report.summary)
        }
    }

    // MARK: - helpers

    private func makeTempDirectory(_ name: String) throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("latexsnip-update-" + name + "-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    @discardableResult
    private func git(_ arguments: [String], in directory: String) -> Int32 {
        let args = ["-c", "user.name=UpdaterTests", "-c", "user.email=tests@example.com",
                    "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
        let result = GitRunner().run(args, in: directory)
        XCTAssertTrue(result.ok, "git " + arguments.joined(separator: " ") + " failed: " + result.output)
        return result.status
    }

    private func commit(file: String, text: String, in directory: String, message: String) throws {
        let url = URL(fileURLWithPath: directory).appendingPathComponent(file)
        try text.write(to: url, atomically: true, encoding: .utf8)
        git(["add", file], in: directory)
        git(["commit", "-m", message], in: directory)
    }
}
