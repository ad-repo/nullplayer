import AppKit
import NullPlayerCore
import UniformTypeIdentifiers

/// The local library's row actions: tags, ratings, Show in Finder, Remove from Library and
/// delete from disk, and adding files, folders and dropped items.
///
/// Every library change posts `MediaLibrary`'s change notification, and the model's debounced
/// reload picks it up, so nothing here reloads the rows itself.
extension LibraryBrowserActions {

    /// The library's own row for `track`. A Folders-tab row for a file the library has not scanned
    /// (copied into a watch folder in Finder, say) is a placeholder built from its URL alone: no tags,
    /// and an id the library does not know, so editing, rating or seeding radio from it did nothing
    /// (#361). Importing the file reads its tags; a scanned track comes back as it is. Reads the file,
    /// so it is off main unless the caller is already off main.
    nonisolated static func imported(_ track: LibraryTrack) -> LibraryTrack {
        MediaLibrary.shared.addTrack(url: track.url) ?? track
    }

    /// Runs `body` on main with the library's row for `track`: a row the library has is used as it
    /// is, and an unscanned file is imported on a background queue first.
    private func withLibraryRow(_ track: LibraryTrack, _ body: @escaping @MainActor (LibraryTrack) -> Void) {
        if let known = MediaLibrary.shared.findTrack(byURL: track.url) { return body(known) }
        DispatchQueue.global(qos: .userInitiated).async {
            let row = Self.imported(track)
            DispatchQueue.main.async { MainActor.assumeIsolated { body(row) } }
        }
    }

    // MARK: - Tags

    func showTags(_ track: LibraryTrack) {
        let kind = ObjectIdentifier(TagsPanel.self)
        let request = nextTagRequest(kind)
        withLibraryRow(track) { row in
            guard self.tagRequests[kind] == request else { return }
            let panel = TagsPanel(track: row)
            self.present(panel) { panel.show() }
        }
    }

    func editTags(_ track: LibraryTrack) {
        let kind = ObjectIdentifier(EditTagsPanel.self)
        let request = nextTagRequest(kind)
        withLibraryRow(track) { row in
            guard self.tagRequests[kind] == request else { return }
            let panel = EditTagsPanel(track: row)
            panel.onSave = { [weak model = self.model] in model?.reloadLocalBrowserAfterMetadataEdit() }
            self.present(panel) { panel.show() }
        }
    }

    func editAlbumTags(_ album: Album) {
        let panel = EditAlbumTagsPanel(album: album)
        panel.onSave = { [weak model] in model?.reloadLocalBrowserAfterMetadataEdit() }
        present(panel) { panel.show() }
    }

    func editVideoTags(_ video: EditVideoTagsPanel.VideoItem) {
        let panel = EditVideoTagsPanel(item: video)
        panel.onSave = { [weak model] in model?.reloadLocalBrowserAfterMetadataEdit() }
        present(panel) { panel.show() }
    }

    /// Numbers a Tags request of `kind`. An import that finishes after a newer request of the same kind
    /// must not open its panel over that one, so only the newest request opens.
    private func nextTagRequest(_ kind: ObjectIdentifier) -> Int {
        let request = (tagRequests[kind] ?? 0) + 1
        tagRequests[kind] = request
        return request
    }

    /// Show `panel`, closing the last one of its kind.
    private func present(_ panel: NSWindow, show: () -> Void) {
        let kind = ObjectIdentifier(type(of: panel))
        tagPanels[kind]?.close()
        tagPanels[kind] = panel
        show()
    }

    // MARK: - Ratings

    /// The library rates on 0–10; nil clears.
    private static func libraryRating(_ stars: Int) -> Int? { stars > 0 ? stars * 2 : nil }

    func rateLocalTrack(_ track: LibraryTrack, stars: Int) {
        let rating = Self.libraryRating(stars)
        withLibraryRow(track) { row in
            MediaLibrary.shared.setRating(for: row.id, rating: rating)
            self.replaceRow { type in
                // Matched by URL: an unscanned Folders row keeps a placeholder id that the import replaced.
                guard case .localTrack(let shown) = type, shown.url == row.url else { return nil }
                var updated = row
                updated.rating = rating
                return .localTrack(updated)
            }
        }
    }

    func rateLocalAlbum(_ albumId: String, stars: Int) {
        MediaLibrary.shared.setAlbumRating(albumId: albumId, rating: Self.libraryRating(stars))
        // The rating is read from the library, so the row only needs rewriting to repaint it.
        replaceRow { type in
            guard case .localAlbum(let album) = type, album.id == albumId else { return nil }
            return .localAlbum(album)
        }
    }

    func rateLocalArtist(_ artistId: String, stars: Int) {
        MediaLibrary.shared.setArtistRating(artistId: artistId, rating: Self.libraryRating(stars))
    }

    // MARK: - Finder

    func showInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Remove from Library

