import XCTest
@testable import LaTeXSnip

/// Custom API: which addresses are accepted, and what goes over the wire. The
/// requests are answered by a stub protocol, so nothing reaches a network.
final class CustomAPITests: XCTestCase {

    override func setUp() {
        super.setUp()
        StubServer.requests = []
        StubServer.answers = []
    }

    func testAddressIsAcceptedWithOrWithoutThePath() throws {
        let expected = "https://api.openai.com/v1/chat/completions"
        for address in ["https://api.openai.com/v1", "  https://api.openai.com/v1//\n",
                        "https://api.openai.com/v1/chat/completions", "https://api.openai.com/v1/chat/completions/"] {
            XCTAssertEqual(try OpenAIVisionRecognizer.endpoint(for: address).absoluteString, expected, address)
        }
    }

    func testPlainHTTPIsOnlyForLocalHosts() throws {
        for address in ["http://localhost:11434/v1", "http://127.0.0.1:8080/v1", "http://[::1]:8000/v1",
                        "http://studio.local:1234/v1", "https://example.com/v1"] {
            XCTAssertNoThrow(try OpenAIVisionRecognizer.endpoint(for: address), address)
        }
        for address in ["http://api.openai.com/v1", "http://192.168.0.5/v1", "http://localhost.example.com/v1"] {
            XCTAssertThrowsError(try OpenAIVisionRecognizer.endpoint(for: address), address) {
                XCTAssertTrue($0.localizedDescription.contains("https"), $0.localizedDescription)
            }
        }
    }

    func testAddressNeedsASchemeAndAHost() {
        for address in ["", "   ", "api.openai.com/v1", "localhost:11434", "ftp://example.com", "https:///v1"] {
            XCTAssertThrowsError(try OpenAIVisionRecognizer.endpoint(for: address), address) {
                XCTAssertTrue($0.localizedDescription.contains("주소"), $0.localizedDescription)
            }
        }
    }

    func testALocalServerNeedsNoKeyAndGetsNoAuthorizationHeader() async throws {
        StubServer.answers = [(200, Self.answer)]
        let latex = try await recognizer("http://localhost:11434/v1", key: "").recognize(png: Data([1]))
        XCTAssertEqual(latex, "x^{2}")
        XCTAssertEqual(StubServer.requests.count, 1)
        XCTAssertNil(StubServer.requests[0].authorization)
    }

    func testOpenAINeedsAKeyAndEveryServerNeedsAModel() async {
        await assertNotConfigured(recognizer("https://api.openai.com/v1", key: ""), mentions: "키")
        await assertNotConfigured(recognizer("http://localhost/v1", key: "", model: " "), mentions: "모델")
        XCTAssertTrue(StubServer.requests.isEmpty)
    }

    func testARefusedTemperatureIsRetriedOnceWithoutIt() async throws {
        StubServer.answers = [(400, #"{"error":"Unsupported value: 'temperature'"}"#), (200, Self.answer)]
        let latex = try await recognizer("https://example.com/v1", key: "secret").recognize(png: Data([1]))
        XCTAssertEqual(latex, "x^{2}")
        XCTAssertEqual(StubServer.requests.map(\.hasTemperature), [true, false])
        XCTAssertEqual(StubServer.requests.map(\.authorization), ["Bearer secret", "Bearer secret"])
    }

    func testOtherErrorsAreNotRetriedAndHideTheKey() async {
        StubServer.answers = [(400, #"{"error":"bad key secret"}"#)]
        do {
            _ = try await recognizer("https://example.com/v1", key: "secret").recognize(png: Data([1]))
            XCTFail("a 400 is an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Custom API"))
            XCTAssertFalse(error.localizedDescription.contains("secret"))
        }
        XCTAssertEqual(StubServer.requests.count, 1)
    }

    func testTheNameInTheLogCarriesNoKeyOrAddress() {
        XCTAssertEqual(recognizer("https://example.com/v1", key: "secret").displayName, "custom-api:vision")
    }

    // MARK: - helpers

    private static let answer = #"{"choices":[{"message":{"content":"x^{2}"}}]}"#

    private func recognizer(_ address: String, key: String, model: String = "vision") -> OpenAIVisionRecognizer {
        var recognizer = OpenAIVisionRecognizer(baseURL: address, apiKey: key, model: model, prompt: "p")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        recognizer.session = URLSession(configuration: configuration)
        return recognizer
    }

    private func assertNotConfigured(_ recognizer: OpenAIVisionRecognizer, mentions word: String) async {
        do {
            _ = try await recognizer.recognize(png: Data([1]))
            XCTFail("expected notConfigured")
        } catch RecognizerError.notConfigured(let message) {
            XCTAssertTrue(message.contains(word), message)
        } catch {
            XCTFail("\(error)")
        }
    }
}

private final class StubServer: URLProtocol {
    struct Seen {
        let authorization: String?
        let hasTemperature: Bool
    }

    static var requests: [Seen] = []
    static var answers: [(Int, String)] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        // URLSession hands the body over as a stream
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                body.append(buffer, count: count)
            }
            stream.close()
        }
        let payload = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        Self.requests.append(Seen(authorization: request.value(forHTTPHeaderField: "Authorization"),
                                  hasTemperature: payload?["temperature"] != nil))
        let (status, text) = Self.answers.isEmpty ? (500, "") : Self.answers.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
