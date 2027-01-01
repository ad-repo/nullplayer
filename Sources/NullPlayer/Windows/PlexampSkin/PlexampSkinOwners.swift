import Foundation
import NullPlayerCore

/// The playing track's album and artist as a skin asks for them (language.md § *Inputs*: `album.discs`… and
/// `artist.albums`), and their ratings, which its `rateAlbum` and `rateArtist` keys change. Looked up once per track, and
/// only for a skin that reads them: a server needs up to four requests.
@MainActor
final class PlexampSkinOwners {
    struct Facts: Equatable {
        var discs = 0, tracks = 0, year = 0
        /// Seconds.
        var duration = 0.0
        /// The library's albums by the artist.
        var albums = 0

        /// `discs`: each of its songs' disc numbers.
        init(discs: [Int?] = [], year: Int? = nil, duration: Double = 0, albums: Int = 0) {
            self.discs = discs.isEmpty ? 0 : max(1, Set(discs.compactMap { $0 }).count)
            (tracks, self.year, self.duration, self.albums) = (discs.count, year ?? 0, duration, albums)
        }
    }

    /// What is known of both. One whose rating couldn't be read isn't in `rated`, so a key can't step from a guess.
    struct Found {
        var facts = Facts()
        var rated: [PlexampRated: (write: (Int?) async throws -> Void, rating: Int?)] = [:]
    }

    /// A rating the listener set that the server hasn't answered for yet: what is shown, and how many writes are waiting.
    private struct Pending {
        var rating: Int?
        var writes: Int
    }

    /// Whether the worn skin reads any of it.
    var isRead = false
    /// What the lookup found, with the server's ratings as last known; `rating(of:)` is what is shown.
    private(set) var found = Found()
    /// Looks a track's up; a test gives its own.
    var find: (Track) async throws -> Found = PlexampSkinOwners.find
    private var track: Track?
    /// Whether `found` is the playing track's own lookup, so its writes go to the playing track's source. Until it lands, a write
    /// would go to the last track's source, which can be another one of the same album name.
    private var settled = false
    /// Counts the album or artist changes: a write answered after one is not shown.
    private var epoch = 0
    /// Counts the ratings saved: a lookup begun before one may hold the rating from before it.
    private var saves = 0
    /// The ratings the listener set and the server hasn't answered for, which are shown over the lookup's.
    private var pending: [PlexampRated: Pending] = [:]
    /// The last write, which the next one waits for: two quick presses reach the source in their order.
    private var writing: Task<Void, Never>?

    func follow(_ now: Track?, onChange: (() -> Void)?) {
        let now = isRead ? now : nil
        guard now?.id != track?.id else { return }
        // The next song of an album keeps what is shown until its own has come, but not its writes (`settled`).
        if now == nil || now?.album != track?.album || now?.artist != track?.artist || Self.server(of: now) != Self.server(of: track) {
            found = Found()
            pending = [:]
            epoch += 1
        }
        settled = false
        track = now
        guard let now else { return }
        Task { [weak self, find, saves] in
            guard var found = try? await find(now), let self, self.track?.id == now.id else { return }
            if self.saves != saves { for (owner, held) in self.found.rated { found.rated[owner]?.rating = held.rating } }
            self.found = found
            self.settled = true
            onChange?()
        }
    }

    /// The rating shown for an owner: the listener's, while a write of it is waiting, else the server's as last known.
    func rating(of owner: PlexampRated) -> Int? {
        if let pending = pending[owner] { return pending.rating }
        return found.rated[owner]?.rating
    }

    /// What a program reads of them; a rating is -1 unrated or not known.
    func setInputs(_ machine: PlexampMachine) {
        let f = found.facts
        func input(_ owner: PlexampRated) -> PlexampValue { .int(PlexampSkinRating.input(rating(of: owner))) }
        machine.inputs["album"] = .record(["discs": .int(f.discs), "tracks": .int(f.tracks), "year": .int(f.year), "duration": .float(f.duration), "rating": input(.album)])
        machine.inputs["artist"] = .record(["albums": .int(f.albums), "rating": input(.artist)])
    }

