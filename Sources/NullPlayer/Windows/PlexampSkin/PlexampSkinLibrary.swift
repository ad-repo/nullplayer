import AppKit
import NullPlayerCore

/// Fills the library lists a skin asks for (`PlexampListRequest`) from the library the browser shows, and does what an entry's
/// key says.
@MainActor
final class PlexampSkinLibrary {
    /// The worn skin's lists; another skin's start over, but not the library they are made from.
    var requests: [String: PlexampListRequest] = [:] {
        didSet { if requests != oldValue { forgetLists() } }
    }
    /// The lists the last frame read, those the listener scrolls, and the entries it drew of each.
    var asked: Set<String> = []
    var browsed: Set<String> = []
    /// And those that begin at the one playing.
    var startsAtCurrent: Set<String> = []
    var drawn: [String: Range<Int>] = [:]
    /// Tracks standing for the albums whose covers show, which the host keeps.
    private(set) var inView: [Track] = []

    var source: LibraryBrowserSource?
    /// The library within `source` that the lists came from: picking another one in the browser keeps the source.
    var sourceLibrary: String?
    var sourceReadAt = Date.distantPast
    private var playing: Playing?
    private var library: Task<[Item], Error>?
    var lists: [String: PlexampLibraryList] = [:]
    var items: [String: [Item]] = [:]
    /// The entries the listener went into, the last the picked one, and the one picked last, whose words and cover stay as its page leaves.
    var picks: [Pick] = []
    var lastPicked: Item?
    /// The worn skin's screens, and how each stands.
    var screenRequests: [String: PlexampScreenRequest] = [:] {
        didSet { if screenRequests != oldValue { forgetLists(); (screens, opensOn, opensHeld) = ([:], nil, nil) } }
    }
    var screens: [String: PlexampScreen] = [:]
    /// The screen that is still to open on an entry, and whether its `opensWhen` held last.
    var opensOn: String?
    var opensHeld: Bool?
    private var screensMovedAt = Date()
    /// What each list was made for: another artist or album makes it another list.
    private var madeFor: [String: String] = [:]
    private var loads: [String: Task<Void, Never>] = [:]
    /// The lists taking more songs (`readOn`).
    private var reading: Set<String> = []
    /// The load that replaces each list, until it ends: no page is read for a list meanwhile, as it would extend the list it replaces.
    private var replacing: [String: UUID] = [:]
    /// How many of a browsed Plex list's server rows are read, where its next page starts: a row with no stream is no song.
    private var serverRows: [String: Int] = [:]
    var covered: [String: Range<Int>] = [:]
    /// Whether the worn skin shows what the Related tab finds (`PlexampSkin.readsRecommendations`): for no other is the server asked.
    var readsRecommendations = false
    /// Whether it shows the artists' pictures of entries (`PlexampSkin.readsArtistPicture`).
    var readsArtistPicture = false
    /// Finds a song's recommendations (`findRecommendations`); a test puts another in.
    var findRecommendations: @MainActor (Track) async throws -> Recommendations = PlexampSkinLibrary.find
    /// The song the recommendations are for, and their lookup, which a failed one tries again after `recommendationRetryAt`.
    var recommendedFor: Track?
    var recommendationLookup: Task<Void, Never>?
    var recommendationRetryAt: Date?
    /// The songs the listener has queued from a recommendation, which say so from then on (`added`).
    var queuedRecommendations: Set<String> = []
    /// The most a list that isn't browsed holds.
    nonisolated static let most = 200
    /// How many of a whole library's songs one that is browsed holds at first, and takes more as the listener nears their end.
    private static let songPage = 5000, songsAhead = 500
    /// When the library changed, until its lists have been made again (`libraryDidChange`).
    var changedAt: Date?
    /// A change is waited out this long, as a scan makes many.
    static let settles: TimeInterval = 2
    private var observers: [NSObjectProtocol] = []

