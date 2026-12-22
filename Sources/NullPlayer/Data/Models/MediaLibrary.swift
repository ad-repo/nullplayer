import Foundation
import AVFoundation
import AppKit
import SQLite
import os

/// The main media library manager
class MediaLibrary {
    
    // MARK: - Singleton
    
    static let shared = MediaLibrary()
    
    // MARK: - Properties
    //
    // Internal, not private, so the `MediaLibrary+*.swift` files reach them. The media collections and path
    // indexes are read and written only on `dataQueue`, the ratings maps only on `ratingsQueue`, and `isScanning`
    // and `scanProgress` only on the main thread (`scanGeneration`, which scans read too, has its own lock);
    // nothing outside those files touches them.
    
    /// Serial queue to guard library state (tracks, movies, episodes, signatures)
    let dataQueue = DispatchQueue(label: "NullPlayer.MediaLibrary.data")

    /// Separate queue for ratings — must NOT share dataQueue because draw() calls
    /// albumRating/artistRating on the main thread, and dataQueue is held for extended
    /// periods during import (O(N) pass, batch flushes), which blocks every frame.
    let ratingsQueue = DispatchQueue(label: "NullPlayer.MediaLibrary.ratings")
    
    /// All tracks in the library (guarded by dataQueue)
    var tracks: [LibraryTrack] = []
    
    /// Indexed by URL path for quick lookup (guarded by dataQueue)
    var tracksByPath: [String: LibraryTrack] = [:]
    
    /// Watch folders for automatic scanning (guarded by dataQueue)
    var watchFolders: [URL] = []

    /// Rescans what changes in the watch folders; told the folder list wherever it changes.
    let folderMonitor = WatchFolderMonitor(rescan: MediaLibrary.rescanChangedFolders)

    /// All local video files (movies) (guarded by dataQueue)
    var movies: [LocalVideo] = []

    /// All local TV episodes (guarded by dataQueue)
    var episodes: [LocalEpisode] = []

    /// All local playlist files (.m3u/.pls/.m3u8) (guarded by dataQueue)
    var playlists: [LocalPlaylist] = []

    /// URL-path index for quick video lookup (guarded by dataQueue)
    var moviesByPath: [String: LocalVideo] = [:]
    var episodesByPath: [String: LocalEpisode] = [:]
    var playlistsByPath: [String: LocalPlaylist] = [:]

    /// Album and artist ratings keyed by id (guarded by ratingsQueue, NOT dataQueue)
    var albumRatings: [String: Int] = [:]   // Key: album.id ("artist|album")
    var artistRatings: [String: Int] = [:]  // Key: artist.id (artist name)

    /// Incremental scan signatures keyed by file path (guarded by dataQueue)
    var scanSignaturesByPath: [String: FileScanSignature] = [:]

    /// Library file location
    let libraryURL: URL
    
    /// Whether the library is currently scanning (main thread only)
    var isScanning = false

    /// Scan progress (0.0 - 1.0) (main thread only)
    var scanProgress: Double = 0

    /// Incremented whenever a clear is requested; in-flight scans check this to discard stale results.
    /// Written on main and read from the scan's background closures, so it sits behind a lock.
    var scanGeneration: Int { scanGenerationLock.withLock { $0 } }
    private let scanGenerationLock = OSAllocatedUnfairLock(initialState: 0)

    /// Bumps the generation under the lock, so a read on a scan's background queue never sees a torn update.
    func advanceScanGeneration() { scanGenerationLock.withLock { $0 += 1 } }

    /// Throttle scan progress notifications to avoid excessive UI churn.
    var lastScanProgressEmitTime: CFAbsoluteTime = 0
    var lastScanProgressValue: Double = 0

    let store = MediaLibraryStore.shared
    var volumeMountObserver: Any?

    /// Serializes the relocation search and rewrite, so two runs cannot race each other's
    /// `loadLibrary`.
    let relocationQueue = DispatchQueue(label: "NullPlayer.MediaLibrary.relocation")

    let scanProgressStateQueue = DispatchQueue(label: "NullPlayer.MediaLibrary.scanProgressState")
    
