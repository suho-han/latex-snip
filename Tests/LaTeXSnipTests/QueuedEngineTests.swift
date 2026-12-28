import XCTest
import CoreGraphics
@testable import LaTeXSnip

/// A capture keeps the engine it was queued under while it waits. A real queue
/// and the app's conversion run against a stub protocol, so nothing reaches a
/// network. Codex is never converted with: that would launch the real CLI.
@MainActor
final class QueuedEngineTests: XCTestCase {

    private static let suite = "LaTeXSnip.queued-engine.tests"
    private var settings: SettingsStore!
    private var queue: SnipQueue!

    override func setUp() async throws {
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
        settings = SettingsStore(suite: Self.suite)
        settings.openAIBaseURL = "https://first.example.com/v1"
        settings.openAIKey = "k"
        settings.openAIModel = "m1"
        ExternalStub.reset()
        // the recogniser uses URLSession.shared, which honours registered classes
        XCTAssertTrue(URLProtocol.registerClass(ExternalStub.self))
        let settings = self.settings!
        queue = SnipQueue(convert: { try await SnipController.convert(png: $0, engine: $1, settings: settings) },
                          copy: { _ in true })
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(ExternalStub.self)
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
    }

    func testAnOnDeviceCaptureIsNeverSentOut() async throws {
        settings.backend = .pix2text
        try capture()
        try capture()
        settings.backend = .openai
        try await waitUntilRead()
        XCTAssertEqual(ExternalStub.requests, [])
    }

    func testAWaitingExternalCaptureFollowsASwitchToOnDevice() async throws {
        settings.backend = .openai
        var sentByFirst: Int?
        // runs before the next item starts
        queue.onFinish = { [settings] _ in
            guard sentByFirst == nil else { return }
            sentByFirst = ExternalStub.requests.count
            settings!.backend = .pix2text
        }
        try capture()
        try capture()
        try await waitUntilRead()
        XCTAssertEqual(queue.items.first?.latex, "x")
        XCTAssertGreaterThan(sentByFirst ?? 0, 0)
        XCTAssertEqual(ExternalStub.requests.count, sentByFirst)
    }

    func testAnExternalCaptureKeepsItsAddressAndModel() async throws {
        settings.backend = .openai
        try capture()
        try capture()
        settings.openAIBaseURL = "https://second.example.com/v1"
        settings.openAIModel = "m2"
        try await waitUntilRead()
        XCTAssertFalse(ExternalStub.requests.isEmpty)
        XCTAssertEqual(Set(ExternalStub.requests), ["first.example.com m1"])
    }

    func testOnlyASwitchFromExternalToOnDeviceIsFollowed() {
        for queued in RecognizerBackend.allCases {
            for current in RecognizerBackend.allCases {
                settings.backend = queued
                let engine = QueuedEngine(settings: settings)
                settings.backend = current
                let follows = queued.usesExternalService && !current.usesExternalService
                XCTAssertEqual(engine.whenRead(settings: settings).backend, follows ? current : queued,
                               "\(queued) -> \(current)")
            }
        }
    }

    // MARK: - helpers

    private func capture() throws {
        queue.enqueue(png: try Self.inkedPNG(), engine: QueuedEngine(settings: settings),
                      rect: .zero, screen: .zero)
    }

    private func waitUntilRead() async throws {
        // long enough for a first load of the Pix2Text model, where installed
        for _ in 0..<6000 {
            if !queue.hasUnfinished { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("timed out")
    }

    /// A blank crop is refused before any engine is called.
    private static func inkedPNG() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 60, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 60))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 40, y: 20, width: 40, height: 20))
        return try ImageTools.png(try XCTUnwrap(context.makeImage()))
    }
}

/// Answers every request and records where it was going as "host model".
private final class ExternalStub: URLProtocol {
    private static let lock = NSLock()
    private static var recorded: [String] = []

    static var requests: [String] { lock.withLock { recorded } }
    static func reset() { lock.withLock { recorded = [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let json = (try? JSONSerialization.jsonObject(with: Self.body(of: request))) as? [String: Any]
        let entry = "\(request.url?.host ?? "?") \(json?["model"] as? String ?? "?")"
        Self.lock.withLock { Self.recorded.append(entry) }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"choices":[{"message":{"content":"x"}}]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// The loading system hands the body over as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(buffer, count: count)
        }
    }
}