    func removeLocalTracks(clicked track: LibraryTrack) {
        let tracks = selectedLocalTracks(clicked: track)
        if tracks.count == 1 {
            MediaLibrary.shared.removeTrack(track)
        } else {
            MediaLibrary.shared.removeTracks(urls: tracks.map(\.url))
        }
    }

    func removeLocalAlbums(clicked album: Album) {
        let albums = selectedLocalAlbums(clicked: album)
        let tracks = albums.flatMap(LibraryPlayable.libraryTracks(of:))
        let name = albums.count == 1 ? "\"\(album.name)\"" : "\(albums.count) Albums"
        guard Self.confirmRemove(name, count: tracks.count, noun: "track") else { return }
        MediaLibrary.shared.removeTracks(urls: tracks.map(\.url))
    }

    func removeLocalArtists(clicked artist: Artist) {
        let artists = selectedLocalArtists(clicked: artist)
        let tracks = Self.libraryTracks(of: artists)
        let name = artists.count == 1 ? "\"\(artist.name)\"" : "\(artists.count) Artists"
        guard Self.confirmRemove(name, count: tracks.count, noun: "track") else { return }
        MediaLibrary.shared.removeTracks(urls: tracks.map(\.url))
    }

    func removeLocalMovies(clicked movie: LocalVideo) {
        let movies = selection(of: movie, as: { if case .localMovie(let m) = $0 { return m }; return nil }, id: \.id)
        if movies.count == 1 {
            MediaLibrary.shared.removeMovie(movie)
        } else {
            MediaLibrary.shared.removeMovies(urls: movies.map(\.url))
        }
    }

    func removeLocalEpisodes(clicked episode: LocalEpisode) {
        let episodes = selection(of: episode, as: { if case .localEpisode(let e) = $0 { return e }; return nil }, id: \.url)
        MediaLibrary.shared.removeEpisodes(urls: episodes.map(\.url))
    }

    func removeLocalShows(clicked show: LocalShow) {
        let shows = selection(of: show, as: { if case .localShow(let s) = $0 { return s }; return nil }, id: \.id)
        let name = shows.count == 1 ? "\"\(show.title)\"" : "\(shows.count) Shows"
        guard Self.confirmRemove(name, count: shows.reduce(0) { $0 + $1.episodeCount }, noun: "episode") else { return }
        MediaLibrary.shared.removeShows(titles: Set(shows.map(\.title)))
    }

    func removeLocalSeasons(clicked season: LocalSeason, showTitle: String) {
        let seasons = selection(of: (season: season, show: showTitle),
                                as: { if case .localSeason(let s, let t) = $0 { return (s, t) }; return nil },
                                id: { LocalSeasonKey(showTitle: $0.show, number: $0.season.number) })
        let name = seasons.count == 1 ? "Season \(season.number) of \"\(showTitle)\"" : "\(seasons.count) Seasons"
        guard Self.confirmRemove(name, count: seasons.reduce(0) { $0 + $1.season.episodes.count }, noun: "episode")
        else { return }
        MediaLibrary.shared.removeSeasons(Set(seasons.map { LocalSeasonKey(showTitle: $0.show, number: $0.season.number) }))
    }

    private static func confirmRemove(_ name: String, count: Int, noun: String) -> Bool {
        confirm("Remove \(name) from Library?",
                "This will remove \(count) \(noun)\(count == 1 ? "" : "s"). Files will not be deleted.",
                confirmTitle: "Remove")
    }

    // MARK: - Delete from disk

    func deleteLocalTracks(clicked track: LibraryTrack) {
        deleteFromDisk(selectedLocalTracks(clicked: track))
    }

    func deleteLocalAlbums(clicked album: Album) {
        deleteFromDisk(selectedLocalAlbums(clicked: album).flatMap(LibraryPlayable.libraryTracks(of:)))
    }

    func deleteLocalArtists(clicked artist: Artist) {
        deleteFromDisk(Self.libraryTracks(of: selectedLocalArtists(clicked: artist)))
    }

    /// Move the files to the Trash, or delete them outright, then drop them from the library.
    private func deleteFromDisk(_ tracks: [LibraryTrack]) {
        guard !tracks.isEmpty else { return }
        let moveToTrash = NSButton(checkboxWithTitle: "Move to Trash instead of deleting permanently", target: nil, action: nil)
        moveToTrash.state = .on
        guard Self.confirm(tracks.count == 1 ? "Delete file from disk?" : "Delete \(tracks.count) files from disk?",
                           "This will permanently delete the file(s) from your computer. This action cannot be undone.",
                           confirmTitle: "Delete", style: .critical, accessory: moveToTrash) else { return }

        var failedFiles: [String] = []
        var removed: [LibraryTrack] = []
        for track in tracks {
            do {
                if moveToTrash.state == .on {
                    try FileManager.default.trashItem(at: track.url, resultingItemURL: nil)
                } else {
                    try FileManager.default.removeItem(at: track.url)
                }
                removed.append(track)
            } catch {
                failedFiles.append(track.url.lastPathComponent)
            }
        }

        if removed.count == 1 {
            MediaLibrary.shared.removeTrack(removed[0])
        } else if !removed.isEmpty {
            MediaLibrary.shared.removeTracks(urls: removed.map(\.url))
        }

        if !failedFiles.isEmpty {
            var message = "Failed to delete:\n" + failedFiles.prefix(5).joined(separator: "\n")
            if failedFiles.count > 5 { message += "\n...and \(failedFiles.count - 5) more" }
            Self.warn("Some files could not be deleted", message)
        }
    }

