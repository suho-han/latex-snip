import XCTest
@testable import LaTeXSnip

final class UpdaterTests: XCTestCase {

    // MARK: - version parsing and ordering

    func testVersionParsesPrefixesSuffixesAndShortForms() {
        XCTAssertEqual(ReleaseVersion("v0.1.2")?.components, [0, 1, 2])
        XCTAssertEqual(ReleaseVersion("0.1.2")?.components, [0, 1, 2])
        XCTAssertEqual(ReleaseVersion("1.0")?.components, [1, 0])
        XCTAssertEqual(ReleaseVersion("v2")?.components, [2])
        XCTAssertEqual(ReleaseVersion("1.0.0-beta.2")?.isPrerelease, true)
        XCTAssertEqual(ReleaseVersion("1.0.0+build7")?.components, [1, 0, 0])
        XCTAssertNil(ReleaseVersion(""))
        XCTAssertNil(ReleaseVersion("v"))
        XCTAssertNil(ReleaseVersion("latest"))
        XCTAssertNil(ReleaseVersion("1.x.0"))
    }

    func testVersionOrderingComparesNumbersNotText() {
        let ordered = ["v0.1.0", "v0.1.2", "v0.2.0", "v0.10.0", "v1.0.0"]
        for (index, text) in ordered.enumerated() {
            guard let version = ReleaseVersion(text) else { return XCTFail("parse " + text) }
            for later in ordered[(index + 1)...] {
                guard let other = ReleaseVersion(later) else { return XCTFail("parse " + later) }
                XCTAssertLessThan(version, other, text + " < " + later)
                XCTAssertGreaterThan(other, version, later + " > " + text)
            }
        }
        XCTAssertEqual(ReleaseVersion("v1.0"), ReleaseVersion("v1.0.0"), "trailing zeroes are the same version")
        // a pre-release never outranks the release with the same numbers
        XCTAssertLessThan(ReleaseVersion("v1.0.0-rc1")!, ReleaseVersion("v1.0.0")!)
        XCTAssertLessThan(ReleaseVersion("v1.0.0-beta")!, ReleaseVersion("v1.0.0-rc1")!)
    }

    // MARK: - feed decoding

    func testFeedDecodesTheLatestReleaseObject() throws {
        let json = """
        {
          "tag_name": "v0.2.0",
          "name": "LaTeXSnip 0.2.0",
          "html_url": "https://github.com/suho-han/latex-snip/releases/tag/v0.2.0",
          "published_at": "2026-12-06T10:00:00Z",
          "assets": [
            {"name": "LaTeXSnip-0.2.0.zip", "browser_download_url": "https://example.com/LaTeXSnip-0.2.0.zip", "size": 1900000},
            {"name": "LaTeXSnip-0.2.0.zip.sha256", "browser_download_url": "https://example.com/sha", "size": 64}
          ]
        }
        """
        let info = try ReleaseFeed.parse(Data(json.utf8)).get()
        XCTAssertEqual(info.tag, "v0.2.0")
        XCTAssertEqual(info.version?.components, [0, 2, 0])
        XCTAssertEqual(info.title, "LaTeXSnip 0.2.0")
        XCTAssertNotNil(info.publishedAt)
        XCTAssertEqual(info.assets.count, 2)
        // the checksum file must not be picked as the installer
        XCTAssertEqual(info.installerAsset?.name, "LaTeXSnip-0.2.0.zip")
        XCTAssertEqual(info.installerAsset?.url, "https://example.com/LaTeXSnip-0.2.0.zip")
    }

    func testFeedRejectsObjectsWithoutATag() {
        XCTAssertThrowsError(try ReleaseFeed.parse(Data("{\"name\": \"no tag\"}".utf8)).get())
        XCTAssertThrowsError(try ReleaseFeed.parse(Data("not json".utf8)).get())
        XCTAssertThrowsError(try ReleaseFeed.parse(Data("{}".utf8)).get())
    }

