import AppKit
import NullPlayerCore

/// Fills the library lists a skin asks for (`PlexampListRequest`) from the library the browser shows, and does what an entry's
/// key says.
// ponytail: albums only, and a whole library is fetched once per source, so an album added since waits for the next launch or
// source; artists, tracks, styles, genres and moods, `picked` and `played` are P62's.
@MainActor
final class PlexampSkinLibrary {
    /// An album of any source.
    struct Album {
        let id: String, title: String, artist: String
        let year: Int?
        let tracks: Int, rating: Int
        let plays: PlexampPlays
        /// Larger is later.
        let added: Double
        let playable: LibraryPlayable
        /// A track that stands for it, which has its cover and its place in the browser; made with the album, off the main thread.
        let track: Track?
    }

    /// The worn skin's lists; another skin's start over, but not the library they are made from.
    var requests: [String: PlexampListRequest] = [:] {
        didSet { if requests != oldValue { forgetLists() } }
    }
    /// The lists the last frame read, those the listener scrolls, and the entries it drew of each.
    var asked: Set<String> = []
    var browsed: Set<String> = []
    var drawn: [String: Range<Int>] = [:]
    /// Tracks standing for the albums whose covers show, which the host keeps.
    private(set) var inView: [Track] = []

    var source: LibraryBrowserSource?
    /// The library within `source` that the lists came from: picking another one in the browser keeps the source.
    var sourceLibrary: String?
    var sourceReadAt = Date.distantPast
    private var playing: (title: String, artist: String)?
    private var library: Task<[Album], Error>?
    var lists: [String: PlexampLibraryList] = [:]
    var albums: [String: [Album]] = [:]
    /// What each list was made for: another artist or album makes it another list.
    private var madeFor: [String: String] = [:]
    private var loads: [String: Task<Void, Never>] = [:]
    private var covered: [String: Range<Int>] = [:]
    /// The most a list that isn't browsed holds.
    private static let most = 200

    isolated deinit {
        library?.cancel()
        loads.values.forEach { $0.cancel() }
    }

    private func forgetLists() {
        loads.values.forEach { $0.cancel() }
        (loads, lists, albums, madeFor, covered, inView) = ([:], [:], [:], [:], [:], [])
    }

    /// Loads the lists something reads, once each and again when they would be others.
    func follow(_ track: Track?, onChange: (() -> Void)?) {
        guard !requests.isEmpty else { return }
        // Read from the defaults, so not every frame.
        if Date().timeIntervalSince(sourceReadAt) > 1 {
            sourceReadAt = Date()
            let now = LibraryBrowserSource.restored(), nowLibrary = Self.libraryID(of: now)
            if now != source || nowLibrary != sourceLibrary {
                library?.cancel()
                (source, sourceLibrary, library) = (now, nowLibrary, nil)
                forgetLists()
            }
        }
        let now = track.map { (title: $0.album ?? "", artist: $0.artist ?? "") }
        if now?.title != playing?.title || now?.artist != playing?.artist {
            playing = now
            for (name, held) in albums { lists[name]?.current = Self.place(of: now, in: held) ?? -1 }
        }
        guard hasLibrary else { return }
        for name in asked {
            guard let request = requests[name] else { continue }
            // One that is browsed holds more.
            let key = self.key(request) + (browsed.contains(name) ? "|whole" : "")
            guard madeFor[name] != key else { continue }
            (madeFor[name], covered[name]) = (key, nil)
            // The albums go with the list: until the load ends, show must not index the list's entries with them.
            (albums[name], lists[name]) = (nil, PlexampLibraryList(state: .loading))
            loads[name]?.cancel()
            loads[name] = Task { [weak self] in await self?.load(name, request, onChange) }
        }
    }

    private var hasLibrary: Bool { source.map { $0 != .radio && $0 != .youtube } ?? false }

    /// The library or music folder a source's albums come from, which the browser changes without the source.
    private static func libraryID(of source: LibraryBrowserSource) -> String? {
        switch source {
        case .plex: return PlexManager.shared.currentLibrary?.id
        case .subsonic: return SubsonicManager.shared.currentMusicFolder?.id
        case .jellyfin: return JellyfinManager.shared.currentMusicLibrary?.id
        case .emby: return EmbyManager.shared.currentMusicLibrary?.id
        default: return nil
        }
    }

    private func key(_ request: PlexampListRequest) -> String {
        if let similar = request.similar { return "\(similar)|\(playing?.artist ?? "")|\(playing?.title ?? "")" }
        return request.by.isEmpty ? "" : "by|\(playing?.artist ?? "")|\(playing?.title ?? "")"
    }

