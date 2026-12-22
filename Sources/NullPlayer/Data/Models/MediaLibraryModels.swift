import Foundation
import AVFoundation
import AppKit
import SQLite

/// Represents an entry in the media library with full metadata
struct LibraryTrack: Identifiable, Codable, Hashable {
    let id: UUID
    let url: URL
    var title: String
    var artist: String?
    var album: String?
    var albumArtist: String?
    var genre: String?
    var year: Int?
    var trackNumber: Int?
    var discNumber: Int?
    var duration: TimeInterval
    var bitrate: Int?
    var sampleRate: Int?
    var channels: Int?
    var fileSize: Int64
    var dateAdded: Date
    var lastPlayed: Date?
    var playCount: Int
    var rating: Int?             // User rating on 0-10 scale (matching Plex), nil if unrated
    var composer: String?
    var comment: String?
    var grouping: String?
    var bpm: Int?
    var musicalKey: String?
    var isrc: String?
    var copyright: String?
    var musicBrainzRecordingID: String?
    var musicBrainzReleaseID: String?
    var discogsReleaseID: Int?
    var discogsMasterID: Int?
    var discogsLabel: String?
    var discogsCatalogNumber: String?
    var artworkURL: String?

    /// Transient — populated from `track_artists` table, not persisted via Codable.
    var artists: [(name: String, role: ArtistRole)] = []
    /// Transient — read from the file's tags by `parseMetadata` (an AIMP skin shows it), not stored.
    var publisher: String?

    private enum CodingKeys: String, CodingKey {
        case id, url, title, artist, album, albumArtist, genre, year
        case trackNumber, discNumber, duration, bitrate, sampleRate, channels
        case fileSize, dateAdded, lastPlayed, playCount, rating
        case composer, comment, grouping, bpm, musicalKey, isrc, copyright
        case musicBrainzRecordingID, musicBrainzReleaseID
        case discogsReleaseID, discogsMasterID, discogsLabel, discogsCatalogNumber
        case artworkURL
        // `artists` is intentionally omitted — transient, re-populated from track_artists
    }

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.title = url.deletingPathExtension().lastPathComponent
        self.duration = 0
        self.fileSize = 0
        self.dateAdded = Date()
        self.playCount = 0
    }
    
    init(id: UUID = UUID(),
         url: URL,
         title: String,
         artist: String? = nil,
         album: String? = nil,
         albumArtist: String? = nil,
         genre: String? = nil,
         year: Int? = nil,
         trackNumber: Int? = nil,
         discNumber: Int? = nil,
         duration: TimeInterval = 0,
         bitrate: Int? = nil,
         sampleRate: Int? = nil,
         channels: Int? = nil,
         fileSize: Int64 = 0,
         dateAdded: Date = Date(),
         lastPlayed: Date? = nil,
         playCount: Int = 0,
         rating: Int? = nil,
         composer: String? = nil,
         comment: String? = nil,
         grouping: String? = nil,
         bpm: Int? = nil,
         musicalKey: String? = nil,
         isrc: String? = nil,
         copyright: String? = nil,
         musicBrainzRecordingID: String? = nil,
         musicBrainzReleaseID: String? = nil,
         discogsReleaseID: Int? = nil,
         discogsMasterID: Int? = nil,
         discogsLabel: String? = nil,
         discogsCatalogNumber: String? = nil,
         artworkURL: String? = nil) {
        self.id = id
        self.url = url
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.year = year
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = duration
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.channels = channels
        self.fileSize = fileSize
        self.dateAdded = dateAdded
        self.lastPlayed = lastPlayed
        self.playCount = playCount
        self.rating = rating
        self.composer = composer
        self.comment = comment
        self.grouping = grouping
        self.bpm = bpm
        self.musicalKey = musicalKey
        self.isrc = isrc
        self.copyright = copyright
        self.musicBrainzRecordingID = musicBrainzRecordingID
        self.musicBrainzReleaseID = musicBrainzReleaseID
        self.discogsReleaseID = discogsReleaseID
        self.discogsMasterID = discogsMasterID
        self.discogsLabel = discogsLabel
        self.discogsCatalogNumber = discogsCatalogNumber
        self.artworkURL = artworkURL
    }
    
    /// Display title (artist - title or just title)
    /// Sanitizes newlines and control characters for proper display
    var displayTitle: String {
        let result: String
        if let artist = artist, !artist.isEmpty {
            result = "\(artist) - \(title)"
        } else {
            result = title
        }
        // Remove newlines and other control characters that break playlist display
        return result.replacingOccurrences(of: "\n", with: " ")
                     .replacingOccurrences(of: "\r", with: " ")
                     .replacingOccurrences(of: "\t", with: " ")
    }
    
    /// Formatted duration string (MM:SS)
    var formattedDuration: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    /// Convert to Track for playback
    func toTrack() -> Track {
        return Track(
            id: id,
            url: url,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            bitrate: bitrate,
            sampleRate: sampleRate,
            channels: channels,
            genre: genre
        )
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    // MARK: - Equatable conformance (custom to exclude `artists`)

    static func == (lhs: LibraryTrack, rhs: LibraryTrack) -> Bool {
        lhs.id == rhs.id &&
        lhs.url == rhs.url &&
        lhs.title == rhs.title &&
        lhs.artist == rhs.artist &&
        lhs.album == rhs.album &&
        lhs.albumArtist == rhs.albumArtist &&
        lhs.genre == rhs.genre &&
        lhs.year == rhs.year &&
        lhs.trackNumber == rhs.trackNumber &&
        lhs.discNumber == rhs.discNumber &&
        lhs.duration == rhs.duration &&
        lhs.bitrate == rhs.bitrate &&
        lhs.sampleRate == rhs.sampleRate &&
        lhs.channels == rhs.channels &&
        lhs.fileSize == rhs.fileSize &&
        lhs.dateAdded == rhs.dateAdded &&
        lhs.lastPlayed == rhs.lastPlayed &&
        lhs.playCount == rhs.playCount &&
        lhs.rating == rhs.rating &&
        lhs.composer == rhs.composer &&
        lhs.comment == rhs.comment &&
        lhs.grouping == rhs.grouping &&
        lhs.bpm == rhs.bpm &&
        lhs.musicalKey == rhs.musicalKey &&
        lhs.isrc == rhs.isrc &&
        lhs.copyright == rhs.copyright &&
        lhs.musicBrainzRecordingID == rhs.musicBrainzRecordingID &&
        lhs.musicBrainzReleaseID == rhs.musicBrainzReleaseID &&
        lhs.discogsReleaseID == rhs.discogsReleaseID &&
        lhs.discogsMasterID == rhs.discogsMasterID &&
        lhs.discogsLabel == rhs.discogsLabel &&
        lhs.discogsCatalogNumber == rhs.discogsCatalogNumber &&
        lhs.artworkURL == rhs.artworkURL
        // `artists` is not compared — it's transient
    }

    mutating func rebuildArtistRoles() {
        // Primary/featured roles from the artist tag.
        artists = ArtistSplitter.split(artist ?? "", isAlbumArtist: false)

        // album_artist role rows — mirrors coalesce(albumArtist, artist, 'Unknown Artist') fallback.
        let albumArtistRows: [(name: String, role: ArtistRole)]
        if let albumArtist, !albumArtist.isEmpty {
            albumArtistRows = ArtistSplitter.split(albumArtist, isAlbumArtist: true)
        } else if let artist, !artist.isEmpty {
            albumArtistRows = ArtistSplitter.split(artist, isAlbumArtist: true)
        } else {
            albumArtistRows = [(name: "Unknown Artist", role: .albumArtist)]
        }
        artists.append(contentsOf: albumArtistRows)
    }

}

