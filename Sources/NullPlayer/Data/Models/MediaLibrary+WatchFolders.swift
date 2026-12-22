import Foundation
import AVFoundation
import AppKit
import SQLite

/// Watch folders: adding and removing them, their summaries, the removal and orphan plans, and the
/// rules a scan commits and cleans by.
extension MediaLibrary {
    /// The watch-folder monitor's rescan, on main: the changed folders, with the cleanup limited to
    /// them. Returns false while a scan runs, so the monitor tries again.
    static func rescanChangedFolders(_ folders: [URL]) -> Bool {
        let library = shared
        guard !library.isScanning else { return false }
        library.importMedia(urls: folders, recursiveDirectories: true, includeVideo: true, isLibraryScan: true,
                            cleanMissingFolderPaths: folders.map(\.path))
        return true
    }

    /// Summaries for each watched folder with local-library item counts by type.
    func watchFolderSummaries() -> [WatchFolderSummary] {
        let folders = watchFoldersSnapshot
        let tracks = tracksSnapshot
        let movies = moviesSnapshot
        let episodes = episodesSnapshot

        // Pre-compute paths once outside the per-folder loop. Tracks are scanned from the
        // already-normalized watch folder URL, so url.path is already resolved — calling
        // resolvingSymlinksInPath() inside the loop (O(N×M) filesystem hits) hangs the
        // window on large libraries backed by network volumes.
        let folderForms  = folders.map(Self.watchFolderForms)
        let trackPaths   = tracks.map   { $0.url.path }
        let moviePaths   = movies.map   { $0.url.path }
        let episodePaths = episodes.map { $0.url.path }

        return zip(folders, folderForms).map { folder, forms in
            let trackCount   = trackPaths.reduce(0)   { $0 + (Self.isPath($1, insideAnyFolderPaths: forms) ? 1 : 0) }
            let movieCount   = moviePaths.reduce(0)   { $0 + (Self.isPath($1, insideAnyFolderPaths: forms) ? 1 : 0) }
            let episodeCount = episodePaths.reduce(0) { $0 + (Self.isPath($1, insideAnyFolderPaths: forms) ? 1 : 0) }
            return WatchFolderSummary(url: folder, trackCount: trackCount,
                                     movieCount: movieCount, episodeCount: episodeCount,
                                     isAvailable: FileManager.default.fileExists(atPath: folder.path))
        }.sorted {
            $0.url.path.localizedCaseInsensitiveCompare($1.url.path) == .orderedAscending
        }
    }

    /// The entries that removing this watch folder with `removeEntries = true` would delete
    /// (overlap-safe with remaining watch folders).
    func removalPlanForWatchFolder(_ url: URL) -> WatchFolderRemovalPlan {
        let removedFolderPath = Self.normalizedPath(for: url)
        return withWatchFolderForms { removalPlanLocked(forFolderPath: removedFolderPath, in: $0) }
    }

    /// The watch folders with their forms, resolved outside `dataQueue` (`watchFolderForms` touches the
    /// filesystem). `forms[0]` is the normalized path. The body runs under the lock only if the folder list
    /// is still the one resolved; otherwise the list is resolved again.
    private func withWatchFolderForms<T>(_ body: ([(folder: URL, forms: [String])]) -> T) -> T {
        while true {
            let folders = watchFoldersSnapshot
            let resolved = folders.map { (folder: $0, forms: Self.watchFolderForms($0)) }
            let result: T? = dataQueue.sync {
                guard watchFolders == folders else { return nil }
                return body(resolved)
            }
            if let result { return result }
        }
    }

