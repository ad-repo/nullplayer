import Foundation

/// One search from the page over every connected source, by the MCP server's `search`: one set of matching
/// rules, and every source's own lookups.
struct PhoneRemoteSearch: Encodable {
    struct Row: Encodable {
        enum Kind: String, Encodable { case artist, album, song, playlist, station }

        var kind: Kind
        var title: String
        /// Who made it and where it is: "Kid A · Radiohead · Plex".
        var detail: String

        /// Nil for a target a search does not return.
        init?(_ target: MCPRefTarget) {
            func join(_ parts: String?...) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
            switch target {
            case .tracks(let tracks):
                guard let track = tracks.first else { return nil }
                self.init(kind: .song, title: track.title,
                          detail: join(track.artist, track.album, track.playHistorySource.displayName))
            case .resolve(let options):
                let source = options.source.map(PlayHistorySource.displayName(for:))
                if let playlist = options.playlist {
                    self.init(kind: .playlist, title: playlist, detail: join(source))
                } else if let album = options.album {
                    self.init(kind: .album, title: album, detail: join(options.artist, source))
                } else if let artist = options.artist {
                    self.init(kind: .artist, title: artist, detail: join(source))
                } else { return nil }
            case .station(let station):
                self.init(kind: .station, title: station.name, detail: "")
            default:
                return nil
            }
        }

        private init(kind: Kind, title: String, detail: String) {
            (self.kind, self.title, self.detail) = (kind, title, detail)
        }
    }

    static let maxRows = 60

    let id: String
    let rows: [Row]
    /// The sources that failed, each with why.
    let skipped: [String]

    // MARK: - Playing what was found

    /// The rows of the last searches, so a phone names one by its place. Several, since phones share them and
    /// a row can be picked while the next search runs.
    @MainActor private static var recent: [(id: String, hits: [MCPTools.Hit], selections: [String: String])] = []

    /// Each source's server and library as they are now.
    @MainActor
    static func selections() -> [String: String] {
        Dictionary(uniqueKeysWithValues: MCPTools.sources.map { ($0, CLISourceResolver.selection(source: $0)) })
    }

    @MainActor
    static func run(_ query: String) async -> PhoneRemoteSearch {
        // The search waits for a server still connecting at launch, and finds its rows in the library restored
        // then. So that one is the selection to keep, not the empty one from before.
        await SourceQueries.startupConnections()
        let searched = selections()
        // The library someone has open on the Mac stays open: a phone must not switch it, nor save another.
        let (found, skipped) = await MCPTools.hits(query, source: nil, kind: nil, keepsLibrary: true)
        // Near misses are for a model to weigh.
        return keep(Array(found.filter { $0.score >= MCPTools.closeMatch }.prefix(maxRows)), skipped: skipped, in: searched)
    }

    /// `searched`: the `selections()` the hits were found in.
    @MainActor
    static func keep(_ hits: [MCPTools.Hit], skipped: [String], in searched: [String: String]) -> PhoneRemoteSearch {
        let listed = hits.compactMap { hit in Row(hit.target).map { (hit, $0) } }
        let id = UUID().uuidString
        recent = Array((recent + [(id, listed.map(\.0), searched)]).suffix(8))
        return PhoneRemoteSearch(id: id, rows: listed.map(\.1), skipped: skipped)
    }

    @MainActor
    static func hit(_ row: Int, of id: String) -> MCPTools.Hit? {
        guard let search = recent.first(where: { $0.id == id }), search.hits.indices.contains(row) else { return nil }
        let hit = search.hits[row]
        // An artist, an album or a playlist is kept by name and looked up again when picked. Another server or
        // library can have the name too, so the row is good only while the one searched is still selected.
        if case .resolve(let options) = hit.target, let source = options.source,
           search.selections[source] != CLISourceResolver.selection(source: source) { return nil }
        return hit
    }

    /// What the page sends to play or queue a row.
    struct Pick: Decodable {
        enum How: String, Decodable {
            case play, replace, next, queue

            var verb: TrackVerb {
                switch self {
                case .play: return .play
                case .replace: return .playAndReplaceQueue
                case .next: return .playNext
                case .queue: return .addToQueue
                }
            }
        }

        var search: String
        var row: Int
        var how: How

        /// Nil when it worked, or what to tell the person.
        @MainActor
        func perform() async -> String? {
            guard let hit = PhoneRemoteSearch.hit(row, of: search) else { return "Search again: this list is too old." }
            do {
                _ = try await MCPTools.perform(hit.target, label: Row(hit.target)?.title ?? hit.label, verb: how.verb)
                return nil
            } catch {
                return (error as? MCPToolError)?.message ?? error.localizedDescription.redactingSensitiveURLQueryItems
            }
        }
    }
}
