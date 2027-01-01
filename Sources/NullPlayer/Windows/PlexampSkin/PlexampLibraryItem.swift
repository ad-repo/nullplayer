import Foundation

extension PlexampSkinLibrary {
    /// An entry of a list, of any source: an album as the source gives it, or an artist, a genre or a song made from albums.
    struct Item {
        /// As `item.kind` and `picked.kind` read it.
        enum Kind: Int { case artist = 1, album, track, tag }

        var kind = Kind.album
        let id: String, title: String, artist: String
        /// A song's; an album's own title.
        var album = ""
        let year: Int?
        let tracks: Int, rating: Int
        let plays: PlexampPlays
        /// Larger is later.
        let added: Double
        var genre: String?
        /// What the play keys queue; an artist has its albums instead, and a genre, which has them too, only opens.
        var playable = LibraryPlayable.tracks([])
        var members: [Item] = []
        /// A track that stands for it, which has its cover and its place in the browser; made with the album, off the main thread.
        let track: Track?

        /// Its songs, an artist's album by album, oldest first.
        @MainActor
        func songs() async throws -> [Track] {
            guard kind == .artist else { return try await playable.tracks() }
            return try await Self.songs(of: PlexampSkinLibrary.sorted(members, by: "year"), most: .max).compactMap(\.track)
        }

        /// The songs of albums, album by album in their order, as entries, until `most` are held: no more albums are asked for once there are.
        @MainActor
        static func songs(of albums: [Item], most: Int) async throws -> [Item] {
            var songs: [Item] = []
            for album in albums where songs.count < most { songs += try await album.playable.tracks().map { .song($0, year: album.year) } }
            return songs
        }

        /// An artist or a genre, from its albums.
        static func group(_ kind: Kind, _ title: String, of albums: [Item]) -> Item {
            Item(kind: kind, id: "\(kind)|\(title)", title: title, artist: kind == .artist ? title : "", year: nil, tracks: 0, rating: -1,
                 plays: .init(count: albums.reduce(0) { $0 + $1.plays.count }, last: albums.compactMap(\.plays.last).max()),
                 added: albums.map(\.added).max() ?? 0, members: albums, track: kind == .artist ? albums.first { $0.track != nil }?.track : nil)
        }

        static func song(_ t: Track, year: Int?) -> Item {
            Item(kind: .track, id: t.plexRatingKey ?? t.url.absoluteString, title: t.title, artist: t.artist ?? "", album: t.album ?? "", year: year,
                 tracks: 0, rating: -1, plays: .init(), added: 0, genre: t.genre, playable: .tracks([t]), track: t)
        }

        var entry: PlexampLibraryList.Entry {
            .init(kind: kind.rawValue, id: id, title: title, artist: artist, album: kind == .album ? title : album, year: year, tracks: tracks, rating: rating, plays: plays)
        }
    }

    /// The playing song, by its names.
    struct Playing: Equatable {
        var album = "", artist = "", song = "", genre = ""

        init(album: String, artist: String, song: String = "", genre: String = "") { (self.album, self.artist, self.song, self.genre) = (album, artist, song, genre) }
        init(_ t: Track) { self.init(album: t.album ?? "", artist: t.artist ?? "", song: t.title, genre: t.genre ?? "") }
    }

    // MARK: - What a list holds

    /// The entries of a list: the first of its `by` with anything in it, each with the first of its `of`; nil for one that can't be had here.
    static func make(_ request: PlexampListRequest, playing: Playing?, picks: [Item], from all: [Item]) async throws -> [Item]? {
        let current = place(of: playing, in: all).map { all[$0] }
        if let similar = request.similar {
            // ponytail: only albums like an album; similar artists aren't asked of Plex, so that list reads unavailable (PLEXAMP_TASKS P62).
            guard request.of.contains("albums"), similar == "album", let current, case .plexAlbum = current.playable,
                  let client = PlexManager.shared.serverClient else { return nil }
            let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return try await client.fetchAlbums(similarTo: current.id, limit: most).compactMap { byID[$0.id] }
        }
        var made: [Item]?
        for by in request.by.isEmpty ? [""] : request.by {
            for kind in request.of {
                guard let found = try await entries(kind, by: by, playing: playing, current: current, picks: picks, from: all) else { continue }
                made = sorted(found, by: request.sort)
                if !found.isEmpty { return made }
            }
        }
        return made
    }

