import Foundation
import CoreGraphics
import ImageIO
#if canImport(FoundationModels)
import FoundationModels
#endif

public enum RecognizerError: LocalizedError {
    case notConfigured(String)
    case failed(String)
    case empty(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let m): return m
        case .failed(let m): return m
        case .empty(let m): return m
        }
    }
}

public protocol LatexRecognizing {
    var displayName: String { get }
    /// One read of the crop as captured is the whole job. The re-reads and
    /// repairs of `SnipPipeline` were measured on the Apple model.
    var readsOnce: Bool { get }
    func recognize(png: Data) async throws -> String
}

public extension LatexRecognizing {
    var readsOnce: Bool { false }
}

public enum RecognizerFactory {
    public static func make(settings: SettingsStore = .shared) -> LatexRecognizing {
        switch settings.backend {
        case .applemodel:
            return AppleOnDeviceRecognizer(prompt: settings.prompt)
        case .pix2text:
            return Pix2TextRecognizer()
        case .codex:
            return CodexCLIRecognizer(codexPath: settings.codexPath, prompt: settings.prompt)
        case .openai:
            return OpenAIVisionRecognizer(
                baseURL: settings.openAIBaseURL,
                apiKey: settings.openAIKey,
                model: settings.openAIModel,
                prompt: settings.prompt
            )
        }
    }
}

/// The engine a capture was queued under. The recognisers hold their own address,
/// key, model and prompt, so making one here fixes where the picture may go.
struct QueuedEngine {
    let backend: RecognizerBackend
    let recognizer: LatexRecognizing

    init(settings: SettingsStore = .shared) {
        backend = settings.backend
        recognizer = RecognizerFactory.make(settings: settings)
    }

    /// The engine to use when the capture's turn comes. Only a switch to on-device
    /// is followed: it withdraws the consent to send a waiting picture out. No
    /// other change may move the picture somewhere it was not queued for.
    func whenRead(settings: SettingsStore = .shared) -> QueuedEngine {
        backend.usesExternalService && !settings.backend.usesExternalService
            ? QueuedEngine(settings: settings) : self
    }
}

// MARK: - Codex CLI (uses an existing ChatGPT/Codex login, no API key)

public struct CodexCLIRecognizer: LatexRecognizing {
    public let codexPath: String
    public let prompt: String
    public var timeout: TimeInterval = 90

    public var displayName: String { "codex-cli" }

    public init(codexPath: String, prompt: String, timeout: TimeInterval = 90) {
        self.codexPath = codexPath
        self.prompt = prompt
        self.timeout = timeout
    }

    public func recognize(png: Data) async throws -> String {
        guard FileManager.default.isExecutableFile(atPath: codexPath) else {
            throw RecognizerError.notConfigured("codex 실행 파일을 찾을 수 없습니다: \(codexPath). 설정에서 경로를 확인하세요.")
        }

        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("latexsnip-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let imageURL = work.appendingPathComponent("formula.png")
        let outputURL = work.appendingPathComponent("answer.txt")
        let logURL = work.appendingPathComponent("codex.log")
        try png.write(to: imageURL)
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let logHandle = try FileHandle(forWritingTo: logURL)
        defer { try? logHandle.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: codexPath)
        process.arguments = [
            "exec", "--skip-git-repo-check", "--ephemeral",
            "-C", work.path, "-s", "read-only",
            "-o", outputURL.path,
            "-i", imageURL.path,
            "-",
        ]
        process.environment = CodexLogin.environment()
        process.currentDirectoryURL = work
        process.standardOutput = logHandle
        process.standardError = logHandle

        let stdinPipe = Pipe()
        process.standardInput = stdinPipe
        try process.run()
        if let data = prompt.data(using: .utf8) {
            try? stdinPipe.fileHandleForWriting.write(contentsOf: data)
        }
        try? stdinPipe.fileHandleForWriting.close()

        try await waitForExit(process, timeout: timeout, logURL: logURL, work: work)

        guard FileManager.default.fileExists(atPath: outputURL.path) else {
            let tail = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            throw RecognizerError.failed("codex가 답을 남기지 않았습니다. 로그: " + tail.suffix(600))
        }
        let raw = (try? String(contentsOf: outputURL, encoding: .utf8)) ?? ""
        let latex = LatexSanitizer.sanitize(raw)
        guard !latex.isEmpty else {
            throw RecognizerError.empty("모델이 빈 응답을 냈습니다.")
        }
        return latex
    }

    private func waitForExit(_ process: Process, timeout: TimeInterval, logURL: URL, work: URL) async throws {
        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in semaphore.signal() }

        let deadline = Date().addingTimeInterval(timeout)
        var timedOut = false
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                while process.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.2)
                }
                if process.isRunning {
                    timedOut = true
                    process.terminate()
                    _ = semaphore.wait(timeout: .now() + 3)
                } else {
                    semaphore.wait()
                }
                continuation.resume()
            }
        }

        if timedOut {
            throw RecognizerError.failed("codex 응답 시간 초과 (\(Int(timeout))초)")
        }
        if process.terminationStatus != 0 {
            if CodexLogin(path: codexPath).state() == .loggedOut {
                throw RecognizerError.notConfigured("Codex 로그인이 필요합니다. 설정 ▸ 인식 엔진에서 「로그인」을 누르세요.")
            }
            let tail = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            throw RecognizerError.failed("codex 종료 코드 \(process.terminationStatus): " + tail.suffix(600))
        }
    }
}

