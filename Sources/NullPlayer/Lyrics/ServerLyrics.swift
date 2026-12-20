import Foundation

/// A server track's lyrics from its own server: Jellyfin (10.9+), Subsonic/OpenSubsonic, Plex and Emby.
/// Only the server NullPlayer is connected to is asked; a track from another falls through to the
/// next source.
@MainActor
enum ServerLyrics {
    static func lyrics(for track: Track) async -> Lyrics? {
        let found = await lookup(track)
        if track.jellyfinId ?? track.subsonicId ?? track.plexRatingKey ?? track.embyId != nil {
            NSLog("Lyrics: server lyrics %@", found.map { "found, \($0.lines.count) lines, synced \($0.isSynced)" } ?? "none")
        }
        return found
    }

    private static func lookup(_ track: Track) async -> Lyrics? {
        do {
            if let id = track.jellyfinId {
                let manager = JellyfinManager.shared
                guard manager.currentServer?.id == track.jellyfinServerId, let client = manager.serverClient else { return nil }
                return try await client.fetchLyrics(itemId: id)
            }
            if let id = track.subsonicId {
                let manager = SubsonicManager.shared
                guard manager.currentServer?.id == track.subsonicServerId, let client = manager.serverClient else { return nil }
                return try await client.fetchLyrics(songId: id, artist: track.artist, title: track.title)
            }
            if let key = track.plexRatingKey {
                let manager = PlexManager.shared
                guard manager.currentServer?.id == track.plexServerId, let client = manager.serverClient else { return nil }
                return try await client.fetchLyrics(ratingKey: key)
            }
            if let id = track.embyId {
                let manager = EmbyManager.shared
                guard manager.currentServer?.id == track.embyServerId, let client = manager.serverClient else { return nil }
                return try await client.fetchLyrics(itemId: id)
            }
        } catch {
            NSLog("Lyrics: server lookup failed: %@", error.localizedDescription)
        }
        return nil
    }
}

extension Lyrics {
    /// A server's structured lines: timed when every line has a start, else plain. Nil when no
    /// line has text.
    init?(serverLines: [(time: TimeInterval?, text: String)]) {
        guard serverLines.contains(where: { !$0.text.isEmpty }) else { return nil }
        let timed = serverLines.allSatisfy { $0.time != nil }
        self.init(lines: serverLines.map { Line(time: timed ? $0.time : nil, text: $0.text) })
    }
}

/// Jellyfin's `GET /Audio/{id}/Lyrics`; each `Start` is in 100 ns ticks.
struct JellyfinLyricsDTO: Decodable {
    struct Line: Decodable {
        let Text: String?
        let Start: Int64?
    }
    let lines: [Line]?
    enum CodingKeys: String, CodingKey { case lines = "Lyrics" }

    var lyrics: Lyrics? {
        Lyrics(serverLines: (lines ?? []).map { ($0.Start.map { TimeInterval($0) / 10_000_000 }, $0.Text ?? "") })
    }
}

/// OpenSubsonic's `getLyricsBySongId`; each `start` is in milliseconds.
struct SubsonicStructuredLyricsResponse: Decodable {
    struct List: Decodable { let structuredLyrics: [Entry]? }
    struct Entry: Decodable {
        let synced: Bool?
        let line: [Line]?
    }
    struct Line: Decodable {
        let start: Int?
        let value: String?
    }
    let lyricsList: List?

    var lyrics: Lyrics? {
        let entries = lyricsList?.structuredLyrics ?? []
        guard let entry = entries.first(where: { $0.synced == true }) ?? entries.first else { return nil }
        return Lyrics(serverLines: (entry.line ?? []).map { ($0.start.map { TimeInterval($0) / 1000 }, $0.value ?? "") })
    }
}

/// Classic Subsonic's `getLyrics`: plain text, matched by artist and title.
struct SubsonicLyricsResponse: Decodable {
    struct Body: Decodable { let value: String? }
    let lyrics: Body?
}

/// An Emby item's streams: its embedded lyrics are a text `Subtitle` stream, the text in `Extradata`.
struct EmbyLyricsItemDTO: Decodable {
    struct Stream: Decodable {
        let kind: String?
        let Extradata: String?
        enum CodingKeys: String, CodingKey { case kind = "Type", Extradata }
    }
    let MediaStreams: [Stream]?

    var lyrics: Lyrics? {
        guard let text = MediaStreams?.first(where: { $0.kind == "Subtitle" && $0.Extradata?.isEmpty == false })?.Extradata else { return nil }
        let lyrics = Lyrics.parse(text)
        return lyrics.lines.isEmpty ? nil : lyrics
    }
}