    func testMissingReleaseIsReportedAsNotFound() throws {
        let root = try makeTempDirectory("feed")
        let feed = ReleaseFeed(url: root.appendingPathComponent("missing.json").path)
        guard case .failure(let error) = feed.fetch() else {
            return XCTFail("a missing feed file must fail")
        }
        XCTAssertEqual(error, .notFound)
        XCTAssertEqual(error.message, "릴리스가 없거나 저장소가 비공개입니다")
    }

    // MARK: - the decision

    func testClassifyKeepsDevelopmentBuildsUntouched() {
        let latest = ReleaseVersion("9.9.9")
        let asset = ReleaseAsset(name: "LaTeXSnip-9.9.9.zip", url: "https://example.com/a.zip")
        if case .development = UpdateMath.classify(current: nil, latest: latest, asset: asset) {
        } else {
            XCTFail("a build without a release tag is a development build")
        }
        XCTAssertEqual(UpdateMath.classify(current: ReleaseVersion("0.1.0"), latest: ReleaseVersion("0.1.0"), asset: asset),
                       .upToDate)
        XCTAssertEqual(UpdateMath.classify(current: ReleaseVersion("0.1.0"), latest: ReleaseVersion("0.1.1"), asset: asset),
                       .available)
        XCTAssertEqual(UpdateMath.classify(current: ReleaseVersion("0.1.2"), latest: ReleaseVersion("0.1.1"), asset: asset),
                       .upToDate, "a newer local build is not downgraded")
        XCTAssertEqual(UpdateMath.classify(current: ReleaseVersion("0.1.0"), latest: ReleaseVersion("0.2.0"), asset: nil),
                       .blocked("릴리스 0.2.0 에 설치 파일(zip)이 없습니다"))
        if case .failed = UpdateMath.classify(current: ReleaseVersion("0.1.0"), latest: nil, asset: nil) {
        } else {
            XCTFail("an unreadable release tag must be reported, not guessed")
        }
    }

    // MARK: - 같은 버전을 계속 다시 올리는 개발 방식

    func testSameVersionWithALaterPublicationIsAnUpdate() {
        let v = ReleaseVersion("0.1.0")
        let asset = ReleaseAsset(name: "LaTeXSnip-0.1.0.zip", url: "https://example.com/a.zip")
        let built = Date(timeIntervalSince1970: 1_800_000_000)
        // 릴리스가 설치본 빌드보다 확실히 나중 → 새 빌드
        XCTAssertEqual(UpdateMath.classify(current: v, latest: v, asset: asset,
                                           publishedAt: built.addingTimeInterval(600),
                                           installedBuiltAt: built), .available)
        // 설치본이 릴리스보다 나중(이미 그 릴리스로 만든 빌드) → 최신
        XCTAssertEqual(UpdateMath.classify(current: v, latest: v, asset: asset,
                                           publishedAt: built,
                                           installedBuiltAt: built.addingTimeInterval(600)), .upToDate)
        // 분 단위 스탬프와 게시 시각의 여유(90초) 안쪽은 같은 빌드로 본다
        XCTAssertEqual(UpdateMath.classify(current: v, latest: v, asset: asset,
                                           publishedAt: built.addingTimeInterval(30),
                                           installedBuiltAt: built), .upToDate)
        // 날짜를 모르면(피드에 published_at 없음) 내려받지 않는다
        XCTAssertEqual(UpdateMath.classify(current: v, latest: v, asset: asset), .upToDate)
    }

    // MARK: - Atom 피드 대체 경로 (익명 API 한도 우회)

    private static let atomSample = """
    <?xml version="1.0" encoding="UTF-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom" xml:lang="en-US">
      <id>tag:github.com,2008:https://github.com/suho-han/latex-snip/releases</id>
      <title>Release notes from latex-snip</title>
      <updated>2026-12-07T10:48:30Z</updated>
      <entry>
        <id>tag:github.com,2008:Repository/1483376993/v0.1.0</id>
        <updated>2026-12-07T10:48:37Z</updated>
        <link rel="alternate" type="text/html" href="https://github.com/suho-han/latex-snip/releases/tag/v0.1.0"/>
        <title>LaTeXSnip 0.1.0</title>
      </entry>
    </feed>
    """

