import Foundation

// MARK: - Emby Server

/// A Emby media server connection
struct EmbyServer: Codable, Identifiable, Equatable {
    let id: String           // UUID string
    let name: String
    let url: String          // Base URL e.g. "http://myserver:8096"
    let username: String
    let userId: String       // Emby User.Id (UUID)

    /// Display URL without credentials
    var displayURL: String {
        url
    }

    /// Get the base URL for API calls
    var baseURL: URL? {
        URL(string: url)
    }
}

/// Credentials for an Emby server (stored in keychain)
struct EmbyServerCredentials: Codable {
    let id: String
    let name: String
    let url: String
    let username: String
    let password: String         // Stored encrypted in keychain
    let accessToken: String      // From auth response
    let userId: String           // From auth response
}

// MARK: - Library Content

/// An artist in an Emby music library
struct EmbyArtist: Identifiable, Equatable, AlbumCountedArtist {
    let id: String           // Emby uses UUID strings
    let name: String
    var albumCount: Int
    let genre: String?
    let imageTag: String?    // For artwork URL construction
    let isFavorite: Bool

    /// The item whose Primary image is this artist's picture — its own, when it has one.
    var artworkItemId: String? { imageTag == nil ? nil : id }
}

/// An album in an Emby music library
struct EmbyAlbum: Identifiable, Equatable, AlbumArtistCredited {
    let id: String
    let name: String
    let artist: String?
    let artistId: String?
    let albumArtistIds: [String]
    let year: Int?
    let genre: String?
    let imageTag: String?
    /// The track whose picture Emby shows for an album with none of its own (`PrimaryImageItemId`).
    let primaryImageItemId: String?
    let songCount: Int
    let duration: Int            // seconds (RunTimeTicks / 10_000_000)
    let created: Date?
    let isFavorite: Bool
    let playCount: Int?

    var formattedDuration: String {
        let minutes = duration / 60
        let hours = minutes / 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes % 60, duration % 60)
        }
        return String(format: "%d:%02d", minutes, duration % 60)
    }

    /// The item whose Primary image is this album's cover: its own when it has one, else the
    /// track Emby names for it.
    var artworkItemId: String? { imageTag == nil ? primaryImageItemId : id }
}

/// A song (track) in an Emby music library
struct EmbySong: Identifiable, Equatable {
    let id: String
    let title: String
    let album: String?
    let artist: String?
    let albumArtist: String?
    let albumId: String?
    let artistId: String?
    let track: Int?              // IndexNumber
    let year: Int?               // ProductionYear
    let genre: String?
    let imageTag: String?
    let size: Int64?
    let contentType: String?     // Container e.g. "flac"
    let duration: Int            // seconds
    let bitRate: Int?            // kbps
    let sampleRate: Int?
    let channels: Int?
    let path: String?
    let discNumber: Int?         // ParentIndexNumber
    let created: Date?           // DateCreated
    let isFavorite: Bool
    let playCount: Int?
    var userRating: Int?         // 0-100 scale, nil if unrated
    var artists: [String] = []   // Every credited artist, by name

    var formattedDuration: String {
        let minutes = duration / 60
        let seconds = duration % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var durationInSeconds: TimeInterval {
        TimeInterval(duration)
    }

    /// The item whose Primary image is this song's cover: its own when it has one, else its
    /// album's (most songs carry none of their own). A `Track`'s `artworkThumb`.
    var artworkItemId: String? { imageTag == nil ? albumId : id }
}

/// A playlist in Emby
struct EmbyPlaylist: Identifiable, Equatable {
    let id: String
    let name: String
    let songCount: Int
    let duration: Int
    let imageTag: String?

    var formattedDuration: String {
        let minutes = duration / 60
        let hours = minutes / 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes % 60, duration % 60)
        }
        return String(format: "%d:%02d", minutes, duration % 60)
    }

    /// The item whose Primary image is this playlist's picture — its own, when it has one.
    var artworkItemId: String? { imageTag == nil ? nil : id }
}

/// A music library in Emby (Emby can have multiple music libraries)
struct EmbyMusicLibrary: Identifiable, Equatable {
    let id: String
    let name: String
    let collectionType: String?  // "music", "movies", "tvshows"
}

// MARK: - Video Content

/// A movie in an Emby video library
struct EmbyMovie: Identifiable, Equatable {
    let id: String
    let title: String
    let year: Int?
    let overview: String?
    let duration: Int?          // seconds
    let contentRating: String?  // e.g. "PG-13"
    let imageTag: String?
    let backdropTag: String?
    let isFavorite: Bool
    let playCount: Int?
    let container: String?

