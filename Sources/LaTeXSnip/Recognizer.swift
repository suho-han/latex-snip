import Foundation
import CoreGraphics
import ImageIO
import Vision
#if canImport(FoundationModels) && !LATEXSNIP_NO_AI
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
    func recognize(png: Data) async throws -> String
}

public enum RecognizerFactory {
    public static func make(settings: SettingsStore = .shared) -> LatexRecognizing {
#if LATEXSNIP_NO_AI
        // AI-free build: only the on-device text OCR path exists in this binary.
        return VisionTextRecognizer()
#else
        switch settings.backend {
        case .applemodel:
            return AppleOnDeviceRecognizer(prompt: settings.prompt)
        case .codex:
            return CodexCLIRecognizer(codexPath: settings.codexPath, prompt: settings.prompt)
        case .openai:
            return OpenAIVisionRecognizer(
                baseURL: settings.openAIBaseURL,
                apiKey: settings.openAIKey,
                model: settings.openAIModel,
                prompt: settings.prompt
            )
        case .vision:
            return VisionTextRecognizer()
        }
#endif
    }
}

// MARK: - Codex CLI (uses an existing ChatGPT/Codex login, no API key)

#if !LATEXSNIP_NO_AI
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
        var environment = ProcessInfo.processInfo.environment
        let searchPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let existing = environment["PATH"], !existing.isEmpty {
            environment["PATH"] = searchPath + ":" + existing
        } else {
            environment["PATH"] = searchPath
        }
        process.environment = environment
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
            let tail = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            throw RecognizerError.failed("codex 종료 코드 \(process.terminationStatus): " + tail.suffix(600))
        }
    }
}

// MARK: - OpenAI-compatible chat completions (vision)

public struct OpenAIVisionRecognizer: LatexRecognizing {
    public let baseURL: String
    public let apiKey: String
    public let model: String
    public let prompt: String

    public var displayName: String { "openai:\(model)" }

    public init(baseURL: String, apiKey: String, model: String, prompt: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.prompt = prompt
    }

    public func recognize(png: Data) async throws -> String {
        guard !apiKey.isEmpty else {
            throw RecognizerError.notConfigured("OpenAI API 키가 비어 있습니다. 설정에서 입력하세요.")
        }
        var trimmed = baseURL.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let url = URL(string: trimmed + "/chat/completions") else {
            throw RecognizerError.notConfigured("잘못된 base URL: \(baseURL)")
        }

        let payload: [String: Any] = [
            "model": model,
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
        request.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw RecognizerError.failed("HTTP 응답을 해석할 수 없습니다.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw RecognizerError.failed("HTTP \(http.statusCode): " + body.suffix(400))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw RecognizerError.failed("응답 형식이 예상과 다릅니다.")
        }
        let latex = LatexSanitizer.sanitize(content)
        guard !latex.isEmpty else { throw RecognizerError.empty("모델이 빈 응답을 냈습니다.") }
        return latex
    }
}

#endif

// MARK: - Apple on-device model (FoundationModels, no network)

#if !LATEXSNIP_NO_AI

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

        let model = SystemLanguageModel.default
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

        let response = try await session.respond {
            instruction
            Attachment(image)
        }

        let latex = LatexSanitizer.sanitize(response.content)
        guard !latex.isEmpty else {
            throw RecognizerError.empty("온디바이스 모델이 빈 응답을 냈습니다.")
        }
        return latex
    }
}

#endif

// MARK: - Apple Vision text recognition (offline, no AI, no network)

public struct VisionTextRecognizer: LatexRecognizing {
    public var displayName: String { "apple-vision" }

    public init() {}

    public func recognize(png: Data) async throws -> String {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw RecognizerError.failed("PNG를 디코딩할 수 없습니다.")
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw RecognizerError.failed("Vision 요청 실패: \(error.localizedDescription)")
        }

        let tokens = (request.results ?? []).compactMap { observation -> TextToken? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return TextToken(text: candidate.string, box: observation.boundingBox)
        }
        let latex = TextFormula.latex(from: tokens)
        guard !latex.isEmpty else {
            throw RecognizerError.empty("Vision이 글자를 찾지 못했습니다. (AI 없는 경로는 텍스트만 읽습니다)")
        }
        return latex
    }
}
