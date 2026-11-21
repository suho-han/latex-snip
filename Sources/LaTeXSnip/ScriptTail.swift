import Foundation

/// The model carries the script level of one part of a line into the next:
/// `a_{b_{c}} + d^{e^{f}}` came back as `a_{b_{c}} + d^{e_{f}}` (deterministic,
/// 8/8 runs), while the same crop cut just before the `+` reads it correctly.
/// So the tail of the line is read a second time on its own, and its version is
/// adopted only when the two differ in nothing but `^` / `_`.
public enum ScriptTail {

    public struct Repair: Equatable {
        public let latex: String
        public let flips: Int
        public let matched: Int
    }

    /// Rewrites the tail of `whole` with the tail of `tailRead` when the two
    /// agree character for character except at script markers.
    public static func reconcile(whole: String, tailRead: String, minimumMatch: Int = 8) -> Repair? {
        // the tail crop starts just before the cut, so the tail read often
        // begins with the operator that the whole line already contains
        for candidate in [tailRead, droppingLeadingOperator(tailRead)] {
            if let repair = match(whole: whole, tail: candidate, minimumMatch: minimumMatch) {
                return repair
            }
        }
        return nil
    }

    private static func match(whole: String, tail: String, minimumMatch: Int) -> Repair? {
        let a = Array(whole)
        let b = Array(tail)
        var matched = 0
        var flips = 0
        while matched < a.count, matched < b.count {
            let ca = a[a.count - 1 - matched]
            let cb = b[b.count - 1 - matched]
            if ca == cb {
                matched += 1
            } else if isScriptMarker(ca), isScriptMarker(cb) {
                flips += 1
                matched += 1
            } else {
                break
            }
        }
        let tailMarkers = String(b[b.count - matched..<b.count]).filter(isScriptMarker).count
        let wholeMarkers = String(a[a.count - matched..<a.count]).filter(isScriptMarker).count
        // never adopt a version that lost a script level: the model collapses
        // nesting more often than it flips a single marker, and dropping a
        // marker would make the result less complete, not more.
        guard flips > 0, matched >= minimumMatch, tailMarkers >= wholeMarkers else { return nil }
        let keep = a.count - matched
        var repaired = String(a[0..<keep])
        repaired += String(b[b.count - matched..<b.count])
        return Repair(latex: repaired, flips: flips, matched: matched)
    }

    static func droppingLeadingOperator(_ text: String) -> String {
        var result = Substring(text)
        while let first = result.first, first.isWhitespace || isOperator(first) {
            result = result.dropFirst()
        }
        return String(result)
    }

    /// True when a script sits inside another script's braces, which is the only
    /// shape the tail re-read can repair.
    public static func hasNestedScript(_ latex: String) -> Bool {
        let characters = Array(latex)
        var index = 0
        while index < characters.count {
            if isScriptMarker(characters[index]) {
                var cursor = index + 1
                while cursor < characters.count, characters[cursor] == " " { cursor += 1 }
                if cursor < characters.count, characters[cursor] == "{" {
                    var depth = 0
                    var inner = cursor
                    while inner < characters.count {
                        if characters[inner] == "{" { depth += 1 }
                        if characters[inner] == "}" {
                            depth -= 1
                            if depth == 0 { break }
                        }
                        if inner > cursor, isScriptMarker(characters[inner]) { return true }
                        inner += 1
                    }
                    index = inner
                }
            }
            index += 1
        }
        return false
    }

    /// Finds `^{a b}` style groups whose content is several bare tokens: that is
    /// what a collapsed nesting looks like (`T_{ij}^{k^{l}}` -> `^{k l}`).
    public static func flatScriptGroups(_ latex: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var index = latex.startIndex
        while index < latex.endIndex {
            let character = latex[index]
            var next = latex.index(after: index)
            defer { index = next }
            // only superscripts: the region we can locate in the picture is the
            // ink above the main band, so a flattened subscript must not be
            // rewritten from it
            guard character == "^" else { continue }
            var cursor = next
            while cursor < latex.endIndex, latex[cursor] == " " { cursor = latex.index(after: cursor) }
            guard cursor < latex.endIndex, latex[cursor] == "{" else { continue }
            var depth = 0
            var end = cursor
            var hasNested = false
            while end < latex.endIndex {
                if latex[end] == "{" { depth += 1 }
                else if latex[end] == "}" {
                    depth -= 1
                    if depth == 0 { break }
                } else if isScriptMarker(latex[end]) {
                    hasNested = true
                }
                end = latex.index(after: end)
            }
            guard end < latex.endIndex else { break }
            next = latex.index(after: end)
            guard !hasNested else { continue }
            let contentStart = latex.index(after: cursor)
            let tokens = latex[contentStart..<end].split(separator: " ").filter { !$0.isEmpty }
            if tokens.count >= 2 {
                ranges.append(contentStart..<end)
            }
        }
        return ranges
    }

    /// Decides whether a region read may replace a flattened script group.
    /// The reading must add a script marker and contain only tokens the group
    /// already had, so nothing new can enter the formula.
    public static func adoptable(groupContent: String, reading: String) -> String? {
        let cleaned = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 24 else { return nil }
        var depth = 0
        for character in cleaned {
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            if depth < 0 { return nil }
        }
        guard depth == 0 else { return nil }
        let markers = cleaned.filter(isScriptMarker).count
        guard markers > 0 else { return nil }
        func tokens(_ text: String) -> [Character] {
            text.filter { !$0.isWhitespace && !isScriptMarker($0) && $0 != "{" && $0 != "}" }
        }
        // same symbols in the same order: the reading may only add script
        // structure, never move or invent content
        guard tokens(cleaned) == tokens(groupContent), !tokens(cleaned).isEmpty else { return nil }
        return cleaned
    }

    static func isScriptMarker(_ character: Character) -> Bool {
        character == "^" || character == "_"
    }

    static func isOperator(_ character: Character) -> Bool {
        "+-=<>,;~".contains(character)
    }
}
