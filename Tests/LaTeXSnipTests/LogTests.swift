import XCTest
@testable import LaTeXSnip

final class LogTests: XCTestCase {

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
