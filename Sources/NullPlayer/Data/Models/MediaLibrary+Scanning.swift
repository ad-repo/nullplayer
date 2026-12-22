import Foundation
import AVFoundation
import AppKit
import SQLite

/// The movie and episode rows a video scan selected for its file, of either kind; both nil when it adds one.
typealias VideoRowsSelected = (movie: LocalVideo?, episode: LocalEpisode?)

/// Scanning: importing files and folders into the library, and the video probe.
extension MediaLibrary {
    // MARK: - Folder Scanning

    /// Adds individual video files to the library (movies or episodes based on classification).
    func addVideoFiles(urls: [URL]) {
        // An already-indexed file is skipped, not re-probed: a re-add must not replace the row.
        for url in urls where dataQueue.sync(execute: { moviesByPath[url.path] == nil && episodesByPath[url.path] == nil }) {
            scanVideoFile(at: url, signature: signatureFromFileSystem(url: url), selected: (movie: nil, episode: nil))
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.libraryDidChangeNotification, object: nil)
        }
    }

    /// Adds `.m3u` / `.m3u8` / `.pls` files to the Plists tab. Outside a watch folder they stay
    /// until removed, since a rescan only cleans paths inside the folders it scans.
    func addPlaylistFiles(urls: [URL]) {
        guard !urls.isEmpty else { return }
        importMedia(urls: urls, recursiveDirectories: false, includeVideo: false,
                    isLibraryScan: false, cleanMissingFolderPaths: [])
    }

    /// Scan a folder incrementally using discover -> diff -> process.
    func scanFolder(_ url: URL, recursive: Bool = true) {
        let normalized = Self.normalizedWatchFolderURL(url)
        importMedia(
            urls: [normalized],
            recursiveDirectories: recursive,
            includeVideo: true,
            isLibraryScan: true,
            cleanMissingFolderPaths: [Self.normalizedPath(for: normalized)]
        )
    }
    
    /// Rescan one watch folder.
    func rescanWatchFolder(_ url: URL, cleanMissing: Bool = true) {
        let normalized = Self.normalizedWatchFolderURL(url)
        let cleanPaths = cleanMissing ? [Self.normalizedPath(for: normalized)] : []
        importMedia(
            urls: [normalized],
            recursiveDirectories: true,
            includeVideo: true,
            isLibraryScan: true,
            cleanMissingFolderPaths: cleanPaths
        )
    }

    /// Rescan all watch folders.
    func rescanWatchFolders(cleanMissing: Bool = true) {
        let folders = watchFoldersSnapshot.map { Self.normalizedWatchFolderURL($0) }
        guard !folders.isEmpty else { return }
        let cleanPaths = cleanMissing ? folders.map { Self.normalizedPath(for: $0) } : []
        importMedia(
            urls: folders,
            recursiveDirectories: true,
            includeVideo: true,
            isLibraryScan: true,
            cleanMissingFolderPaths: cleanPaths
        )
    }

    /// Cancels an in-flight library scan by resetting isScanning and notifying observers.
    /// Must be called on the main thread after incrementing scanGeneration.
    func cancelScanIfActive() {
        guard isScanning else { return }
        isScanning = false
        scanProgress = 0
        NotificationCenter.default.post(name: Self.scanProgressNotification, object: 0.0)
    }

    func importMedia(
        urls: [URL],
        recursiveDirectories: Bool,
        includeVideo: Bool,
        isLibraryScan: Bool,
        cleanMissingFolderPaths: [String]
    ) {
        guard !urls.isEmpty else { return }
        if isLibraryScan, isScanning { return }

        let generation = scanGeneration
        if isLibraryScan {
            NSLog("MediaLibrary: Starting library scan of %d folder(s)", urls.count)
            scanProgressStateQueue.sync {
                lastScanProgressEmitTime = 0
                lastScanProgressValue = 0
            }
            DispatchQueue.main.async {
                self.isScanning = true
                self.scanProgress = 0
                NotificationCenter.default.post(name: Self.scanProgressNotification, object: 0.0)
            }
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            if isLibraryScan, self.scanGeneration != generation { return }

            var audioMetadataTasks: [LocalDiscoveredMediaFile] = []
            // A changed video keeps its row until its probe commits the replacement of the rows it selected.
            var videoRescanTasks: [(file: LocalDiscoveredMediaFile, selected: VideoRowsSelected)] = []
            var skippedCount = 0
            var didQuickMutate = false
            var cleanedTrackPaths: [String] = []
            var cleanedMoviePaths: [String] = []
            var cleanedEpisodePaths: [String] = []
            var cleanedPlaylistPaths: [String] = []
            var quickAddedTracks: [(track: LibraryTrack, sig: FileScanSignature?)] = []
            var discoveredPaths = Set<String>()

            // Read cue-split preference for this scan
            let cueSplitOnImportEnabled = UserDefaults.standard.bool(forKey: "cueSplitOnImportEnabled")
            // The watch folders this scan starts under: `mayCommit` drops what a folder removed mid-scan would add.
            let watchedAtStart = isLibraryScan ? self.watchFolderPaths() : []

            // Stream discovery: process audio in 500-file batches as the enumerator yields them.
            // Tracks appear in the library immediately rather than waiting for full enumeration.
            let discovery = LocalFileDiscovery.discoverMediaStreaming(
                from: urls,
                recursiveDirectories: recursiveDirectories,
                includeVideo: includeVideo,
                includeLegacyWMA: isLibraryScan,
                includePlaylists: true,
                cueSplitOnImportEnabled: cueSplitOnImportEnabled,
                audioBatchSize: 500
            ) { audioBatch in
                if isLibraryScan, self.scanGeneration != generation { return }
                discoveredPaths.formUnion(audioBatch.map(\.path))

                var batchAdded: [(track: LibraryTrack, sig: FileScanSignature?)] = []
                let watchedNow = self.watchFolderPaths()
                self.dataQueue.sync {
                    for file in audioBatch where Self.mayCommit(file.path, watchedAtStart: watchedAtStart, watchedNow: watchedNow) {
                        let signature = self.signature(for: file)
                        if self.tracksByPath[file.path] == nil {
                            let track = self.makeFastTrack(from: file)
                            self.tracks.append(track)
                            self.tracksByPath[file.path] = track
                            self.scanSignaturesByPath[file.path] = signature
                            audioMetadataTasks.append(file)
                            batchAdded.append((track: track, sig: nil))
                        } else if self.scanSignaturesByPath[file.path] == signature {
                            skippedCount += 1
                        } else {
                            if let idx = self.tracks.firstIndex(where: { $0.url.path == file.path }) {
                                var existing = self.tracks[idx]
                                existing.fileSize = file.fileSize
                                self.tracks[idx] = existing
                                self.tracksByPath[file.path] = existing
                            }
                            self.scanSignaturesByPath[file.path] = signature
                            audioMetadataTasks.append(file)
                        }
                    }
                    // Stored with the publish, so a tag save in between cannot be overwritten by this batch.
                    self.store.upsertTracks(batchAdded)
                }

                if !batchAdded.isEmpty {
                    quickAddedTracks.append(contentsOf: batchAdded)
                    didQuickMutate = true
                    self.notifyChangeCoalesced()
                }
            }

            NSLog("MediaLibrary: Discovery complete — %d audio, %d video, %d playlist files, %d cue files found", discovery.audioFiles.count, discovery.videoFiles.count, discovery.playlistFiles.count, discovery.cueFiles.count)

            // Pre-pass: split cue albums if enabled (runs after discovery, before cleanup)
            var backingFilesWithSplitTracks = Set<String>()
            if cueSplitOnImportEnabled && !discovery.cueFiles.isEmpty {
                NSLog("MediaLibrary: Cue split enabled, processing %d cue files", discovery.cueFiles.count)
                var splitTrackURLs: [URL] = []
                for cueFile in discovery.cueFiles {
                    // A cue whose watch folder was removed mid-scan is not split: the split writes files on disk.
                    if isLibraryScan, !Self.mayCommit(cueFile.url.path, watchedAtStart: watchedAtStart,
                                                      watchedNow: self.watchFolderPaths()) { continue }
                    let outcome = CueAlbumSplitter.splitIfNeeded(cueURL: cueFile.url)
                    if let backingPath = outcome.backingFileToExclude {
                        backingFilesWithSplitTracks.insert(backingPath.path)
                    }
                    splitTrackURLs.append(contentsOf: outcome.trackFiles)
                }
                NSLog("MediaLibrary: Cue split pre-pass complete, %d backing files excluded, %d split track files", backingFilesWithSplitTracks.count, splitTrackURLs.count)

                // Remove backing files from the library now that splits exist
                // (they were added during the discovery streaming callback).
                self.dataQueue.sync {
                    var backingPaths: [String] = []
                    self.tracks.removeAll { track in
                        guard backingFilesWithSplitTracks.contains(track.url.path) else { return false }
                        self.tracksByPath.removeValue(forKey: track.url.path)
                        self.scanSignaturesByPath.removeValue(forKey: track.url.path)
                        backingPaths.append(track.url.path)
                        didQuickMutate = true
                        return true
                    }
                    // Under the lock, so a tag save cannot read the row back from the store after memory dropped it.
                    self.store.deleteTracks(byURLs: backingPaths.map(URL.init(fileURLWithPath:)))
                    cleanedTrackPaths += backingPaths
                }

                // Critical: the backing files were ALSO queued for metadata enrichment during
                // discovery. The enrichment pass (below) re-inserts any queued file it finds
                // missing from tracksByPath — which would resurrect the backing under its own
                // tags right after we excluded it. Drop them from the queue.
                audioMetadataTasks.removeAll { backingFilesWithSplitTracks.contains($0.path) }

                // Add the freshly-written split track files now. They were created AFTER
                // discovery enumerated audio (the per-cue subdir didn't exist yet), so they
                // would otherwise not be imported until a second scan. On idempotent re-scans
                // discovery has already added them, so the dedup guard below skips re-adding.
                let splitFiles: [LocalDiscoveredMediaFile] = splitTrackURLs.compactMap { url in
                    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                    let rv = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                    return LocalDiscoveredMediaFile(
                        url: url,
                        path: url.path,
                        fileSize: Int64(rv?.fileSize ?? 0),
                        contentModificationDate: rv?.contentModificationDate
                    )
                }
                if !splitFiles.isEmpty {
                    var splitAdded: [(track: LibraryTrack, sig: FileScanSignature?)] = []
                    let watchedNow = self.watchFolderPaths()
                    self.dataQueue.sync {
                        for file in splitFiles where Self.mayCommit(file.path, watchedAtStart: watchedAtStart, watchedNow: watchedNow) {
                            guard self.tracksByPath[file.path] == nil else { continue }
                            let signature = self.signature(for: file)
                            let track = self.makeFastTrack(from: file)
                            self.tracks.append(track)
                            self.tracksByPath[file.path] = track
                            self.scanSignaturesByPath[file.path] = signature
                            audioMetadataTasks.append(file)
                            splitAdded.append((track: track, sig: nil))
                        }
                        self.store.upsertTracks(splitAdded)
                    }
                    if !splitAdded.isEmpty {
                        quickAddedTracks.append(contentsOf: splitAdded)
                        didQuickMutate = true
                        self.notifyChangeCoalesced()
                    }
                    // Keep them out of the cleanup pass (they live inside a watched folder).
                    discoveredPaths.formUnion(splitFiles.map(\.path))
                }
            }

            discoveredPaths.formUnion(discovery.videoFiles.map(\.path))
            discoveredPaths.formUnion(discovery.playlistFiles.map(\.path))
            // Do NOT add cue files to discovered paths — they are never imported as tracks or playlists
            // Each folder's real path too: discovery reports real paths, so under a symlinked
            // root (`/tmp`) a deleted file never matched the folder and was never cleaned (#361).
            // Only folders that exist now are cleaned: a folder that has gone (an unmounted share) is no
            // evidence that its rows are stale, and cleanup is gated per folder, so a healthy root cannot
            // authorise cleanup of another root that went away mid-scan.
            let cleanFolderPathSet = Set(cleanMissingFolderPaths + cleanMissingFolderPaths.map(WatchFolderMonitor.realPath))
                .filter(Self.isExistingDirectory)
            let watchRootForms = self.watchFoldersSnapshot.map { [$0.path, WatchFolderMonitor.realPath($0.path)] }
            let cleanFolderPaths = Self.foldersToClean(cleanFolderPathSet, watchRoots: watchRootForms, discoveredPaths: discoveredPaths)
            // A protected (empty) watch root's rows stay, even under a cleaned ancestor (`isCleanableRow`).
            let protectedRoots = Self.protectedWatchRoots(watchRootForms, discoveredPaths: discoveredPaths)

            // Cleanup is skipped when discovery could not read part of the tree (evidence of absence is
            // missing). A watch root with nothing discovered in it is left out per root (`foldersToClean`).
            if discovery.unreadable {
                NSLog("MediaLibrary: Skipping cleanup (unreadable folder)")
            }

            // Cleanup pass: remove stale files from watched folders (runs after full discovery
            // so discoveredPaths is complete). New tracks already visible from streaming above.
            let watchedAtCommit = self.watchFolderPaths()
            self.dataQueue.sync {
                // The rows dropped here, deleted from the store before the lock is released (see `cleanedTrackPaths`).
                var droppedTrackPaths: [String] = [], droppedMoviePaths: [String] = []
                var droppedEpisodePaths: [String] = [], droppedPlaylistPaths: [String] = []
                if !cleanFolderPaths.isEmpty && !discovery.unreadable {
                    self.tracks.removeAll { track in
                        guard Self.isCleanableRow(track.url.path, cleanFolders: cleanFolderPaths, protectedRoots: protectedRoots),
                              !discoveredPaths.contains(track.url.path) else { return false }
                        self.tracksByPath.removeValue(forKey: track.url.path)
                        self.scanSignaturesByPath.removeValue(forKey: track.url.path)
                        droppedTrackPaths.append(track.url.path)
                        didQuickMutate = true
                        return true
                    }
                    self.movies.removeAll { movie in
                        guard Self.isCleanableRow(movie.url.path, cleanFolders: cleanFolderPaths, protectedRoots: protectedRoots),
                              !discoveredPaths.contains(movie.url.path) else { return false }
                        self.moviesByPath.removeValue(forKey: movie.url.path)
                        self.scanSignaturesByPath.removeValue(forKey: movie.url.path)
                        droppedMoviePaths.append(movie.url.path)
                        didQuickMutate = true
                        return true
                    }
                    self.episodes.removeAll { episode in
                        guard Self.isCleanableRow(episode.url.path, cleanFolders: cleanFolderPaths, protectedRoots: protectedRoots),
                              !discoveredPaths.contains(episode.url.path) else { return false }
                        self.episodesByPath.removeValue(forKey: episode.url.path)
                        self.scanSignaturesByPath.removeValue(forKey: episode.url.path)
                        droppedEpisodePaths.append(episode.url.path)
                        didQuickMutate = true
                        return true
                    }
                    self.playlists.removeAll { playlist in
                        guard Self.isCleanableRow(playlist.url.path, cleanFolders: cleanFolderPaths, protectedRoots: protectedRoots),
                              !discoveredPaths.contains(playlist.url.path) else { return false }
                        self.playlistsByPath.removeValue(forKey: playlist.url.path)
                        self.scanSignaturesByPath.removeValue(forKey: playlist.url.path)
                        droppedPlaylistPaths.append(playlist.url.path)
                        didQuickMutate = true
                        return true
                    }
                }

                for file in discovery.videoFiles where Self.mayCommit(file.path, watchedAtStart: watchedAtStart, watchedNow: watchedAtCommit) {
                    let signature = self.signature(for: file)
                    // The rows this scan selects, read under dataQueue: the probe's commit replaces exactly these.
                    let selected: VideoRowsSelected = (movie: self.moviesByPath[file.path], episode: self.episodesByPath[file.path])
                    let hasVideoEntry = selected.movie != nil || selected.episode != nil
                    if hasVideoEntry && self.scanSignaturesByPath[file.path] == signature {
                        skippedCount += 1
                        continue
                    }

                    // A changed video keeps its row, and its old signature, until the probe commits the
                    // replacement: a folder removed meanwhile with its entries kept still has the row.
                    if !hasVideoEntry { self.scanSignaturesByPath[file.path] = signature }
                    videoRescanTasks.append((file: file, selected: selected))
                }

                self.store.deleteTracks(byURLs: droppedTrackPaths.map(URL.init(fileURLWithPath:)))
                self.store.deleteMovies(byURLs: droppedMoviePaths.map(URL.init(fileURLWithPath:)))
                self.store.deleteEpisodes(byURLs: droppedEpisodePaths.map(URL.init(fileURLWithPath:)))
                self.store.deletePlaylistsByPath(droppedPlaylistPaths)
                cleanedTrackPaths += droppedTrackPaths
                cleanedMoviePaths += droppedMoviePaths
                cleanedEpisodePaths += droppedEpisodePaths
                cleanedPlaylistPaths += droppedPlaylistPaths

                // Checked under dataQueue, so a clear that began after this import is seen here:
                // clear bumps scanGeneration before its own dataQueue block and store deletion.
                guard self.scanGeneration == generation else { return }
                // Watch folders are normalized on add and load, so url.path matches them. A folder
                // removed while this scan ran must not bring its playlists back. Explicit imports
                // (addPlaylistFiles, not a library scan) are outside any watch folder and kept.
                let watchedFolderPaths = watchedAtCommit
                var playlistsToUpsert: [(playlist: LocalPlaylist, sig: FileScanSignature?)] = []
                for file in discovery.playlistFiles {
                    if isLibraryScan, !Self.isPath(file.path, insideAnyFolderPaths: watchedFolderPaths) {
                        continue
                    }
                    let signature = self.signature(for: file)
                    if self.playlistsByPath[file.path] != nil,
                       self.scanSignaturesByPath[file.path] == signature {
                        skippedCount += 1
                        continue
                    }

                    let playlist = self.playlistsByPath[file.path] ?? LocalPlaylist(
                        id: UUID(),
                        url: file.url,
                        title: file.url.deletingPathExtension().lastPathComponent,
                        fileSize: file.fileSize,
                        dateAdded: Date()
                    )
                    let updatedPlaylist = LocalPlaylist(
                        id: playlist.id,
                        url: file.url,
                        title: file.url.deletingPathExtension().lastPathComponent,
                        fileSize: file.fileSize,
                        dateAdded: playlist.dateAdded,
                        scanFileSize: signature.fileSize,
                        scanModDate: signature.contentModificationDate
                    )
                    self.playlistsByPath[file.path] = updatedPlaylist
                    self.scanSignaturesByPath[file.path] = signature
                    playlistsToUpsert.append((playlist: updatedPlaylist, sig: signature))
                }

                if !playlistsToUpsert.isEmpty {
                    self.store.upsertPlaylists(playlistsToUpsert)
                    self.playlists = Array(self.playlistsByPath.values)
                    didQuickMutate = true
                    self.notifyChangeCoalesced()
                }
            }

            // Removals were deleted from the store under dataQueue above; notify only.
            if !cleanedTrackPaths.isEmpty || !cleanedMoviePaths.isEmpty || !cleanedEpisodePaths.isEmpty || !cleanedPlaylistPaths.isEmpty {
                self.notifyChangeCoalesced()
            }

            if didQuickMutate {
                NSLog("MediaLibrary: Quick pass — added %d tracks, removed %d tracks/%d movies/%d episodes/%d playlists",
                      quickAddedTracks.count, cleanedTrackPaths.count, cleanedMoviePaths.count, cleanedEpisodePaths.count, cleanedPlaylistPaths.count)
            }

            let totalDiscovered = max(discovery.audioFiles.count + discovery.videoFiles.count, 1)
            let progressCounterQueue = DispatchQueue(label: "NullPlayer.MediaLibrary.importProgress")
            var processedCount = skippedCount
            let markProcessed: (Int) -> Void = { delta in
                progressCounterQueue.sync {
                    processedCount += delta
                    if isLibraryScan {
                        self.emitScanProgress(generation: generation, processed: processedCount, total: totalDiscovered, force: false)
                    }
                }
            }

            if isLibraryScan {
                self.emitScanProgress(generation: generation, processed: processedCount, total: totalDiscovered, force: true)
            }

            var didVideoMutate = false
            for task in videoRescanTasks {
                if isLibraryScan, self.scanGeneration != generation { break }
                // Checked before each video; its commit checks again under dataQueue (`scanVideoFile`). Resolved
                // outside dataQueue, since watchFolderPaths touches the filesystem.
                let file = task.file
                let mayCommit = {
                    !isLibraryScan || Self.mayCommit(file.path, watchedAtStart: watchedAtStart, watchedNow: self.watchFolderPaths())
                }
                if mayCommit(), self.scanVideoFile(at: file.url, signature: self.signature(for: file),
                                                   watchedAtStart: watchedAtStart, selected: task.selected) {
                    didVideoMutate = true
                }
                markProcessed(1)
            }

            let metadataWorkerCount = self.metadataWorkerCount(for: urls)
            let metadataSemaphore = DispatchSemaphore(value: metadataWorkerCount)
            let metadataGroup = DispatchGroup()
            let metadataResultsQueue = DispatchQueue(label: "NullPlayer.MediaLibrary.metadataResults")
            var pendingMetadata: [(track: LibraryTrack, signature: FileScanSignature)] = []
            let metadataFlushBatchSize = 500
            var didMetadataMutate = false

            // Must be called on metadataResultsQueue (serial queue) to avoid races on pendingMetadata
            let flushPendingMetadata: () -> Void = {
                let batch = pendingMetadata
                pendingMetadata.removeAll(keepingCapacity: true)
                guard !batch.isEmpty, !isLibraryScan || self.scanGeneration == generation else { return }
                didMetadataMutate = true
                // Update dict (O(1) per track) — skip the O(N) firstIndex array scan here.
                // The tracks array is synced in a single O(N) pass after metadataGroup.wait().
                var committed: [(track: LibraryTrack, signature: FileScanSignature)] = []
                let watchedNow = self.watchFolderPaths()
                self.dataQueue.sync {
                    for result in batch where Self.mayCommit(result.track.url.path, watchedAtStart: watchedAtStart, watchedNow: watchedNow) {
                        let path = result.track.url.path
                        self.tracksByPath[path] = result.track
                        self.scanSignaturesByPath[path] = result.signature
                        committed.append(result)
                    }
                    self.store.upsertTracks(committed.map { (track: $0.track, sig: Optional($0.signature)) })
                }
                guard !committed.isEmpty else { return }
                NSLog("MediaLibrary: Flushed %d enriched tracks to DB", batch.count)
                self.notifyChangeCoalesced()
            }

            for file in audioMetadataTasks {
                metadataGroup.enter()
                metadataSemaphore.wait()
                DispatchQueue.global(qos: .userInitiated).async {
                    defer {
                        metadataSemaphore.signal()
                        markProcessed(1)
                        metadataGroup.leave()
                    }
                    if isLibraryScan, self.scanGeneration != generation { return }
                    var track = self.dataQueue.sync {
                        self.tracksByPath[file.path] ?? self.makeFastTrack(from: file)
                    }
                    track.fileSize = file.fileSize
                    autoreleasepool {
                        LibraryMetadataReader.parseMetadata(for: &track)
                    }
                    let signature = self.signature(for: file)
                    metadataResultsQueue.sync {
                        pendingMetadata.append((track: track, signature: signature))
                        if pendingMetadata.count >= metadataFlushBatchSize {
                            flushPendingMetadata()
                        }
                    }
                }
            }

            metadataGroup.wait()

            // Flush any remaining tracks not yet written
            metadataResultsQueue.sync {
                flushPendingMetadata()
            }

            // Sync tracks array from tracksByPath in one O(N) pass.
            // flushPendingMetadata updated only the dict (O(1) per track) to avoid the
            // O(N) firstIndex scan per flush that made this O(N²) overall for large libraries.
            if didMetadataMutate {
                self.dataQueue.sync {
                    for i in 0..<self.tracks.count {
                        let path = self.tracks[i].url.path
                        if let enriched = self.tracksByPath[path] {
                            self.tracks[i] = enriched
                        }
                    }
                }
            }
            NSLog("MediaLibrary: Metadata enrichment complete — all tracks flushed")

            if didVideoMutate || didMetadataMutate {
                self.notifyChangeCoalesced()
            }

            let didMutate = didQuickMutate || didVideoMutate || didMetadataMutate
            if didMutate {
                self.notifyChange()
            }

            if isLibraryScan {
                let totalTracks = self.dataQueue.sync { self.tracks.count }
                NSLog("MediaLibrary: Scan complete — %d total tracks in library (skipped %d unchanged)", totalTracks, skippedCount)
                self.emitScanProgress(generation: generation, processed: totalDiscovered, total: totalDiscovered, force: true)
                DispatchQueue.main.async {
                    guard self.scanGeneration == generation else { return }
                    self.isScanning = false
                    self.scanProgress = 1
                    NotificationCenter.default.post(name: Self.scanProgressNotification, object: 1.0)
                }
            }
        }
    }
    
    // MARK: - Video File Scanning

    /// Scan a single video file, classify it as a movie or TV episode, and add it to the library.
    /// Classification priority: iTunes TV atoms → SxxExx filename pattern → parent "Season N" folder → movie.
    /// The iTunes TV atoms: tvsh (show), tvsn (season), tves (episode number), tven (episode title). An atom's
    /// key is its four-char code as a number, so they are matched by identifier.
    static func iTunesTVFields(_ items: [AVMetadataItem]) -> (show: String?, season: Int?, episode: Int?, episodeTitle: String?) {
        func value(_ atom: String) -> AVMetadataItem? { items.first { $0.identifier?.rawValue == "itsk/" + atom } }
        return (value("tvsh")?.stringValue, value("tvsn")?.numberValue?.intValue,
                value("tves")?.numberValue?.intValue, value("tven")?.stringValue)
    }

    /// The commit replaces the file's movie or episode row, of either kind, in one `dataQueue` step, and only
    /// while the library still holds exactly `selected` (the rows the scan chose, both nil for an add). A row
    /// committed or edited since then (a concurrent probe, a tag save) stays, and so does the old row when the
    /// store refuses the write. `watchedAtStart` gates the commit as `mayCommit` does (empty: not gated).
    /// Returns whether a row was stored.
    @discardableResult
    private func scanVideoFile(at url: URL, signature: FileScanSignature? = nil,
                               watchedAtStart: [String] = [], selected: VideoRowsSelected) -> Bool {
        let path = url.path

        let asset = AVAsset(url: url)
        let duration = CMTimeGetSeconds(asset.duration)
        let fileSize = signature?.fileSize
            ?? (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int64
            ?? 0

        var titleFromMetadata: String? = nil
        var yearFromMetadata: Int? = nil
        var tvShowName: String? = nil
        var tvSeasonNumber: Int? = nil
        var tvEpisodeNumber: Int? = nil

        // Common metadata for title and year (works across MP4, MOV, MKV, etc.)
        for format in asset.availableMetadataFormats {
            for item in asset.metadata(forFormat: format) {
                guard let commonKey = item.commonKey else { continue }
                switch commonKey {
                case .commonKeyTitle:
                    if let val = item.stringValue, !val.isEmpty, titleFromMetadata == nil {
                        titleFromMetadata = val
                    }
                case .commonKeyCreationDate:
                    if let yearStr = item.stringValue, let year = Int(yearStr.prefix(4)), yearFromMetadata == nil {
                        yearFromMetadata = year
                    }
                default: break
                }
            }
        }

        let tv = Self.iTunesTVFields(asset.metadata(forFormat: .iTunesMetadata))
        tvShowName = tv.show
        tvSeasonNumber = tv.season
        tvEpisodeNumber = tv.episode
        if titleFromMetadata == nil { titleFromMetadata = tv.episodeTitle }

        let filename = url.deletingPathExtension().lastPathComponent

        // Filename pattern: "Show Name S01E02", "Show.Name.S01E02", "Show_Name_s1e3", etc.
        if tvShowName == nil {
            let sePattern = #"^(.+?)[.\s_\-]+[Ss](\d{1,2})[Ee](\d{1,2})"#
            if let regex = try? NSRegularExpression(pattern: sePattern),
               let match = regex.firstMatch(in: filename, range: NSRange(filename.startIndex..., in: filename)),
               let showRange = Range(match.range(at: 1), in: filename),
               let sRange   = Range(match.range(at: 2), in: filename),
               let eRange   = Range(match.range(at: 3), in: filename) {
                tvShowName = String(filename[showRange])
                    .replacingOccurrences(of: ".", with: " ")
                    .trimmingCharacters(in: .whitespaces)
                tvSeasonNumber = Int(filename[sRange])
                tvEpisodeNumber = Int(filename[eRange])
            }
        }

        // Folder structure: parent is "Season 1" / "S01" → grandparent is the show name
        if tvShowName == nil {
            let parentName = url.deletingLastPathComponent().lastPathComponent
            let grandparentName = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            let seasonPattern = #"^[Ss]eason\s*(\d+)$|^[Ss](\d{1,2})$"#
            if let regex = try? NSRegularExpression(pattern: seasonPattern),
               let match = regex.firstMatch(in: parentName, range: NSRange(parentName.startIndex..., in: parentName)),
               !grandparentName.isEmpty {
                if let r = Range(match.range(at: 1), in: parentName), !parentName[r].isEmpty {
                    tvSeasonNumber = Int(parentName[r]) ?? 1
                } else if let r = Range(match.range(at: 2), in: parentName) {
                    tvSeasonNumber = Int(parentName[r]) ?? 1
                } else {
                    tvSeasonNumber = 1
                }
                tvShowName = grandparentName
            }
        }

        // Classify and store. The store write sits under dataQueue with the publish, so a tag save's read-merge-store
        // step cannot interleave with it. The store is written first: memory changes only once it has stored the row.
        if let showTitle = tvShowName, !showTitle.isEmpty {
            var episode = LocalEpisode(url: url, showTitle: showTitle,
                                       seasonNumber: tvSeasonNumber ?? 1,
                                       episodeNumber: tvEpisodeNumber)
            episode.title = titleFromMetadata ?? filename
            episode.duration = duration
            episode.fileSize = fileSize
            return commitIfMayCommit(path, watchedAtStart: watchedAtStart) {
                guard moviesByPath[path] == selected.movie, episodesByPath[path] == selected.episode else { return false }
                let sig = signature ?? signatureFromFileSystem(url: url, fallbackFileSize: fileSize)
                guard store.upsertEpisode(episode, sig: sig) else { return false }
                dropVideoRowLocked(url, storingEpisode: true)
                episodes.append(episode)
                episodesByPath[path] = episode
                scanSignaturesByPath[path] = sig ?? FileScanSignature(fileSize: fileSize, contentModificationDate: nil)
                return true
            }
        } else {
            var movie = LocalVideo(url: url)
            movie.title = titleFromMetadata ?? filename
            movie.year = yearFromMetadata
            movie.duration = duration
            movie.fileSize = fileSize
            return commitIfMayCommit(path, watchedAtStart: watchedAtStart) {
                guard moviesByPath[path] == selected.movie, episodesByPath[path] == selected.episode else { return false }
                let sig = signature ?? signatureFromFileSystem(url: url, fallbackFileSize: fileSize)
                guard store.upsertMovie(movie, sig: sig) else { return false }
                dropVideoRowLocked(url, storingEpisode: false)
                movies.append(movie)
                moviesByPath[path] = movie
                scanSignaturesByPath[path] = sig ?? FileScanSignature(fileSize: fileSize, contentModificationDate: nil)
                return true
            }
        }
    }

    /// Drops `url`'s row, of either kind, from memory before its replacement is stored. The store is written
    /// only for a row of the other kind: the upsert that follows replaces a same-kind row by its URL.
    /// Caller must hold dataQueue.
    private func dropVideoRowLocked(_ url: URL, storingEpisode: Bool) {
        let path = url.path
        let hadMovie = moviesByPath.removeValue(forKey: path) != nil
        let hadEpisode = episodesByPath.removeValue(forKey: path) != nil
        if hadMovie { movies.removeAll { $0.url.path == path } }
        if hadEpisode { episodes.removeAll { $0.url.path == path } }
        if storingEpisode, hadMovie { store.deleteMovies(byURLs: [url]) }
        if !storingEpisode, hadEpisode { store.deleteEpisodes(byURLs: [url]) }
    }

    private func emitScanProgress(generation: Int, processed: Int, total: Int, force: Bool) {
        guard scanGeneration == generation, total > 0 else { return }
        let normalized = min(1.0, max(0.0, Double(processed) / Double(total)))
        let now = CFAbsoluteTimeGetCurrent()

        var shouldEmit = force
        scanProgressStateQueue.sync {
            if !shouldEmit {
                let progressDelta = abs(normalized - lastScanProgressValue)
                let timeDelta = now - lastScanProgressEmitTime
                shouldEmit = progressDelta >= 0.02 || timeDelta >= 0.20
            }
            if shouldEmit {
                lastScanProgressValue = normalized
                lastScanProgressEmitTime = now
            }
        }
        guard shouldEmit else { return }

        DispatchQueue.main.async {
            self.scanProgress = normalized
            NotificationCenter.default.post(name: Self.scanProgressNotification, object: normalized)
        }
    }

    private func makeFastTrack(from file: LocalDiscoveredMediaFile) -> LibraryTrack {
        var track = LibraryTrack(url: file.url)
        track.title = file.url.deletingPathExtension().lastPathComponent
        track.fileSize = file.fileSize
        return track
    }

    private func signature(for file: LocalDiscoveredMediaFile) -> FileScanSignature {
        FileScanSignature(fileSize: file.fileSize, contentModificationDate: file.contentModificationDate)
    }

    func signatureFromFileSystem(url: URL, fallbackFileSize: Int64 = 0) -> FileScanSignature? {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let discoveredSize = values?.fileSize.map(Int64.init) ?? 0
        let fileSize = discoveredSize > 0 ? discoveredSize : fallbackFileSize
        let modificationDate = values?.contentModificationDate
        return FileScanSignature(fileSize: fileSize, contentModificationDate: modificationDate)
    }

    private func metadataWorkerCount(for roots: [URL]) -> Int {
        let hasNonLocalVolume = roots.contains { root in
            let values = try? root.resourceValues(forKeys: [.volumeIsLocalKey])
            return values?.volumeIsLocal == false
        }

        if hasNonLocalVolume {
            return 2
        }

        let suggested = max(2, ProcessInfo.processInfo.activeProcessorCount / 2)
        return min(8, suggested)
    }
}