/// Represents an album in the library
struct Album: Identifiable, Hashable {
    let id: String  // "artist|album" key
    let name: String
    let artist: String?
    let year: Int?
    var tracks: [LibraryTrack]
    
    var displayName: String {
        if let artist = artist, !artist.isEmpty {
            return "\(artist) - \(name)"
        }
        return name
    }
    
    var totalDuration: TimeInterval {
        tracks.reduce(0) { $0 + $1.duration }
    }
    
    var formattedDuration: String {
        let totalSeconds = Int(totalDuration)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, totalSeconds % 60)
        }
        return String(format: "%d:%02d", minutes, totalSeconds % 60)
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Represents an artist in the library
struct Artist: Identifiable, Hashable {
    let id: String  // Artist name as key
    let name: String
    var albums: [Album]
    
    var trackCount: Int {
        albums.reduce(0) { $0 + $1.tracks.count }
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Lightweight summary of an album for paginated display (no tracks loaded).
struct AlbumSummary: Identifiable {
    let id: String       // "albumArtist|album" key
    let name: String
    let artist: String?
    let year: Int?
    let trackCount: Int
}

/// Represents a local video file (movie) in the library
struct LocalVideo: Identifiable, Codable, Equatable {
    let id: UUID
    let url: URL
    var title: String
    var year: Int?
    var duration: TimeInterval
    var fileSize: Int64
    var dateAdded: Date

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.title = url.deletingPathExtension().lastPathComponent
        self.duration = 0
        self.fileSize = 0
        self.dateAdded = Date()
    }

    init(id: UUID, url: URL, title: String, year: Int?, duration: TimeInterval, fileSize: Int64, dateAdded: Date) {
        self.id = id
        self.url = url
        self.title = title
        self.year = year
        self.duration = duration
        self.fileSize = fileSize
        self.dateAdded = dateAdded
    }

    var formattedDuration: String {
        let totalSeconds = Int(duration)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, totalSeconds % 60)
        }
        return String(format: "%d:%02d", minutes, totalSeconds % 60)
    }

    /// Convert to a `.video` Track, which `loadTrack` routes to the video player
    func toTrack() -> Track {
        Track(url: url, title: title, duration: duration > 0 ? duration : nil, mediaType: .video)
    }
}

