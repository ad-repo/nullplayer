import Foundation
import NullPlayerCore

/// What only a Plex library gives a skin's lists: styles and moods, several genres an album, and what sounds alike.
extension PlexampSkinLibrary {
    /// The server and library the browser shows, for a list made from its albums; nil for another source's.
    private static func plex(_ all: [Item]) -> (client: PlexServerClient, library: String)? {
        guard case .plexAlbum? = all.first?.playable, let client = PlexManager.shared.serverClient, let library = PlexManager.shared.currentLibrary?.id else { return nil }
        return (client, library)
    }

    /// The styles, genres or moods `of` names, of the library or of `item`; nil for another kind of list, or another source's.
    static func plexTags(_ of: String, by: String, playing: Playing?, current: Item?, pick: Item?, from all: [Item]) async throws -> [Item]? {
        guard let kind = ["styles": PlexServerClient.TagKind.style, "genres": .genre, "moods": .mood][of], let (client, library) = plex(all) else { return nil }
        let id: String?
        switch by {
        case "": return try await client.fetchTags(kind, libraryID: library).map { tag($0, bySong: false, from: all) }
        case "track": id = playing?.plexKey
        case "album": id = current?.id
        case "artist": id = current?.plexArtist
        default: id = pick?.kind == .artist ? pick?.members.first?.plexArtist : pick?.id
        }
        guard let id, !id.isEmpty else { return [] }
        return try await client.fetchTags(kind, of: id).map { tag($0, bySong: by == "track", from: all) }
    }

    /// A tag's entry: its id is its kind and key, as two tags of one title (a style and a genre) are two lists.
    static func tag(_ tag: PlexServerClient.Tag, bySong: Bool, from all: [Item]) -> Item {
        var item = Item.group(.tag, tag.title, of: [], id: "\(tag.kind)|\(tag.key)")
        item.fetchMembers = {
            guard let (client, library) = plex(all) else { return [] }
            let ids = try await client.fetchAlbumIDs(with: tag, bySong: bySong, libraryID: library)
            return all.filter { ids.contains($0.id) }
        }
        return item
    }

    /// The albums like the playing one, or the artists like its own; nil where that can't be had.
    static func plexSimilar(_ request: PlexampListRequest, to current: Item?, from all: [Item]) async throws -> [Item]? {
        guard let current, let (client, _) = plex(all) else { return nil }
        switch request.similar {
        case "album" where request.of.contains("albums"):
            let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return try await client.fetchAlbums(similarTo: current.id, limit: most).compactMap { byID[$0.id] }
        case "artist" where request.of.contains("artists"):
            guard let id = current.plexArtist else { return nil }
            let byArtist = Dictionary(grouping: all) { $0.artist.lowercased() }
            return try await client.fetchArtists(similarTo: id, limit: most).compactMap { a in byArtist[a.title.lowercased()].map { artist(a, of: $0, server: client.server.id) } }
        default: return nil
        }
    }

    /// The library's artists in the server's order, each with its albums at hand: some have none, only songs on others'.
    static func plexArtists(from all: [Item]) async throws -> [Item]? {
        guard let (client, library) = plex(all) else { return nil }
        let manager = PlexManager.shared
        let artists = manager.isContentPreloaded && !manager.cachedArtists.isEmpty ? manager.cachedArtists : try await client.fetchAllArtists(libraryID: library)
        // Over the whole library, so off the main actor, as `wholeLibrarySongs` does.
        let byArtist = await Task.detached { Dictionary(grouping: all) { $0.plexArtist ?? "" } }.value
        return artists.map { artist($0, of: byArtist[$0.id] ?? [], id: "artist|\($0.id)", server: client.server.id) }
    }

    private static func artist(_ artist: PlexArtist, of albums: [Item], id: String? = nil, server: String) -> Item {
        var item = Item.group(.artist, artist.title, of: albums, id: id)
        item.artistTrack = Item.artist(artist.title, thumb: artist.thumb, server: server)
        return item
    }

    /// The library's songs, `most` of them from `offset` on, in the order asked for, how many it has, and how many rows were read.
    static func plexSongs(sort: String?, offset: Int = 0, most: Int, from all: [Item]) async throws -> (songs: [Item], total: Int, rows: Int)? {
        guard let (client, library) = plex(all) else { return nil }
        let order = ["added": "addedAt:desc", "played": "lastViewedAt:desc", "title": "titleSort", "year": "year", "rating": "userRating:desc",
                     "plays": "viewCount:desc", "random": "random"][sort ?? "title"]
        let (tracks, total) = try await client.fetchTracks(libraryID: library, sort: order, offset: offset, limit: most)
        return (tracks.compactMap { song in
            PlexManager.shared.convertToTrack(song).map {
                var item = Item.song($0, year: song.parentYear, rating: song.userRating.map { Int($0) } ?? -1, plays: .init(count: song.viewCount ?? 0, last: song.lastViewedAt))
                // Sorted again by the list, so by the server's own title sort, which it put them in.
                item.sortTitle = song.titleSort
                return item
            }
        }, total, tracks.count)
    }
}

private extension PlexampSkinLibrary.Item {
    /// The id of a Plex album's artist.
    var plexArtist: String? {
        guard case .plexAlbum(let album) = playable else { return nil }
        return album.parentKey?.plexItemID
    }
}