    var formattedDuration: String? {
        guard let dur = duration else { return nil }
        let hours = dur / 3600
        let minutes = (dur % 3600) / 60
        if hours > 0 {
            return String(format: "%dh %dm", hours, minutes)
        }
        return String(format: "%dm", minutes)
    }

    /// The item whose Primary image is this video's cover — its own, when it has one. A `Track`'s `artworkThumb`.
    var artworkItemId: String? { imageTag == nil ? nil : id }
}

/// A TV show (series) in an Emby video library
struct EmbyShow: Identifiable, Equatable {
    let id: String
    let title: String
    let year: Int?
    let overview: String?
    let imageTag: String?
    let backdropTag: String?
    let childCount: Int         // number of seasons
    let isFavorite: Bool

    /// The item whose Primary image is this show's picture — its own, when it has one.
    var artworkItemId: String? { imageTag == nil ? nil : id }
}

/// A season of a TV show in Emby
struct EmbySeason: Identifiable, Equatable {
    let id: String
    let title: String
    let index: Int?             // season number
    let seriesId: String
    let seriesName: String?
    let imageTag: String?
    let childCount: Int         // number of episodes

    /// The item whose Primary image is this season's picture — its own, when it has one.
    var artworkItemId: String? { imageTag == nil ? nil : id }
}

/// An episode of a TV show in Emby
struct EmbyEpisode: Identifiable, Equatable {
    let id: String
    let title: String
    let index: Int?             // episode number
    let parentIndex: Int?       // season number
    let seriesId: String
    let seriesName: String?
    let seasonId: String?
    let seasonName: String?
    let overview: String?
    let duration: Int?          // seconds
    let imageTag: String?
    let isFavorite: Bool
    let playCount: Int?
    let container: String?

    var episodeIdentifier: String {
        let s = parentIndex.map { String(format: "S%02d", $0) } ?? ""
        let e = index.map { String(format: "E%02d", $0) } ?? ""
        return "\(s)\(e)"
    }

    var formattedDuration: String? {
        guard let dur = duration else { return nil }
        let hours = dur / 3600
        let minutes = (dur % 3600) / 60
        if hours > 0 {
            return String(format: "%dh %dm", hours, minutes)
        }
        return String(format: "%dm", minutes)
    }

    /// The item whose Primary image is this video's cover — its own, when it has one. A `Track`'s `artworkThumb`.
    var artworkItemId: String? { imageTag == nil ? nil : id }
}

// MARK: - Search Results

/// Results from an Emby search query
struct EmbySearchResults {
    var artists: [EmbyArtist] = []
    var albums: [EmbyAlbum] = []
    var songs: [EmbySong] = []
    var movies: [EmbyMovie] = []
    var shows: [EmbyShow] = []
    var episodes: [EmbyEpisode] = []

    var isEmpty: Bool {
        artists.isEmpty && albums.isEmpty && songs.isEmpty && movies.isEmpty && shows.isEmpty && episodes.isEmpty
    }

    var totalCount: Int {
        artists.count + albums.count + songs.count + movies.count + shows.count + episodes.count
    }
}

// MARK: - API Response DTOs

/// Single DTO for all Emby items (BaseItemDto has many optional fields)
struct EmbyItemDTO: Decodable {
    let Id: String
    let Name: String
    let ItemType: String?          // "MusicArtist", "MusicAlbum", "Audio", "Playlist", "CollectionFolder", "Movie", "Series", "Season", "Episode"
    let AlbumArtist: String?
    let AlbumArtists: [NameIdPair]?
    let Album: String?
    let AlbumId: String?
    let Artists: [String]?
    let ArtistItems: [NameIdPair]?
    let IndexNumber: Int?          // Track number / episode number
    let ParentIndexNumber: Int?    // Disc number / season number
    let ProductionYear: Int?
    let Genres: [String]?
    let RunTimeTicks: Int64?
    let Size: Int64?
    let Container: String?
    let Path: String?
    let ImageTags: [String: String]?
    let PrimaryImageItemId: String?  // An album's stand-in picture: a track's, when it has none of its own
    let BackdropImageTags: [String]?
    let ChildCount: Int?           // Album count for artists, song count for albums, season/episode count
    let SongCount: Int?
    let DateCreated: String?
    let CollectionType: String?    // "music", "movies", "tvshows"
    let MediaSources: [MediaSourceDTO]?
    let UserData: UserDataDTO?
    let Overview: String?          // Description/summary for movies/episodes
    let OfficialRating: String?    // Content rating e.g. "PG-13"
    let SeriesId: String?          // Parent series for episodes/seasons
    let SeriesName: String?        // Parent series name
    let SeasonId: String?          // Parent season for episodes
    let SeasonName: String?        // Parent season name

