import AppKit
import NullPlayerCore

/// What Plexamp's Related tab finds for the playing song, as a skin's repeats draw it (skins.md § `repeat`): `similarTracks`, the
/// songs that sound like it, and `relatedTracks`, a row of songs by its artist and by each artist like that one.
/// Only a Plex server knows either; `discoverTracks`, from outside the library, stays empty.
@MainActor
final class PlexampSkinRelated {
    typealias Item = PlexampSkinLibrary.Item
    struct Found {
        var similar: [(item: Item, similarity: Int)] = []
        /// A row an artist, the playing one's first.
        var rows: [[Item]] = []
    }

    /// Whether the worn skin reads any (`PlexampSkin.readsRecommendations`): for no other is the server asked.
    var isRead = false
    /// The entries the last frame drew of each list, whose covers are wanted.
    var drawn: [String: Range<Int>] = [:]
    private(set) var inView: [Track] = []
    private(set) var lookup: Task<Void, Never>?
    private var track: Track?
    private var retryAt: Date?
    private var items: [String: [Item]] = [:]
    private var lists: [String: PlexampLibraryList] = [:]
    private var rows: [Int] = []
    /// The songs the listener has queued from a list, which say so from then on.
    private var added: Set<String> = []
    private let ask: @MainActor (Track) async throws -> Found

    init(ask: @escaping @MainActor (Track) async throws -> Found = PlexampSkinRelated.find) { self.ask = ask }
    isolated deinit { lookup?.cancel() }

    /// Looks again at each song, and a while after a server didn't answer.
    func follow(_ now: Track?, onChange: (() -> Void)?) {
        guard isRead else { return }
        guard now?.id != track?.id || retryAt.map({ $0 <= Date() }) == true else { return }
        lookup?.cancel()
        (track, retryAt, items, lists, rows, lookup) = (now, nil, [:], [:], [], nil)
        guard let now else { return }
        lookup = Task { [weak self, ask] in
            do {
                let found = try await ask(now)
                guard !Task.isCancelled else { return }
                self?.hold(found, for: now)
            } catch {
                guard !Task.isCancelled else { return }
                self?.retryAt = Date(timeIntervalSinceNow: 60)
            }
            onChange?()
        }
    }

    private func hold(_ found: Found, for playing: Track) {
        func put(_ name: String, _ held: [Item], similarity: [Int] = []) {
            items[name] = held
            lists[name] = PlexampLibraryList(state: held.isEmpty ? .empty : .ready, entries: held.enumerated().map { i, item in
                var e = item.entry
                e.duration = item.track?.duration ?? 0
                e.similarity = similarity.isEmpty ? -1 : similarity[i]
                e.added = added.contains(item.id)
                (e.sameAlbum, e.sameArtist) = (!e.album.isEmpty && e.album == playing.album, !e.artist.isEmpty && e.artist == playing.artist)
                return e
            })
        }
        put(PlexampNode.recommendation("similarTracks"), found.similar.map(\.item), similarity: found.similar.map(\.similarity))
        // Without a `group`, one song of each row, as the tab shows its cards.
        let held = found.rows.filter { !$0.isEmpty }
        put(PlexampNode.recommendation("relatedTracks"), held.map { $0[0] })
        for (i, row) in held.enumerated() { put(PlexampNode.recommendation("relatedTracks", group: i), row) }
        rows = held.map(\.count)
    }

    /// Gives the frame its lists, with the covers in view.
    func show(_ content: inout PlexampSkinContent, cover: (Track) -> CGImage?) {
        inView = []
        for (name, held) in items {
            for i in (drawn[name] ?? 0..<0).clamped(to: 0..<held.count) {
                guard let track = held[i].track else { continue }
                inView.append(track)
                let image = cover(track)
                if lists[name]?.entries[i].cover !== image { lists[name]?.entries[i].cover = image }
            }
        }
        content.lists.merge(lists) { $1 }
        content.relatedRows = rows
    }

    /// Does what an entry's key says; false for one that isn't a recommendation's. Its `play` adds to the queue, as a tap in the tab does.
    func perform(_ key: String, on list: String, _ index: Int, id: String) -> Bool {
        guard let held = items[list] else { return false }
        // A press held while another song began is for an entry that has gone.
        guard held.indices.contains(index), held[index].id == id, let track = held[index].track else { return true }
        switch key {
        case "play", "addToQueue", "playNext":
            (key == "playNext" ? TrackVerb.playNext : .addToQueue).run({ [track] })
            noteAdded(id)
        case "menu":
            let menu = NSMenu()
            TrackVerb.addMenuItems(to: menu) { [track] }
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        case "open": WindowManager.shared.showInMediaLibrary(track, album: true)
        default: return false
        }
        return true
    }

    func noteAdded(_ id: String) {
        added.insert(id)
        for (name, held) in items { for (i, item) in held.enumerated() where item.id == id { lists[name]?.entries[i].added = true } }
    }

    // MARK: - The server

    private static let mostSimilar = 50, mostArtists = 12, mostOfArtist = 10

    /// What the playing song's Plex server finds; nothing for a song of another source or server.
    static func find(_ track: Track) async throws -> Found {
        guard let key = track.plexRatingKey, PlexampSkinOwners.isReachable(track) else { return Found() }
        guard let client = PlexManager.shared.serverClient, let library = PlexManager.shared.currentLibrary?.id else { throw URLError(.notConnectedToInternet) }
        func item(_ song: PlexTrack) -> Item? {
            PlexManager.shared.convertToTrack(song).map {
                .song($0, year: song.parentYear, rating: song.userRating.map { Int($0) } ?? -1, plays: .init(count: song.viewCount ?? 0, last: song.lastViewedAt))
            }
        }
        async let near = client.fetchTracks(similarTo: key, limit: mostSimilar)
        let artist = try await client.fetchTrackDetails(trackID: key)?.grandparentKey?.plexItemID
        var artists: [String] = []
        if let artist { artists = [artist] + (try await client.fetchArtists(similarTo: artist, limit: mostArtists)).map(\.id).filter { $0 != artist } }
        let songs = try await withThrowingTaskGroup(of: (Int, [PlexTrack]).self) { group in
            for (i, id) in artists.enumerated() { group.addTask { (i, try await client.fetchPopularTracks(artistID: id, libraryID: library, limit: mostOfArtist)) } }
            return try await group.reduce(into: [Int: [PlexTrack]]()) { $0[$1.0] = $1.1 }
        }
        return Found(similar: try await near.compactMap { song, distance in item(song).map { ($0, similarity(distance)) } },
                     // Each row in another order every time, as the tab has them.
                     rows: artists.indices.map { (songs[$0] ?? []).filter { $0.id != key }.shuffled().compactMap(item) })
    }

    /// A distance as the tab's percentage.
    static func similarity(_ distance: Double?) -> Int { distance.map { Int(((1 - min(1, max(0, $0))) * 100).rounded()) } ?? -1 }
}