    func testAtomFeedGivesTheTagTimeAndAssetPath() throws {
        let data = Data(UpdaterTests.atomSample.utf8)
        let info = try ReleaseFeed.parseAtom(data, repositoryURL: "https://github.com/suho-han/latex-snip").get()
        XCTAssertEqual(info.tag, "v0.1.0")
        XCTAssertEqual(info.source, .atom)
        XCTAssertEqual(info.title, "LaTeXSnip 0.1.0")
        XCTAssertEqual(info.installerAsset?.name, "LaTeXSnip-0.1.0.zip")
        XCTAssertEqual(info.installerAsset?.url,
                       "https://github.com/suho-han/latex-snip/releases/download/v0.1.0/LaTeXSnip-0.1.0.zip")
        // 파일 목록이 없으므로 digest 는 비어 있고, 체크섬은 규칙으로 만든 .sha256 자산을 쓴다
        XCTAssertEqual(info.installerAsset?.sha256, "")
        let published = try XCTUnwrap(info.publishedAt)
        XCTAssertEqual(published.timeIntervalSince1970, 1796640517, accuracy: 1)
    }

    func testAtomURLComesFromTheAPIURL() {
        XCTAssertEqual(ReleaseFeed.atomURL(for: ReleaseFeed.defaultURL),
                       "https://github.com/suho-han/latex-snip/releases.atom")
        // GitHub API 주소가 아니면 대체 경로를 만들지 않는다(로컬 피드 등)
        XCTAssertNil(ReleaseFeed.atomURL(for: "http://127.0.0.1:28471/latest.json"))
        XCTAssertNil(ReleaseFeed.atomURL(for: "/tmp/latest.json"))
    }

    func testEmptyAtomFeedMeansNoRelease() {
        let empty = Data("<feed xmlns=\"http://www.w3.org/2005/Atom\"></feed>".utf8)
        guard case .failure(let error) = ReleaseFeed.parseAtom(empty, repositoryURL: "https://github.com/a/b") else {
            return XCTFail("릴리스가 없는 피드는 notFound 여야 한다")
        }
        XCTAssertEqual(error, .notFound)
    }

    func testCheckFallsBackToTheAtomFeedWhenTheAPIWillNotAnswer() throws {
        let root = try makeTempDirectory("atom-fallback")
        let broken = root.appendingPathComponent("latest.json")
        try Data("{\"message\":\"API rate limit exceeded\"}".utf8).write(to: broken)   // tag_name 없음
        let atom = root.appendingPathComponent("releases.atom")
        try Data(UpdaterTests.atomSample.utf8).write(to: atom)

        let feed = ReleaseFeed(url: broken.path, atomURL: atom.path)
        let report = Updater(feed: feed).check()
        // 기준(설치본)은 테스트 프로세스의 Info.plist 라 version=0.1.0/dev 이고,
        // 0.1.0 태그는 개발 빌드를 교체하지 않는다 — 그래도 피드는 Atom 으로 읽혔다.
        XCTAssertEqual(report.feedSource, "atom")
        XCTAssertEqual(report.latestTag, "v0.1.0")
        XCTAssertEqual(report.assetName, "LaTeXSnip-0.1.0.zip")
        // Atom 에는 digest 가 없으므로 체크섬은 함께 배포한 .sha256 파일에서 가져온다
        // (여기서는 파일 피드라 자산 경로도 파일 경로로 만들어진다)
        XCTAssertTrue(report.checksumURL.hasSuffix("/releases/download/v0.1.0/LaTeXSnip-0.1.0.zip.sha256"),
                      report.checksumURL)
    }