// MARK: - OpenAI-compatible chat completions (vision)

/// "Custom API" in the app: OpenAI itself or any server that speaks the same
/// chat-completions protocol, including one running on this Mac.
public struct OpenAIVisionRecognizer: LatexRecognizing {
    public let baseURL: String
    public let apiKey: String
    public let model: String
    public let prompt: String
    /// A test swaps in a session with a stub protocol.
    var session: URLSession = .shared

    /// Goes to the log, so neither the key nor the address belongs in it.
    public var displayName: String { "custom-api:\(model)" }

    public init(baseURL: String, apiKey: String, model: String, prompt: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.prompt = prompt
    }

    /// The chat-completions URL for an address typed with or without that path.
    static func endpoint(for address: String) throws -> URL {
        var trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw RecognizerError.notConfigured("Custom API 주소가 비어 있습니다. 설정에서 입력하세요.")
        }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard var parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), !host.isEmpty else {
            throw RecognizerError.notConfigured("Custom API 주소가 올바르지 않습니다. https://api.openai.com/v1 처럼 http(s) 와 서버 이름까지 입력하세요.")
        }
        // Plain http would put the key and the picture on the wire in clear text.
        guard scheme == "https" || isLocal(host: host) else {
            throw RecognizerError.notConfigured("http 주소는 이 Mac 이나 로컬 네트워크(localhost, 127.0.0.1, ::1, *.local)에만 쓸 수 있습니다. 그 밖의 서버는 https 로 입력하세요.")
        }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix("/chat/completions") { path += "/chat/completions" }
        parts.percentEncodedPath = path
        guard let url = parts.url else {
            throw RecognizerError.notConfigured("Custom API 주소가 올바르지 않습니다. 설정에서 확인하세요.")
        }
        return url
    }

    private static func isLocal(host: String) -> Bool {
        let name = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return ["localhost", "127.0.0.1", "::1"].contains(name) || name.hasSuffix(".local")
    }

    public func recognize(png: Data) async throws -> String {
        let url = try Self.endpoint(for: baseURL)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        // Local servers need no key; OpenAI itself always does.
        guard !key.isEmpty || url.host?.lowercased() != "api.openai.com" else {
            throw RecognizerError.notConfigured("Custom API 키가 비어 있습니다. api.openai.com 을 쓰려면 설정에서 입력하세요.")
        }
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RecognizerError.notConfigured("Custom API 모델 이름이 비어 있습니다. 설정에서 입력하세요.")
        }

        var payload: [String: Any] = [
            "model": model.trimmingCharacters(in: .whitespacesAndNewlines),
            "temperature": 0,
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "text", "text": prompt],
                    ["type": "image_url", "image_url": ["url": "data:image/png;base64," + png.base64EncodedString()]],
                ],
            ]],
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        var (data, response) = try await session.data(for: request)
        // Some models accept only their default temperature.
        if (response as? HTTPURLResponse)?.statusCode == 400,
           String(data: data, encoding: .utf8)?.contains("temperature") == true {
            payload["temperature"] = nil
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            (data, response) = try await session.data(for: request)
        }
        guard let http = response as? HTTPURLResponse else {
            throw RecognizerError.failed("HTTP 응답을 해석할 수 없습니다.")
        }
        guard (200..<300).contains(http.statusCode) else {
            var body = String(data: data, encoding: .utf8) ?? ""
            // a server may echo the key back, and errors end up in the log
            if !key.isEmpty { body = body.replacingOccurrences(of: key, with: "***") }
            throw RecognizerError.failed("Custom API 오류 (HTTP \(http.statusCode)): " + body.suffix(400))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw RecognizerError.failed("Custom API 응답 형식이 예상과 다릅니다.")
        }
        let latex = LatexSanitizer.sanitize(content)
        guard !latex.isEmpty else { throw RecognizerError.empty("모델이 빈 응답을 냈습니다.") }
        return latex
    }
}


