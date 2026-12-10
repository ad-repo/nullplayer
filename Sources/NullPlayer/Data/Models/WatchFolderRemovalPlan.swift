import Foundation

/// The library entries that removing one watch folder (with its entries) would delete.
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

    /// Entries under `removedFolderPath` that no remaining watch folder also covers.
    static func make(
        removedFolderPath: String,
        remainingFolderPaths: [String],
        trackURLs: [URL],
        movieURLs: [URL],
        episodeURLs: [URL],
        playlistURLs: [URL]
    ) -> WatchFolderRemovalPlan {
        func matching(_ urls: [URL]) -> Set<URL> {
            Set(urls.filter {
                MediaLibrary.shouldRemovePath(
                    $0.path,
                    whenRemovingFolderPath: removedFolderPath,
                    remainingFolderPaths: remainingFolderPaths
                )
            })
        }
        return WatchFolderRemovalPlan(
            trackURLs: matching(trackURLs),
            movieURLs: matching(movieURLs),
            episodeURLs: matching(episodeURLs),
            playlistURLs: matching(playlistURLs)
        )
    }
}
