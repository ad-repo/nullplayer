import Foundation
import NullPlayerCore

/// Why a source query has no answer. Each caller words it for its own surface: the CLI names
/// its flags (`CLIQueryHandler.report`), the MCP server names its tool parameters.
enum SourceQueryError: Error {
    case unsupported(source: String)
    case artistRequired(source: String)
    case artistNotFound(String, server: String)
}

/// What the CLI's `--list-*` and `--search*` queries read, without printing. Shared by
/// `CLIQueryHandler` and the MCP server, so both see the same rows from the same calls.
/// Callers run `CLISourceResolver.checkConnectivity` and library selection first.
enum SourceQueries {
    struct SourceStatus: Encodable {
        let name: String
        let connected: Bool
        let detail: String
    }

    struct AlbumHit {
        let artist: String?
        let title: String
        let year: Int?
    }

    /// Ends once the servers restored at launch are connected, or could not be. Until then a server has
    /// no library selected.
    static func startupConnections() async {
        await PlexManager.shared.serverRefreshTask?.value
        await SubsonicManager.shared.serverConnectTask?.value
        await JellyfinManager.shared.serverConnectTask?.value
        await EmbyManager.shared.serverConnectTask?.value
    }

    static func sourceStatuses() async -> [SourceStatus] {
        // Wait for the background connect/refresh tasks so status reflects the configured
        // servers instead of racing startup and reporting them all "Not configured".
        await startupConnections()

        var subsonic = false, jellyfin = false, emby = false
        if case .connected = SubsonicManager.shared.connectionState { subsonic = true }
        if case .connected = JellyfinManager.shared.connectionState { jellyfin = true }
        if case .connected = EmbyManager.shared.connectionState { emby = true }
        return [
            SourceStatus(name: "local", connected: true, detail: "Local Library"),
            SourceStatus(name: "plex", connected: PlexManager.shared.isLinked, detail: "Plex"),
            SourceStatus(name: "subsonic", connected: subsonic, detail: "Subsonic/Navidrome"),
            SourceStatus(name: "jellyfin", connected: jellyfin, detail: "Jellyfin"),
            SourceStatus(name: "emby", connected: emby, detail: "Emby"),
            SourceStatus(name: "radio", connected: true, detail: "Internet Radio"),
        ]
    }

    static func libraries(source: String) throws -> [(name: String, current: Bool)] {
        switch source {
        case "plex":
            let current = PlexManager.shared.currentLibrary?.id
            return PlexManager.shared.availableLibraries.map { ($0.title, $0.id == current) }
        case "subsonic":
            let current = SubsonicManager.shared.currentMusicFolder?.id
            return SubsonicManager.shared.musicFolders.map { ($0.name, $0.id == current) }
        case "jellyfin":
            let current = JellyfinManager.shared.currentMusicLibrary?.id
            return JellyfinManager.shared.musicLibraries.map { ($0.name, $0.id == current) }
        case "emby":
            let current = EmbyManager.shared.currentMusicLibrary?.id
            return EmbyManager.shared.musicLibraries.map { ($0.name, $0.id == current) }
        default:
            throw SourceQueryError.unsupported(source: source)
        }
    }

    static func artists(source: String) async throws -> [String] {
        switch source {
        case "local": return MediaLibrary.shared.allArtists().map { $0.name }
        case "plex": return try await PlexManager.shared.fetchArtists().map { $0.title }
        case "subsonic": return try await SubsonicManager.shared.fetchArtists().map { $0.name }
        case "jellyfin": return try await JellyfinManager.shared.fetchArtists().map { $0.name }
        case "emby": return try await EmbyManager.shared.fetchArtists().map { $0.name }
        default: throw SourceQueryError.unsupported(source: source)
        }
    }

    /// Album names. Local lists every album (or one artist's); the servers need the artist.
    static func albums(source: String, artist: String?) async throws -> [String] {
        if source == "local" {
            var filter = LibraryFilter()
            if let artist { filter.artists = [artist] }
            let tracks = MediaLibrary.shared.filteredTracks(filter: filter, sortBy: .album)
            return Array(Set(tracks.compactMap { $0.album })).sorted()
        }
        guard ["plex", "subsonic", "jellyfin", "emby"].contains(source) else {
            throw SourceQueryError.unsupported(source: source)
        }
        guard let artist else { throw SourceQueryError.artistRequired(source: source) }
        switch source {
        case "plex":
            let a = try findArtist(try await PlexManager.shared.fetchArtists(), named: artist, \.title, source: source)
            return try await PlexManager.shared.fetchAlbums(forArtist: a).map { $0.title }
        case "subsonic":
            let a = try findArtist(try await SubsonicManager.shared.fetchArtists(), named: artist, \.name, source: source)
            return try await SubsonicManager.shared.fetchAlbums(forArtist: a).map { $0.name }
        case "jellyfin":
            let a = try findArtist(try await JellyfinManager.shared.fetchArtists(), named: artist, \.name, source: source)
            return try await JellyfinManager.shared.fetchAlbums(forArtist: a).map { $0.name }
        default:
            let a = try findArtist(try await EmbyManager.shared.fetchArtists(), named: artist, \.name, source: source)
            return try await EmbyManager.shared.fetchAlbums(forArtist: a).map { $0.name }
        }
    }