    /// Caller must hold dataQueue.
    private func removalPlanLocked(forFolderPath removedFolderPath: String,
                                   in folders: [(folder: URL, forms: [String])]) -> WatchFolderRemovalPlan {
        // Match on url.path directly (resolved at scan time) — not normalizedPath() per entry,
        // which is an O(N) filesystem hit (~20s on a 60k-track library). Folder forms are per folder.
        let removed = folders.filter { $0.forms[0] == removedFolderPath }
        let remaining = folders.filter { $0.forms[0] != removedFolderPath }
        return WatchFolderRemovalPlan.make(
            removedFolderPaths: removed.isEmpty ? [removedFolderPath] : removed.flatMap(\.forms),
            remainingFolderPaths: remaining.flatMap(\.forms),
            trackURLs: tracks.map(\.url),
            movieURLs: movies.map(\.url),
            episodeURLs: episodes.map(\.url),
            playlistURLs: playlists.map(\.url)
        )
    }

    /// Entries under no watch folder, in either of its spellings. Caller must hold dataQueue.
    private func orphanPlanLocked(in folders: [(folder: URL, forms: [String])]) -> WatchFolderRemovalPlan {
        WatchFolderRemovalPlan.orphans(
            watchFolderPaths: folders.flatMap(\.forms),
            trackURLs: tracks.map(\.url),
            movieURLs: movies.map(\.url),
            episodeURLs: episodes.map(\.url),
            playlistURLs: playlists.map(\.url)
        )
    }

    /// Drops a plan's entries from memory and the store, under the same lock, so a tag save in between
    /// cannot read a row back. Caller must hold dataQueue.
    private func removeEntriesLocked(_ plan: WatchFolderRemovalPlan) {
        // Compare against url.path directly (resolved at scan time) — not normalizedPath() per entry.
        tracks.removeAll { track in
            guard plan.trackURLs.contains(track.url) else { return false }
            tracksByPath.removeValue(forKey: track.url.path)
            scanSignaturesByPath.removeValue(forKey: track.url.path)
            return true
        }
        movies.removeAll { movie in
            guard plan.movieURLs.contains(movie.url) else { return false }
            moviesByPath.removeValue(forKey: movie.url.path)
            scanSignaturesByPath.removeValue(forKey: movie.url.path)
            return true
        }
        episodes.removeAll { episode in
            guard plan.episodeURLs.contains(episode.url) else { return false }
            episodesByPath.removeValue(forKey: episode.url.path)
            scanSignaturesByPath.removeValue(forKey: episode.url.path)
            return true
        }
        playlists.removeAll { playlist in
            guard plan.playlistURLs.contains(playlist.url) else { return false }
            playlistsByPath.removeValue(forKey: playlist.url.path)
            scanSignaturesByPath.removeValue(forKey: playlist.url.path)
            return true
        }
        store.deleteTracks(byURLs: Array(plan.trackURLs))
        store.deleteMovies(byURLs: Array(plan.movieURLs))
        store.deleteEpisodes(byURLs: Array(plan.episodeURLs))
        store.deletePlaylistsByPath(plan.playlistURLs.map(\.path))
    }

