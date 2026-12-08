import AppKit
import NullPlayerCore

/// Typo-tolerant name matching, so "aphex twn" finds Aphex Twin.
enum MCPMatch {
    /// 1 for the same name, down to 0 for nothing in common.
    static func score(_ query: String, _ candidate: String) -> Double {
        let q = normalize(query), c = normalize(candidate)
        guard !q.isEmpty, !c.isEmpty else { return 0 }
        if q == c { return 1 }
        // A candidate that is a short prefix of the query ("A" for "aphex twn") must cover half of it
        // to count, or it outranks the close name.
        if c.hasPrefix(q) || (q.hasPrefix(c) && c.count * 2 >= q.count) { return 0.9 }
        if c.contains(q) { return 0.85 }
        let cTokens = c.split(separator: " ")
        if q.split(separator: " ").allSatisfy({ token in cTokens.contains { $0.hasPrefix(token) } }) { return 0.8 }
        let a = Array(q.replacingOccurrences(of: " ", with: "")), b = Array(c.replacingOccurrences(of: " ", with: ""))
        return 1 - Double(editDistance(a, b)) / Double(max(a.count, b.count))
    }

    /// The best candidate scoring at least `threshold`, or nil.
    static func best(_ query: String, in candidates: [String], threshold: Double = 0.75) -> Int? {
        let scored = candidates.indices.map { ($0, score(query, candidates[$0])) }
        guard let top = scored.max(by: { $0.1 < $1.1 }), top.1 >= threshold else { return nil }
        return top.0
    }

    /// Up to `count` near names, best first, for a "Did you mean" line.
    static func suggestions(_ query: String, in candidates: [String], count: Int = 5) -> [String] {
        candidates.map { ($0, score(query, $0)) }
            .filter { $0.1 >= 0.4 }
            .sorted { $0.1 > $1.1 }
            .prefix(count).map(\.0)
    }

    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        var result = String(words).split(separator: " ").joined(separator: " ")
        if result.hasPrefix("the ") { result.removeFirst(4) }
        return result
    }

    private static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return previous[b.count]
    }
}
