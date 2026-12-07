import AppKit
import NullPlayerCore

/// Every tool the server offers, in `tools/list` order. Keep it to 15: small models pick worse
/// from longer lists (`MCPServerTests` holds the line).
enum MCPTools {
    static var all: [MCPTool] { playback + library + routing + menus }
}

/// One MCP tool: what `tools/list` advertises and what `tools/call` runs.
///
/// Built for small, cheap models (see `skills/mcp-server`): flat parameters, every one optional
/// unless marked, forgiving values, and a short text reply that already carries the new state.
struct MCPTool {
    struct Param {
        enum Kind: String { case string, number, boolean }
        let name: String
        let kind: Kind
        let description: String
        var choices: [String]? = nil
        var required = false
    }

    let name: String
    let description: String
    var params: [Param] = []
    /// Only reads state: `readOnlyHint`. A tool that changes state is never destructive unless it
    /// says so (`destructiveHint` is on for the tools that can clear or replace the queue).
    var readOnly = false
    var destructive = false
    let run: @MainActor (MCPArgs) async throws -> String

    var listing: [String: Any] {
        var properties: [String: Any] = [:]
        for param in params {
            var schema: [String: Any] = ["type": param.kind.rawValue, "description": param.description]
            if let choices = param.choices { schema["enum"] = choices }
            properties[param.name] = schema
        }
        return [
            "name": name,
            "description": description,
            "inputSchema": [
                "type": "object",
                "properties": properties,
                "required": params.filter(\.required).map(\.name),
            ] as [String: Any],
            "annotations": [
                "readOnlyHint": readOnly,
                "destructiveHint": destructive,
                "openWorldHint": false,
            ],
        ]
    }
}

/// A mistake the model can fix. Sent back as an `isError` tool result in plain words, never as a
/// JSON-RPC error, so the model reads what to do next.
struct MCPToolError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// A tool call's arguments, read forgivingly: `"50"` is 50, `"on"` is true, choices ignore case
/// and take synonyms. Small models get the type wrong far more often than the intent.
struct MCPArgs {
    let raw: [String: Any]

    init(_ raw: [String: Any]) { self.raw = raw }

    func string(_ key: String) -> String? {
        switch raw[key] {
        case let value as String:
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case let value as NSNumber: return value.stringValue
        default: return nil
        }
    }

    func double(_ key: String) throws -> Double? {
        if let number = raw[key] as? NSNumber, !(raw[key] is Bool) { return number.doubleValue }
        guard let text = string(key) else { return nil }
        guard let value = Double(text.replacingOccurrences(of: "%", with: "")) else {
            throw MCPToolError("\(key) must be a number, got \"\(text)\"")
        }
        return value
    }

    func int(_ key: String) throws -> Int? {
        try double(key).map { Int($0.rounded()) }
    }

    func bool(_ key: String) throws -> Bool? {
        if let value = raw[key] as? Bool { return value }
        guard let text = string(key)?.lowercased() else { return nil }
        if ["true", "on", "yes", "1", "enable", "enabled", "show"].contains(text) { return true }
        if ["false", "off", "no", "0", "disable", "disabled", "hide"].contains(text) { return false }
        throw MCPToolError("\(key) must be true or false, got \"\(text)\"")
    }

    /// One of `choices`, matched without case; `synonyms` maps other words onto a choice.
    func choice(_ key: String, _ choices: [String], synonyms: [String: String] = [:]) throws -> String? {
        guard let text = string(key)?.lowercased().replacingOccurrences(of: " ", with: "-") else { return nil }
        if let match = choices.first(where: { $0 == text }) ?? synonyms[text] { return match }
        throw MCPToolError("\(key) must be one of: \(choices.joined(separator: ", ")). Got \"\(text)\".")
    }

    func required(_ key: String, hint: String) throws -> String {
        guard let value = string(key) else { throw MCPToolError("Pass \(key): \(hint)") }
        return value
    }
}

