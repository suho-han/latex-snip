import AppKit

/// Single place that owns writes to the general pasteboard.
public enum Clipboard {

    /// Writes `text` and reads it back: a write that the pasteboard did not
    /// keep (another process clearing it, a failed launch) must not be
    /// reported as a copy. The result is what the UI shows.
    @discardableResult
    public static func copy(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        guard pb.setString(text, forType: .string) else { return false }
        return pb.string(forType: .string) == text
    }

    public static func read() -> String? {
        NSPasteboard.general.string(forType: .string)
    }
}
