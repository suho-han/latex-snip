import AppKit

/// Single place that owns writes to the general pasteboard.
public enum Clipboard {

    @discardableResult
    public static func copy(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.setString(text, forType: .string)
    }

    public static func read() -> String? {
        NSPasteboard.general.string(forType: .string)
    }
}