    /// Notification names
    static let libraryDidChangeNotification = Notification.Name("MediaLibraryDidChange")
    static let scanProgressNotification = Notification.Name("MediaLibraryScanProgress")
    static let trackRatingDidChangeNotification = Notification.Name("MediaLibraryTrackRatingDidChange")
    
    // MARK: - Initialization
    
    private init() {
        // Create library directory
        let libraryDir = MediaLibraryStore.libraryDirectory
        
        try? FileManager.default.createDirectory(at: libraryDir, withIntermediateDirectories: true)
        
        libraryURL = libraryDir.appendingPathComponent("library.db")

        store.open()
        loadLibrary()
        setupVolumeMonitoring()

        // Trigger backfill if v2→v3 migration ran and track_artists are not yet populated
        if !UserDefaults.standard.bool(forKey: "trackArtistsBackfillComplete") {
            store.backfillTrackArtistsIfNeeded {
                self.loadLibrary()
                NotificationCenter.default.post(name: MediaLibrary.libraryDidChangeNotification, object: nil)
            }
        }
    }

    // MARK: - Thread-Safe Accessors
    
    var tracksSnapshot: [LibraryTrack] {
        dataQueue.sync { tracks }
    }
    
    var watchFoldersSnapshot: [URL] {
        dataQueue.sync { watchFolders }
    }

    var moviesSnapshot: [LocalVideo] {
        dataQueue.sync { movies }
    }

    var episodesSnapshot: [LocalEpisode] {
        dataQueue.sync { episodes }
    }