    enum CodingKeys: String, CodingKey {
        case Id, Name, AlbumArtist, AlbumArtists, Album, AlbumId, Artists, ArtistItems
        case IndexNumber, ParentIndexNumber, ProductionYear, Genres, RunTimeTicks, Size
        case Container, Path, ImageTags, PrimaryImageItemId, BackdropImageTags, ChildCount, SongCount, DateCreated, CollectionType
        case MediaSources, UserData, Overview, OfficialRating, SeriesId, SeriesName, SeasonId, SeasonName
        case ItemType = "Type"
    }

    struct NameIdPair: Decodable { let Name: String; let Id: String }
    struct UserDataDTO: Decodable { let IsFavorite: Bool?; let PlayCount: Int?; let Rating: Double? }
    struct MediaSourceDTO: Decodable { let Bitrate: Int?; let Container: String?; let Size: Int64? }

    // MARK: - Converter Methods

    func toArtist() -> EmbyArtist {
        EmbyArtist(
            id: Id,
            name: Name,
            albumCount: 0,  // filled in by `countingAlbums`: an artist's ChildCount is its song count
            genre: Genres?.first,
            imageTag: ImageTags?["Primary"],
            isFavorite: UserData?.IsFavorite ?? false
        )
    }

    func toAlbum() -> EmbyAlbum {
        let durationSeconds: Int
        if let ticks = RunTimeTicks {
            durationSeconds = Int(ticks / 10_000_000)
        } else {
            durationSeconds = 0
        }

        return EmbyAlbum(
            id: Id,
            name: Name,
            artist: AlbumArtist ?? AlbumArtists?.first?.Name,
            artistId: AlbumArtists?.first?.Id,
            albumArtistIds: AlbumArtists?.map(\.Id) ?? [],
            year: ProductionYear,
            genre: Genres?.first,
            imageTag: ImageTags?["Primary"],
            primaryImageItemId: PrimaryImageItemId,
            songCount: ChildCount ?? SongCount ?? 0,
            duration: durationSeconds,
            created: parseEmbyDate(DateCreated),
            isFavorite: UserData?.IsFavorite ?? false,
            playCount: UserData?.PlayCount
        )
    }

    func toSong() -> EmbySong {
        let durationSeconds: Int
        if let ticks = RunTimeTicks {
            durationSeconds = Int(ticks / 10_000_000)
        } else {
            durationSeconds = 0
        }

        // Extract bitrate from MediaSources (convert from bps to kbps)
        let bitRateKbps: Int?
        if let bps = MediaSources?.first?.Bitrate {
            bitRateKbps = bps / 1000
        } else {
            bitRateKbps = nil
        }

        return EmbySong(
            id: Id,
            title: Name,
            album: Album,
            artist: Artists?.first ?? ArtistItems?.first?.Name,
            albumArtist: AlbumArtist ?? AlbumArtists?.first?.Name,
            albumId: AlbumId,
            artistId: ArtistItems?.first?.Id,
            track: IndexNumber,
            year: ProductionYear,
            genre: Genres?.first,
            imageTag: ImageTags?["Primary"],
            size: Size ?? MediaSources?.first?.Size,
            contentType: Container ?? MediaSources?.first?.Container,
            duration: durationSeconds,
            bitRate: bitRateKbps,
            sampleRate: nil,  // Not directly available in BaseItemDto
            channels: nil,    // Not directly available in BaseItemDto
            path: Path,
            discNumber: ParentIndexNumber,
            created: parseEmbyDate(DateCreated),
            isFavorite: UserData?.IsFavorite ?? false,
            playCount: UserData?.PlayCount,
            userRating: UserData?.Rating != nil ? Int(UserData!.Rating!) : nil,
            artists: Artists ?? []
        )
    }

    func toPlaylist() -> EmbyPlaylist {
        let durationSeconds: Int
        if let ticks = RunTimeTicks {
            durationSeconds = Int(ticks / 10_000_000)
        } else {
            durationSeconds = 0
        }

        return EmbyPlaylist(
            id: Id,
            name: Name,
            songCount: ChildCount ?? 0,
            duration: durationSeconds,
            imageTag: ImageTags?["Primary"]
        )
    }

    func toMusicLibrary() -> EmbyMusicLibrary {
        EmbyMusicLibrary(
            id: Id,
            name: Name,
            collectionType: CollectionType
        )
    }

