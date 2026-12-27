import CryptoKit
import Foundation

/// The Pix2Text MFR 1.5 files. They are not part of the app: about 160 MB is
/// fetched the first time somebody picks that engine, and nothing before that.
///
/// Every address is pinned to one published revision and every file to its
/// sha256, because one of them (the ONNX Runtime library) is code this process
/// loads: a file that does not match is never installed.
public final class Pix2TextModelStore {

    public enum State: Equatable {
        /// this Mac cannot run the published runtime library (Intel)
        case unsupported
        case missing
        /// 0...1 over all files
        case downloading(Double)
        case installed
        case failed(String)
    }

    struct Asset {
        let name: String
        let url: URL
        let size: Int64
        let sha256: String
    }

    /// What the recogniser opens. The runtime library arrives inside an archive,
    /// so it has its own size and digest.
    struct InstalledFile {
        let name: String
        let size: Int64
    }

    static let modelRevision = "1cef9f0bdcd6a4c63df7de1311fb0894593340cc"
    static let runtimeVersion = "1.32.0"
    static let runtimeSHA256 = "51c5a25a3dfafd74f62f403e6e0dc7881d97c0e627c703a4d9548c5677abc8fd"
    static let runtimeArchive = "onnxruntime.tgz"
    static let runtimeMember = "onnxruntime-osx-arm64-\(runtimeVersion)/lib/libonnxruntime.\(runtimeVersion).dylib"

    static let encoderName = "encoder_model.onnx"
    static let decoderName = "decoder_model.onnx"
    static let tokenizerName = "tokenizer.json"
    static let runtimeName = "libonnxruntime.dylib"

    static let assets: [Asset] = {
        let model = "https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/\(modelRevision)/"
        let runtime = "https://github.com/microsoft/onnxruntime/releases/download/v\(runtimeVersion)/onnxruntime-osx-arm64-\(runtimeVersion).tgz"
        return [
            Asset(name: tokenizerName, url: URL(string: model + tokenizerName)!, size: 113_168,
                  sha256: "4ffbeb2143e6a38324bb6111b7a8109530d38a076a8439aa5777535f0a32758a"),
            Asset(name: decoderName, url: URL(string: model + decoderName)!, size: 32_026_253,
                  sha256: "917deb98e91a0453c5f234f58a0f32f9fb037de8527c7eb4ed394daf9e692f2a"),
            Asset(name: encoderName, url: URL(string: model + encoderName)!, size: 87_510_770,
                  sha256: "080a3f660f08bc9ebcacdd96e34be6b6400f8c7e62d7cd0dd8251badc37f610b"),
            Asset(name: runtimeArchive, url: URL(string: runtime)!, size: 38_721_388,
                  sha256: "8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043"),
        ]
    }()

    static let installedFiles = [
        InstalledFile(name: encoderName, size: 87_510_770),
        InstalledFile(name: decoderName, size: 32_026_253),
        InstalledFile(name: tokenizerName, size: 113_168),
        InstalledFile(name: runtimeName, size: 47_589_736),
    ]

    public static let downloadSizeText = "약 160MB"

    /// Posted on the main thread whenever `state` changes.
    public static let didChange = Notification.Name("LatexSnipPix2TextModelChanged")

    public static let shared = Pix2TextModelStore()

    /// Fetches one file and returns where it was put; reports bytes received.
    typealias Fetch = (URL, @escaping (Int64) -> Void) async throws -> URL
    /// Takes the runtime library out of the archive (archive, destination).
    typealias Unpack = (URL, URL) throws -> Void

    public let directory: URL
    private let supported: Bool
    private let assets: [Asset]
    private let files: [InstalledFile]
    private let fetch: Fetch
    private let unpack: Unpack
    private let lock = NSLock()
    private var progress: Double?
    private var failure: String?
    private var task: Task<Void, Never>?

    init(directory: URL? = nil,
         supported: Bool = Pix2TextModelStore.isAppleSilicon,
         assets: [Asset] = Pix2TextModelStore.assets,
         files: [InstalledFile] = Pix2TextModelStore.installedFiles,
         fetch: @escaping Fetch = Pix2TextModelStore.download,
         unpack: @escaping Unpack = Pix2TextModelStore.unpackRuntime) {
        self.directory = directory ?? Pix2TextModelStore.defaultDirectory
        self.supported = supported
        self.assets = assets
        self.files = files
        self.fetch = fetch
        self.unpack = unpack
    }

    static var isAppleSilicon: Bool {
#if arch(arm64)
        return true
#else
        return false
#endif
    }

    /// A test run must neither find nor touch the files of the installed app.
    static var defaultDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["LATEXSNIP_MODEL_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let base = SettingsStore.isRunningTests
            ? FileManager.default.temporaryDirectory.appendingPathComponent("latexsnip-tests", isDirectory: true)
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("LaTeXSnip", isDirectory: true)
        return base.appendingPathComponent("pix2text-mfr-1.5", isDirectory: true)
    }

    // MARK: - State

