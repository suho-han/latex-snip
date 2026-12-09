import XCTest
@testable import LaTeXSnip

final class LogTests: XCTestCase {

    /// `swift test` used to append every pipeline line to the app log the user
    /// reads, and to funnel `.shared` settings into their real preferences.
    func testTestsStayOutOfTheAppLogAndPreferences() throws {
        XCTAssertTrue(SettingsStore.isRunningTests)
        XCTAssertEqual(SettingsStore.shared.suite, SettingsStore.testSuiteName)

        let marker = "test-marker-" + UUID().uuidString
        Log.shared.write(marker)
        let contents = (try? String(contentsOf: Log.shared.fileURL, encoding: .utf8)) ?? ""
        XCTAssertFalse(contents.contains(marker), "테스트는 실제 앱 로그에 쓰지 않는다")
        // 다른 디렉터리를 준 로거는 테스트 픽스처라 그대로 쓴다
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("latexsnip-log-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fixture = Log(directory: directory)
        fixture.write(marker)
        let written = try XCTUnwrap(String(data: try Data(contentsOf: fixture.fileURL), encoding: .utf8))
        XCTAssertTrue(written.contains(marker))
    }

    func testLogRotatesInsteadOfGrowingForever() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("latexsnip-log-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }

        let log = Log(directory: directory)
        let line = String(repeating: "x", count: 1_000)
        for _ in 0..<1_100 { log.write(line) }   // ~1.1 MB, past the 1 MB limit

        let rotated = directory.appendingPathComponent("LaTeXSnip.1.log")
        XCTAssertTrue(FileManager.default.fileExists(atPath: rotated.path), "old log should be kept as .1")
        let size = (try FileManager.default.attributesOfItem(atPath: log.fileURL.path)[.size] as? NSNumber)?.intValue ?? 0
        XCTAssertLessThan(size, 1_048_576 + 2_000, "current log restarts after rotation")
    }

    func testPreviewKeepsTheLogFromArchivingSnips() {
        XCTAssertEqual(Log.preview("\\frac{1}{2}"), "\\frac{1}{2}")
        let long = String(repeating: "a", count: 200)
        XCTAssertEqual(Log.preview(long), String(repeating: "a", count: 60) + "…(200 chars)")
    }
}