    /// One kind of entry of one thing; nil where that can't be had: no source's styles or moods are read, nor every song of a library.
    // ponytail: a song's or an album's one genre, as the sources' models keep it, where Plex can have several.
    private static func entries(_ kind: String, by: String, playing: Playing?, current: Item?, picks: [Item], from all: [Item]) async throws -> [Item]? {
        if by == "track" {
            guard kind == "genres", let genre = playing?.genre else { return nil }
            return genre.isEmpty ? [] : [.group(.tag, genre, of: all.filter { same($0.genre ?? "", genre) })]
        }
        let albums: [Item]
        switch by {
        case "": albums = all
        case "artist":
            // The album's artist, as a song's own can name a guest.
            let artist = current?.artist ?? playing?.artist ?? ""
            albums = artist.isEmpty ? [] : all.filter { same($0.artist, artist) }
        case "album": albums = current.map { [$0] } ?? []
        case "picked":
            guard let pick = pick(for: kind, in: picks) else { return [] }
            albums = pick.kind == .album ? [pick] : pick.members
        default: return nil
        }
        switch kind {
        case "albums": return albums
        case "artists": return groups(.artist, albums) { $0.artist }
        case "genres": return groups(.tag, albums) { $0.genre ?? "" }
        case "tracks":
            guard !by.isEmpty else { return nil }
            return try await Item.songs(of: albums, most: most)
        default: return nil
        }
    }

    /// The last of the picks that a list of `kind` can be of: picking an album leaves the list of its artist's albums as it is.
    static func pick(for kind: String, in picks: [Item]) -> Item? {
        let of: Set<Item.Kind>
        switch kind {
        case "albums": of = [.artist, .tag]
        case "artists": of = [.tag]
        case "tracks": of = [.artist, .album, .tag]
        default: of = [.artist, .album]
        }
        return picks.last { of.contains($0.kind) }
    }

    /// The albums' artists or genres, each with its albums, by name.
    private static func groups(_ kind: Item.Kind, _ albums: [Item], name: (Item) -> String) -> [Item] {
        Dictionary(grouping: albums.filter { !name($0).isEmpty }) { name($0).lowercased() }.values
            .map { .group(kind, name($0[0]), of: $0) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    static func sorted(_ items: [Item], by sort: String?) -> [Item] {
        switch sort {
        case "added": return items.sorted { $0.added > $1.added }
        case "title": return items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case "year": return items.sorted { ($0.year ?? .max) < ($1.year ?? .max) }
        case "rating": return items.sorted { $0.rating > $1.rating }
        case "plays": return items.sorted { $0.plays.count > $1.plays.count }
        case "played": return items.sorted { $0.plays.last ?? .distantPast > $1.plays.last ?? .distantPast }
        case "random": return items.shuffled()
        default: return items
        }
    }

    /// An album's artist: its album-artist tag, else the artist of the track that stands for it (local files often have no album-artist tag).
    nonisolated static func albumArtist(_ tagged: String?, _ track: Track?) -> String {
        if let tagged, !tagged.isEmpty { return tagged }
        return track?.artist ?? ""
    }

    /// Where the playing album, artist or song is: for an album or a song one of its name by its artist, else the only one of its name.
    static func place(of playing: Playing?, in items: [Item]) -> Int? {
        guard let playing, let kind = items.first?.kind, kind != .tag else { return nil }
        let name = kind == .artist ? playing.artist : kind == .track ? playing.song : playing.album
        guard !name.isEmpty else { return nil }
        let named = items.indices.filter { same(items[$0].title, name) && (kind != .track || same(items[$0].album, playing.album)) }
        return named.first { same(items[$0].artist, playing.artist) } ?? (named.count == 1 ? named[0] : nil)
    }
}
