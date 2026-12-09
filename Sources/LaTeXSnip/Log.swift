import Foundation

/// Minimal file logger: a bundled agent app has no visible stderr,
/// so every run leaves a trail in ~/Library/Logs/LaTeXSnip.log.
public final class Log {
    public static let shared = Log()

    private let url: URL
    /// The app's own log (`~/Library/Logs`); a logger pointed at another
    /// directory is a test fixture and always writes.
    private let isAppLog: Bool
    private let queue = DispatchQueue(label: "latexsnip.log")
    private let formatter: DateFormatter

    /// Only the first characters of a recognized formula are kept: the point of
    /// the log is to see which branch ran, not to archive what the user snipped.
    public static func preview(_ text: String, limit: Int = 60) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "…(\(text.count) chars)"
    }

    init(directory: URL? = nil) {
        isAppLog = directory == nil
        let base = directory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("LaTeXSnip.log")
        formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    }

    public var fileURL: URL { url }

    /// Synchronous on purpose: CLI modes exit immediately after logging, and a
    /// queued write would be lost when the process terminates.
    /// Keeps the trail bounded: the log is appended to on every snip and would
    /// otherwise grow without limit on a machine that never reboots.
    private let maximumBytes = 1_048_576

    private func rotateIfNeeded() {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > maximumBytes else { return }
        let previous = url.deletingPathExtension().appendingPathExtension("1.log")
        try? FileManager.default.removeItem(at: previous)
        try? FileManager.default.moveItem(at: url, to: previous)
    }

    public func write(_ message: String) {
        // A test run is not a snip: it must not append to the log that the app
        // explains itself with (`LATEXSNIP_LOG=1` opts back in for debugging).
        if isAppLog, SettingsStore.isRunningTests,
           ProcessInfo.processInfo.environment["LATEXSNIP_LOG"] == nil {
            return
        }
        let line = "[" + formatter.string(from: Date()) + "] " + message + "\n"
        queue.sync {
            rotateIfNeeded()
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