    func testFallbackKeepsTheOriginalErrorWhenThereIsNoReleaseAtAll() throws {
        let root = try makeTempDirectory("atom-empty")
        let broken = root.appendingPathComponent("latest.json")
        try Data("{".utf8).write(to: broken)
        let empty = root.appendingPathComponent("releases.atom")
        try Data("<feed xmlns=\"http://www.w3.org/2005/Atom\"></feed>".utf8).write(to: empty)

        let report = Updater(feed: ReleaseFeed(url: broken.path, atomURL: empty.path)).check()
        // 대체 경로도 답을 못 하면 원래 오류를 그대로 보고한다(무엇이 잘못됐는지 잃지 않는다)
        XCTAssertTrue(report.summary.contains("릴리스 정보를 읽지 못했습니다"), report.summary)
        XCTAssertEqual(report.feedSource, "")
    }

    func testChecksumFileIsParsedTheWayShasumWritesIt() {
        let hex = String(repeating: "ab", count: 32)
        XCTAssertEqual(ReleaseInstaller.parseChecksumFile(hex + "  dist/LaTeXSnip-0.1.0.zip\n"), hex)
        XCTAssertEqual(ReleaseInstaller.parseChecksumFile(hex + "\n"), hex)
        XCTAssertEqual(ReleaseInstaller.parseChecksumFile("찾을 수 없음\n"), "")
    }

    func testInstallerUsesThePublishedChecksumFileWhenTheAPIHasNoDigest() throws {
        let root = try makeTempDirectory("checksum")
        let zip = root.appendingPathComponent("LaTeXSnip-0.1.0.zip")
        try Data("zip-bytes".utf8).write(to: zip)
        let good = ReleaseInstaller.sha256(of: Data("zip-bytes".utf8))
        let sum = root.appendingPathComponent("LaTeXSnip-0.1.0.zip.sha256")
        try Data((good + "  dist/LaTeXSnip-0.1.0.zip\n").utf8).write(to: sum)
        let installer = ReleaseInstaller(workRoot: root)

        // 만들어 둔 zip 은 앱 번들이 아니라 풀 수 없으므로, 체크섬 통과 뒤 단계에서
        // 실패한다. 중요한 것은 "체크섬 불일치"로 막히지 않는다는 점이다.
        if case .failure(let failure) = installer.stage(assetURL: zip, expectedVersion: "0.1.0",
                                                        expectedSHA256: "", checksumURL: sum) {
            XCTAssertFalse(failure.message.contains("체크섬"), failure.message)
        }
        // 체크섬 파일 내용을 틀리게 바꾸면 다운로드 단계에서 막고, 임시물도 남기지 않는다
        try Data(String(repeating: "0", count: 64).utf8).write(to: sum)
        guard case .failure(let failure) = installer.stage(assetURL: zip, expectedVersion: "0.1.0",
                                                           expectedSHA256: "", checksumURL: sum) else {
            return XCTFail("체크섬이 다르면 실패해야 한다")
        }
        XCTAssertTrue(failure.message.contains("체크섬"), failure.message)
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        XCTAssertEqual(leftovers.filter { $0.hasPrefix("latexsnip-release-") }.count, 0)
    }

    func testRateLimitedFeedSaysWhatHappened() {
        // 익명 API 한도(60/h)에 걸린 경우 — 무엇이 일어났는지 문장에 남긴다
        XCTAssertTrue(ReleaseFeedError.http(403).message.contains("익명 API 한도"))
        XCTAssertTrue(ReleaseFeedError.http(429).message.contains("익명 API 한도"))
        XCTAssertEqual(ReleaseFeedError.http(500).message, "릴리스 서버 응답 500")
    }

