import Foundation

/// The library entries that removing one watch folder (with its entries) would delete, or that
/// Remove Orphaned Entries would (entries under no watch folder).
///
/// The confirmation sheet is built from a plan, and the removal only proceeds when the plan
/// recomputed under the data lock still equals the confirmed one. The entries deleted are then
/// exactly the entries the user was shown.
struct WatchFolderRemovalPlan: Equatable {
    var trackURLs = Set<URL>()
    var movieURLs = Set<URL>()
    var episodeURLs = Set<URL>()
    var playlistURLs = Set<URL>()

    var itemCount: Int {
        trackURLs.count + movieURLs.count + episodeURLs.count + playlistURLs.count
    }

    /// Entries under any of `removedFolderPaths` (one folder's spellings) that no remaining watch
    /// folder also covers.
    static func make(
        removedFolderPaths: [String],
        remainingFolderPaths: [String],
        trackURLs: [URL],
        movieURLs: [URL],
        episodeURLs: [URL],
        playlistURLs: [URL]
    ) -> WatchFolderRemovalPlan {
        make(trackURLs: trackURLs, movieURLs: movieURLs, episodeURLs: episodeURLs, playlistURLs: playlistURLs) {
            MediaLibrary.isPath($0, insideAnyFolderPaths: removedFolderPaths)
                && !MediaLibrary.isPath($0, insideAnyFolderPaths: remainingFolderPaths)
        }
    }

    /// Entries under none of `watchFolderPaths`.
    static func orphans(
        watchFolderPaths: [String],
        trackURLs: [URL],
        movieURLs: [URL],
        episodeURLs: [URL],
        playlistURLs: [URL]
    ) -> WatchFolderRemovalPlan {
        make(trackURLs: trackURLs, movieURLs: movieURLs, episodeURLs: episodeURLs, playlistURLs: playlistURLs) {
            !MediaLibrary.isPath($0, insideAnyFolderPaths: watchFolderPaths)
        }
    }

    private static func make(
        trackURLs: [URL],
        movieURLs: [URL],
        episodeURLs: [URL],
        playlistURLs: [URL],
        removing removes: (String) -> Bool
    ) -> WatchFolderRemovalPlan {
        func matching(_ urls: [URL]) -> Set<URL> { Set(urls.filter { removes($0.path) }) }
        return WatchFolderRemovalPlan(
            trackURLs: matching(trackURLs),
            movieURLs: matching(movieURLs),
            episodeURLs: matching(episodeURLs),
            playlistURLs: matching(playlistURLs)
        )
    }
}