    /// Return a canonical filesystem URL representation for watch-folder matching.
    static func normalizedWatchFolderURL(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    /// Return canonical path string for matching.
    static func normalizedPath(for url: URL) -> String {
        normalizedWatchFolderURL(url).path
    }

    /// The two spellings a watch folder's rows may carry: its normalized form, and its real path, which
    /// discovery stores. `resolvingSymlinksInPath` turns `/private/tmp` into `/tmp`; `realpath` keeps it.
    static func watchFolderForms(_ folder: URL) -> [String] {
        let normalized = normalizedPath(for: folder)
        let real = WatchFolderMonitor.realPath(folder.path)
        return real == normalized ? [normalized] : [normalized, real]
    }

    /// Whether a directory (or a link to one) is at `path`.
    static func isExistingDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Whether a file path is in (or equals) a folder path.
    static func isPath(_ filePath: String, insideFolderPath folderPath: String) -> Bool {
        if folderPath == "/" { return true }
        return filePath == folderPath || filePath.hasPrefix(folderPath + "/")
    }

    /// Whether a file path is inside any folder path in the provided list.
    static func isPath(_ filePath: String, insideAnyFolderPaths folderPaths: [String]) -> Bool {
        folderPaths.contains { isPath(filePath, insideFolderPath: $0) }
    }

    /// The watch folders' paths as scan rows carry them: the stored form and the real path. `realPath`
    /// touches the filesystem (slow on an offline share), so call this outside `dataQueue`, never inside it.
    func watchFolderPaths() -> [String] {
        watchFoldersSnapshot.flatMap { [$0.path, WatchFolderMonitor.realPath($0.path)] }
    }

    /// Runs `commit` under dataQueue only while a scan that started under `watchedAtStart` may still commit
    /// `path` (`mayCommit`), judged against the watch folders held by that same lock. False when it refuses.
    func commitIfMayCommit(_ path: String, watchedAtStart: [String], _ commit: () -> Bool) -> Bool {
        withWatchFolderForms { folders in
            guard Self.mayCommit(path, watchedAtStart: watchedAtStart, watchedNow: folders.flatMap { $0.forms }) else { return false }
            return commit()
        }
    }

    /// Whether a scan may still commit `path`. A file under a watch folder the scan started with commits
    /// only while a watch folder still holds it, so a folder removed mid-scan gets no rows back. A folder
    /// the library never watched (AIMP's Add files or folders scan) is not gated: `watchedAtStart` does not hold it.
    static func mayCommit(_ path: String, watchedAtStart: [String], watchedNow: [String]) -> Bool {
        !isPath(path, insideAnyFolderPaths: watchedAtStart) || isPath(path, insideAnyFolderPaths: watchedNow)
    }

    /// The folders whose rows a scan may clean, judged per watch root: a root with nothing discovered
    /// inside it (under any of its forms) keeps its rows (an unmounted share is an empty mount point, and a
    /// root emptied on purpose is not cleaned), whatever another root in the same scan found. Other folders
    /// are kept as given. `watchRoots` holds each watch root's forms (stored and real) as one group.
    static func foldersToClean(_ folders: Set<String>, watchRoots: [[String]], discoveredPaths: Set<String>) -> [String] {
        folders.filter { folder in
            guard let forms = watchRoots.first(where: { $0.contains(folder) }) else { return true }
            return forms.contains { form in discoveredPaths.contains { isPath($0, insideFolderPath: form) } }
        }
    }

    /// The watch-root forms whose subtrees keep their rows: a root with nothing discovered inside it (an
    /// unmounted share is an empty mount point). A cleaned folder that is a strict ancestor of such a root
    /// must not reach its rows (`/Music` over an empty `/Music/Share`), so `isCleanableRow` keeps them. A
    /// nested root that has files is not protected, so a rescan of its parent still cleans what is gone there.
    static func protectedWatchRoots(_ watchRoots: [[String]], discoveredPaths: Set<String>) -> [String] {
        watchRoots.filter { forms in
            !forms.contains { form in discoveredPaths.contains { isPath($0, insideFolderPath: form) } }
        }.flatMap { $0 }
    }

    /// Whether a row under a cleaned folder may be removed. A row inside a protected watch root is kept when
    /// the folder reaching it strictly contains that root. A folder cleaned from inside the root still cleans it.
    static func isCleanableRow(_ path: String, cleanFolders: [String], protectedRoots: [String]) -> Bool {
        cleanFolders.contains { folder in
            isPath(path, insideFolderPath: folder) && !protectedRoots.contains { root in
                root != folder && isPath(root, insideFolderPath: folder) && isPath(path, insideFolderPath: root)
            }
        }
    }

    /// Add a watch folder
    func addWatchFolder(_ url: URL) {
        let normalized = Self.normalizedWatchFolderURL(url)
        let normalizedPath = Self.normalizedPath(for: normalized)
        var didAdd = false
        withWatchFolderForms { folders in
            let alreadyPresent = folders.contains { $0.forms[0] == normalizedPath }
            if !alreadyPresent {
                watchFolders.append(normalized)
                didAdd = true
            }
        }
        if didAdd {
            NSLog("MediaLibrary: Added watch folder: %@", normalized.path)
            store.insertWatchFolder(normalized)
            folderMonitor.watch(watchFoldersSnapshot)
        }
    }
    
    /// Remove a watch folder while keeping existing indexed entries for compatibility.
    func removeWatchFolder(_ url: URL) {
        removeWatchFolder(url, removeEntries: false)
    }

    /// Remove a watch folder
    ///
    /// With `removeEntries`, `expecting` is the plan the user confirmed. If the folder's entries
    /// no longer match it (a scan added or dropped one while the confirmation was open), nothing
    /// is removed and the current plan is returned so the caller can confirm again. Returns nil
    /// when the removal happened.
    @discardableResult
    func removeWatchFolder(_ url: URL, removeEntries: Bool,
                           expecting expected: WatchFolderRemovalPlan? = nil) -> WatchFolderRemovalPlan? {
        let removedFolderPath = Self.normalizedPath(for: url)
        var didMutateWatchFolders = false
        var plan = WatchFolderRemovalPlan()
        var changedPlan: WatchFolderRemovalPlan?

        withWatchFolderForms { folders in
            guard folders.contains(where: { $0.forms[0] == removedFolderPath }) else {
                return
            }
            if removeEntries {
                plan = removalPlanLocked(forFolderPath: removedFolderPath, in: folders)
                if let expected, plan != expected {
                    changedPlan = plan
                    return
                }
            }

            watchFolders = folders.filter { $0.forms[0] != removedFolderPath }.map(\.folder)
            didMutateWatchFolders = true

            guard removeEntries else { return }
            // The plan was built under this same lock.
            removeEntriesLocked(plan)
        }

        if let changedPlan { return changedPlan }
        guard didMutateWatchFolders else { return nil }

        NSLog("MediaLibrary: Removed watch folder: %@ (removed entries: %d tracks, %d movies, %d episodes, %d playlists)",
              removedFolderPath, plan.trackURLs.count, plan.movieURLs.count, plan.episodeURLs.count,
              plan.playlistURLs.count)
        store.deleteWatchFolder(removedFolderPath)
        folderMonitor.watch(watchFoldersSnapshot)

        if removeEntries, plan.itemCount > 0 {
            notifyChange()
        }
        return nil
    }

    /// Counts of entries that are no longer inside any current watch folder. These are
    /// "orphans" — typically left behind by an older buggy removal that deleted the
    /// watch folder but not its entries. Preview for `removeOrphanedEntries()`.
    func orphanedEntryCounts() -> (tracks: Int, movies: Int, episodes: Int, playlists: Int) {
        withWatchFolderForms { Self.counts(of: orphanPlanLocked(in: $0)) }
    }

    /// Remove every library entry whose file is not inside any current watch folder.
    /// Deletes from both the in-memory arrays and the SQLite store. Returns the counts
    /// removed. Files on disk are never touched.
    @discardableResult
    func removeOrphanedEntries() -> (tracks: Int, movies: Int, episodes: Int, playlists: Int) {
        let plan = withWatchFolderForms { folders in
            let plan = orphanPlanLocked(in: folders)
            removeEntriesLocked(plan)
            return plan
        }
        let counts = Self.counts(of: plan)
        guard plan.itemCount > 0 else { return counts }

        NSLog("MediaLibrary: Removed orphaned entries not under any watch folder: %d tracks, %d movies, %d episodes, %d playlists",
              counts.tracks, counts.movies, counts.episodes, counts.playlists)
        notifyChange()
        return counts
    }

    private static func counts(of plan: WatchFolderRemovalPlan) -> (tracks: Int, movies: Int, episodes: Int, playlists: Int) {
        (plan.trackURLs.count, plan.movieURLs.count, plan.episodeURLs.count, plan.playlistURLs.count)
    }
}
