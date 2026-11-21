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

    static func isScriptMarker(_ character: Character) -> Bool {
        character == "^" || character == "_"
    }

    static func isOperator(_ character: Character) -> Bool {
        "+-=<>,;~".contains(character)
    }
}
