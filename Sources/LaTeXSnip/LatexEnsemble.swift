import Foundation

/// Combines several recognitions of the same image.
///
/// Sampling is deterministic for most inputs, so this is only worth its cost
/// when the model wavers: when the samples agree, a single run had the same
/// answer anyway. A systematic misreading (e.g. the extent of a square root)
/// is reproduced by every sample and cannot be voted away.
public enum LatexEnsemble {

    public struct Result {
        public let latex: String
        public let agreement: Double
        public let method: String
        public let variants: Int
    }

    public static func combine(_ samples: [String]) -> Result {
        let cleaned = samples.filter { !$0.isEmpty }
        guard let first = cleaned.first else {
            return Result(latex: "", agreement: 0, method: "empty", variants: 0)
        }
        guard cleaned.count > 1 else {
            return Result(latex: first, agreement: 1, method: "single", variants: 1)
        }

        let normalized = cleaned.map(normalize)
        var counts: [String: Int] = [:]
        for key in normalized { counts[key, default: 0] += 1 }
        let variants = counts.count

        if let (key, count) = counts.max(by: { $0.value < $1.value }), count > 1,
           let index = normalized.firstIndex(of: key) {
            return Result(latex: cleaned[index],
                          agreement: Double(count) / Double(cleaned.count),
                          method: "majority",
                          variants: variants)
        }

        // all different: take the sample closest to the others (medoid)
        var bestIndex = 0
        var bestDistance = Int.max
        for index in normalized.indices {
            var total = 0
            for other in normalized.indices where other != index {
                total += distance(normalized[index], normalized[other])
            }
            if total < bestDistance {
                bestDistance = total
                bestIndex = index
            }
        }
        return Result(latex: cleaned[bestIndex],
                      agreement: 1 / Double(cleaned.count),
                      method: "medoid",
                      variants: variants)
    }

    /// Spacing and spacing commands do not change the formula, so two samples
    /// that differ only there count as the same answer.
    static func normalize(_ latex: String) -> String {
        var text = latex
        for command in ["\\,", "\\;", "\\:", "\\!", "\\ "] {
            text = text.replacingOccurrences(of: command, with: "")
        }
        return text.filter { !$0.isWhitespace }
    }

    static func distance(_ a: String, _ b: String) -> Int {
        if a == b { return 0 }
        let left = Array(a)
        let right = Array(b)
        if left.isEmpty { return right.count }
        if right.isEmpty { return left.count }
        var previous = Array(0...right.count)
        var current = [Int](repeating: 0, count: right.count + 1)
        for i in 1...left.count {
            current[0] = i
            for j in 1...right.count {
                let cost = left[i - 1] == right[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[right.count]
    }
}
