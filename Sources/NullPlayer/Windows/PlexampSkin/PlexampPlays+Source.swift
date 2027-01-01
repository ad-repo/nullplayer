import Foundation
import NullPlayerCore

extension PlexampPlays {
    /// A track's plays where it comes from: the library's own history for a file, the connected server's count for its track.
    /// Nil for one of neither, a radio stream or another server's.
    // ponytail: one track at a time, as the ratings; `fetchTrackDetails(trackIDs:)` batches Plex's if a long queue needs it.
    // Only Plex gives the day: of the others' tracks NullPlayer reads the count alone.
    @MainActor static func read(_ track: Track) async throws -> PlexampPlays? {
        if track.url.isFileURL {
            let url = track.url
            let held = await Task.detached { MediaLibraryStore.shared.playTotals(forURL: url) }.value
            return .init(count: held.count, last: held.last)
        }
        guard PlexampSkinOwners.isReachable(track) else { return nil }
        if let id = track.plexRatingKey {
            return try await PlexManager.shared.serverClient?.fetchTrackDetails(trackID: id).map { .init(count: $0.viewCount ?? 0, last: $0.lastViewedAt) }
        }
        if let id = track.subsonicId { return try await SubsonicManager.shared.serverClient?.fetchSong(id: id).map { .init(count: $0.playCount ?? 0) } }
        if let id = track.jellyfinId { return try await JellyfinManager.shared.serverClient?.fetchSong(id: id).map { .init(count: $0.playCount ?? 0) } }
        if let id = track.embyId { return try await EmbyManager.shared.serverClient?.fetchSong(id: id).map { .init(count: $0.playCount ?? 0) } }
        return nil
    }
}
