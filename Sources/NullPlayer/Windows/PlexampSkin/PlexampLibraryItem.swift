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
        /// Asks the server for them, of a tag it is only known to have.
        var fetchMembers: (() async throws -> [Item])?
        /// Its place among titles, where its source gives one of its own.
        var sortTitle: String?
        /// A track that stands for it, which has its cover and its place in the browser; made with the album, off the main thread.
        let track: Track?
        /// And one that has its artist's picture (`artist(_:thumb:server:)`), where that is known.
        var artistTrack: Track?
        /// The tracks whose covers it is shown with, its picture first: an artist's is their own, and its album's cover stays the fallback until it loads.
        var pictures: [Track] { (kind == .artist ? [artistTrack, track] : [track]).compactMap { $0 } }

        /// A track that stands for an artist, so their picture loads and is kept as covers are.
        static func artist(_ name: String?, thumb: String?, server: String?) -> Track? {
            guard let thumb, let url = URL(string: "nullplayer-artist:") else { return nil }
            // Plex's picture is asked by the thumb (`serverArtworkURL`), which needs a rating key to be Plex's: the thumb stands in for
            // one, as no song's is known here. The URL is a stand-in that is never played, as an album's is (`standIn`).
            return Track(url: url, title: name ?? "", plexRatingKey: thumb, plexServerId: server, artworkThumb: thumb)
        }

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
        static func group(_ kind: Kind, _ title: String, of albums: [Item], id: String? = nil) -> Item {
            Item(kind: kind, id: id ?? "\(kind)|\(title)", title: title, artist: kind == .artist ? title : "", year: nil, tracks: 0, rating: -1,
                 plays: .init(count: albums.reduce(0) { $0 + $1.plays.count }, last: albums.compactMap(\.plays.last).max()),
                 added: albums.map(\.added).max() ?? 0, members: albums, track: kind == .artist ? albums.first { $0.track != nil }?.track : nil)
        }

        static func song(_ t: Track, year: Int?, rating: Int = -1, plays: PlexampPlays = .init(), added: Double = 0) -> Item {
            Item(kind: .track, id: t.plexRatingKey ?? t.url.absoluteString, title: t.title, artist: t.artist ?? "", album: t.album ?? "", year: year,
                 tracks: 0, rating: rating, plays: plays, added: added, genre: t.genre, playable: .tracks([t]), track: t)
        }

        var entry: PlexampLibraryList.Entry {
            .init(kind: kind.rawValue, id: id, title: title, artist: artist, album: kind == .album ? title : album, year: year, tracks: tracks, rating: rating, plays: plays)
        }
    }

    /// The playing song, by its names.
    struct Playing: Equatable {
        var album = "", artist = "", song = "", genre = ""
        /// Its id on the Plex server the browser shows; empty for any other song.
        var plexKey = ""

        init(album: String, artist: String, song: String = "", genre: String = "") { (self.album, self.artist, self.song, self.genre) = (album, artist, song, genre) }
        @MainActor
        init(_ t: Track) {
            self.init(album: t.album ?? "", artist: t.artist ?? "", song: t.title, genre: t.genre ?? "")
            if let key = t.plexRatingKey, PlexampSkinOwners.isReachable(t) { plexKey = key }
        }
    }

    // MARK: - What a list holds

    /// The entries of a list: the first of its `by` with anything in it, each with the first of its `of`; nil for one that can't be had here.
    /// `songs`: the most it takes of a whole library's. `total` is how many the list is in all: its entries, unless the library has more.
    /// `rows` is how many of the library's rows it read, which can be more than its items: a server's row with no stream is no item.
    static func make(_ request: PlexampListRequest, playing: Playing?, picks: [Item], from all: [Item], songs: Int = most) async throws -> (items: [Item], total: Int, rows: Int)? {
        let current = place(of: playing, in: all).map { all[$0] }
        if request.similar != nil { return try await plexSimilar(request, to: current, from: all).map { ($0, $0.count, $0.count) } }
        var made: [Item]?
        for by in request.by.isEmpty ? [""] : request.by {
            for kind in request.of {
                let found: [Item]?
                if kind == "tracks", by.isEmpty {
                    // In order already, and cut in it: a server's own order is the one its next songs follow on in.
                    guard let whole = try await wholeLibrarySongs(sort: request.sort, most: songs, from: all) else { continue }
                    if !whole.songs.isEmpty { return (whole.songs, whole.total, whole.rows) }
                    found = []
                } else if kind == "artists", by.isEmpty, let artists = try await plexArtists(from: all) {
                    found = artists
                } else if let tags = try await plexTags(kind, by: by, playing: playing, current: current, pick: pick(for: kind, in: picks), from: all) {
                    found = tags
                } else {
                    found = try await entries(kind, by: by, playing: playing, current: current, picks: picks, from: all)
                }
                guard let found else { continue }
                let ordered = sorted(found, by: request.sort ?? order(of: kind, by: by, pick: pick(for: kind, in: picks)))
                made = ordered
                if !found.isEmpty { return (ordered, ordered.count, ordered.count) }
            }
        }
        return made.map { ($0, $0.count, $0.count) }
    }

    /// Every song of the library in order, cut to `most`, and how many there are; nil for a source that has no list of them.
    // ponytail: Subsonic, Jellyfin and Emby aren't asked for theirs (PLEXAMP_TASKS P80).
    private static func wholeLibrarySongs(sort: String?, most: Int, from all: [Item]) async throws -> (songs: [Item], total: Int, rows: Int)? {
        guard case .localAlbum? = all.first?.playable else { return try await plexSongs(sort: sort, most: most, from: all) }
        return await Task.detached {
            // A song's plays are what `play_events` records: playback writes no others.
            let plays = MediaLibraryStore.shared.localSongPlayTotals()
            let songs = MediaLibrary.shared.tracksSnapshot.map { t in
                let total = plays[t.url.absoluteString]
                return Item.song(t.toTrack(), year: t.year, rating: t.rating ?? -1, plays: .init(count: total?.count ?? 0, last: total?.last), added: t.dateAdded.timeIntervalSince1970)
            }
            return (leadingSongs(songs, sort: sort, most: most), songs.count, songs.count)
        }.value
    }

    /// The first `most` of a library's songs in the order `sort` names, title order when it names none: the songs are cut before a list sorts them.
    nonisolated static func leadingSongs(_ songs: [Item], sort: String?, most: Int) -> [Item] {
        Array(sorted(songs, by: sort ?? "title").prefix(most))
    }

    /// One kind of entry of one thing, from the albums at hand; nil where that can't be had: only Plex's styles and moods are (`plexTags`).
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
            albums = pick.kind == .album ? [pick] : try await pick.fetchMembers?() ?? pick.members
        default: return nil
        }
        switch kind {
        case "albums": return albums
        case "artists": return groups(.artist, albums) { $0.artist }
        case "genres": return groups(.tag, albums) { $0.genre ?? "" }
        case "tracks": return try await Item.songs(of: albums, most: most)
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
            .sorted { LibraryTextSorter.areInOrder($0.title, $1.title, ascending: true) }
    }

    private static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    /// The order of a list that names none, as in Plexamp 5.1.0-beta.6: titles, an artist's newest albums first, and the rest as they
    /// come (an album's songs, and groups, which are in order already).
    private static func order(of kind: String, by: String, pick: Item?) -> String? {
        let isArtist = by == "artist" || by == "picked" && pick?.kind == .artist
        switch kind {
        case "albums": return isArtist ? "newest" : "title"
        case "tracks": return isArtist || by.isEmpty ? "title" : nil
        default: return nil
        }
    }

    nonisolated static func sorted(_ items: [Item], by sort: String?) -> [Item] {
        switch sort {
        case "added": return items.sorted { $0.added > $1.added }
        case "title":
            return items.sorted { a, b in
                LibraryTextSorter.compare(a.sortTitle ?? LibraryTextSorter.normalized(a.title), b.sortTitle ?? LibraryTextSorter.normalized(b.title), ignoreLeadingArticles: false) == .orderedAscending
            }
        // One without a year comes first, as in Plexamp.
        case "year": return items.sorted { ($0.year ?? 0) < ($1.year ?? 0) }
        case "newest":
            // Newest year first; a year's items keep the title order they came in, which their offsets record.
            return sorted(items, by: "title").enumerated().sorted { a, b in
                let (x, y) = (a.element.year ?? 0, b.element.year ?? 0)
                return x != y ? x > y : a.offset < b.offset
            }.map(\.element)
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
