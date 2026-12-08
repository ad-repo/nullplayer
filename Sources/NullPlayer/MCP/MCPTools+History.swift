import Foundation

/// browse's history kinds: what you play, what you just played, and what you stopped playing. They
/// carry taste, not suggestions: the model recommends from its own knowledge and checks with search.
extension MCPTools {
    static let historyKinds = ["taste", "top", "recent", "forgotten"]
    static let periods: [String: StatsTimeRange] = ["week": .last7Days, "month": .last30Days, "year": .last365Days, "all": .allTime]

    @MainActor
    static func historyRows(_ kind: String, period: String) throws -> [(label: String, target: MCPRefTarget)] {
        let store = PlayHistoryStore()
        func artistRow(_ row: TopDimensionRow, _ note: String) -> (label: String, target: MCPRefTarget) {
            ("\(row.displayName) · \(row.playCount) plays\(note)", .query(row.displayName, kind: "artist", artist: nil))
        }
        if kind == "forgotten" { return try forgotten(store).map { artistRow($0, ", none in 90 days") } }
        switch kind {
        case "top":
            return try store.fetchTopArtists(filter: StatsFilterState(timeRange: periods[period]!))
                .filter { $0.displayName != "Unknown" }.map { artistRow($0, "") }
        default:
            var seen = Set<[String]>()  // the pair, not a joined string: "A|B" + "C" must not equal "A" + "B|C"
            return try store.fetchRecentEvents(filter: StatsFilterState(timeRange: periods[period]!, selectedContentType: "music"))
                .filter { seen.insert([$0.artist, $0.title]).inserted }
                .map { event in
                    let ago = RelativeDateTimeFormatter().localizedString(for: event.playedAt, relativeTo: Date())
                    return ("\(event.artist) – \(event.title)\(event.album.isEmpty ? "" : " · \(event.album)") · \(ago)",
                            .query(event.title, kind: "track", artist: event.artist))
                }
        }
    }

    /// Played before, nothing in the last 90 days.
    static func forgotten(_ store: PlayHistoryStore) throws -> [TopDimensionRow] {
        // Every artist played in the window, not the top 250 by plays: an artist with one recent play
        // must never be reported as forgotten.
        let lately = Set(try store.fetchTopArtists(filter: StatsFilterState(timeRange: .last90Days), limit: Int.max)
            .map(\.displayName))
        return try store.fetchTopArtists(filter: StatsFilterState(timeRange: .allTime))
            .filter { $0.displayName != "Unknown" && !lately.contains($0.displayName) }
    }

    /// The distinct artist – title pairs of `events`, most recent first, up to `count`.
    static func justPlayed(_ events: [RecentEventRow], count: Int) -> String {
        var seen = Set<[String]>()
        return events.filter { $0.artist != "Unknown" && seen.insert([$0.artist, $0.title]).inserted }
            .prefix(count)
            .map { "\($0.artist) – \($0.title)" }
            .joined(separator: ", ")
    }

    /// The whole taste in five short lines, so a recommendation costs one call and ~150 tokens.
    @MainActor
    static func tasteSummary() async throws -> String {
        let store = PlayHistoryStore()
        func names(_ rows: [TopDimensionRow], _ count: Int = 8) -> String {
            rows.map(\.displayName).filter { $0 != "Unknown" }.prefix(count).joined(separator: ", ")
        }
        let recent = try store.fetchRecentEvents(filter: StatsFilterState(timeRange: .last7Days, selectedContentType: "music"))
        let collection = await collectionLine() ?? ""
        let lines = [
            ("Lately (30 days)", names(try store.fetchTopArtists(filter: StatsFilterState()))),
            ("All time", names(try store.fetchTopArtists(filter: StatsFilterState(timeRange: .allTime)))),
            ("Not played in 90 days", names(try forgotten(store))),
            ("Top genres", names(try store.fetchGenreBreakdown(filter: StatsFilterState(timeRange: .last365Days)), 6)),
            ("Just played", justPlayed(recent, count: 4)),
            ("Your collection", collection),
        ].filter { !$0.1.isEmpty }
        guard !lines.isEmpty else { return "No play history yet." }
        return lines.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
            + "\nSuggest from these, then play {query:\"artist or album\"}: it says if the library lacks it."
    }
}