    private func load(_ name: String, _ request: PlexampListRequest, _ onChange: (() -> Void)?) async {
        let playing = playing
        do {
            guard let source else { return }
            let made = try await Self.make(request, playing: playing, from: whole(source))
            guard !Task.isCancelled else { return }
            guard let made else {
                albums[name] = nil
                lists[name] = PlexampLibraryList(state: .unavailable)
                onChange?()
                return
            }
            let held = browsed.contains(name) ? made : Array(made.prefix(Self.most))
            albums[name] = held
            lists[name] = PlexampLibraryList(state: held.isEmpty ? .empty : .ready, entries: held.map {
                .init(id: $0.id, title: $0.title, artist: $0.artist, year: $0.year, tracks: $0.tracks, rating: $0.rating, plays: $0.plays)
            }, current: Self.place(of: self.playing, in: held) ?? -1)
        } catch {
            guard !Task.isCancelled else { return }
            albums[name] = nil
            lists[name] = PlexampLibraryList(state: .unavailable)
            onChange?()
            // Tried again after a while, soon for a server still connecting; a still skin at rest has to be woken for it.
            try? await Task.sleep(for: .seconds((error as? URLError)?.code == .notConnectedToInternet ? 3 : 30))
            guard !Task.isCancelled else { return }
            madeFor[name] = nil
        }
        onChange?()
    }

    private func whole(_ source: LibraryBrowserSource) async throws -> [Album] {
        let task = library ?? Task { try await Self.fetch(source) }
        library = task
        do { return try await task.value } catch {
            library = nil
            throw error
        }
    }

    // MARK: - What a list holds

    /// The entries of a list; nil for a kind that can't be had here.
    static func make(_ request: PlexampListRequest, playing: (title: String, artist: String)?, from all: [Album]) async throws -> [Album]? {
        guard request.of.contains("albums") else { return nil }
        let current = place(of: playing, in: all).map { all[$0] }
        if let similar = request.similar {
            guard similar == "album", let current, case .plexAlbum = current.playable,
                  let client = PlexManager.shared.serverClient else { return nil }
            let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return try await client.fetchAlbums(similarTo: current.id, limit: most).compactMap { byID[$0.id] }
        }
        guard !request.by.isEmpty else { return sorted(all, by: request.sort) }
        guard request.by.contains("artist") else { return nil }
        // The album's artist, as a song's own can name a guest.
        guard let artist = current?.artist ?? playing?.artist, !artist.isEmpty else { return [] }
        return sorted(all.filter { $0.artist.caseInsensitiveCompare(artist) == .orderedSame }, by: request.sort)
    }

    static func sorted(_ albums: [Album], by sort: String?) -> [Album] {
        switch sort {
        case "added": return albums.sorted { $0.added > $1.added }
        case "title": return albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case "year": return albums.sorted { ($0.year ?? .max) < ($1.year ?? .max) }
        case "rating": return albums.sorted { $0.rating > $1.rating }
        case "plays": return albums.sorted { $0.plays.count > $1.plays.count }
        case "played": return albums.sorted { $0.plays.last ?? .distantPast > $1.plays.last ?? .distantPast }
        case "random": return albums.shuffled()
        default: return albums
        }
    }

    /// An album's artist: its album-artist tag, else the artist of the track that stands for it (local files often have no album-artist tag).
    nonisolated static func albumArtist(_ tagged: String?, _ track: Track?) -> String {
        if let tagged, !tagged.isEmpty { return tagged }
        return track?.artist ?? ""
    }

    /// Where the playing album is: one of its name by its artist, else the only one of its name.
    static func place(of playing: (title: String, artist: String)?, in albums: [Album]) -> Int? {
        guard let playing, !playing.title.isEmpty else { return nil }
        let named = albums.indices.filter { albums[$0].title.caseInsensitiveCompare(playing.title) == .orderedSame }
        return named.first { albums[$0].artist.caseInsensitiveCompare(playing.artist) == .orderedSame } ?? (named.count == 1 ? named[0] : nil)
    }

    // MARK: - Drawing

    /// Gives the frame its lists, with the covers in view; `cover` has one loaded and gives it once it is.
    func show(_ content: inout PlexampSkinContent, cover: (Track) -> CGImage?) {
        guard !requests.isEmpty else { return }
        content.hasLibrary = hasLibrary
        inView = []
        for (name, held) in albums where asked.contains(name) {
            let rows = (drawn[name] ?? 0..<0).clamped(to: 0..<held.count)
            for i in covered[name] ?? 0..<0 where !rows.contains(i) { lists[name]?.entries[i].cover = nil }
            covered[name] = rows
            for i in rows {
                guard let track = held[i].track else { continue }
                inView.append(track)
                let image = cover(track)
                // Only when it changes: the drawn frame holds the list, so a write copies it.
                if lists[name]?.entries[i].cover !== image { lists[name]?.entries[i].cover = image }
            }
        }
        content.lists = lists
    }

    // MARK: - Keys

