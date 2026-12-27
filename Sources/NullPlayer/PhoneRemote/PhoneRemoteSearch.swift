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
    @MainActor private static var recent: [(id: String, hits: [MCPTools.Hit])] = []

    @MainActor
    static func run(_ query: String) async -> PhoneRemoteSearch {
        // The library someone has open on the Mac stays open: a phone must not switch it, nor save another.
        let (found, skipped) = await MCPTools.hits(query, source: nil, kind: nil, keepsLibrary: true)
        // Near misses are for a model to weigh.
        return keep(Array(found.filter { $0.score >= MCPTools.closeMatch }.prefix(maxRows)), skipped: skipped)
    }

    @MainActor
    static func keep(_ hits: [MCPTools.Hit], skipped: [String]) -> PhoneRemoteSearch {
        let listed = hits.compactMap { hit in Row(hit.target).map { (hit, $0) } }
        let id = UUID().uuidString
        recent = Array((recent + [(id, listed.map(\.0))]).suffix(8))
        return PhoneRemoteSearch(id: id, rows: listed.map(\.1), skipped: skipped)
    }

    @MainActor
    static func hit(_ row: Int, of id: String) -> MCPTools.Hit? {
        guard let hits = recent.first(where: { $0.id == id })?.hits, hits.indices.contains(row) else { return nil }
        return hits[row]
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
