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

    /// Saves `tracks` as `name`: says where, and how many went in. A track without the server's id
    /// cannot go on a server playlist, so it is left out; if none has one, nothing is saved.
    @MainActor
    static func save(_ tracks: [Track], name: String) async throws -> (place: String, count: Int) {
        guard !tracks.isEmpty else { throw Refusal("There is nothing to save.") }
        // A YouTube download is a file like any other.
        let sources = Set(tracks.map { $0.playHistorySource == .youtube ? .local : $0.playHistorySource })
        guard sources.count == 1, let source = sources.first else {
            throw Refusal("These tracks come from \(sources.map(\.displayName).sorted().joined(separator: " and ")); a playlist holds one source.")
        }
        switch source {
        case .plex:
            guard let client = PlexManager.shared.serverClient else { throw Refusal("Plex is not connected.") }
            let keys = try serverIds(tracks.compactMap(\.plexRatingKey), source)
            try await client.createAudioPlaylist(title: name, ratingKeys: keys)
            return ("Plex playlist \"\(name)\"", keys.count)
        case .subsonic:
            guard SubsonicManager.shared.serverClient != nil else { throw Refusal("Subsonic is not connected.") }
            let ids = try serverIds(tracks.compactMap(\.subsonicId), source)
            try await SubsonicManager.shared.createPlaylist(name: name, songIds: ids)
            return ("Subsonic playlist \"\(name)\"", ids.count)
        case .jellyfin:
            guard JellyfinManager.shared.serverClient != nil else { throw Refusal("Jellyfin is not connected.") }
            let ids = try serverIds(tracks.compactMap(\.jellyfinId), source)
            try await JellyfinManager.shared.createPlaylist(name: name, itemIds: ids)
            return ("Jellyfin playlist \"\(name)\"", ids.count)
        case .emby:
            guard EmbyManager.shared.serverClient != nil else { throw Refusal("Emby is not connected.") }
            let ids = try serverIds(tracks.compactMap(\.embyId), source)
            try await EmbyManager.shared.createPlaylist(name: name, itemIds: ids)
            return ("Emby playlist \"\(name)\"", ids.count)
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
            return (file.path, tracks.count)
        default:
            throw Refusal("Radio streams cannot be saved as a playlist.")
        }
    }

    private static func serverIds(_ ids: [String], _ source: PlayHistorySource) throws -> [String] {
        guard !ids.isEmpty else {
            throw Refusal("None of these tracks has a \(source.displayName) id, so there is nothing to put in a \(source.displayName) playlist.")
        }
        return ids
    }
}
