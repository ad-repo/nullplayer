import Foundation
import NullPlayerCore

extension PlexampPlays {
    /// A track's plays where it comes from: the library's own history for a file, the connected server's count for its track.
    /// Nil for one of neither, a radio stream or another server's; throws where the server can't be asked.
    // ponytail: one track at a time, as the ratings; `fetchTrackDetails(trackIDs:)` batches Plex's if a long queue needs it.
    // Only Plex gives the day: of the others' tracks NullPlayer reads the count alone.
    @MainActor static func read(_ track: Track) async throws -> PlexampPlays? {
        if track.url.isFileURL {
            let url = track.url
            let held = await Task.detached { MediaLibraryStore.shared.playTotals(forURL: url) }.value
            return .init(count: held.count, last: held.last)
        }
        guard PlexampSkinOwners.isReachable(track) else { throw TrackRatingService.Unread() }
        switch TrackRatingService.source(of: track) {
        case .plex(let ratingKey)?:
            guard let details = try await PlexManager.shared.serverClient?.fetchTrackDetails(trackID: ratingKey) else { throw TrackRatingService.Unread() }
            return .init(count: details.viewCount ?? 0, last: details.lastViewedAt)
        case .subsonic(let id)?:
            guard let song = try await SubsonicManager.shared.serverClient?.fetchSong(id: id) else { throw TrackRatingService.Unread() }
            return .init(count: song.playCount ?? 0)
        case .jellyfin(let id)?:
            guard let song = try await JellyfinManager.shared.serverClient?.fetchSong(id: id) else { throw TrackRatingService.Unread() }
            return .init(count: song.playCount ?? 0)
        case .emby(let id)?:
            guard let song = try await EmbyManager.shared.serverClient?.fetchSong(id: id) else { throw TrackRatingService.Unread() }
            return .init(count: song.playCount ?? 0)
        case .library?, nil:
            return nil
        }
    }
}
