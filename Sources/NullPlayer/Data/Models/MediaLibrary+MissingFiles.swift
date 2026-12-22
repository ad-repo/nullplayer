import Foundation
import AVFoundation
import AppKit
import SQLite

/// Missing files: relocating a moved watch folder and forgetting rows whose file is gone.
extension MediaLibrary {
    // MARK: - Watch-Folder Relocation

    /// Watch roots that are no longer at their recorded path, each paired with a verified new home.
    ///
    /// **Proposes only — nothing is rewritten.** The caller shows the moves and passes the ones the
    /// user accepts to `applyRelocations`. This is never run automatically, at launch or on a volume
    /// mount: an unmounted NAS and a moved folder look identical from here, and a copy of the NAS's
    /// music on another drive passes the same verification a genuine move does. Re-pointing a watch
    /// root at that copy while the NAS is merely disconnected would take the NAS out of the library
    /// for good, so only the user can say which one it is.
    ///
    /// A root that is missing and cannot be placed is left alone — deleting is unrecoverable where
    /// waiting costs nothing. Stats the filesystem, so never call it on the main thread.
    func findRelocatedWatchFolders() -> [(from: URL, to: URL)] {
        relocationQueue.sync {
            let fileManager = FileManager.default
            return watchFoldersSnapshot.compactMap { folder in
                var isDirectory: ObjCBool = false
                if fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory),
                   isDirectory.boolValue { return nil }
                guard let destination = relocationCandidate(for: folder) else {
                    NSLog("MediaLibrary: watch folder '%@' is missing and no new home was found — leaving its rows intact",
                          folder.path)
                    return nil
                }
                return (from: folder, to: destination)
            }
        }
    }

    /// Re-point each accepted move, and return the ones that rewrote at least one row.
    ///
    /// Rows keep their identity, so play counts, ratings and history survive; that is the point of
    /// rewriting rather than deleting and rescanning. The live case this was written from:
    /// `~/Library/Mobile Documents/com~apple~CloudDocs/music/` became
    /// `~/iCloud Drive (Archive)/music/` when iCloud Drive was turned off, and recovering it took a
    /// hand-written SQL prefix rewrite across three tables.
    @discardableResult
    func applyRelocations(_ moves: [(from: URL, to: URL)]) -> [(from: URL, to: URL)] {
        guard !moves.isEmpty else { return [] }
        return relocationQueue.sync {
            var applied: [(from: URL, to: URL)] = []
            for move in moves {
                let counts = store.relocatePathPrefix(from: move.from.path, to: move.to.path)
                let rows = counts.values.reduce(0, +)
                guard rows > 0 else { continue }
                NSLog("MediaLibrary: relocated watch folder '%@' -> '%@' (%d rows)",
                      move.from.path, move.to.path, rows)
                applied.append(move)
            }
            if !applied.isEmpty {
                // Every in-memory index is keyed by path, so they are all stale now. Reloading from
                // the store is both simpler and safer than rewriting six dictionaries in place.
                loadLibrary()
                notifyChange()
            }
            return applied
        }
    }

    /// Where a missing watch root appears to have moved to, or nil when nothing can be established.
    ///
    /// **A name match is never enough on its own.** `~/Music` and `~/iCloud Drive (Archive)/music`
    /// are both plausibly "music"; only one of them holds the files the library recorded. So every
    /// candidate is verified against the rows themselves — the recorded paths beneath the old root
    /// are re-based onto the candidate and checked on disk — and a candidate that cannot account
    /// for most of them is rejected. That check is what makes doing this automatically safe.
    private func relocationCandidate(for missingRoot: URL) -> URL? {
        let recorded = recordedRelativePaths(under: missingRoot, limit: 40)
        // With nothing recorded beneath it there is no way to verify a guess, and an unverified
        // guess is worse than leaving the root alone.
        guard !recorded.isEmpty else { return nil }

        for candidate in relocationSearchRoots(for: missingRoot) {
            guard candidate.path != missingRoot.path else { continue }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }

            let found = recorded.filter {
                FileManager.default.fileExists(atPath: candidate.appendingPathComponent($0).path)
            }.count
            // A clear majority, not merely one lucky hit: a folder that happens to share a couple
            // of filenames is not the library's folder.
            if found * 5 >= recorded.count * 3 {
                NSLog("MediaLibrary: relocation candidate '%@' accounts for %d of %d recorded files",
                      candidate.path, found, recorded.count)
                return candidate.standardizedFileURL
            }
        }
        return nil
    }

    /// Recorded paths beneath a root, relative to it — the fingerprint a candidate is checked against.
    private func recordedRelativePaths(under root: URL, limit: Int) -> [String] {
        let rootPath = Self.normalizedPath(for: root)
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        var result: [String] = []
        dataQueue.sync {
            for track in tracks where track.url.path.hasPrefix(prefix) {
                result.append(String(track.url.path.dropFirst(prefix.count)))
                if result.count >= limit { return }
            }
            for movie in movies where movie.url.path.hasPrefix(prefix) {
                result.append(String(movie.url.path.dropFirst(prefix.count)))
                if result.count >= limit { return }
            }
            for episode in episodes where episode.url.path.hasPrefix(prefix) {
                result.append(String(episode.url.path.dropFirst(prefix.count)))
                if result.count >= limit { return }
            }
        }
        return result
    }

    /// Directories worth testing as the new home of a missing root, cheapest and likeliest first.
    ///
    /// Bounded on purpose — this runs at startup, and walking the whole disk to find a folder is
    /// not something a music player should do. Each entry is a place a folder realistically ends
    /// up: still under a surviving ancestor, remounted under `/Volumes`, or somewhere shallow in
    /// the home directory (which is where the iCloud Drive archive case lands).
    private func relocationSearchRoots(for missingRoot: URL) -> [URL] {
        let fileManager = FileManager.default
        let name = missingRoot.lastPathComponent
        guard !name.isEmpty, name != "/" else { return [] }
        var candidates: [URL] = []
        var seen = Set<String>()

        func offer(_ url: URL) {
            let standardized = url.standardizedFileURL
            if seen.insert(standardized.path).inserted { candidates.append(standardized) }
        }

        // 1. Same name under a surviving ancestor — a parent directory was renamed.
        var ancestor = missingRoot.deletingLastPathComponent()
        while ancestor.path != "/" && ancestor.pathComponents.count > 1 {
            if fileManager.fileExists(atPath: ancestor.path) {
                offer(ancestor.appendingPathComponent(name))
                break
            }
            ancestor = ancestor.deletingLastPathComponent()
        }

        // 2. Remounted under a different mount point.
        if let volumes = try? fileManager.contentsOfDirectory(
            at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil) {
            for volume in volumes { offer(volume.appendingPathComponent(name)) }
        }

        // 3. Shallow in the home directory: `~/<name>` and `~/<dir>/<name>`, one level down only.
        let home = fileManager.homeDirectoryForCurrentUser
        offer(home.appendingPathComponent(name))
        if let entries = try? fileManager.contentsOfDirectory(
            at: home, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for entry in entries
            where (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                offer(entry.appendingPathComponent(name))
            }
        }
        return candidates
    }

    /// Forget rows whose file is genuinely gone, for watch roots that are **present** right now.
    ///
    /// This is the only safe caller of `removeMissingItemsInWatchedFolders`, and the gate is the
    /// whole point of it. `fileExists` cannot tell an unmounted NAS, a signed-out iCloud Drive or a
    /// renamed parent from a deleted file — so the question is never asked of a root that is not
    /// there. When the root *is* there and a file under it is not, the file really was deleted, and
    /// that is the one case where forgetting the row is right.
    ///
    /// A moved root is skipped by the same gate — it is not present at its recorded path — so its
    /// rows survive until the user accepts or declines the relocation `MenuActions.findMissingFiles`
    /// offers first. The report that opened this row is exactly that case: two rows whose files were
    /// fine, one directory rename away, which the ungated version would have deleted along with
    /// their play counts and ratings. Stats the filesystem, so never call it on the main thread.
    @discardableResult
    func forgetDeletedItemsInPresentWatchFolders(dryRun: Bool = false) -> (tracks: Int, movies: Int, episodes: Int) {
        let fileManager = FileManager.default
        let present = watchFoldersSnapshot.filter { folder in
            var isDirectory: ObjCBool = false
            let exists = fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory)
            if !exists || !isDirectory.boolValue {
                NSLog("MediaLibrary: watch folder '%@' is not present — skipping cleanup of its rows",
                      folder.path)
                return false
            }
            // A mount point that is present but empty is what an unmounted network share looks
            // like from here. Deleting every row beneath it would be the worst possible reading.
            let entries = (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []
            if entries.isEmpty {
                NSLog("MediaLibrary: watch folder '%@' is present but empty — treating it as unavailable",
                      folder.path)
                return false
            }
            return true
        }
        guard !present.isEmpty else { return (0, 0, 0) }
        return removeMissingItemsInWatchedFolders(present, dryRun: dryRun)
    }

    /// Forget rows outside every watch folder whose file is gone.
    ///
    /// The other half of the missing-file class, and the larger one in practice: entries added
    /// through `Add Files…` sit outside every watch root, so no rescan ever revisits them and
    /// `removeMissingItemsInWatchedFolders` cannot see them by construction. Measured on the live
    /// library that opened this work: 60 such rows, against 0 inside a watch root.
    ///
    /// Same refusal to guess as its sibling. A row is forgotten only when the **first surviving
    /// ancestor directory** of its path is an ordinary mounted directory — meaning the folder
    /// really was deleted out from under it. If that ancestor is `/Volumes` or `/`, the whole
    /// volume is simply not mounted and the row is left alone.
    @discardableResult
    func forgetDeletedItemsOutsideWatchFolders(dryRun: Bool = false) -> (tracks: Int, movies: Int, episodes: Int) {
        let fileManager = FileManager.default
        let folderPaths = watchFoldersSnapshot.map { Self.normalizedPath(for: $0) }
        return forgetRows(dryRun: dryRun) { url in
            guard url.isFileURL else { return false }
            guard !Self.isPath(Self.normalizedPath(for: url), insideAnyFolderPaths: folderPaths) else { return false }
            guard !fileManager.fileExists(atPath: url.path) else { return false }
            return Self.firstSurvivingAncestorIsMounted(url)
        }
    }

    /// Whether the nearest existing ancestor of a missing file is an ordinary mounted directory.
    ///
    /// `/Volumes` and `/` do not count: reaching either means every real directory on the way down
    /// is absent, which is what an unmounted share looks like — not what a deleted file looks like.
    static func firstSurvivingAncestorIsMounted(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        var ancestor = url.deletingLastPathComponent()
        while ancestor.pathComponents.count > 1 {
            if fileManager.fileExists(atPath: ancestor.path) {
                let path = ancestor.standardizedFileURL.path
                // `/Volumes/<name>` itself counts as unmounted too: an unclean eject or a dropped
                // share leaves the mount point behind as an empty directory.
                return path != "/Volumes" && path != "/"
                    && ancestor.deletingLastPathComponent().standardizedFileURL.path != "/Volumes"
            }
            ancestor = ancestor.deletingLastPathComponent()
        }
        return false
    }

    /// Forget what was genuinely deleted, inside and outside the watch roots — the one cleanup entry
    /// point the UI calls. Never relocates: a root that is not at its recorded path is skipped, and
    /// moving it is a separate, confirmed step. Stats the filesystem, so never call it on the main
    /// thread.
    @discardableResult
    func forgetMissingFiles(dryRun: Bool = false) -> (tracks: Int, movies: Int, episodes: Int) {
        let inside = forgetDeletedItemsInPresentWatchFolders(dryRun: dryRun)
        let outside = forgetDeletedItemsOutsideWatchFolders(dryRun: dryRun)
        let total = (tracks: inside.tracks + outside.tracks,
                     movies: inside.movies + outside.movies,
                     episodes: inside.episodes + outside.episodes)
        NSLog("MediaLibrary: forgetMissingFiles(dryRun: %d) %d track(s), %d movie(s), %d episode(s)",
              dryRun ? 1 : 0, total.tracks, total.movies, total.episodes)
        return total
    }

    @discardableResult
    private func removeMissingItemsInWatchedFolders(_ folders: [URL], dryRun: Bool = false) -> (tracks: Int, movies: Int, episodes: Int) {
        let folderPaths = Array(Set(folders.map { Self.normalizedPath(for: $0) }))
        guard !folderPaths.isEmpty else { return (0, 0, 0) }

        let fileManager = FileManager.default
        return forgetRows(dryRun: dryRun) { url in
            Self.isPath(Self.normalizedPath(for: url), insideAnyFolderPaths: folderPaths)
                && !fileManager.fileExists(atPath: url.path)
        }
    }

    /// Forget every track, movie and episode `isGone` picks — deciding which **outside** `dataQueue`.
    ///
    /// `isGone` stats the filesystem, and on a slow or half-mounted network volume one stat can take
    /// seconds. Run under `dataQueue.sync` it held every reader of the library, the main thread
    /// included, for the whole pass. So the URLs are snapshotted under the lock, tested without it,
    /// and the lock is taken again only to drop the rows already chosen. A dry run counts through
    /// the same predicate and keeps everything, so a confirmation count cannot drift from what is
    /// deleted.
    private func forgetRows(dryRun: Bool, where isGone: (URL) -> Bool) -> (tracks: Int, movies: Int, episodes: Int) {
        let (trackURLs, movieURLs, episodeURLs) = dataQueue.sync {
            (tracks.map(\.url), movies.map(\.url), episodes.map(\.url))
        }
        let goneTracks = Set(trackURLs.filter(isGone).map(\.path))
        let goneMovies = Set(movieURLs.filter(isGone).map(\.path))
        let goneEpisodes = Set(episodeURLs.filter(isGone).map(\.path))
        if dryRun { return (goneTracks.count, goneMovies.count, goneEpisodes.count) }
        guard !goneTracks.isEmpty || !goneMovies.isEmpty || !goneEpisodes.isEmpty else { return (0, 0, 0) }

        var removedTrackPaths: [String] = []
        var removedMoviePaths: [String] = []
        var removedEpisodePaths: [String] = []
        dataQueue.sync {
            tracks.removeAll { track in
                guard goneTracks.contains(track.url.path) else { return false }
                tracksByPath.removeValue(forKey: track.url.path)
                scanSignaturesByPath.removeValue(forKey: track.url.path)
                removedTrackPaths.append(track.url.path)
                return true
            }
            movies.removeAll { movie in
                guard goneMovies.contains(movie.url.path) else { return false }
                moviesByPath.removeValue(forKey: movie.url.path)
                scanSignaturesByPath.removeValue(forKey: movie.url.path)
                removedMoviePaths.append(movie.url.path)
                return true
            }
            episodes.removeAll { episode in
                guard goneEpisodes.contains(episode.url.path) else { return false }
                episodesByPath.removeValue(forKey: episode.url.path)
                scanSignaturesByPath.removeValue(forKey: episode.url.path)
                removedEpisodePaths.append(episode.url.path)
                return true
            }
            // Under the lock, so a tag save cannot read a row the store still has after memory dropped it and
            // put it back; batched, one transaction, so the lock is held for one delete, not one per row.
            store.deleteTracks(byURLs: removedTrackPaths.map(URL.init(fileURLWithPath:)))
            store.deleteMovies(byURLs: removedMoviePaths.map(URL.init(fileURLWithPath:)))
            store.deleteEpisodes(byURLs: removedEpisodePaths.map(URL.init(fileURLWithPath:)))
        }
        if !removedTrackPaths.isEmpty || !removedMoviePaths.isEmpty || !removedEpisodePaths.isEmpty {
            notifyChange()
        }
        return (removedTrackPaths.count, removedMoviePaths.count, removedEpisodePaths.count)
    }
}