    func testDigestDecidesWhenTheSameVersionIsRepublished() {
        let v = ReleaseVersion("0.1.0")
        let asset = ReleaseAsset(name: "LaTeXSnip-0.1.0.zip", url: "https://example.com/a.zip",
                                 digest: "sha256:AAAABBBB")
        XCTAssertEqual(asset.sha256, "aaaabbbb")
        let built = Date(timeIntervalSince1970: 1_800_000_000)
        // 캐시가 같은 파일을 계속 내려 주는 동안은 "최신"이다(재설치 반복 방지)
        XCTAssertEqual(UpdateMath.classify(current: v, latest: v, asset: asset,
                                           publishedAt: built, installedBuiltAt: built,
                                           installedDigest: "aaaabbbb"), .upToDate)
        // 자산이 바뀌면 게시 시각이 같아도 새 빌드다
        XCTAssertEqual(UpdateMath.classify(current: v, latest: v, asset: asset,
                                           publishedAt: built, installedBuiltAt: built,
                                           installedDigest: "ccccdddd"), .available)
        // 체크섬이 없는 서버면 예전처럼 시각으로 판단한다
        let noDigest = ReleaseAsset(name: "LaTeXSnip-0.1.0.zip", url: "https://example.com/a.zip")
        XCTAssertEqual(UpdateMath.classify(current: v, latest: v, asset: noDigest,
                                           publishedAt: built.addingTimeInterval(600),
                                           installedBuiltAt: built,
                                           installedDigest: "aaaabbbb"), .available)
    }

    func testFeedReadsTheAssetDigest() throws {
        let json = """
        {"tag_name":"v0.1.0","published_at":"2026-12-07T10:18:36Z",
         "assets":[{"name":"LaTeXSnip-0.1.0.zip","browser_download_url":"https://example.com/a.zip",
                    "size":10,"digest":"sha256:67194B22"}]}
        """
        let info = try ReleaseFeed.parse(Data(json.utf8)).get()
        XCTAssertEqual(info.installerAsset?.sha256, "67194b22")
        XCTAssertNotNil(info.publishedAt)
    }

    func testInstallerRejectsBytesThatDoNotMatchTheReleaseChecksum() throws {
        let root = try makeTempDirectory("digest")
        let zip = root.appendingPathComponent("LaTeXSnip-0.1.0.zip")
        try Data("zip-bytes".utf8).write(to: zip)
        let installer = ReleaseInstaller(workRoot: root)
        let result = installer.stage(assetURL: zip, expectedVersion: "0.1.0",
                                     expectedSHA256: String(repeating: "0", count: 64))
        guard case .failure(let failure) = result else {
            return XCTFail("a checksum mismatch must not be staged")
        }
        XCTAssertTrue(failure.message.contains("체크섬"), failure.message)
        // 실패하면 임시 폴더도 남기지 않는다
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        XCTAssertEqual(leftovers.filter { $0.hasPrefix("latexsnip-release-") }.count, 0)
    }

    func testRebuildIsReportedForUsers() {
        var report = UpdateReport()
        report.state = .available
        report.currentVersion = "0.1.0"
        report.currentTag = "v0.1.0"
        report.latestVersion = "0.1.0"
        report.latestTag = "v0.1.0"
        report.assetName = "LaTeXSnip-0.1.0.zip"
        report.assetURL = "https://example.com/LaTeXSnip-0.1.0.zip"
        XCTAssertTrue(report.isRebuild)
        XCTAssertTrue(report.userSummary.contains("같은 버전"), report.userSummary)
        XCTAssertTrue(report.json().contains("\"isRebuild\": \"true\""), report.json())
    }

