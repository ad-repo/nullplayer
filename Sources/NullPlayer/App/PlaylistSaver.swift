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

    /// Saves `tracks` as `name`: says where, and how many went in. A server playlist takes every track
    /// or none (`serverIds`).
    @MainActor
    static func save(_ tracks: [Track], name: String) async throws -> (place: String, count: Int) {
        guard !tracks.isEmpty else { throw Refusal("There is nothing to save.") }
        // A YouTube download is a file like any other.
        let sources = Set(tracks.map { $0.playHistorySource == .youtube ? .local : $0.playHistorySource })
        guard sources.count == 1, let source = sources.first else {
            throw Refusal("These tracks come from \(sources.map(\.displayName).sorted().joined(separator: " and ")); a playlist holds one source.")
        }
        // Each server's createPlaylist is @MainActor and makes no other await before its save, so no server can
        // connect between `serverIds`' check of the tracks and the save.
        switch source {
        case .plex:
            guard PlexManager.shared.serverClient != nil else { throw Refusal("Plex is not connected.") }
            let keys = try serverIds(tracks, source, id: \.plexRatingKey, server: \.plexServerId,
                                     connected: PlexManager.shared.currentServer?.id)
            try await PlexManager.shared.createPlaylist(name: name, ratingKeys: keys)
            return ("Plex playlist \"\(name)\"", keys.count)
        case .subsonic:
            guard SubsonicManager.shared.serverClient != nil else { throw Refusal("Subsonic is not connected.") }
            let ids = try serverIds(tracks, source, id: \.subsonicId, server: \.subsonicServerId,
                                    connected: SubsonicManager.shared.currentServer?.id)
            try await SubsonicManager.shared.createPlaylist(name: name, songIds: ids)
            return ("Subsonic playlist \"\(name)\"", ids.count)
        case .jellyfin:
            guard JellyfinManager.shared.serverClient != nil else { throw Refusal("Jellyfin is not connected.") }
            let ids = try serverIds(tracks, source, id: \.jellyfinId, server: \.jellyfinServerId,
                                    connected: JellyfinManager.shared.currentServer?.id)
            try await JellyfinManager.shared.createPlaylist(name: name, itemIds: ids)
            return ("Jellyfin playlist \"\(name)\"", ids.count)
        case .emby:
            guard EmbyManager.shared.serverClient != nil else { throw Refusal("Emby is not connected.") }
            let ids = try serverIds(tracks, source, id: \.embyId, server: \.embyServerId,
                                    connected: EmbyManager.shared.currentServer?.id)
            try await EmbyManager.shared.createPlaylist(name: name, itemIds: ids)
            return ("Emby playlist \"\(name)\"", ids.count)
        case .local:
            // An .m3u holds whole files: a cue track is a segment of a shared file, and its bounds would be lost.
            guard !tracks.contains(where: \.isCueTrack) else {
                throw Refusal("Cue sheet tracks are segments of a shared file, and a .m3u cannot keep their start and end. Nothing was saved.")
            }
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

    /// The server's id for each track. A track filed on another server has an id the connected server
    /// cannot resolve, and one with no server or item id cannot be checked or added, so either refuses
    /// the save rather than sending ids that point at other items or dropping tracks unseen.
    static func serverIds(_ tracks: [Track], _ source: PlayHistorySource, id: KeyPath<Track, String?>,
                          server: KeyPath<Track, String?>, connected: String?) throws -> [String] {
        let unknown = tracks.filter { $0[keyPath: id] == nil || $0[keyPath: server] == nil }.count
        guard unknown == 0 else {
            throw Refusal("\(unknown) of these \(tracks.count) tracks carry no \(source.displayName) server record, so they cannot be checked against the connected server; nothing was saved.")
        }
        guard tracks.allSatisfy({ $0[keyPath: server] == connected }) else {
            throw Refusal("Some of these tracks are on a different \(source.displayName) server. Reconnect to that server to save them; nothing was saved.")
        }
        return tracks.compactMap { $0[keyPath: id] }
    }
}