    /// Does what the key of an entry says (language.md § *The library*); false for one that isn't an entry's.
    func perform(_ key: String, on list: String, _ index: Int, id: String) -> Bool {
        guard ["open", "play", "playNext", "addToQueue", "menu"].contains(key) else { return false }
        // A press held across a reload is for the album it was pressed on; if that has gone, it does nothing.
        guard let album = albums[list].flatMap({ $0.indices.contains(index) ? $0[index] : nil }), album.id == id else { return true }
        switch key {
        case "open":
            if let track = album.track { WindowManager.shared.showInMediaLibrary(track, album: true) }
        case "play": TrackVerb.playAndReplaceQueue.run(album.playable)
        case "playNext": TrackVerb.playNext.run(album.playable)
        case "addToQueue": TrackVerb.addToQueue.run(album.playable)
        case "menu":
            let menu = NSMenu()
            TrackVerb.addMenuItems(to: menu, for: album.playable)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        default: break
        }
        return true
    }

    // MARK: - Sources

    /// A local album's history from its tracks: all their plays, and the latest.
    nonisolated static func localPlays(_ tracks: [LibraryTrack]) -> PlexampPlays {
        PlexampPlays(count: tracks.reduce(0) { $0 + $1.playCount }, last: tracks.compactMap(\.lastPlayed).max())
    }

    /// Every album of a source; throws while its server isn't connected, as it is tried again.
    private static func fetch(_ source: LibraryBrowserSource) async throws -> [Album] {
        func connected(_ isConnected: Bool) throws { if !isConnected { throw URLError(.notConnectedToInternet) } }
        switch source {
        case .radio, .youtube: return []
        case .local:
            return await Task.detached {
                let store = MediaLibraryStore.shared, ratings = store.albumRatings()
                return store.albumSummaries(limit: .max, offset: 0, sort: .dateAddedDesc).enumerated().map { i, a in
                    let album = NullPlayer.Album(id: a.id, name: a.name, artist: a.artist, year: a.year, tracks: [])
                    let tracks = store.tracksForAlbum(a.id), track = tracks.first?.toTrack()
                    return Album(id: a.id, title: a.name, artist: albumArtist(a.artist, track), year: a.year, tracks: a.trackCount, rating: ratings[a.id] ?? -1,
                                 plays: localPlays(tracks), added: Double(-i), playable: .localAlbum(album), track: track)
                }
            }.value
        case .plex(let server):
            let manager = PlexManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server && manager.currentLibrary != nil)
            let all = manager.isContentPreloaded && !manager.cachedAlbums.isEmpty ? manager.cachedAlbums : try await manager.fetchAllAlbums()
            return all.map { a in
                Album(id: a.id, title: a.title, artist: a.parentTitle ?? "", year: a.year, tracks: a.trackCount,
                      rating: a.userRating.map { Int($0.rounded()) } ?? -1, plays: .init(count: a.viewCount ?? 0, last: a.lastViewedAt), added: a.addedAt?.timeIntervalSince1970 ?? 0,
                      playable: .plexAlbum(a),
                      track: standIn(a.title, a.parentTitle) { .init(url: $0, title: $1, artist: $2, album: $1, plexRatingKey: a.id, plexServerId: server, artworkThumb: a.thumb) })
            }
        case .subsonic(let server):
            let manager = SubsonicManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server)
            return try await manager.fetchAlbums().map { a in
                Album(id: a.id, title: a.name, artist: a.artist ?? "", year: a.year, tracks: a.songCount, rating: a.userRating.map { $0 * 2 } ?? -1,
                      plays: .init(count: a.playCount ?? 0), added: a.created?.timeIntervalSince1970 ?? 0, playable: .subsonicAlbum(a),
                      track: standIn(a.name, a.artist) { .init(url: $0, title: $1, artist: $2, album: $1, subsonicId: a.id, subsonicServerId: server, artworkThumb: a.coverArt) })
            }
        case .jellyfin(let server):
            let manager = JellyfinManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server)
            return try await manager.fetchAlbums().map { a in
                Album(id: a.id, title: a.name, artist: a.artist ?? "", year: a.year, tracks: a.songCount, rating: -1,
                      plays: .init(count: a.playCount ?? 0), added: a.created?.timeIntervalSince1970 ?? 0, playable: .jellyfinAlbum(a),
                      track: standIn(a.name, a.artist) { .init(url: $0, title: $1, artist: $2, album: $1, jellyfinId: a.id, jellyfinServerId: server, artworkThumb: a.artworkItemId) })
            }
        case .emby(let server):
            let manager = EmbyManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server)
            return try await manager.fetchAlbums().map { a in
                Album(id: a.id, title: a.name, artist: a.artist ?? "", year: a.year, tracks: a.songCount, rating: -1,
                      plays: .init(count: a.playCount ?? 0), added: a.created?.timeIntervalSince1970 ?? 0, playable: .embyAlbum(a),
                      track: standIn(a.name, a.artist) { .init(url: $0, title: $1, artist: $2, album: $1, embyId: a.id, embyServerId: server, artworkThumb: a.primaryImageItemId ?? a.id) })
            }
        }
    }

    /// A server album as a track, for its cover and its names: it is never played.
    private static func standIn(_ title: String, _ artist: String?, _ make: (URL, String, String?) -> Track) -> Track {
        make(URL(string: "nullplayer-album:")!, title, artist)
    }
}
