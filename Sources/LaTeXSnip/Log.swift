import Foundation

/// Minimal file logger: a bundled agent app has no visible stderr,
/// so every run leaves a trail in ~/Library/Logs/LaTeXSnip.log.
public final class Log {
    public static let shared = Log()

    private let url: URL
    private let queue = DispatchQueue(label: "latexsnip.log")
    private let formatter: DateFormatter

    private init() {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("LaTeXSnip.log")
        formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    }

    public var fileURL: URL { url }

    /// Synchronous on purpose: CLI modes exit immediately after logging, and a
    /// queued write would be lost when the process terminates.
    public func write(_ message: String) {
        let line = "[" + formatter.string(from: Date()) + "] " + message + "\n"
        queue.sync {
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: self.url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: self.url)
            }
        }
    }

    public func tail(_ lines: Int = 40) -> String {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text.split(separator: "\n").suffix(lines).joined(separator: "\n")
    }
}