    var playlistsSnapshot: [LocalPlaylist] {
        dataQueue.sync {
            playlists.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    /// Returns all TV shows derived by grouping episodes by show title → season → episode number.
    func allShows() -> [LocalShow] {
        let snapshot = dataQueue.sync { episodes }
        var grouped: [String: [Int: [LocalEpisode]]] = [:]
        for ep in snapshot {
            grouped[ep.showTitle, default: [:]][ep.seasonNumber, default: []].append(ep)
        }
        return grouped.map { showTitle, seasonMap in
            let seasons = seasonMap.sorted { $0.key < $1.key }.map { num, eps in
                LocalSeason(number: num, episodes: eps.sorted {
                    ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0)
                })
            }
            return LocalShow(id: showTitle, title: showTitle, seasons: seasons)
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    // MARK: - Library Management
    
    /// Add a single track to the library (quick validates file before adding)
    /// Set skipValidation to true for internal use when validation was already done
    @discardableResult
    func addTrack(url: URL, skipValidation: Bool = false) -> LibraryTrack? {
        let path = url.path

        // Quick check under lock
        if let existing = dataQueue.sync(execute: { tracksByPath[path] }) {
            return existing
        }
        
        // Quick validate file (existence + extension check - fast)
        if !skipValidation {
            if let error = AudioFileValidator.quickValidate(url: url, includeVideo: false) {
                NSLog("MediaLibrary: Skipping invalid file '%@': %@", url.lastPathComponent, error)
                return nil
            }
        }
        
        // Create track with metadata outside lock
        var track = LibraryTrack(url: url)
        LibraryMetadataReader.parseMetadata(for: &track)
        let signature = signatureFromFileSystem(url: url, fallbackFileSize: track.fileSize)
        
        var didAdd = false
        var result: LibraryTrack?
        
        // The store insert happens under the same lock as the memory publish: a rating set in between
        // would otherwise update memory and match no stored row, and the insert would store nil.
        dataQueue.sync {
            if let existing = tracksByPath[path] {
                result = existing
                return
            }
            
            tracks.append(track)
            tracksByPath[path] = track
            if let signature {
                scanSignaturesByPath[path] = signature
            }
            result = track
            didAdd = true
            store.upsertTrack(track, sig: signature)
        }
        
        if didAdd {
            notifyChange()
        }

        return result
    }

    /// Add multiple tracks to the library (quick validates all files first)
    func addTracks(urls: [URL]) {
        guard !urls.isEmpty else { return }

        // Quick validate all files first (existence + extension - fast)
        let validation = AudioFileValidator.quickValidate(urls: urls, includeVideo: false)

        // Notify about invalid files
        if validation.hasInvalidFiles {
            AudioFileValidator.notifyInvalidFiles(validation.invalidFiles)
        }

        guard !validation.validURLs.isEmpty else { return }

        // When cue-split-on-import is enabled, the user may add the backing audio file
        // directly (Add Files…) rather than scanning its folder. Fold in any sibling .cue
        // in the same folder that backs one of the added files so the split pre-pass runs.
        // (Discovery only collects cues it enumerates from a directory; a directly-picked
        // audio file would otherwise never surface its sibling cue.)
        var importURLs = validation.validURLs
        if UserDefaults.standard.bool(forKey: "cueSplitOnImportEnabled") {
            importURLs.append(contentsOf: siblingCuesForAddedAudio(validation.validURLs))
        }

        importMedia(
            urls: importURLs,
            recursiveDirectories: false,
            includeVideo: false,
            isLibraryScan: false,
            cleanMissingFolderPaths: []
        )
    }

    /// Finds sibling `.cue` files (in the same folders as the supplied audio files) whose
    /// resolved backing — honoring the cue's `FILE` line, with the same-basename fallback —
    /// is one of those audio files. Returns the cue URLs so `addTracks` can fold them into the
    /// import and let the split pre-pass run. Bounded: only the added files' own directories are
    /// scanned, non-recursively.
    private func siblingCuesForAddedAudio(_ audioURLs: [URL]) -> [URL] {
        let addedPaths = Set(audioURLs.map { $0.standardizedFileURL.path })
        let dirs = Set(audioURLs.map { $0.deletingLastPathComponent().standardizedFileURL })

        var result: [URL] = []
        var seen = Set<String>()
        for dir in dirs {
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { continue }
            for entry in entries where entry.pathExtension.lowercased() == "cue" {
                guard let cue = try? CueSheet.parse(from: entry) else { continue }
                let backing = CueAlbumSplitter.resolveBackingFileWithFallback(for: entry, fileName: cue.fileName)
                guard addedPaths.contains(backing.standardizedFileURL.path) else { continue }
                if seen.insert(entry.standardizedFileURL.path).inserted {
                    result.append(entry)
                }
            }
        }
        return result
    }
    
    /// Remove a track from the library
    func removeTrack(_ track: LibraryTrack) {
        dataQueue.sync {
            tracks.removeAll { $0.id == track.id }
            tracksByPath.removeValue(forKey: track.url.path)
            scanSignaturesByPath.removeValue(forKey: track.url.path)
            store.deleteTrackByPath(track.url.path)
        }
        notifyChange()
    }

    /// Remove tracks by URL
    func removeTracks(urls: [URL]) {
        let pathsToRemove = Set(urls.map(\.path))
        guard !pathsToRemove.isEmpty else { return }

        dataQueue.sync {
            tracks.removeAll { pathsToRemove.contains($0.url.path) }
            for path in pathsToRemove {
                tracksByPath.removeValue(forKey: path)
                scanSignaturesByPath.removeValue(forKey: path)
            }
            for path in pathsToRemove { store.deleteTrackByPath(path) }
        }
        notifyChange()
    }
    
    /// Clear all local media entries from the library (tracks, movies, episodes, playlists).
    /// Watch folders are preserved.
    func clearLibrary() {
        NSLog("MediaLibrary: Clearing entire library")
        advanceScanGeneration()
        cancelScanIfActive()
        dataQueue.sync {
            tracks.removeAll()
            tracksByPath.removeAll()
            movies.removeAll()
            moviesByPath.removeAll()
            episodes.removeAll()
            episodesByPath.removeAll()
            playlists.removeAll()
            playlistsByPath.removeAll()
            scanSignaturesByPath.removeAll()
            store.deleteAllMedia()
        }
        ratingsQueue.sync {
            albumRatings.removeAll()
            artistRatings.removeAll()
        }
        notifyChange()
    }

    /// Clear music entries only (tracks + track-derived ratings).
    /// Movies, TV episodes, and watch folders are preserved.
    func clearMusicLibrary() {
        NSLog("MediaLibrary: Clearing music library")
        advanceScanGeneration()
        cancelScanIfActive()
        dataQueue.sync {
            tracks.removeAll()
            tracksByPath.removeAll()
            scanSignaturesByPath = scanSignaturesByPath.filter { path, _ in
                moviesByPath[path] != nil || episodesByPath[path] != nil
            }
            store.deleteAllTracks()
        }
        ratingsQueue.sync {
            albumRatings.removeAll()
            artistRatings.removeAll()
        }
        notifyChange()
    }

    /// Clear movie entries only.
    /// Music tracks, TV episodes, and watch folders are preserved.
    func clearMovieLibrary() {
        NSLog("MediaLibrary: Clearing movie library")
        advanceScanGeneration()
        cancelScanIfActive()
        dataQueue.sync {
            movies.removeAll()
            moviesByPath.removeAll()
            scanSignaturesByPath = scanSignaturesByPath.filter { path, _ in
                tracksByPath[path] != nil || episodesByPath[path] != nil
            }
        }
        store.deleteAllMovies()
        notifyChange()
    }

    /// Clear TV entries only (episodes/shows).
    /// Music tracks, movies, and watch folders are preserved.
    func clearTVLibrary() {
        NSLog("MediaLibrary: Clearing TV library")
        advanceScanGeneration()
        cancelScanIfActive()
        dataQueue.sync {
            episodes.removeAll()
            episodesByPath.removeAll()
            scanSignaturesByPath = scanSignaturesByPath.filter { path, _ in
                tracksByPath[path] != nil || moviesByPath[path] != nil
            }
        }
        store.deleteAllEpisodes()
        notifyChange()
    }
    
    /// Update play statistics for a track
    func recordPlay(for track: LibraryTrack) {
        var updatedTrack: LibraryTrack?
        dataQueue.sync {
            guard let index = tracks.firstIndex(where: { $0.id == track.id }) else { return }
            tracks[index].playCount += 1
            tracks[index].lastPlayed = Date()
            tracksByPath[track.url.path] = tracks[index]
            updatedTrack = tracks[index]
        }
        if let t = updatedTrack {
            store.updatePlayStats(trackId: t.id, playCount: t.playCount, lastPlayed: t.lastPlayed ?? Date())
        }
    }
    
    /// Set the rating for a track
    /// - Parameters:
    ///   - trackId: The UUID of the track to rate
    ///   - rating: Rating on 0-10 scale (matching Plex), or nil to clear
    func setRating(for trackId: UUID, rating: Int?) {
        var didUpdate = false
        dataQueue.sync {
            guard let index = tracks.firstIndex(where: { $0.id == trackId }) else { return }
            tracks[index].rating = rating
            tracksByPath[tracks[index].url.path] = tracks[index]
            didUpdate = true
        }
        if didUpdate {
            store.updateTrackRating(trackId: trackId, rating: rating)
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.trackRatingDidChangeNotification, object: trackId)
            }
        }
    }
    
    func albumRating(for albumId: String) -> Int? {
        ratingsQueue.sync { albumRatings[albumId] }
    }

    func artistRating(for artistId: String) -> Int? {
        ratingsQueue.sync { artistRatings[artistId] }
    }

    func setAlbumRating(albumId: String, rating: Int?) {
        ratingsQueue.sync {
            if let rating = rating { albumRatings[albumId] = rating }
            else { albumRatings.removeValue(forKey: albumId) }
        }
        // No libraryDidChange: the browser reloads its rows from the first page on it, which drops an
        // album opened from a later page. The caller refreshes the album's row instead.
        store.setAlbumRating(albumId: albumId, rating: rating)
    }

    func setArtistRating(artistId: String, rating: Int?) {
        ratingsQueue.sync {
            if let rating = rating { artistRatings[artistId] = rating }
            else { artistRatings.removeValue(forKey: artistId) }
        }
        store.setArtistRating(artistId: artistId, rating: rating)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.libraryDidChangeNotification, object: nil)
        }
    }

    /// Stores a tag edit on the track at `url`. `merge` gets the track as the library holds it now and returns
    /// the row to store, all in one `dataQueue` step, so no other change to the row (a rating, say) lands
    /// between the read and the write. False when the track is not in the library (removed while its editor
    /// was open), and false when the database did not store it, in which case the in-memory row is left as it was.
    @discardableResult
    func updateTrack(atURL url: URL, merge: (LibraryTrack) -> LibraryTrack) -> Bool {
        let path = url.path
        return dataQueue.sync {
            // In-memory miss: browser edit panels can be opened before the cache loads a track.
            // Only persist if the row still exists in the DB, so a stale editor cannot recreate a removed row.
            guard let current = tracksByPath[path] ?? store.track(forURL: url) else { return false }
            var track = merge(current)
            track.rebuildArtistRoles()
            let sig = signatureFromFileSystem(url: url, fallbackFileSize: track.fileSize)
            guard store.upsertTrack(track, sig: sig) else { return false }
            if let index = tracks.firstIndex(where: { $0.url.path == path }) { tracks[index] = track } else { tracks.append(track) }
            tracksByPath[path] = track
            if let s = sig { scanSignaturesByPath[path] = s }
            notifyChange()
            return true
        }
    }

    /// Stores a tag edit on the movie at `url`, read and merged in one `dataQueue` step (see `updateTrack(atURL:merge:)`).
    /// False when the movie is gone or the database did not store it.
    @discardableResult
    func updateMovie(atURL url: URL, merge: (LocalVideo) -> LocalVideo) -> Bool {
        let path = url.path
        return dataQueue.sync {
            guard let index = movies.firstIndex(where: { $0.url.path == path }) else { return false }
            let movie = merge(movies[index])
            let sig = signatureFromFileSystem(url: url, fallbackFileSize: movie.fileSize)
            guard store.upsertMovie(movie, sig: sig) else { return false }
            movies[index] = movie
            moviesByPath[path] = movie
            if let s = sig { scanSignaturesByPath[path] = s }
            notifyChange()
            return true
        }
    }

    /// Stores a tag edit on the episode at `url`, read and merged in one `dataQueue` step (see `updateTrack(atURL:merge:)`).
    /// False when the episode is gone or the database did not store it.
    @discardableResult
    func updateEpisode(atURL url: URL, merge: (LocalEpisode) -> LocalEpisode) -> Bool {
        let path = url.path
        return dataQueue.sync {
            guard let index = episodes.firstIndex(where: { $0.url.path == path }) else { return false }
            let episode = merge(episodes[index])
            let sig = signatureFromFileSystem(url: url, fallbackFileSize: episode.fileSize)
            guard store.upsertEpisode(episode, sig: sig) else { return false }
            episodes[index] = episode
            episodesByPath[path] = episode
            if let s = sig { scanSignaturesByPath[path] = s }
            notifyChange()
            return true
        }
    }

    /// Remove a movie from the library (file is not deleted)
    func removeMovie(_ movie: LocalVideo) {
        removeMovies(urls: [movie.url])
    }

    /// Remove movies by URL
    func removeMovies(urls: [URL]) {
        let pathsToRemove = Set(urls.map(\.path))
        guard !pathsToRemove.isEmpty else { return }

        dataQueue.sync {
            movies.removeAll { pathsToRemove.contains($0.url.path) }
            for path in pathsToRemove {
                moviesByPath.removeValue(forKey: path)
                scanSignaturesByPath.removeValue(forKey: path)
            }
            store.deleteMovies(byURLs: pathsToRemove.map(URL.init(fileURLWithPath:)))
        }
        notifyChange()
    }

    /// Remove episodes by URL
    func removeEpisodes(urls: [URL]) {
        let paths = Set(urls.map(\.path))
        guard !paths.isEmpty else { return }
        removeEpisodes(matching: { paths.contains($0.url.path) })
    }

    /// Remove every episode of the given shows, as they are in the library now (files are not deleted)
    func removeShows(titles: Set<String>) {
        removeEpisodes(matching: { titles.contains($0.showTitle) })
    }

    /// Remove every episode of the given seasons, as they are in the library now (files are not deleted)
    func removeSeasons(_ seasons: Set<LocalSeasonKey>) {
        removeEpisodes(matching: { seasons.contains(LocalSeasonKey(showTitle: $0.showTitle, number: $0.seasonNumber)) })
    }

    private func removeEpisodes(matching shouldRemove: (LocalEpisode) -> Bool) {
        dataQueue.sync {
            let toRemove = episodes.filter(shouldRemove)
            toRemove.forEach {
                episodesByPath.removeValue(forKey: $0.url.path)
                scanSignaturesByPath.removeValue(forKey: $0.url.path)
            }
            episodes.removeAll(where: shouldRemove)
            store.deleteEpisodes(byURLs: toRemove.map(\.url))
        }
        notifyChange()
    }

    /// Find a library track by its file URL
    func findTrack(byURL url: URL) -> LibraryTrack? {
        dataQueue.sync { tracksByPath[url.path] }
    }

    func findMovie(byURL url: URL) -> LocalVideo? {
        dataQueue.sync { moviesByPath[url.path] }
    }

    func findEpisode(byURL url: URL) -> LocalEpisode? {
        dataQueue.sync { episodesByPath[url.path] }
    }
    
    // MARK: - Querying
    
    /// Get all unique artists
    func allArtists() -> [Artist] {
        var artistDict: [String: [LibraryTrack]] = [:]
        for track in tracksSnapshot {
            let albumArtistNames = track.artists
                .filter { $0.role == .albumArtist }
                .map { $0.name }
            // Fallback to raw albumArtist/artist if artists not yet populated (e.g. quick-add pass)
            let effectiveNames = albumArtistNames.isEmpty
                ? [track.albumArtist ?? track.artist ?? "Unknown Artist"]
                : albumArtistNames
            for name in effectiveNames {
                artistDict[name, default: []].append(track)
            }
        }
        return artistDict.map { name, tracks in
            let albums = albumsForTracks(tracks)
            return Artist(id: name, name: name, albums: albums)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    
    /// Get all unique albums
    func allAlbums() -> [Album] {
        var albumDict: [String: [LibraryTrack]] = [:]
        for track in tracksSnapshot {
            let albumName = track.album ?? "Unknown Album"
            let artistName = track.albumArtist ?? track.artist ?? "Unknown Artist"
            let key = "\(artistName)|\(albumName)"
            albumDict[key, default: []].append(track)
        }
        
        return albumDict.map { key, tracks in
            let firstTrack = tracks.first
            return Album(
                id: key,
                name: firstTrack?.album ?? "Unknown Album",
                artist: firstTrack?.albumArtist ?? firstTrack?.artist,
                year: firstTrack?.year,
                tracks: tracks.sorted {
                    // Sort by disc number first, then track number
                    let disc0 = $0.discNumber ?? 1
                    let disc1 = $1.discNumber ?? 1
                    if disc0 != disc1 { return disc0 < disc1 }
                    return ($0.trackNumber ?? 0) < ($1.trackNumber ?? 0)
                }
            )
        }.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
    
    /// Get all unique genres
    func allGenres() -> [String] {
        let genres = Set(tracksSnapshot.compactMap { $0.genre })
        return genres.sorted()
    }
    
    /// Search tracks
    func search(query: String) -> [LibraryTrack] {
        let snapshot = tracksSnapshot
        guard !query.isEmpty else { return snapshot }
        
        let lowercaseQuery = query.lowercased()
        return snapshot.filter { track in
            track.title.lowercased().contains(lowercaseQuery) ||
            (track.artist?.lowercased().contains(lowercaseQuery) ?? false) ||
            (track.album?.lowercased().contains(lowercaseQuery) ?? false)
        }
    }
    
    /// Filter and sort tracks
    func filteredTracks(filter: LibraryFilter, sortBy: LibrarySortOption, ascending: Bool = true) -> [LibraryTrack] {
        var result = tracksSnapshot
        
        // Apply search filter
        if !filter.searchText.isEmpty {
            let query = filter.searchText.lowercased()
            result = result.filter { track in
                track.title.lowercased().contains(query) ||
                (track.artist?.lowercased().contains(query) ?? false) ||
                (track.album?.lowercased().contains(query) ?? false)
            }
        }
        
        // Apply artist filter
        if !filter.artists.isEmpty {
            result = result.filter { track in
                let albumArtistNames = track.artists.filter { $0.role == .albumArtist }.map { $0.name }
                if albumArtistNames.isEmpty {
                    // Fallback for tracks loaded before backfill completes
                    guard let name = track.albumArtist ?? track.artist else { return false }
                    return filter.artists.contains(name)
                }
                return albumArtistNames.contains { filter.artists.contains($0) }
            }
        }
        
        // Apply album filter
        if !filter.albums.isEmpty {
            result = result.filter { track in
                guard let album = track.album else { return false }
                return filter.albums.contains(album)
            }
        }
        
        // Apply genre filter
        if !filter.genres.isEmpty {
            result = result.filter { track in
                guard let genre = track.genre else { return false }
                return filter.genres.contains(genre)
            }
        }
        
        // Apply year filter
        if let yearRange = filter.yearRange {
            result = result.filter { track in
                guard let year = track.year else { return false }
                return yearRange.contains(year)
            }
        }
        
        // Sort
        result.sort { a, b in
            let comparison: ComparisonResult
            switch sortBy {
            case .title:
                comparison = a.title.localizedCaseInsensitiveCompare(b.title)
            case .artist:
                comparison = (a.artist ?? "").localizedCaseInsensitiveCompare(b.artist ?? "")
            case .album:
                comparison = (a.album ?? "").localizedCaseInsensitiveCompare(b.album ?? "")
            case .dateAdded:
                comparison = a.dateAdded.compare(b.dateAdded)
            case .duration:
                comparison = a.duration < b.duration ? .orderedAscending : (a.duration > b.duration ? .orderedDescending : .orderedSame)
            case .playCount:
                comparison = a.playCount < b.playCount ? .orderedAscending : (a.playCount > b.playCount ? .orderedDescending : .orderedSame)
            }
            return ascending ? (comparison == .orderedAscending) : (comparison == .orderedDescending)
        }
        
        return result
    }
    
    // MARK: - Persistence (SQLite-backed — individual mutations are persisted immediately via store)

    func loadLibrary() {
        let rawTracks = store.allTracks()
        let trackURLStrings = rawTracks.map { $0.url.absoluteString }
        let artistsByURL = store.artistsForURLs(trackURLStrings)
        let loadedTracks = rawTracks.map { track -> LibraryTrack in
            var t = track
            t.artists = artistsByURL[t.url.absoluteString] ?? []
            return t
        }
        let loadedMovies = store.allMovies()
        let loadedEpisodes = store.allEpisodes()
        let loadedPlaylists = store.allPlaylists()
        let loadedWatchFolders = store.allWatchFolders()
        let loadedAlbumRatings = store.albumRatings()
        let loadedArtistRatings = store.artistRatings()
        let loadedSignatures = store.allSignatures()

        let normalizedWatchFolders = Self.normalizedUniqueWatchFolderURLs(loadedWatchFolders)
        ratingsQueue.sync {
            albumRatings = loadedAlbumRatings
            artistRatings = loadedArtistRatings
        }
        folderMonitor.watch(normalizedWatchFolders)
        dataQueue.sync {
            tracks = loadedTracks
            watchFolders = normalizedWatchFolders
            movies = loadedMovies
            episodes = loadedEpisodes
            playlists = loadedPlaylists
            scanSignaturesByPath = loadedSignatures

            // Rebuild indices
            tracksByPath.removeAll()
            for track in tracks { tracksByPath[track.url.path] = track }
            moviesByPath.removeAll()
            for movie in movies { moviesByPath[movie.url.path] = movie }
            episodesByPath.removeAll()
            for episode in episodes { episodesByPath[episode.url.path] = episode }
            playlistsByPath.removeAll()
            for playlist in playlists { playlistsByPath[playlist.url.path] = playlist }
            scanSignaturesByPath = scanSignaturesByPath.filter { path, _ in
                tracksByPath[path] != nil || moviesByPath[path] != nil || episodesByPath[path] != nil || playlistsByPath[path] != nil
            }
        }
    }
    
    // MARK: - Volume Monitoring

    func setupVolumeMonitoring() {
        volumeMountObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSNotification.Name("NSWorkspaceDidMountNotification"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let mountedURL = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            let mountedPath = mountedURL.path
            let affected = self.watchFoldersSnapshot.filter { $0.path.hasPrefix(mountedPath + "/") || $0.path == mountedPath }
            guard !affected.isEmpty else { return }
            NSLog("MediaLibrary: Volume mounted at '%@' — rescanning %d watch folder(s)", mountedPath, affected.count)
            for folder in affected {
                self.rescanWatchFolder(folder, cleanMissing: true)
            }
        }
    }

    func notifyChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.libraryDidChangeNotification, object: nil)
        }
    }

    func notifyChangeCoalesced(delay: TimeInterval = 0.25) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            NotificationCenter.default.post(name: Self.libraryDidChangeNotification, object: nil)
        }
    }

    // MARK: - Helpers
    
    private func albumsForTracks(_ tracks: [LibraryTrack]) -> [Album] {
        var albumDict: [String: [LibraryTrack]] = [:]
        
        for track in tracks {
            let albumName = track.album ?? "Unknown Album"
            albumDict[albumName, default: []].append(track)
        }
        
        return albumDict.map { name, tracks in
            let firstTrack = tracks.first
            return Album(
                id: "\(firstTrack?.artist ?? "")|\(name)",
                name: name,
                artist: firstTrack?.albumArtist ?? firstTrack?.artist,
                year: firstTrack?.year,
                tracks: tracks.sorted {
                    // Sort by disc number first, then track number
                    let disc0 = $0.discNumber ?? 1
                    let disc1 = $1.discNumber ?? 1
                    if disc0 != disc1 { return disc0 < disc1 }
                    return ($0.trackNumber ?? 0) < ($1.trackNumber ?? 0)
                }
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func normalizedUniqueWatchFolderURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let normalized = normalizedWatchFolderURL(url)
            let path = normalized.path
            if seen.insert(path).inserted {
                result.append(normalized)
            }
        }
        return result
    }

}

