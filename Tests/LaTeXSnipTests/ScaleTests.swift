import XCTest
@testable import LaTeXSnip

final class ScaleTests: XCTestCase {

    func testEnlargedCropIsTwiceAsBig() throws {
        let url = URL(fileURLWithPath: "Examples/equations/diffusion-step.png")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path))
        let image = try ImageTools.loadImage(url)
        let doubled = try XCTUnwrap(ImageTools.upscaled(image, factor: 2))
        XCTAssertEqual(doubled.width, image.width * 2)
        XCTAssertEqual(doubled.height, image.height * 2)
        XCTAssertTrue(ImageInk.hasContent(doubled))
        // scale 1 must not copy the bitmap
        XCTAssertEqual(ImageTools.upscaled(image, factor: 1)?.width, image.width)
    }

    func testRecognizeScaleDefaultsToTwoAndCanBeOverridden() {
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        XCTAssertEqual(store.recognizeScale, 2, "measured best on 10pt/200dpi crops")
        SettingsStore.Overrides.scale = 1
        defer { SettingsStore.Overrides.scale = nil }
        XCTAssertEqual(store.recognizeScale, 1)
    }

    func testPreparedImageIsEncodableInBothOrientations() throws {
        let url = URL(fileURLWithPath: "Examples/equations/nonlocal-gaussian.png")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path))
        let image = try ImageTools.loadImage(url)
        XCTAssertNotNil(SnipPipeline.prepared(image, scale: 2, inverted: false))
        XCTAssertNotNil(SnipPipeline.prepared(image, scale: 2, inverted: true))
    }
}