    public var state: State {
        guard supported else { return .unsupported }
        lock.lock()
        let (progress, failure) = (self.progress, self.failure)
        lock.unlock()
        if let progress { return .downloading(progress) }
        if isInstalled { return .installed }
        if let failure { return .failed(failure) }
        return .missing
    }

    public var isInstalled: Bool {
        files.allSatisfy { Self.size(of: url(for: $0.name)) == $0.size }
    }

    func url(for name: String) -> URL { directory.appendingPathComponent(name) }

    // MARK: - Download

    /// Starts the download unless one is running or the files are there.
    public func startDownload() {
        guard supported, !isInstalled else { return }
        lock.lock()
        guard progress == nil else { return lock.unlock() }
        progress = 0
        failure = nil
        task = Task.detached(priority: .utility) { [self] in
            do {
                try await install()
                finish(nil)
                Log.shared.write("pix2text: model installed in \(directory.path)")
            } catch {
                let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
                finish(cancelled ? nil : error.localizedDescription)
                Log.shared.write("pix2text: download \(cancelled ? "cancelled" : "failed: \(error.localizedDescription)")")
            }
        }
        lock.unlock()
        announce()
    }

    public func cancelDownload() {
        lock.lock()
        let running = task
        lock.unlock()
        running?.cancel()
    }

    /// Waits for a running download (the CLI and the tests).
    func waitForDownload() async {
        await currentTask()?.value
    }

    private func currentTask() -> Task<Void, Never>? {
        lock.lock()
        defer { lock.unlock() }
        return task
    }

    private func finish(_ message: String?) {
        lock.lock()
        progress = nil
        failure = message
        task = nil
        lock.unlock()
        announce()
    }

    private func report(_ fraction: Double) {
        lock.lock()
        // whole percents: a notification per network packet would only redraw
        let changed = progress.map { Int($0 * 100) != Int(fraction * 100) } ?? false
        if changed { progress = fraction }
        lock.unlock()
        if changed { announce() }
    }

    private func announce() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    /// Files collect in a folder beside the final one and move over together, so
    /// a half-finished download is never mistaken for an installed model. What
    /// already arrived intact stays there for the next try.
    private func install() async throws {
        let manager = FileManager.default
        let staging = directory.deletingLastPathComponent()
            .appendingPathComponent(directory.lastPathComponent + ".partial", isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)

        let total = Double(max(assets.reduce(0) { $0 + $1.size }, 1))
        var done: Int64 = 0
        for asset in assets {
            try Task.checkCancellation()
            let target = staging.appendingPathComponent(asset.name)
            if (try? Self.sha256(of: target)) != asset.sha256 {
                let before = done
                let arrived = try await fetch(asset.url) { [weak self] received in
                    self?.report(Double(before + min(received, asset.size)) / total)
                }
                defer { try? manager.removeItem(at: arrived) }
                guard try Self.sha256(of: arrived) == asset.sha256 else {
                    throw RecognizerError.failed("내려받은 파일이 원본과 다릅니다: \(asset.name)")
                }
                try? manager.removeItem(at: target)
                try manager.moveItem(at: arrived, to: target)
            }
            done += asset.size
            report(Double(done) / total)
        }

        let archive = staging.appendingPathComponent(Self.runtimeArchive)
        try unpack(archive, staging.appendingPathComponent(Self.runtimeName))
        try? manager.removeItem(at: archive)
        try? manager.removeItem(at: directory)
        try manager.moveItem(at: staging, to: directory)
        guard isInstalled else { throw RecognizerError.failed("모델 파일을 설치하지 못했습니다.") }
    }

    static func unpackRuntime(archive: URL, to destination: URL) throws {
        let work = destination.deletingLastPathComponent().appendingPathComponent("runtime", isDirectory: true)
        let manager = FileManager.default
        try? manager.removeItem(at: work)
        try manager.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: work) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xzf", archive.path, "-C", work.path, runtimeMember]
        try process.run()
        process.waitUntilExit()
        let library = work.appendingPathComponent(runtimeMember)
        guard process.terminationStatus == 0, try sha256(of: library) == runtimeSHA256 else {
            throw RecognizerError.failed("실행 라이브러리를 풀지 못했습니다.")
        }
        try? manager.removeItem(at: destination)
        try manager.moveItem(at: library, to: destination)
    }

    // MARK: - Files

    private static func size(of url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }

    static func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func download(_ url: URL, onBytes: @escaping (Int64) -> Void) async throws -> URL {
        let delegate = DownloadDelegate(onBytes: onBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.continuation = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let onBytes: (Int64) -> Void
    var continuation: CheckedContinuation<URL, Error>?
    private var result: Result<URL, Error>?

    init(onBytes: @escaping (Int64) -> Void) { self.onBytes = onBytes }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        onBytes(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // the file disappears when this returns, so it is moved right here
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            result = .failure(RecognizerError.failed("모델 서버 응답 HTTP \(status)"))
            return
        }
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("latexsnip-" + UUID().uuidString)
        result = Result {
            try FileManager.default.moveItem(at: location, to: kept)
            return kept
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let outcome = error.map { .failure($0) } ?? result ?? .failure(URLError(.badServerResponse))
        continuation?.resume(with: outcome)
        continuation = nil
    }
}