    func testBuildStampParsesTheBundleVersion() {
        XCTAssertNotNil(Updater.parseBuildStamp("202612071908"))
        XCTAssertNil(Updater.parseBuildStamp("2026-12-07"))
        XCTAssertNil(Updater.parseBuildStamp(""))
        let parsed = Updater.parseBuildStamp("202612071908")
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: parsed!)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 12)
        XCTAssertEqual(components.day, 7)
        XCTAssertEqual(components.hour, 19)
        XCTAssertEqual(components.minute, 8)
    }

    func testReportSpeaksToUsersAndMachines() {
        var report = UpdateReport()
        report.state = .available
        report.currentVersion = "0.1.0"
        report.currentTag = "v0.1.0"
        report.latestVersion = "0.2.0"
        report.latestTag = "v0.2.0"
        report.assetName = "LaTeXSnip-0.2.0.zip"
        report.assetURL = "https://example.com/LaTeXSnip-0.2.0.zip"
        XCTAssertTrue(report.userSummary.contains("0.2.0"), report.userSummary)
        XCTAssertFalse(report.userSummary.contains("v0.2.0"), "the menu does not show raw tags: " + report.userSummary)
        XCTAssertTrue(report.canApply)
        let json = report.json()
        XCTAssertTrue(json.contains("\"state\": \"available\""), json)
        XCTAssertTrue(json.contains("\"canApply\": \"true\""), json)
        XCTAssertTrue(json.contains("\"assetURL\": \"https://example.com/LaTeXSnip-0.2.0.zip\""), json)

        var development = UpdateReport()
        development.state = .development("릴리스 빌드가 아닙니다")
        development.currentVersion = "0.1.0"
        XCTAssertFalse(development.canApply)
        XCTAssertTrue(development.userSummary.contains("개발 빌드"), development.userSummary)
    }

    // MARK: - checking a feed end to end (file-backed feed, no network)

    func testCheckReportsAvailableFromAFileFeed() throws {
        let root = try makeTempDirectory("check")
        let zip = root.appendingPathComponent("LaTeXSnip-0.1.1.zip")
        try Data("zip".utf8).write(to: zip)
        let feedURL = try writeFeed(in: root, tag: "v0.1.1", assetName: "LaTeXSnip-0.1.1.zip", assetPath: zip.path)

        let updater = Updater(feedURL: feedURL)
        let report = updater.check()
        // The test bundle carries no LaTeXSnipReleaseTag, so it is a dev build.
        XCTAssertFalse(report.isReleaseBuild)
        if case .development = report.state {
        } else {
            XCTFail("expected a development build, got " + report.summary)
        }
        XCTAssertEqual(report.latestTag, "v0.1.1", "the feed is still read for a development build")
        XCTAssertFalse(report.canApply, "a development build must never be replaced")
    }

    // MARK: - release notes for the window

    func testFeedCarriesTheReleaseNotesAndRepository() throws {
        let json = """
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/suho-han/latex-snip/releases/tag/v0.2.0",
          "body": "## 0.2.0\\n- 첫 줄\\n",
          "assets": []
        }
        """
        let info = try ReleaseFeed.parse(Data(json.utf8)).get()
        XCTAssertEqual(info.notes, "## 0.2.0\n- 첫 줄", "notes keep the release body")
        XCTAssertEqual(info.repositoryURL, "https://github.com/suho-han/latex-snip")
    }

    func testReportKeepsTheNotesAndRepositoryForTheWindow() throws {
        let root = try makeTempDirectory("notes")
        let feedURL = try writeFeed(in: root, tag: "v0.1.1", assetName: "LaTeXSnip-0.1.1.zip",
                                    assetPath: "/tmp/LaTeXSnip-0.1.1.zip", body: "릴리스 노트 첫 줄")
        let report = Updater(feedURL: feedURL).check()
        XCTAssertEqual(report.latestNotes, "릴리스 노트 첫 줄", "the window shows what the release published")
        // a local feed file cannot say which repository it came from
        XCTAssertEqual(report.repositoryURL, ReleaseFeed.defaultRepositoryURL)
        XCTAssertEqual(ReleaseFeed.defaultRepositoryURL, "https://github.com/suho-han/latex-snip")
    }

    func testLongReleaseNotesAreCutButEmptyOnesStayEmpty() {
        XCTAssertEqual(Updater.clipNotes("  \n "), "")
        let clipped = Updater.clipNotes(String(repeating: "줄\n", count: 3000))
        XCTAssertGreaterThan(clipped.count, Updater.notesLimit)
        XCTAssertLessThan(clipped.count, Updater.notesLimit + 120, "only the tail is added")
        XCTAssertTrue(clipped.contains("전문을 볼 수 있습니다"), String(clipped.suffix(40)))
    }

    func testAtomEntryContentBecomesPlainNotes() throws {
        let atom = """
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry>
            <title>LaTeXSnip 0.2.0</title>
            <link rel="alternate" type="text/html" href="https://github.com/suho-han/latex-snip/releases/tag/v0.2.0"/>
            <updated>2026-12-13T00:00:00Z</updated>
            <content type="html">&lt;p&gt;첫 줄 &amp;amp; 둘째 줄&lt;/p&gt;</content>
          </entry>
        </feed>
        """
        let info = try ReleaseFeed.parseAtom(Data(atom.utf8),
                                            repositoryURL: "https://github.com/suho-han/latex-snip").get()
        XCTAssertEqual(info.notes, "첫 줄 & 둘째 줄", info.notes)
        XCTAssertEqual(info.repositoryURL, "https://github.com/suho-han/latex-snip")
    }

    func testClassifyAgainstTheFeedAssetUsesTheReleaseZip() throws {
        let root = try makeTempDirectory("asset")
        let feedURL = try writeFeed(in: root, tag: "v0.3.0", assetName: "LaTeXSnip-0.3.0.zip", assetPath: "/tmp/x.zip")
        let info = try ReleaseFeed(url: feedURL).fetch().get()
        let state = UpdateMath.classify(current: ReleaseVersion("0.2.0"), latest: info.version, asset: info.installerAsset)
        XCTAssertEqual(state, .available)
        XCTAssertEqual(info.installerAsset?.name, "LaTeXSnip-0.3.0.zip")
    }

    // MARK: - installer verification

    func testInstallerRejectsAnAppWhoseVersionDiffers() throws {
        let app = try makeFakeApp(version: "0.1.0", bundleID: "dev.suhohan.LaTeXSnip")
        let failure = ReleaseInstaller().verify(app: app, expectedVersion: "0.2.0")
        XCTAssertEqual(failure?.message.contains("버전이 다릅니다"), true, failure?.message ?? "no failure")
    }

    func testInstallerRejectsAnotherBundle() throws {
        let app = try makeFakeApp(version: "0.2.0", bundleID: "com.example.Other")
        let failure = ReleaseInstaller().verify(app: app, expectedVersion: "0.2.0")
        XCTAssertEqual(failure?.message.contains("다른 앱입니다"), true, failure?.message ?? "no failure")
    }

    func testInstallerRejectsAnUnsignedBundle() throws {
        let app = try makeFakeApp(version: "0.2.0", bundleID: "dev.suhohan.LaTeXSnip")
        let failure = ReleaseInstaller().verify(app: app, expectedVersion: "0.2.0")
        // unsigned or signed by an unexpected identity: both must be refused
        XCTAssertNotNil(failure, "an unsigned bundle must not be installed")
        XCTAssertTrue(failure?.message.contains("서명") == true, failure?.message ?? "no failure")
    }

    // MARK: - helpers

    private func makeTempDirectory(_ name: String) throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("latexsnip-release-" + name + "-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func writeFeed(in root: URL, tag: String, assetName: String, assetPath: String,
                          body: String = "") throws -> String {
        var json: [String: Any] = [
            "tag_name": tag,
            "name": "LaTeXSnip " + tag,
            "html_url": "https://example.com/release",
            "assets": [["name": assetName, "browser_download_url": assetPath, "size": 3]],
        ]
        if !body.isEmpty { json["body"] = body }
        let data = try JSONSerialization.data(withJSONObject: json)
        let url = root.appendingPathComponent("release.json")
        try data.write(to: url)
        return url.path
    }

    private func makeFakeApp(version: String, bundleID: String) throws -> URL {
        let root = try makeTempDirectory("app")
        let app = root.appendingPathComponent("LaTeXSnip.app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": "LaTeXSnip",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }
}