    /// A rating key: shown at once and written to the source, and put back if that fails. False while the rating isn't known.
    func rate(_ owner: PlexampRated, _ change: (Int?) -> Int?) -> Bool {
        guard settled, let held = found.rated[owner], let track, Self.isReachable(track) else { return false }
        let current = rating(of: owner)
        let rating = change(current)
        guard rating != current else { return true }
        pending[owner] = Pending(rating: rating, writes: (pending[owner]?.writes ?? 0) + 1)
        let epoch = epoch
        writing = Task { [weak self, writing] in
            await writing?.value
            var saved = true
            do { try await held.write(rating) } catch { saved = false }
            guard let self, self.epoch == epoch, var waiting = self.pending[owner] else { return }
            if saved {
                self.found.rated[owner]?.rating = rating
                self.saves += 1
            }
            // The last write to answer decides what is shown: a failed one leaves the server's rating, the last one it confirmed.
            waiting.writes -= 1
            self.pending[owner] = waiting.writes == 0 ? nil : waiting
        }
        return true
    }

    // MARK: - Sources

    /// The server a track's item is on: the same names on another server are another album or artist.
    private static func server(of t: Track?) -> String? { t?.plexServerId ?? t?.subsonicServerId ?? t?.jellyfinServerId ?? t?.embyServerId }

    /// Whether a server's track is the connected server's: on another one its id is another item's.
    static func isReachable(_ t: Track) -> Bool {
        func isSame(_ id: String?, _ connected: String?) -> Bool { id == nil || id == connected }
        if t.plexRatingKey != nil { return isSame(t.plexServerId, PlexManager.shared.currentServer?.id) }
        if t.subsonicId != nil { return isSame(t.subsonicServerId, SubsonicManager.shared.currentServer?.id) }
        if t.jellyfinId != nil { return isSame(t.jellyfinServerId, JellyfinManager.shared.currentServer?.id) }
        return t.embyId == nil || isSame(t.embyServerId, EmbyManager.shared.currentServer?.id)
    }

    /// A server's ratings go through the client that read them: an id means nothing on another server, and a write may wait past
    /// a switch to one. The servers rate any item by its id, in their own units (`TrackRatingService` has them for songs).
    private static func find(_ track: Track) async throws -> Found {
        guard isReachable(track) else { return Found() }
        if let key = track.plexRatingKey { return try await plex(key) }
        if let id = track.subsonicId { return try await subsonic(id) }
        if let id = track.jellyfinId { return try await jellyfin(id) }
        if let id = track.embyId { return try await emby(id) }
        guard track.url.isFileURL else { return Found() }
        let url = track.url
        return await Task.detached { local(url) }.value
    }

    private nonisolated static func local(_ url: URL) -> Found {
        guard let song = MediaLibrary.shared.findTrack(byURL: url) else { return Found() }
        let store = MediaLibraryStore.shared, tag = song.albumArtist ?? ""
        var made = Found()
        if let album = song.album, !album.isEmpty {
            let id = "\(tag)|\(album)", songs = store.tracksForAlbum(id)
            made.facts = Facts(discs: songs.map(\.discNumber), year: songs.compactMap(\.year).min(), duration: songs.reduce(0) { $0 + $1.duration })
            made.rated[.album] = ({ MediaLibrary.shared.setAlbumRating(albumId: id, rating: $0) }, MediaLibrary.shared.albumRating(for: id))
        }
        if let artist = tag.isEmpty ? song.artist : tag, !artist.isEmpty {
            made.facts.albums = store.albumsForArtist(artist).count
            made.rated[.artist] = ({ MediaLibrary.shared.setArtistRating(artistId: artist, rating: $0) }, MediaLibrary.shared.artistRating(for: artist))
        }
        return made
    }

