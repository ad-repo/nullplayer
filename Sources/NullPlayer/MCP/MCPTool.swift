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

    /// A finite number: "nan" and "inf" parse as Doubles but are never a value a tool can use.
    func double(_ key: String) throws -> Double? {
        if let number = raw[key] as? NSNumber, !(raw[key] is Bool) {
            guard number.doubleValue.isFinite else { throw MCPToolError("\(key) must be a number") }
            return number.doubleValue
        }
        guard let text = string(key) else { return nil }
        guard let value = Double(text.replacingOccurrences(of: "%", with: "")), value.isFinite else {
            throw MCPToolError("\(key) must be a number, got \"\(text)\"")
        }
        return value
    }

    /// A whole number, rounded. Throws rather than trapping when the value does not fit an `Int`.
    func int(_ key: String) throws -> Int? {
        guard let value = try double(key) else { return nil }
        guard let whole = Int(exactly: value.rounded()) else {
            throw MCPToolError("\(key) is too large: \"\(string(key) ?? "\(value)")\"")
        }
        return whole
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

/// Shared reply formatting.
enum MCPText {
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
