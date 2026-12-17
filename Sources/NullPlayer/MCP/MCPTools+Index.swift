import Foundation

/// browse's collection kinds, read from the Model Analysis Index (`AnalysisIndex/`): what the
/// enabled libraries hold, and which of their albums were never played. Taste says what you like;
/// these say what you own, so a recommendation can come from your own shelves.
extension MCPTools {
    static let indexKinds = ["collection", "unplayed", "missing"]

    /// The index, opened; its queries run off the main thread (a rebuild of its album table takes ~1 s).
    private static func index<T: Sendable>(_ query: @escaping @Sendable (AnalysisIndexStore) throws -> T) async throws -> T {
        let store = AnalysisIndexStore.shared
        store.open()
        return try await Task.detached(priority: .userInitiated) { try query(store) }.value
    }

    @MainActor
    private static var notBuilt: String {
        AnalysisIndexSync.running != nil
            ? "The Model Analysis Index is still syncing your libraries. Try again in a minute."
            : "Nothing in the Model Analysis Index yet: nullPlayer ▸ Model Analysis Index ▸ Sync Now."
    }

    /// The collection in four lines.
    @MainActor
    static func collectionText() async throws -> String {
        guard let s = try await index({ try $0.summary() }) else { return notBuilt }
        func tallies(_ rows: [AnalysisIndexStore.Tally]) -> String {
            rows.map { "\($0.name) \($0.albums) (\($0.unplayed))" }.joined(separator: ", ")
        }
        var lines = ["\(s.libraries) libraries: \(s.artists) artists, \(s.albums) albums, \(s.tracks) tracks; "
                     + "\(s.unplayed) albums never played. \(s.movies) movies, \(s.shows) shows."]
        if !s.genres.isEmpty { lines.append("Genres, albums (never played): " + tallies(s.genres)) }
        if !s.decades.isEmpty { lines.append("Decades, albums (never played): " + tallies(s.decades)) }
        lines.append("Unplayed albums: browse {kind:\"unplayed\", genre:\"…\", decade:\"1970s\"}")
        return lines.joined(separator: "\n")
    }

    /// One line for taste, or nil when nothing is indexed.
    @MainActor
    static func collectionLine() async -> String? {
        guard let s = try? await index({ try $0.summary() }) else { return nil }
        return "\(s.albums) albums, \(s.unplayed) never played (browse {kind:\"unplayed\"})"
    }

    @MainActor
    static func unplayedRows(_ args: MCPArgs) async throws -> [(label: String, target: MCPRefTarget)] {
        let filter = AnalysisIndexStore.AlbumFilter(genre: args.string("genre"), decade: try decade(args),
                                                    artist: args.string("artist"))
        let rows = try await index { try $0.unplayedAlbums(filter) }
        if rows.isEmpty, try await index({ try $0.summary() }) == nil { throw MCPToolError(notBuilt) }
        return rows.map { row in
            let details = [row.year.map(String.init), row.genre, "\(row.tracks) tracks"].compactMap { $0 }
            return ("\(row.artist) – \(row.album) · \(details.joined(separator: " · ")) (\(row.sources.joined(separator: ", ")))",
                    .query(row.album, kind: "album", artist: row.artist))
        }
    }

    /// Which of the model's suggested artists the enabled libraries lack: the answer to "what
    /// artists am I missing that I'd like", where the model supplies the taste-based names and
    /// the index says which are not owned. One call for any number of names.
    @MainActor
    static func missingText(_ args: MCPArgs) async throws -> String {
        let names = try args.required("names", hint: "artists to check, comma-separated: names:\"Can, Neu!, Faust\"")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let checked = try await index { try $0.ownedArtists(names) }
        let missing = checked.filter { $0.owned == nil }.map(\.asked)
        if missing.count == checked.count, try await index({ try $0.summary() }) == nil { throw MCPToolError(notBuilt) }
        let owned = checked.compactMap { asked, artist -> String? in
            guard let artist else { return nil }
            let name = MCPMatch.score(asked, artist.artist) >= 0.9 ? artist.artist : "\(asked) as \(artist.artist)"
            return "\(name) (\(artist.albums) albums, \(artist.unplayed) never played)"
        }
        return [missing.isEmpty ? "Missing: none, every one is in the library." : "Missing: " + missing.joined(separator: ", "),
                owned.isEmpty ? nil : "Owned: " + owned.joined(separator: ", ")]
            .compactMap { $0 }.joined(separator: "\n")
    }

    /// "1970", "1970s", "70s" or "'70s" as 1970.
    static func decade(_ args: MCPArgs) throws -> Int? {
        guard let text = args.string("decade") else { return nil }
        let digits = text.filter(\.isNumber)
        guard let value = Int(digits) else { throw MCPToolError("decade is like \"1970s\", got \"\(text)\".") }
        let year = digits.count == 2 ? (value < 30 ? 2000 : 1900) + value : value
        guard (1000...2999).contains(year) else { throw MCPToolError("decade is like \"1970s\", got \"\(text)\".") }
        return year / 10 * 10
    }
}