    /// Tracks, optionally narrowed to an artist and album. The servers need the artist.
    static func tracks(source: String, artist: String?, album: String?) async throws -> [Track] {
        switch source {
        case "local":
            var filter = LibraryFilter()
            if let artist { filter.artists = [artist] }
            if let album { filter.albums = [album] }
            return MediaLibrary.shared.filteredTracks(filter: filter, sortBy: .title).map { $0.toTrack() }
        case "plex":
            guard let artist else { throw SourceQueryError.artistRequired(source: source) }
            let mgr = PlexManager.shared
            let a = try findArtist(try await mgr.fetchArtists(), named: artist, \.title, source: source)
            let albums = try await mgr.fetchAlbums(forArtist: a)
            let targetAlbums = album.map { name in albums.filter { $0.title.caseInsensitiveCompare(name) == .orderedSame } } ?? albums
            // One request per album, up to 8 in flight so a big discography cannot flood the
            // server; the album order is kept.
            let perAlbum = try await withThrowingTaskGroup(of: (Int, [Track]).self) { group in
                var byIndex = [[Track]](repeating: [], count: targetAlbums.count)
                for (index, alb) in targetAlbums.enumerated() {
                    if index >= 8, let (done, tracks) = try await group.next() { byIndex[done] = tracks }
                    group.addTask { (index, mgr.convertToTracks(try await mgr.fetchTracks(forAlbum: alb))) }
                }
                for try await (index, tracks) in group { byIndex[index] = tracks }
                return byIndex
            }
            return perAlbum.flatMap { $0 }
        case "subsonic", "jellyfin", "emby":
            guard let artist else { throw SourceQueryError.artistRequired(source: source) }
            let opts = CLIOptions(source: source, artist: artist, album: album)
            return try await CLISourceResolver.resolveContent(source: source, opts: opts)
        default:
            throw SourceQueryError.unsupported(source: source)
        }
    }

    /// The server's artist under the name typed, ignoring case, or the not-found error.
    private static func findArtist<T>(_ artists: [T], named artist: String, _ name: KeyPath<T, String>,
                                      source: String) throws -> T {
        guard let found = artists.first(where: { $0[keyPath: name].caseInsensitiveCompare(artist) == .orderedSame }) else {
            throw SourceQueryError.artistNotFound(artist, server: serverName(source))
        }
        return found
    }

    static func genres() -> [String] {
        let tracks = MediaLibrary.shared.filteredTracks(filter: LibraryFilter(), sortBy: .title)
        return Array(Set(tracks.compactMap { $0.genre })).sorted()
    }

    /// Track hits. Radio stations are not tracks: search them with `RadioManager.searchStations`.
    static func searchTracks(source: String, query: String) async throws -> [Track] {
        switch source {
        case "local":
            return MediaLibrary.shared.search(query: query).map { $0.toTrack() }
        case "plex":
            return PlexManager.shared.convertToTracks(try await PlexManager.shared.search(query: query).tracks)
        case "subsonic":
            return SubsonicManager.shared.convertToTracks(try await SubsonicManager.shared.search(query: query).songs)
        case "jellyfin":
            let mgr = JellyfinManager.shared
            return mgr.convertToTracks(try await mgr.search(query: query, parentId: mgr.currentMusicLibrary?.id).songs)
        case "emby":
            let mgr = EmbyManager.shared
            return mgr.convertToTracks(try await mgr.search(query: query, parentId: mgr.currentMusicLibrary?.id).songs)
        default:
            throw SourceQueryError.unsupported(source: source)
        }
    }

    /// The album hits of a search, from the same calls the Library Browser's Search tab makes.
    static func searchAlbums(source: String, query: String) async throws -> [AlbumHit] {
        switch source {
        case "local":
            return MediaLibraryStore.shared.searchAlbumSummaries(query: query).map { AlbumHit(artist: $0.artist, title: $0.name, year: $0.year) }
        case "plex":
            return try await PlexManager.shared.searchWithArtistAlbums(query: query).albums
                .map { AlbumHit(artist: $0.parentTitle, title: $0.title, year: $0.year) }
        case "subsonic":
            return try await SubsonicManager.shared.searchWithArtistAlbums(query: query).albums
                .map { AlbumHit(artist: $0.artist, title: $0.name, year: $0.year) }
        case "jellyfin":
            let mgr = JellyfinManager.shared
            return try await mgr.searchWithArtistAlbums(query: query, parentId: mgr.currentMusicLibrary?.id).albums
                .map { AlbumHit(artist: $0.artist, title: $0.name, year: $0.year) }
        case "emby":
            let mgr = EmbyManager.shared
            return try await mgr.searchWithArtistAlbums(query: query, parentId: mgr.currentMusicLibrary?.id).albums
                .map { AlbumHit(artist: $0.artist, title: $0.name, year: $0.year) }
        default:
            throw SourceQueryError.unsupported(source: source)
        }
    }

    static func playlists(source: String) async throws -> [String] {
        switch source {
        case "plex": return try await PlexManager.shared.fetchAudioPlaylists().map { $0.title }
        case "subsonic": return try await SubsonicManager.shared.fetchPlaylists().map { $0.name }
        case "jellyfin": return try await JellyfinManager.shared.fetchPlaylists().map { $0.name }
        case "emby": return try await EmbyManager.shared.fetchPlaylists().map { $0.name }
        default: throw SourceQueryError.unsupported(source: source)
        }
    }

    private static func serverName(_ source: String) -> String {
        ["plex": "Plex", "subsonic": "Subsonic", "jellyfin": "Jellyfin", "emby": "Emby"][source] ?? source
    }
}
