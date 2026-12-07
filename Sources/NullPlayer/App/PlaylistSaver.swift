import Foundation

/// Saves tracks as a named playlist where they came from: on their server (Plex, Subsonic,
/// Jellyfin, Emby), or as an `.m3u` the library lists when they are files. One source each.
enum PlaylistSaver {
    struct Refusal: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    /// Where a playlist of local files is written.
    static var localFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music/NullPlayer Playlists", isDirectory: true)
    }

    /// Saves `tracks` as `name` and says where.
    @MainActor
    static func save(_ tracks: [Track], name: String) async throws -> String {
        guard !tracks.isEmpty else { throw Refusal("There is nothing to save.") }
        // A YouTube download is a file like any other.
        let sources = Set(tracks.map { $0.playHistorySource == .youtube ? .local : $0.playHistorySource })
        guard sources.count == 1, let source = sources.first else {
            throw Refusal("These tracks come from \(sources.map(\.displayName).sorted().joined(separator: " and ")); a playlist holds one source.")
        }
        switch source {
        case .plex:
            guard let client = PlexManager.shared.serverClient else { throw Refusal("Plex is not connected.") }
            try await client.createAudioPlaylist(title: name, ratingKeys: tracks.compactMap(\.plexRatingKey))
            return "Plex playlist \"\(name)\""
        case .subsonic:
            guard SubsonicManager.shared.serverClient != nil else { throw Refusal("Subsonic is not connected.") }
            try await SubsonicManager.shared.createPlaylist(name: name, songIds: tracks.compactMap(\.subsonicId))
            return "Subsonic playlist \"\(name)\""
        case .jellyfin:
            try await JellyfinManager.shared.createPlaylist(name: name, itemIds: tracks.compactMap(\.jellyfinId))
            return "Jellyfin playlist \"\(name)\""
        case .emby:
            try await EmbyManager.shared.createPlaylist(name: name, itemIds: tracks.compactMap(\.embyId))
            return "Emby playlist \"\(name)\""
        case .local:
            let folder = localFolder
            let file = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ":", with: "-") + ".m3u")
            guard !FileManager.default.fileExists(atPath: file.path) else {
                throw Refusal("\(file.path) already exists; pick another name.")
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Playlist.m3u(for: tracks).write(to: file, atomically: true, encoding: .utf8)
            MediaLibrary.shared.addPlaylistFiles(urls: [file])
            return file.path
        default:
            throw Refusal("Radio streams cannot be saved as a playlist.")
        }
    }
}
