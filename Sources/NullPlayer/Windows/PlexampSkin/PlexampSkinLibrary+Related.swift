import Foundation
import NullPlayerCore

/// The Related tab's lists (`similarTracks`, `relatedTracks`, as a skin's repeats draw them, skins.md § `repeat`): what the playing
/// song's Plex server finds. Only a Plex server knows either; `discoverTracks`, from outside the library, stays empty.
extension PlexampSkinLibrary {
    /// The songs that sound like the playing one, the nearest first with how alike they are, and a row of songs by each artist like
    /// its own, the playing one's first.
    struct Recommendations {
        var similar: [(item: Item, similarity: Int)] = []
        var rows: [[Item]] = []
    }

    /// As many as the tab shows: songs alike, artists alike, and songs of the playing artist and of each other one (measured in
    /// Plexamp 5.1.0-beta.6, `probes/related.json`).
    private static let mostSimilar = 12, mostArtists = 4, mostOfPlaying = 10, mostOfOther = 5

    /// Looks the playing song's recommendations up again when it changes, and a while after a server didn't answer.
    func followRecommendations(_ track: Track?, onChange: (() -> Void)?) {
        guard readsRecommendations else { return }
        guard track?.id != recommendedFor?.id || recommendationRetryAt.map({ $0 <= Date() }) == true else { return }
        recommendationLookup?.cancel()
        (recommendedFor, recommendationRetryAt, recommendationLookup) = (track, nil, nil)
        for name in Array(items.keys) where PlexampNode.isRecommendation(name) { (items[name], lists[name]) = (nil, nil) }
        guard let track else { return }
        let find = findRecommendations
        recommendationLookup = Task { [weak self] in
            do {
                let found = try await find(track)
                guard !Task.isCancelled else { return }
                self?.holdRecommendations(found, for: track)
            } catch {
                guard !Task.isCancelled else { return }
                self?.recommendationRetryAt = Date(timeIntervalSinceNow: 60)
            }
            onChange?()
        }
    }

    private func holdRecommendations(_ found: Recommendations, for playing: Track) {
        func put(_ name: String, _ held: [(item: Item, similarity: Int)]) {
            (items[name], covered[name]) = (held.map(\.item), nil)
            lists[name] = PlexampLibraryList(state: held.isEmpty ? .empty : .ready, entries: held.map { item, similarity in
                var e = item.entry
                e.duration = item.track?.duration ?? 0
                e.similarity = similarity
                e.added = queuedRecommendations.contains(Self.queueKey(item))
                (e.sameAlbum, e.sameArtist) = (!e.album.isEmpty && e.album == playing.album, !e.artist.isEmpty && e.artist == playing.artist)
                return e
            })
        }
        put(PlexampNode.recommendation("similarTracks"), found.similar)
        // Without a `group`, one song of each row, as the tab shows its cards; then each row by its number.
        let rows = found.rows.filter { !$0.isEmpty }
        put(PlexampNode.recommendation("relatedTracks"), rows.map { ($0[0], -1) })
        for (i, row) in rows.enumerated() { put(PlexampNode.recommendation("relatedTracks", group: i), row.map { ($0, -1) }) }
    }

    /// Queued from a recommendation: the song says so in every list from then on.
    func noteQueued(_ queued: Item) {
        let key = Self.queueKey(queued)
        queuedRecommendations.insert(key)
        for (name, held) in items where PlexampNode.isRecommendation(name) {
            for (i, item) in held.enumerated() where Self.queueKey(item) == key { lists[name]?.entries[i].added = true }
        }
    }

    /// A song's Plex rating key is only unique within its server, so the queued set keys it with the server too.
    private static func queueKey(_ item: Item) -> String { "\(item.track?.plexServerId ?? "")|\(item.id)" }

    /// What the playing song's Plex server finds; nothing for a song of another source or server.
    static func find(_ track: Track) async throws -> Recommendations {
        guard let key = track.plexRatingKey, PlexampSkinOwners.isReachable(track) else { return Recommendations() }
        guard let client = PlexManager.shared.serverClient, let library = PlexManager.shared.currentLibrary?.id else { throw URLError(.notConnectedToInternet) }
        func item(_ song: PlexTrack) -> Item? {
            PlexManager.track(from: song, client: client).map {
                var item = Item.song($0, year: song.parentYear, rating: song.userRating.map { Int($0) } ?? -1, plays: .init(count: song.viewCount ?? 0, last: song.lastViewedAt))
                item.artistTrack = Item.artist($0.artist, thumb: song.grandparentThumb, server: $0.plexServerId)
                return item
            }
        }
        async let near = client.fetchTracks(similarTo: key, limit: mostSimilar)
        let artist = try await client.fetchTrackDetails(trackID: key)?.grandparentKey?.plexItemID
        var artists: [String] = []
        if let artist { artists = [artist] + (try await client.fetchArtists(likedWith: artist, limit: mostArtists)).map(\.id).filter { $0 != artist } }
        let songs = try await withThrowingTaskGroup(of: (Int, [PlexTrack]).self) { group in
            for (i, id) in artists.enumerated() { group.addTask { (i, try await client.fetchPopularTracks(artistID: id, libraryID: library, limit: i == 0 ? mostOfPlaying : mostOfOther, oneOfEach: i > 0)) } }
            return try await group.reduce(into: [Int: [PlexTrack]]()) { $0[$1.0] = $1.1 }
        }
        return Recommendations(similar: try await near.compactMap { song, distance in item(song).map { ($0, similarity(distance)) } },
                               rows: artists.indices.map { (songs[$0] ?? []).compactMap(item) })
    }

    /// A distance as the tab's percentage.
    static func similarity(_ distance: Double?) -> Int { distance.map { Int(((1 - min(1, max(0, $0))) * 100).rounded(.up)) } ?? -1 }
}
