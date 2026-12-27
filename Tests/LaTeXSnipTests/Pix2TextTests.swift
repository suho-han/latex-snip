import CoreGraphics
import CryptoKit
import XCTest
@testable import LaTeXSnip

final class Pix2TextModelStoreTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("latexsnip-store-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String] = []
        func add(_ name: String) { lock.lock(); names.append(name); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return names }
    }

    /// A store of two tiny files whose "server" hands out `served`.
    private func store(served: [String: String], expected: [String: String], supported: Bool = true,
                       fetched: Counter = Counter()) -> Pix2TextModelStore {
        let root = self.root!
        let assets = expected.keys.sorted().map { name in
            Pix2TextModelStore.Asset(name: name, url: URL(string: "https://example.com/\(name)")!,
                                     size: Int64(expected[name]!.utf8.count),
                                     sha256: SHA256.hash(data: Data(expected[name]!.utf8))
                                         .map { String(format: "%02x", $0) }.joined())
        }
        return Pix2TextModelStore(
            directory: root.appendingPathComponent("model"),
            supported: supported,
            assets: assets,
            files: [.init(name: "a.onnx", size: 5), .init(name: Pix2TextModelStore.runtimeName, size: 7)],
            fetch: { url, onBytes in
                let name = url.lastPathComponent
                fetched.add(name)
                guard let body = served[name] else { throw URLError(.notConnectedToInternet) }
                let file = root.appendingPathComponent(UUID().uuidString)
                try Data(body.utf8).write(to: file)
                onBytes(Int64(body.utf8.count))
                return file
            },
            unpack: { archive, destination in
                try FileManager.default.copyItem(at: archive, to: destination)
            })
    }

    private let good = ["a.onnx": "model", Pix2TextModelStore.runtimeArchive: "library"]

    func testDownloadInstallsEveryFile() async {
        let store = store(served: good, expected: good)
        XCTAssertEqual(store.state, .missing)
        store.startDownload()
        await store.waitForDownload()
        XCTAssertEqual(store.state, .installed)
        let left = try? FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertEqual(left, ["model"], "no partial folder or stray file remains")
    }

    /// One of the files is code this process loads: a changed file must not be installed.
    func testAFileThatDoesNotMatchItsDigestIsRefused() async {
        var served = good
        served[Pix2TextModelStore.runtimeArchive] = "LIBRARY"
        let store = store(served: served, expected: good)
        store.startDownload()
        await store.waitForDownload()
        guard case .failed(let reason) = store.state else { return XCTFail("\(store.state)") }
        XCTAssertTrue(reason.contains(Pix2TextModelStore.runtimeArchive), reason)
        XCTAssertFalse(store.isInstalled)
    }

    func testARetryKeepsWhatAlreadyArrived() async {
        let first = store(served: ["a.onnx": "model"], expected: good)
        first.startDownload()
        await first.waitForDownload()
        guard case .failed = first.state else { return XCTFail("\(first.state)") }

        let fetched = Counter()
        let second = store(served: good, expected: good, fetched: fetched)
        second.startDownload()
        await second.waitForDownload()
        XCTAssertEqual(second.state, .installed)
        XCTAssertEqual(fetched.all, [Pix2TextModelStore.runtimeArchive], "only the missing file is fetched again")
    }

    func testNothingIsFetchedOnAnUnsupportedMac() async {
        let fetched = Counter()
        let store = store(served: good, expected: good, supported: false, fetched: fetched)
        store.startDownload()
        await store.waitForDownload()
        XCTAssertEqual(store.state, .unsupported)
        XCTAssertEqual(fetched.all, [])
    }

    func testAddressesArePinnedAndEncrypted() {
        for asset in Pix2TextModelStore.assets {
            XCTAssertEqual(asset.url.scheme, "https")
            XCTAssertEqual(asset.sha256.count, 64)
            XCTAssertFalse(asset.url.path.contains("/main/"), "a branch can change under the digest: \(asset.url)")
        }
    }
}

final class Pix2TextReadingTests: XCTestCase {

    // MARK: - Body text at the edges

    /// Rows of `width` pixels; each entry is how many separate strokes the row holds.
    private func picture(_ rows: [Int], width: Int = 100) -> [UInt8] {
        rows.flatMap { strokes in (0..<width).map { UInt8($0 % 2 == 0 && $0 / 2 < strokes ? 0 : 255) } }
    }

    func testCutTextIsRemovedAtBothEdges() {
        let rows = [30, 25, 0, 3, 4, 3, 0, 28]
        XCTAssertEqual(Set(EdgeText.rows(pixels: picture(rows), width: 100, height: rows.count)), [0, 1, 7])
    }