// MARK: - Persistence Data Structure

private struct LibraryData: Codable {
    let tracks: [LibraryTrack]
    let watchFolders: [URL]
    let movies: [LocalVideo]
    let episodes: [LocalEpisode]
    let albumRatings: [String: Int]
    let artistRatings: [String: Int]
    let scanSignaturesByPath: [String: FileScanSignature]

    init(tracks: [LibraryTrack], watchFolders: [URL], movies: [LocalVideo],
         episodes: [LocalEpisode], albumRatings: [String: Int], artistRatings: [String: Int],
         scanSignaturesByPath: [String: FileScanSignature]) {
        self.tracks = tracks; self.watchFolders = watchFolders
        self.movies = movies; self.episodes = episodes
        self.albumRatings = albumRatings; self.artistRatings = artistRatings
        self.scanSignaturesByPath = scanSignaturesByPath
    }

    // Backwards-compatible: existing library.json files may lack newer keys
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tracks = try container.decode([LibraryTrack].self, forKey: .tracks)
        watchFolders = try container.decode([URL].self, forKey: .watchFolders)
        movies = try container.decodeIfPresent([LocalVideo].self, forKey: .movies) ?? []
        episodes = try container.decodeIfPresent([LocalEpisode].self, forKey: .episodes) ?? []
        albumRatings = try container.decodeIfPresent([String: Int].self, forKey: .albumRatings) ?? [:]
        artistRatings = try container.decodeIfPresent([String: Int].self, forKey: .artistRatings) ?? [:]
        scanSignaturesByPath = try container.decodeIfPresent([String: FileScanSignature].self, forKey: .scanSignaturesByPath) ?? [:]
    }
}

// MARK: - Library Errors

enum LibraryError: LocalizedError {
    case noLibraryFile
    case backupNotFound
    case invalidBackupFile
    
    var errorDescription: String? {
        switch self {
        case .noLibraryFile:
            return "No library file exists to backup."
        case .backupNotFound:
            return "The backup file was not found."
        case .invalidBackupFile:
            return "The backup file is invalid or corrupted."
        }
    }
}