// MARK: - Apple on-device model (FoundationModels, no network)

/// Runs Apple's on-device model (Apple Intelligence) with the crop attached as
/// an image. Everything stays on the machine; no API key, no network call.
public struct AppleOnDeviceRecognizer: LatexRecognizing {
    public let prompt: String

    public var displayName: String { "apple-ondevice" }

    public init(prompt: String) {
        self.prompt = prompt
    }

    public func recognize(png: Data) async throws -> String {
        guard #available(macOS 27.0, *) else {
            throw RecognizerError.notConfigured("온디바이스 모델은 macOS 27 이상에서만 사용할 수 있습니다.")
        }
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw RecognizerError.failed("PNG를 디코딩할 수 없습니다.")
        }

        // OCR has to reproduce whatever the image says: the default guardrails
        // occasionally refuse a perfectly harmless formula ("detected content
        // likely to be unsafe"), so ask for the permissive transformation mode
        // that Apple provides for exactly this kind of rewriting.
        let model = SystemLanguageModel(useCase: .general,
                                        guardrails: .permissiveContentTransformations)
        guard model.isAvailable else {
            throw RecognizerError.notConfigured("Apple Intelligence 모델을 사용할 수 없습니다 (시스템 설정 > Apple Intelligence 확인): \(model.availability)")
        }

        let session = LanguageModelSession(
            model: model,
            instructions: "You are a LaTeX OCR engine. You output only LaTeX code — no prose, no code fences, no dollar signs."
        )

        let instruction = prompt.isEmpty
            ? "Transcribe the formula in this image into a single LaTeX expression."
            : prompt

        // The model sometimes answers in 1.3 s and sometimes stalls; a stuck
        // call used to leave the capture HUD spinning with no way out.
        let deadline = SettingsStore.shared.modelTimeoutSeconds
        var attempt = 0
        var response: LanguageModelSession.Response<String>?
        while attempt < 2 {
            attempt += 1
            do {
                response = try await AsyncDeadline.run(seconds: deadline) {
                    try await session.respond {
                        instruction
                        Attachment(image)
                    }
                }
                break
            } catch is AsyncDeadline.Expired {
                Log.shared.write("model: no answer within \(deadline)s (attempt \(attempt))")
                guard attempt < 2 else {
                    throw RecognizerError.failed("온디바이스 모델이 \(Int(deadline))초 안에 응답하지 않았습니다. 한 번 더 시도했지만 같았습니다 — 잠시 뒤 다시 선택해 주세요.")
                }
            } catch let error as LanguageModelError {
                // The permissive guardrail still refuses now and then. Say what
                // happened in plain words instead of echoing Apple's wording.
                if case .guardrailViolation = error {
                    throw RecognizerError.failed("이미지를 수식으로 읽을 수 없다고 판단했습니다(안전 필터). 영역을 조금 넓게 잡고 다시 시도해 주세요.")
                }
                throw RecognizerError.failed(error.localizedDescription)
            }
        }
        guard let response else {
            throw RecognizerError.failed("온디바이스 모델이 응답하지 않았습니다.")
        }

        let latex = LatexSanitizer.sanitize(response.content)
        guard !latex.isEmpty else {
            throw RecognizerError.empty("온디바이스 모델이 빈 응답을 냈습니다.")
        }
        return latex
    }
}