/// Typo-tolerant name matching, so "aphex twn" finds Aphex Twin.
enum MCPMatch {
    /// 1 for the same name, down to 0 for nothing in common.
    static func score(_ query: String, _ candidate: String) -> Double {
        let q = normalize(query), c = normalize(candidate)
        guard !q.isEmpty, !c.isEmpty else { return 0 }
        if q == c { return 1 }
        if c.hasPrefix(q) || q.hasPrefix(c) { return 0.9 }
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

/// What a numbered row (`#3`) in the last list stands for, so the next call can pass `ref: 3`
/// instead of copying a name or id.
enum MCPRefTarget {
    case tracks([Track])
    /// Resolved later through `CLISourceResolver`, which owns every source's lookup rules.
    case resolve(CLIOptions)
    case station(RadioStation)
    case thisMac
    case output(AudioOutputDevice)
    case cast(CastDevice)
    /// A menu item's path, matched again on a freshly built menu when used.
    case menuItem(String)
    /// Found by name across connected sources when used, as play {query} does (a history row).
    case query(String, kind: String?, artist: String?)
    /// A row that only informs (a source, a library).
    case info
}

/// The last list any tool printed.
@MainActor
enum MCPRefs {
    // ponytail: one list for every client; key it by Mcp-Session-Id if several clients share one app.
    private static var rows: [(label: String, target: MCPRefTarget)] = []

    static func store(_ rows: [(label: String, target: MCPRefTarget)]) { self.rows = rows }

    static func target(_ ref: Int) throws -> (label: String, target: MCPRefTarget) {
        guard rows.indices.contains(ref - 1) else {
            throw MCPToolError(rows.isEmpty
                ? "No list to pick #\(ref) from. Call search, browse or devices first."
                : "#\(ref) is not in the last list (1-\(rows.count)).")
        }
        return rows[ref - 1]
    }

    /// Rows named by "3", "1-5", "1,3,7" or "all", in that order.
    static func targets(_ spec: String) throws -> [(label: String, target: MCPRefTarget)] {
        let text = spec.lowercased().filter { !$0.isWhitespace && $0 != "#" }
        if text == "all" {
            _ = try target(1)  // the no-list error
            return rows
        }
        return try text.split(separator: ",").flatMap { part -> [(label: String, target: MCPRefTarget)] in
            let ends = part.split(separator: "-", maxSplits: 1).compactMap { Int($0) }
            guard let first = ends.first, let last = ends.last, ends.count == part.split(separator: "-").count,
                  first <= last else {
                throw MCPToolError("ref is a row number, \"1-5\", \"1,3\" or \"all\"; got \"\(spec)\".")
            }
            return try (first...last).map { try target($0) }
        }
    }
}

/// Shared reply formatting.
enum MCPText {
    static let defaultLimit = 10
    static let maxLimit = 50

    /// `#n label` rows for one page, remembered as refs, with a footer pointing at the next page.
    /// Numbering is global across pages so a ref from page two still resolves.
    @MainActor
    static func page(_ rows: [(label: String, target: MCPRefTarget)], args: MCPArgs,
                     empty: String) throws -> String {
        guard !rows.isEmpty else { return empty }
        let offset = max(0, try args.int("offset") ?? 0)
        let limit = min(max(1, try args.int("limit") ?? defaultLimit), maxLimit)
        MCPRefs.store(rows)
        let shown = rows.dropFirst(offset).prefix(limit)
        var lines = shown.enumerated().map { "#\(offset + $0.offset + 1) \($0.element.label)" }
        let remaining = rows.count - offset - shown.count
        if remaining > 0 { lines.append("… \(remaining) more of \(rows.count) (offset=\(offset + shown.count), or limit up to \(maxLimit))") }
        return lines.joined(separator: "\n")
    }

    static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }

    static func trackLine(_ track: Track) -> String {
        [track.artist, track.title].compactMap { $0 }.joined(separator: " – ")
    }

    /// A track row in a list: its album too, so "which albums have X" needs no second call.
    static func trackRow(_ track: Track) -> String {
        trackLine(track) + (track.album.map { " · \($0)" } ?? "")
    }
}
