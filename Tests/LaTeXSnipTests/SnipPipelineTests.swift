import XCTest
import CoreGraphics
@testable import LaTeXSnip

/// Exercises the real snip pipeline with a scripted recogniser, so the branch
/// logic (blank crop, cross-check, fix toggles) is covered without a model.
final class SnipPipelineTests: XCTestCase {

    private final class FakeRecognizer: LatexRecognizing {
        let displayName = "fake"
        var responses: [String]
        private(set) var calls = 0

        init(responses: [String]) { self.responses = responses }

        func recognize(png: Data) async throws -> String {
            calls += 1
            guard responses.count > 1 else { return responses[0] }
            return responses.removeFirst()
        }
    }

    override func tearDown() {
        SettingsStore.Overrides.radicalFix = nil
        SettingsStore.Overrides.fracFix = nil
        SettingsStore.Overrides.nestFix = nil
        SettingsStore.Overrides.tailFix = nil
        SettingsStore.Overrides.verifyRead = nil
        SettingsStore.Overrides.scale = nil
        super.tearDown()
    }

    /// White background with a strip of ink: ImageInk refuses a blank crop,
    /// so every non-blank test image needs at least a little ink.
    private func inkImage(width: Int = 700, height: Int = 150) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 40, y: 40, width: 120, height: 20))
        return context.makeImage()!
    }

    private func blankImage(width: Int = 700, height: Int = 150) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    func testBlankCropNeverReachesTheRecogniser() async {
        let fake = FakeRecognizer(responses: ["\\int_{0}^{\\infty} e^{-x^{2}} dx"])
        do {
            _ = try await SnipPipeline.transcribe(png: Data(), image: blankImage(), recognizer: fake)
            XCTFail("a blank crop must be refused before any model call")
        } catch let error as RecognizerError {
            XCTAssertTrue(error.localizedDescription.contains("비어"), error.localizedDescription)
        } catch {
            XCTFail("unexpected error type: \(error)")
        }
        XCTAssertEqual(fake.calls, 0, "no model call may be paid for an empty crop")
    }

    func testAgreeingSecondReadIsKeptAsTheAlternative() async throws {
        let fake = FakeRecognizer(responses: ["\\alpha + \\beta"])
        let transcription = try await SnipPipeline.transcribe(png: Data(),
                                                              image: inkImage(),
                                                              recognizer: fake)
        XCTAssertEqual(transcription.latex, "\\alpha + \\beta")
        XCTAssertEqual(transcription.alternative, "\\alpha + \\beta",
                       "the agreeing second read is kept: it often preserves what the first dropped")
        XCTAssertNil(transcription.note, "an agreement is not a warning")
        XCTAssertEqual(fake.calls, 2, "one whole-line read plus the inverted cross-check")
    }

    func testDisagreeingReadsProduceTheWarningNote() async throws {
        let fake = FakeRecognizer(responses: ["\\alpha + \\beta", "\\alpha + \\gamma"])
        let transcription = try await SnipPipeline.transcribe(png: Data(),
                                                              image: inkImage(),
                                                              recognizer: fake)
        XCTAssertEqual(transcription.latex, "\\alpha + \\beta", "the first read is still copied")
        XCTAssertEqual(transcription.alternative, "\\alpha + \\gamma")
        XCTAssertEqual(transcription.note, "두 번 읽었을 때 결과가 다릅니다 — 확인 후 사용하세요")
    }

    func testRadicalFixOffLeavesSqrtUntouched() async throws {
        SettingsStore.Overrides.radicalFix = false
        let fake = FakeRecognizer(responses: ["\\sqrt{1-\\beta_t} x_{t-1}"])
        let transcription = try await SnipPipeline.transcribe(png: Data(),
                                                              image: inkImage(),
                                                              recognizer: fake)
        XCTAssertEqual(transcription.latex, "\\sqrt{1-\\beta_t} x_{t-1}")
        XCTAssertNil(transcription.note)
        XCTAssertEqual(fake.calls, 2, "no radicand re-read may be paid when the fix is off")
    }

    func testCropOfADegenerateSelectionThrows() {
        // A zero-area selection never becomes a crop. (0.2 pt is legal: the
        // pixel rounding gives it a 1-px-wide crop on purpose.)
        XCTAssertThrowsError(try SnipPipeline.croppedImage(from: inkImage(width: 400, height: 100),
                                                           selectionInPoints: CGRect(x: 10, y: 10, width: 0, height: 0),
                                                           viewSize: CGSize(width: 400, height: 100),
                                                           margin: 0)) { error in
            XCTAssertEqual((error as? LocalizedError)?.errorDescription, "선택 영역이 너무 작습니다", "\(error)")
        }
    }
}