    init() {
        observers = [(MediaLibrary.libraryDidChangeNotification, false), (PlexManager.libraryContentDidPreloadNotification, true)].map { name, isPlex in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.libraryDidChange(isPlex: isPlex) }
            }
        }
    }

    /// Notes that the music folder's library, or Plex's, isn't what the lists were made from.
    private func libraryDidChange(isPlex: Bool) {
        switch source {
        case .plex?: guard isPlex else { return }      // a Plex server's lists hear of Plex's library only
        case .local?: guard !isPlex else { return }    // a folder's lists hear of the music folder's only
        default: return                                // no source, or one with no library to change
        }
        changedAt = Date()
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        library?.cancel()
        loads.values.forEach { $0.cancel() }
        recommendationLookup?.cancel()
    }

    private func forgetLists() {
        loads.values.forEach { $0.cancel() }
        (loads, lists, items, madeFor, covered, inView, picks, lastPicked) = ([:], [:], [:], [:], [:], [], [], nil)
        (reading, changedAt, replacing, serverRows) = ([], nil, [:], [:])
        recommendationLookup?.cancel()
        // The recommendations went with the lists: the next song's are looked up again.
        (recommendedFor, recommendationLookup) = (nil, nil)
    }

    /// Loads the lists something reads, once each and again when they would be others.
    func follow(_ track: Track?, onChange: (() -> Void)?) {
        guard !requests.isEmpty || readsRecommendations else { return }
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
        followRecommendations(track, onChange: onChange)
        let now = track.map { Playing($0) }
        if now != playing {
            playing = now
            for (name, held) in items { lists[name]?.current = Self.place(of: now, in: held) ?? -1 }
        }
        guard hasLibrary else { return }
        if let changed = changedAt, Date().timeIntervalSince(changed) > Self.settles {
            changedAt = nil
            library?.cancel()
            library = nil
            // What they hold stays until they are made again; one whose pick has gone, until it is asked for again.
            for (name, made) in madeFor {
                let now = requests[name].flatMap(key).map { $0 + (browsed.contains(name) ? "|whole" : "") }
                if now == made { start(name, onChange) } else {
                    loads[name]?.cancel()
                    reading.remove(name)
                    replacing[name] = nil
                    madeFor[name] = nil
                }
            }
        }
        let opensList = upScreen.flatMap { screenRequests[$0]?.opens }
        for name in asked.union(opensList.map { [$0] } ?? []) {
            guard let request = requests[name] else { continue }
            guard let of = key(request) else {
                // Of a pick that isn't made: what it held stays as its page leaves.
                if lists[name] == nil { lists[name] = PlexampLibraryList(state: .loading) }
                continue
            }
            // One that is browsed holds more.
            let key = of + (browsed.contains(name) ? "|whole" : "")
            guard madeFor[name] != key else { continue }
            (madeFor[name], covered[name]) = (key, nil)
            // The items go with the list: until the load ends, show must not index the list's entries with them.
            (items[name], lists[name]) = (nil, PlexampLibraryList(state: .loading))
            start(name, onChange)
        }
        for name in asked.intersection(browsed) { readOn(name, onChange) }
    }

    private func start(_ name: String, _ onChange: (() -> Void)?) {
        guard let request = requests[name] else { return }
        loads[name]?.cancel()
        reading.remove(name)
        let token = UUID()
        replacing[name] = token
        loads[name] = Task { [weak self] in
            await self?.load(name, request, onChange)
            if self?.replacing[name] == token { self?.replacing[name] = nil }
        }
    }

    /// Takes the next of a Plex library's songs once the listener nears the last one held.
    // ponytail: a list in random order stays at its first page, as the server shuffles each one anew.
    private func readOn(_ name: String, _ onChange: (() -> Void)?) {
        guard let request = requests[name], request.sort != "random", let held = items[name], held.first?.kind == .track, let source,
              let list = lists[name], let length = list.length, let row = serverRows[name], row < length, replacing[name] == nil, !reading.contains(name),
              let seen = drawn[name]?.upperBound, seen > held.count - Self.songsAhead else { return }
        reading.insert(name)
        loads[name] = Task { [weak self] in
            let more = try? await Self.plexSongs(sort: request.sort, offset: row, most: Self.songPage, from: self?.whole(source) ?? [])
            guard let self, !Task.isCancelled else { return }
            if let more, more.rows > 0 {
                let all = held + more.songs
                items[name] = all
                serverRows[name] = row + more.rows
                lists[name]?.entries += more.songs.map(\.entry)
                lists[name]?.length = more.total
                lists[name]?.current = Self.place(of: playing, in: all) ?? -1
            } else {
                // Asked again only after a while.
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
            }
            reading.remove(name)
            onChange?()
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

    /// What a list is made for, which makes it another list when it changes; nil for one only of a pick, with none made.
    private func key(_ request: PlexampListRequest) -> String? {
        let now = playing ?? Playing(album: "", artist: "")
        func part(_ by: String) -> String? {
            switch by {
            case "picked": return request.of.lazy.compactMap { Self.pick(for: $0, in: self.picks.map(\.item)) }.first.map { "picked|" + $0.id }
            // Without its id a song's genre is all the list holds of it, so another song of it is the same list.
            case "track": return "\(by)|\(now.plexKey.isEmpty ? now.genre : now.plexKey)"
            default: return "\(by)|\(now.artist)|\(now.album)"
            }
        }
        if let similar = request.similar { return part(similar) }
        let parts = request.by.compactMap(part)
        return parts.isEmpty && !request.by.isEmpty ? nil : parts.joined(separator: "|")
    }

    /// How many of a whole library's songs the list takes: a folder's all of them, a browsed Plex list the page it has read on to.
    private func songLimit(of name: String, in source: LibraryBrowserSource) -> Int {
        if !browsed.contains(name) { return Self.most }
        if source == .local { return .max }
        return max(Self.songPage, items[name]?.count ?? 0)
    }

    private func load(_ name: String, _ request: PlexampListRequest, _ onChange: (() -> Void)?) async {
        let playing = playing
        do {
            guard let source else { return }
            let made = try await Self.make(request, playing: playing, picks: picks.map(\.item), from: whole(source), songs: songLimit(of: name, in: source))
            guard !Task.isCancelled else { return }
            guard let made else {
                items[name] = nil
                lists[name] = PlexampLibraryList(state: .unavailable)
                onChange?()
                return
            }
            let held = browsed.contains(name) ? made.items : Array(made.items.prefix(Self.most))
            (items[name], covered[name], serverRows[name]) = (held, nil, made.rows)
            lists[name] = PlexampLibraryList(state: held.isEmpty ? .empty : .ready, entries: held.map(\.entry), length: made.total, current: Self.place(of: self.playing, in: held) ?? -1)
        } catch {
            guard !Task.isCancelled else { return }
            items[name] = nil
            lists[name] = PlexampLibraryList(state: .unavailable)
            onChange?()
            // Tried again after a while, soon for a server still connecting; a still skin at rest has to be woken for it.
            try? await Task.sleep(for: .seconds((error as? URLError)?.code == .notConnectedToInternet ? 3 : 30))
            guard !Task.isCancelled else { return }
            madeFor[name] = nil
        }
        onChange?()
    }

    private func whole(_ source: LibraryBrowserSource) async throws -> [Item] {
        let task = library ?? Task { try await Self.fetch(source) }
        library = task
        do { return try await task.value } catch {
            library = nil
            throw error
        }
    }

    // MARK: - Drawing

    /// Gives the frame its lists, with the covers in view; `cover` has one loaded and gives it once it is.
    func show(_ content: inout PlexampSkinContent, cover: (Track) -> CGImage?) {
        moveScreens()
        content.screens = screens
        guard !requests.isEmpty || readsRecommendations else { return }
        content.hasLibrary = hasLibrary
        inView = []
        if let last = lastPicked {
            content.picked = (picks.count, picks.last?.item.kind.rawValue ?? 0, last.pictures.reduce(nil as CGImage?) { $0 ?? cover($1) })
            content.fields.merge(["pickedTitle": last.title, "pickedArtist": last.artist, "pickedYear": last.year.map(String.init) ?? ""]) { $1 }
            inView += last.pictures
        }
        for name in lists.keys {
            let id = picks.first { $0.list == name }?.item.id
            lists[name]?.picked = id.flatMap { id in items[name]?.firstIndex { $0.id == id } } ?? -1
        }
        for (name, held) in items where asked.contains(name) || PlexampNode.isRecommendation(name) {
            let rows = (drawn[name] ?? 0..<0).clamped(to: 0..<held.count)
            for i in covered[name] ?? 0..<0 where !rows.contains(i) {
                lists[name]?.entries[i].cover = nil
                lists[name]?.entries[i].artistCover = nil
            }
            covered[name] = rows
            for i in rows {
                let pictures = held[i].pictures
                guard !pictures.isEmpty else { continue }
                inView += pictures
                let image = pictures.reduce(nil as CGImage?) { $0 ?? cover($1) }
                // Only when it changes: the drawn frame holds the list, so a write copies it.
                if lists[name]?.entries[i].cover !== image { lists[name]?.entries[i].cover = image }
                guard readsArtistPicture, let artist = held[i].artistTrack else { continue }
                inView.append(artist)
                let picture = cover(artist)
                if lists[name]?.entries[i].artistCover !== picture { lists[name]?.entries[i].artistCover = picture }
            }
        }
        content.lists = lists
    }

    /// Moves each screen on or off over its seconds.
    private func moveScreens() {
        let now = Date(), dt = now.timeIntervalSince(screensMovedAt)
        screensMovedAt = now
        for name in screens.keys { screens[name]?.move(dt, over: screenRequests[name]?.seconds ?? 0) }
    }

    // MARK: - Keys

    /// Does what the key of an entry says; false for one that isn't an entry's.
    func perform(_ key: String, on list: String, _ index: Int, id: String) -> Bool {
        guard ["open", "play", "playNext", "addToQueue", "menu", "pick"].contains(key) else { return false }
        // A press held across a reload is for the entry it was pressed on; if that has gone, it does nothing.
        guard let item = items[list].flatMap({ $0.indices.contains(index) ? $0[index] : nil }), item.id == id else { return true }
        // A recommendation's play queues it, as a tap in the Related tab does, and it says so from then on.
        let recommended = PlexampNode.isRecommendation(list), verb = recommended && key == "play" ? "addToQueue" : key
        guard perform(verb, on: item, in: list) else { return false }
        if recommended, verb == "addToQueue" || verb == "playNext" { noteQueued(item) }
        return true
    }

    // MARK: - Sources

    /// Every album of a source; throws while its server isn't connected, as it is tried again.
    private static func fetch(_ source: LibraryBrowserSource) async throws -> [Item] {
        func connected(_ isConnected: Bool) throws { if !isConnected { throw URLError(.notConnectedToInternet) } }
        switch source {
        case .radio, .youtube: return []
        case .local:
            return await Task.detached {
                let store = MediaLibraryStore.shared, ratings = store.albumRatings(), plays = store.localAlbumPlayTotals()
                return store.albumSummaries(limit: .max, offset: 0, sort: .dateAddedDesc).enumerated().map { i, a in
                    let album = NullPlayer.Album(id: a.id, name: a.name, artist: a.artist, year: a.year, tracks: [])
                    let track = store.tracksForAlbum(a.id).first?.toTrack(), total = plays[a.id]
                    return Item(id: a.id, title: a.name, artist: albumArtist(a.artist, track), year: a.year, tracks: a.trackCount, rating: ratings[a.id] ?? -1,
                                 plays: PlexampPlays(count: total?.count ?? 0, last: total?.last), added: Double(-i), genre: track?.genre, playable: .localAlbum(album), track: track)
                }
            }.value
        case .plex(let server):
            let manager = PlexManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server && manager.currentLibrary != nil)
            let all = manager.isContentPreloaded && !manager.cachedAlbums.isEmpty ? manager.cachedAlbums : try await manager.fetchAllAlbums()
            return all.map { a in
                Item(id: a.id, title: a.title, artist: a.parentTitle ?? "", year: a.year, tracks: a.trackCount,
                      rating: a.userRating.map { Int($0.rounded()) } ?? -1, plays: .init(count: a.viewCount ?? 0, last: a.lastViewedAt), added: a.addedAt?.timeIntervalSince1970 ?? 0,
                      genre: a.genre, playable: .plexAlbum(a), sortTitle: a.titleSort ?? a.title,
                      track: standIn(a.title, a.parentTitle) { .init(url: $0, title: $1, artist: $2, album: $1, plexRatingKey: a.id, plexServerId: server, artworkThumb: a.thumb) })
            }
        case .subsonic(let server):
            let manager = SubsonicManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server)
            return try await manager.fetchAlbums().map { a in
                Item(id: a.id, title: a.name, artist: a.artist ?? "", year: a.year, tracks: a.songCount, rating: a.userRating.map { $0 * 2 } ?? -1,
                      plays: .init(count: a.playCount ?? 0), added: a.created?.timeIntervalSince1970 ?? 0, genre: a.genre, playable: .subsonicAlbum(a),
                      track: standIn(a.name, a.artist) { .init(url: $0, title: $1, artist: $2, album: $1, subsonicId: a.id, subsonicServerId: server, artworkThumb: a.coverArt) })
            }
        case .jellyfin(let server):
            let manager = JellyfinManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server)
            return try await manager.fetchAlbums().map { a in
                Item(id: a.id, title: a.name, artist: a.artist ?? "", year: a.year, tracks: a.songCount, rating: -1,
                      plays: .init(count: a.playCount ?? 0), added: a.created?.timeIntervalSince1970 ?? 0, genre: a.genre, playable: .jellyfinAlbum(a),
                      track: standIn(a.name, a.artist) { .init(url: $0, title: $1, artist: $2, album: $1, jellyfinId: a.id, jellyfinServerId: server, artworkThumb: a.artworkItemId) })
            }
        case .emby(let server):
            let manager = EmbyManager.shared
            try connected(manager.serverClient != nil && manager.currentServer?.id == server)
            return try await manager.fetchAlbums().map { a in
                Item(id: a.id, title: a.name, artist: a.artist ?? "", year: a.year, tracks: a.songCount, rating: -1,
                      plays: .init(count: a.playCount ?? 0), added: a.created?.timeIntervalSince1970 ?? 0, genre: a.genre, playable: .embyAlbum(a),
                      track: standIn(a.name, a.artist) { .init(url: $0, title: $1, artist: $2, album: $1, embyId: a.id, embyServerId: server, artworkThumb: a.primaryImageItemId ?? a.id) })
            }
        }
    }

    /// A server album as a track, for its cover and its names: it is never played.
    private static func standIn(_ title: String, _ artist: String?, _ make: (URL, String, String?) -> Track) -> Track {
        make(URL(string: "nullplayer-album:")!, title, artist)
    }
}