/// Represents a local playlist file (.m3u, .pls, .m3u8) in the library
struct LocalPlaylist: Identifiable, Codable, Hashable {
    let id: UUID
    let url: URL          // the .m3u/.pls file — stable natural key
    var title: String     // url.deletingPathExtension().lastPathComponent
    var fileSize: Int64
    var dateAdded: Date
    var scanFileSize: Int64?
    var scanModDate: Date?

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: LocalPlaylist, rhs: LocalPlaylist) -> Bool {
        lhs.id == rhs.id &&
        lhs.url == rhs.url &&
        lhs.title == rhs.title &&
        lhs.fileSize == rhs.fileSize &&
        lhs.dateAdded == rhs.dateAdded &&
        lhs.scanFileSize == rhs.scanFileSize &&
        lhs.scanModDate == rhs.scanModDate
    }
}

/// Represents a local TV episode in the library
struct LocalEpisode: Identifiable, Codable, Equatable {
    let id: UUID
    let url: URL
    var title: String
    var showTitle: String
    var seasonNumber: Int      // Defaults to 1 if unknown
    var episodeNumber: Int?
    var duration: TimeInterval
    var fileSize: Int64
    var dateAdded: Date

    init(url: URL, showTitle: String, seasonNumber: Int = 1, episodeNumber: Int? = nil) {
        self.id = UUID()
        self.url = url
        self.title = url.deletingPathExtension().lastPathComponent
        self.showTitle = showTitle
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.duration = 0
        self.fileSize = 0
        self.dateAdded = Date()
    }

    init(id: UUID, url: URL, title: String, showTitle: String, seasonNumber: Int, episodeNumber: Int?,
         duration: TimeInterval, fileSize: Int64, dateAdded: Date) {
        self.id = id
        self.url = url
        self.title = title
        self.showTitle = showTitle
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.duration = duration
        self.fileSize = fileSize
        self.dateAdded = dateAdded
    }

    var formattedDuration: String {
        let totalSeconds = Int(duration)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, totalSeconds % 60)
        }
        return String(format: "%d:%02d", minutes, totalSeconds % 60)
    }

    /// Convert to a `.video` Track, which `loadTrack` routes to the video player
    func toTrack() -> Track {
        Track(url: url, title: title, artist: showTitle, duration: duration > 0 ? duration : nil, mediaType: .video)
    }
}

/// A season within a local TV show (derived grouping, not persisted directly)
struct LocalSeason {
    let number: Int
    var episodes: [LocalEpisode]
}

/// A season's identity in the library: its show's title and its number.
struct LocalSeasonKey: Hashable {
    let showTitle: String
    let number: Int
}

/// A TV show grouping in the local library (derived, not persisted directly)
struct LocalShow: Identifiable {
    let id: String  // show title used as stable key
    let title: String
    var seasons: [LocalSeason]

    var episodeCount: Int {
        seasons.reduce(0) { $0 + $1.episodes.count }
    }

    /// Every episode, season by season
    var episodes: [LocalEpisode] { seasons.flatMap(\.episodes) }
}

/// Sort options for library browsing
enum LibrarySortOption: String, CaseIterable, Codable {
    case title = "Title"
    case artist = "Artist"
    case album = "Album"
    case dateAdded = "Date Added"
    case duration = "Duration"
    case playCount = "Play Count"
}

/// Filter options for library browsing
struct LibraryFilter: Codable {
    var searchText: String = ""
    var artists: Set<String> = []
    var albums: Set<String> = []
    var genres: Set<String> = []
    var yearRange: ClosedRange<Int>?
    
    var isEmpty: Bool {
        searchText.isEmpty && artists.isEmpty && albums.isEmpty && genres.isEmpty && yearRange == nil
    }
}

/// Per-watch-folder library counts used by folder-management UI.
struct WatchFolderSummary {
    let url: URL
    let trackCount: Int
    let movieCount: Int
    let episodeCount: Int
    /// Pre-computed at construction time to avoid filesystem I/O on the main thread during
    /// table view rendering (FileManager.fileExists on NAS paths can block for seconds).
    let isAvailable: Bool

    var totalCount: Int { trackCount + movieCount + episodeCount }
}

struct FileScanSignature: Codable, Hashable {
    let fileSize: Int64
    let contentModificationDate: Date?
}