    private static func plex(_ key: String) async throws -> Found {
        guard let client = PlexManager.shared.serverClient, let song = try await client.fetchTrackDetails(trackID: key) else { return Found() }
        let album = song.parentKey?.plexItemID, artist = song.grandparentKey?.plexItemID
        async let songs = { () async throws -> [PlexTrack] in
            guard let album else { return [] }
            return try await client.fetchTracks(forAlbum: album)
        }()
        async let albums = { () async throws -> [PlexAlbum] in
            guard let artist else { return [] }
            return try await client.fetchAlbums(forArtist: artist)
        }()
        async let items = client.fetchTrackDetails(trackIDs: [album, artist].compactMap { $0 })
        var made = try await Found(facts: Facts(discs: songs.map(\.parentIndex), year: song.parentYear, duration: songs.reduce(0) { $0 + $1.durationInSeconds },
                                                albums: albums.count))
        for item in try await items {
            made.rated[item.id == album ? .album : .artist] = ({ try await client.rateItem(ratingKey: item.id, rating: ($0 ?? 0) > 0 ? $0 : nil) }, item.userRating.map { Int($0) })
        }
        return made
    }

    private static func subsonic(_ id: String) async throws -> Found {
        guard let client = SubsonicManager.shared.serverClient, let song = try await client.fetchSong(id: id) else { return Found() }
        var made = Found(), artistID = song.artistId
        if let id = song.albumId {
            let (album, songs) = try await client.fetchAlbum(id: id)
            made.facts = Facts(discs: songs.map(\.discNumber), year: album.year, duration: Double(album.duration))
            made.rated[.album] = ({ try await client.setRating(id: id, rating: ($0 ?? 0) / 2) }, album.userRating.map { $0 * 2 })
            artistID = album.artistId ?? artistID
        }
        if let id = artistID {
            let (artist, albums) = try await client.fetchArtist(id: id)
            made.facts.albums = albums.count
            made.rated[.artist] = ({ try await client.setRating(id: id, rating: ($0 ?? 0) / 2) }, artist.userRating.map { $0 * 2 })
        }
        return made
    }

    private static func jellyfin(_ id: String) async throws -> Found {
        guard let client = JellyfinManager.shared.serverClient, let song = try await client.fetchSong(id: id) else { return Found() }
        var made = Found(), artistID = song.artistId
        if let id = song.albumId {
            let (album, songs) = try await client.fetchAlbum(id: id)
            made.facts = Facts(discs: songs.map(\.discNumber), year: album.year, duration: songs.reduce(0) { $0 + Double($1.duration) })
            artistID = album.artistId ?? artistID
            if let item = try await client.fetchSong(id: id) { made.rated[.album] = ({ try await client.setRating(itemId: id, rating: ($0 ?? 0) * 10) }, item.userRating.map { $0 / 10 }) }
        }
        if let id = artistID {
            made.facts.albums = try await client.fetchAlbums(forArtistID: id).count
            if let item = try await client.fetchSong(id: id) { made.rated[.artist] = ({ try await client.setRating(itemId: id, rating: ($0 ?? 0) * 10) }, item.userRating.map { $0 / 10 }) }
        }
        return made
    }

    private static func emby(_ id: String) async throws -> Found {
        guard let client = EmbyManager.shared.serverClient, let song = try await client.fetchSong(id: id) else { return Found() }
        var made = Found(), artistID = song.artistId
        if let id = song.albumId {
            let (album, songs) = try await client.fetchAlbum(id: id)
            made.facts = Facts(discs: songs.map(\.discNumber), year: album.year, duration: songs.reduce(0) { $0 + Double($1.duration) })
            artistID = album.artistId ?? artistID
            if let item = try await client.fetchSong(id: id) { made.rated[.album] = ({ try await client.setRating(itemId: id, rating: ($0 ?? 0) * 10) }, item.userRating.map { $0 / 10 }) }
        }
        if let id = artistID {
            made.facts.albums = try await client.fetchAlbums(forArtistID: id).count
            if let item = try await client.fetchSong(id: id) { made.rated[.artist] = ({ try await client.setRating(itemId: id, rating: ($0 ?? 0) * 10) }, item.userRating.map { $0 / 10 }) }
        }
        return made
    }
}
