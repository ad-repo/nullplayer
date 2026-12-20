import Foundation

/// A server track's lyrics from its own server: Jellyfin (10.9+), Subsonic/OpenSubsonic, Plex and Emby.
/// Only the server NullPlayer is connected to is asked; a track from another falls through to the
/// next source. That skip is no answer (`.failed`), so it is never cached as a miss.
@MainActor
enum ServerLyrics {
    static func lyrics(for track: Track) async -> LyricsLookup {
        do {
            if let id = track.jellyfinId {
                let manager = JellyfinManager.shared
                guard manager.currentServer?.id == track.jellyfinServerId, let client = manager.serverClient else { return .failed }
                return LyricsLookup(try await client.fetchLyrics(itemId: id))
            }
            if let id = track.subsonicId {
                let manager = SubsonicManager.shared
                guard manager.currentServer?.id == track.subsonicServerId, let client = manager.serverClient else { return .failed }
                return LyricsLookup(try await client.fetchLyrics(songId: id, artist: track.artist, title: track.title))
            }
            if let key = track.plexRatingKey {
                let manager = PlexManager.shared
                guard manager.currentServer?.id == track.plexServerId, let client = manager.serverClient else { return .failed }
                return LyricsLookup(try await client.fetchLyrics(ratingKey: key))
            }
            if let id = track.embyId {
                let manager = EmbyManager.shared
                guard manager.currentServer?.id == track.embyServerId, let client = manager.serverClient else { return .failed }
                return LyricsLookup(try await client.fetchLyrics(itemId: id))
            }
        } catch {
            NSLog("Lyrics: server lookup failed: %@", error.localizedDescription)
            return .failed
        }
        return .absent
    }
}