    func toMovie() -> EmbyMovie {
        let durationSeconds: Int?
        if let ticks = RunTimeTicks {
            durationSeconds = Int(ticks / 10_000_000)
        } else {
            durationSeconds = nil
        }

        return EmbyMovie(
            id: Id,
            title: Name,
            year: ProductionYear,
            overview: Overview,
            duration: durationSeconds,
            contentRating: OfficialRating,
            imageTag: ImageTags?["Primary"],
            backdropTag: BackdropImageTags?.first,
            isFavorite: UserData?.IsFavorite ?? false,
            playCount: UserData?.PlayCount,
            container: Container ?? MediaSources?.first?.Container
        )
    }

    func toShow() -> EmbyShow {
        EmbyShow(
            id: Id,
            title: Name,
            year: ProductionYear,
            overview: Overview,
            imageTag: ImageTags?["Primary"],
            backdropTag: BackdropImageTags?.first,
            childCount: ChildCount ?? 0,
            isFavorite: UserData?.IsFavorite ?? false
        )
    }

    func toSeason() -> EmbySeason {
        EmbySeason(
            id: Id,
            title: Name,
            index: IndexNumber,
            seriesId: SeriesId ?? "",
            seriesName: SeriesName,
            imageTag: ImageTags?["Primary"],
            childCount: ChildCount ?? 0
        )
    }

    func toEpisode() -> EmbyEpisode {
        let durationSeconds: Int?
        if let ticks = RunTimeTicks {
            durationSeconds = Int(ticks / 10_000_000)
        } else {
            durationSeconds = nil
        }

        return EmbyEpisode(
            id: Id,
            title: Name,
            index: IndexNumber,
            parentIndex: ParentIndexNumber,
            seriesId: SeriesId ?? "",
            seriesName: SeriesName,
            seasonId: SeasonId,
            seasonName: SeasonName,
            overview: Overview,
            duration: durationSeconds,
            imageTag: ImageTags?["Primary"],
            isFavorite: UserData?.IsFavorite ?? false,
            playCount: UserData?.PlayCount,
            container: Container ?? MediaSources?.first?.Container
        )
    }
}

// MARK: - Auth Response

/// Authentication response from Emby server
struct EmbyAuthResponse: Decodable {
    let AccessToken: String
    let User: EmbyUserDTO

    struct EmbyUserDTO: Decodable {
        let Id: String
        let Name: String
    }
}

// MARK: - Query Result

/// Items query result wrapper
struct EmbyQueryResult: Decodable {
    let Items: [EmbyItemDTO]
    let TotalRecordCount: Int?
}

/// Views response
struct EmbyViewsResponse: Decodable {
    let Items: [EmbyItemDTO]
}

// MARK: - Date Parsing Helper

/// Parse ISO 8601 date strings from Emby API
private func parseEmbyDate(_ dateString: String?) -> Date? {
    guard let dateString = dateString else { return nil }

    // Try ISO 8601 with fractional seconds first
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: dateString) {
        return date
    }

    // Try without fractional seconds
    formatter.formatOptions = [.withInternetDateTime]
    if let date = formatter.date(from: dateString) {
        return date
    }

    // Try simple date format (yyyy-MM-dd)
    let simpleFormatter = DateFormatter()
    simpleFormatter.dateFormat = "yyyy-MM-dd"
    return simpleFormatter.date(from: dateString)
}

// MARK: - Errors

enum EmbyClientError: LocalizedError {
    case invalidURL
    case invalidResponse
    case httpError(statusCode: Int)
    case unauthorized
    case serverOffline
    case networkError(Error)
    case authenticationFailed
    case noContent

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server URL"
        case .invalidResponse:
            return "Invalid response from server"
        case .httpError(let code):
            return "Server error: \(code)"
        case .unauthorized:
            return "Authentication failed - check username and password"
        case .serverOffline:
            return "Server is offline or unreachable"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .authenticationFailed:
            return "Invalid username or password"
        case .noContent:
            return "No content returned from server"
        }
    }
}

/// An Emby item's streams: its embedded lyrics are a text `Subtitle` stream titled `Lyrics`, the text in `Extradata`.
struct EmbyLyricsItemDTO: Decodable {
    struct Stream: Decodable {
        let kind: String?
        let title: String?
        let Extradata: String?
        enum CodingKeys: String, CodingKey { case kind = "Type", title = "Title", Extradata }
    }
    let MediaStreams: [Stream]?

    var lyrics: Lyrics? {
        guard let text = MediaStreams?.first(where: {
            $0.kind == "Subtitle" && $0.title == "Lyrics" && $0.Extradata?.isEmpty == false
        })?.Extradata else { return nil }
        let lyrics = Lyrics.parse(text)
        return lyrics.texts.isEmpty ? nil : lyrics
    }
}