    func testATightlySelectedFormulaKeepsItsNumerator() {
        let rows = [3, 5, 0, 1, 0, 4, 2]
        XCTAssertEqual(EdgeText.rows(pixels: picture(rows), width: 100, height: rows.count), [])
    }

    func testTextInsideThePictureStays() {
        let rows = [0, 30, 0, 3, 0]
        XCTAssertEqual(EdgeText.rows(pixels: picture(rows), width: 100, height: rows.count), [])
    }

    func testAPictureIsNeverBlankedCompletely() {
        XCTAssertEqual(EdgeText.rows(pixels: picture([30, 30]), width: 100, height: 2), [])
        XCTAssertEqual(EdgeText.rows(pixels: picture([30, 0, 30]), width: 100, height: 3), [])
    }

    // MARK: - Output

    func testTokensDecodeThroughTheByteAlphabet() {
        let tokenizer = Pix2TextTokenizer(vocabulary: ["<s>": 1, "</s>": 2, "\\frac": 10, "\u{0120}{": 11, "\u{0120}a": 12])
        XCTAssertEqual(tokenizer.decode([1, 10, 11, 12, 2]), "\\frac { a")
    }

    func testKnownOperatorsGetTheirOwnCommand() {
        XCTAssertEqual(LatexSanitizer.sanitize(Pix2TextOutput.namedOperators("\\operatorname { l o g } p")), "\\log p")
        XCTAssertEqual(Pix2TextOutput.namedOperators("\\operatorname { s i m } x"), "\\operatorname { s i m } x")
    }

    func testAnAlignedBlockOfOneRowIsUnwrapped() {
        XCTAssertEqual(Pix2TextOutput.withoutSingleRow("\\begin{aligned} { D } & { { } = x } \\\\ \\end{aligned}"), "D = x")
        let two = "\\begin{aligned} { a } \\\\ { b } \\\\ \\end{aligned}"
        XCTAssertEqual(Pix2TextOutput.withoutSingleRow(two), two)
    }

    /// `\mathbf y` used to come out as the unknown command `\mathbfy`.
    func testAnUnbracedStyleCommandKeepsItsSpace() {
        XCTAssertEqual(LatexSanitizer.sanitize("{ \\mathrm A } + \\mathbf y _ { i }"), "{\\mathrm A} + \\mathbf y_{i}")
    }

    // MARK: - Pipeline

    private final class Once: LatexRecognizing, @unchecked Sendable {
        var seen: [Data] = []
        let displayName = "once"
        let readsOnce = true
        func recognize(png: Data) async throws -> String { seen.append(png); return "\\sqrt{x} + \\frac{a}{b}" }
    }

    func testAnEngineThatReadsOnceIsCalledOnceWithTheCropItself() async throws {
        let image = try XCTUnwrap(Warmup.sampleImage())
        let png = try ImageTools.png(image)
        let recognizer = Once()
        let result = try await SnipPipeline.transcribe(png: png, image: image, recognizer: recognizer)
        XCTAssertEqual(result.latex, "\\sqrt{x} + \\frac{a}{b}")
        XCTAssertEqual(recognizer.seen, [png])
    }

    /// A launch must not send a picture anywhere.
    func testExternalEnginesAreNotWarmedUp() {
        for backend in RecognizerBackend.allCases where backend.usesExternalService {
            XCTAssertFalse(Warmup.canWarm(backend))
        }
    }

    func testWithoutItsFilesTheEngineSaysWhereToGetThem() async throws {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("latexsnip-none-" + UUID().uuidString)
        let recognizer = Pix2TextRecognizer(store: Pix2TextModelStore(directory: empty, supported: true))
        do {
            _ = try await recognizer.recognize(png: Data())
            XCTFail("no model, no reading")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("설정"), error.localizedDescription)
        }
    }

    /// Runs the real model when `LATEXSNIP_MODEL_DIR` points at its files.
    func testTheRealModelReadsARenderedFormula() async throws {
        guard ProcessInfo.processInfo.environment["LATEXSNIP_MODEL_DIR"] != nil else {
            throw XCTSkip("LATEXSNIP_MODEL_DIR is not set")
        }
        let image = try XCTUnwrap(MiniLatexRenderer.render("\\frac{a}{b} + x^{2}", baseSize: 32, maxWidth: 1200, scale: 2).image)
        let latex = try await Pix2TextRecognizer(store: Pix2TextModelStore()).recognize(png: try ImageTools.png(image))
        XCTAssertEqual(latex, "\\frac{a}{b} + x^{2}")
    }
}