    // MARK: - Selection

    private func selectedLocalTracks(clicked track: LibraryTrack) -> [LibraryTrack] {
        selection(of: track, as: { if case .localTrack(let t) = $0 { return t }; return nil }, id: \.url)
    }

    private func selectedLocalAlbums(clicked album: Album) -> [Album] {
        selection(of: album, as: { if case .localAlbum(let a) = $0 { return a }; return nil }, id: \.id)
    }

    private func selectedLocalArtists(clicked artist: Artist) -> [Artist] {
        selection(of: artist, as: { if case .localArtist(let a) = $0 { return a }; return nil }, id: \.id)
    }

    /// Every track of `artists`, once each. A paged artist row is a stub with no albums: its
    /// albums are read from the store.
    private static func libraryTracks(of artists: [Artist]) -> [LibraryTrack] {
        let store = MediaLibraryStore.shared
        let tracks = artists.flatMap { artist in
            artist.albums.isEmpty
                ? store.albumsForArtist(artist.name).flatMap { store.tracksForAlbum($0.id) }
                : artist.albums.flatMap(LibraryPlayable.libraryTracks(of:))
        }
        var seen = Set<URL>()
        return tracks.filter { seen.insert($0.url).inserted }
    }

    // MARK: - Adding to the library

    func addFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        let playlistTypes = LocalFileDiscovery.playlistExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = [.audio, .mp3, .wav, .aiff] + playlistTypes
        panel.message = "Select audio or playlist files to add to your library"
        guard panel.runModal() == .OK else { return }
        _ = addDroppedItems(panel.urls)
    }

    func addVideoFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        // Every container we play, so formats like .mkv, .avi and .webm aren't greyed out.
        var videoTypes: [UTType] = [.movie, .video]
        for ext in AudioFileValidator.supportedVideoExtensions {
            if let type = UTType(filenameExtension: ext) { videoTypes.append(type) }
        }
        panel.allowedContentTypes = videoTypes
        panel.message = "Select video files to add to your library"
        guard panel.runModal() == .OK else { return }
        MediaLibrary.shared.addVideoFiles(urls: panel.urls)
        model.showLocalMovies()
    }

    func addWatchFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Select a folder to add to your library"
        let folderDelegate = TopLevelFolderPickerDelegate()
        panel.delegate = folderDelegate
        withExtendedLifetime(folderDelegate) {
            guard panel.runModal() == .OK, let url = panel.url else { return }
            MediaLibrary.shared.addWatchFolder(url)
            MediaLibrary.shared.scanFolder(url)
            showLocalSource()
        }
    }

    func manageWatchFolders() {
        WatchFolderManagerDialog.present { [weak model] in
            guard let model, model.currentSource.isLocal else { return }
            model.loadLocalData()
        }
    }

    /// After adding files, show them: switch to the Local source from any other.
    private func showLocalSource() {
        if !model.currentSource.isLocal { model.currentSource = .local }
    }

    /// Files and folders dropped on the browser: folders become watch folders, audio and video
    /// files join the library, and `.m3u` / `.pls` playlists are classified off-main and routed
    /// (`importPlaylistFiles`): radio stations when they hold streams, else the Plists tab.
    func addDroppedItems(_ urls: [URL]) -> Bool {
        var audioURLs: [URL] = []
        var videoURLs: [URL] = []
        var playlistURLs: [URL] = []
        var addedFolder = false
        for url in urls {
            if LocalFileDiscovery.isDirectory(url) {
                MediaLibrary.shared.addWatchFolder(url)
                MediaLibrary.shared.scanFolder(url)
                addedFolder = true
            } else if LocalFileDiscovery.isSupportedPlaylistFile(url) {
                playlistURLs.append(url)
            } else if LocalFileDiscovery.isSupportedAudioFile(url) {
                audioURLs.append(url)
            } else if LocalFileDiscovery.isSupportedVideoFile(url) {
                videoURLs.append(url)
            }
        }
        importPlaylistFiles(playlistURLs, reportEmpty: false)
        if !audioURLs.isEmpty {
            MediaLibrary.shared.addTracks(urls: audioURLs)
            showLocalSource()
        }
        if !videoURLs.isEmpty {
            MediaLibrary.shared.addVideoFiles(urls: videoURLs)
            model.showLocalMovies()
        }
        return !audioURLs.isEmpty || !videoURLs.isEmpty || !playlistURLs.isEmpty || addedFolder
    }
}
