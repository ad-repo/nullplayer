import Foundation
import NullPlayerCore

/// A Plex server's rows, as fetched for the selected library. Replacing it with a fresh value
/// drops every one of them; the expansion of their rows is collapsed alongside.
struct PlexBrowserCache {
    var artists: [PlexArtist] = []
    var albums: [PlexAlbum] = []
    /// Album count per artist id, counted from the albums' `parentKey`.
    var artistAlbumCounts: [String: Int] = [:]
    var artistGroupsByName: [String: [PlexArtist]] = [:]
    var albumsByArtistGroupKey: [String: [PlexAlbum]] = [:]
    var albumCountsByArtistGroupKey: [String: Int] = [:]
    /// Albums fetched on expand, by artist group key.
    var artistAlbums: [String: [PlexAlbum]] = [:]
    /// Albums fetched for a search result's artist, by normalized name (search ids can vary).
    var artistAlbumsByName: [String: [PlexAlbum]] = [:]
    var albumTracks: [String: [PlexTrack]] = [:]
    var movies: [PlexMovie] = []
    var shows: [PlexShow] = []
    var showSeasons: [String: [PlexSeason]] = [:]
    var seasonEpisodes: [String: [PlexEpisode]] = [:]
    /// Playlists span the server's libraries, so picking another library keeps them.
    var playlists: [PlexPlaylist] = []
    var playlistTracks: [String: [PlexTrack]] = [:]
    var searchResults: PlexSearchResults?

    /// Set an album's or track's rating in every list here, so a rebuild shows it rather than the old one.
    mutating func setRating(_ ratingKey: String, userRating: Double?) {
        func set(_ albums: inout [PlexAlbum]) {
            for index in albums.indices where albums[index].id == ratingKey { albums[index].userRating = userRating }
        }
        func set(_ tracks: inout [PlexTrack]) {
            for index in tracks.indices where tracks[index].id == ratingKey { tracks[index].userRating = userRating }
        }
        set(&albums)
        for key in albumsByArtistGroupKey.keys { set(&albumsByArtistGroupKey[key, default: []]) }
        for key in artistAlbums.keys { set(&artistAlbums[key, default: []]) }
        for key in artistAlbumsByName.keys { set(&artistAlbumsByName[key, default: []]) }
        for key in albumTracks.keys { set(&albumTracks[key, default: []]) }
        for key in playlistTracks.keys { set(&playlistTracks[key, default: []]) }
    }
}

extension ServerMusicCache {
    /// Set a song's rating, on its server's scale, in every song list here, so a rebuild shows it
    /// rather than the old one.
    mutating func setSongRating(_ id: String, userRating: Int?) {
        func set(_ songs: inout [Server.Song]) {
            for index in songs.indices where songs[index].id == id { songs[index].userRating = userRating }
        }
        for key in albumSongs.keys { set(&albumSongs[key, default: []]) }
        for key in playlistTracks.keys { set(&playlistTracks[key, default: []]) }
    }
}

extension ServerMusicCache where Server == SubsonicManager {
    /// Set an album's or song's rating (1–5) in every list here.
    mutating func setRating(_ id: String, stars: Int?) {
        func set(_ albums: inout [SubsonicAlbum]) {
            for index in albums.indices where albums[index].id == id { albums[index].userRating = stars }
        }
        set(&albums)
        for key in artistAlbums.keys { set(&artistAlbums[key, default: []]) }
        setSongRating(id, userRating: stars)
    }
}

/// Each row's EQ profile marker by row id, for the store revision it was read at, so a paint reads
/// no store. A new list starts empty (`LibraryBrowserModel.displayItems`).
struct LibraryRowEQMarkers {
    private var marks: [String: Bool] = [:]
    private var revision = -1

    mutating func marked(_ id: String, revision: Int, read: () -> Bool) -> Bool {
        if revision != self.revision {
            marks.removeAll()
            self.revision = revision
        }
        if let marked = marks[id] { return marked }
        let marked = read()
        marks[id] = marked
        return marked
    }
}
