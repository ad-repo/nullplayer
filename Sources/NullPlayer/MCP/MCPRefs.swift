import AppKit
import NullPlayerCore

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

    static func target(_ ref: Int) throws -> (label: String, target: MCPRefTarget) {
        // Range-check before subtracting: `ref - 1` traps for Int.min.
        guard ref >= 1, ref <= rows.count else {
            throw MCPToolError(rows.isEmpty
                ? "No list to pick #\(ref) from. Call search, browse or devices first."
                : "#\(ref) is not in the last list (1-\(rows.count)).")
        }
        return rows[ref - 1]
    }

    static let defaultLimit = 10
    static let maxLimit = 50

    /// Rows named by "3", "1-5", "1,3,7" or "all", in that order.
    static func targets(_ spec: String) throws -> [(label: String, target: MCPRefTarget)] {
        let text = spec.lowercased().filter { !$0.isWhitespace && $0 != "#" }
        if text == "all" {
            _ = try target(1)  // the no-list error
            return rows
        }
        let picked = try text.split(separator: ",").flatMap { part -> [(label: String, target: MCPRefTarget)] in
            let ends = part.split(separator: "-", maxSplits: 1).compactMap { Int($0) }
            guard let first = ends.first, let last = ends.last, ends.count == part.split(separator: "-").count,
                  first <= last else {
                throw MCPToolError("ref is a row number, \"1-5\", \"1,3\" or \"all\"; got \"\(spec)\".")
            }
            return try (first...last).map { try target($0) }
        }
        // An empty selection ("#", "") names no row; returning it would leave the caller indexing nothing.
        guard !picked.isEmpty else {
            throw MCPToolError("ref is a row number, \"1-5\", \"1,3\" or \"all\"; got \"\(spec)\".")
        }
        return picked
    }

    /// `#n label` rows for one page, remembered as refs, with a footer pointing at the next page.
    /// Numbering is global across pages so a ref from page two still resolves.
    static func list(_ items: [(label: String, target: MCPRefTarget)], args: MCPArgs, empty: String) throws -> String {
        // An empty result replaces the last list too, so "play {ref:1}" cannot reach an older search.
        guard !items.isEmpty else {
            self.rows = []
            return empty
        }
        let offset = max(0, try args.int("offset") ?? 0)
        let limit = min(max(1, try args.int("limit") ?? defaultLimit), maxLimit)
        self.rows = items
        let shown = items.dropFirst(offset).prefix(limit)
        var lines = shown.enumerated().map { "#\(offset + $0.offset + 1) \($0.element.label)" }
        let remaining = items.count - offset - shown.count
        if remaining > 0 { lines.append("… \(remaining) more of \(items.count) (offset=\(offset + shown.count), or limit up to \(maxLimit))") }
        return lines.joined(separator: "\n")
    }
}
