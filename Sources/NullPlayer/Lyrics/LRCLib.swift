import CryptoKit
import Foundation

/// The opt-in online source, lrclib.net. Each answer is kept on disk, a miss as an empty file, so a
/// track is looked up once. The request carries the track's artist, title, album and duration and
/// a generic User-Agent; nothing about the user.
enum LRCLib {
    static let cacheFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NullPlayer/Lyrics", isDirectory: true)

    static func lyrics(for track: Track) async -> LyricsLookup {
        guard let artist = track.artist, !artist.isEmpty, !track.title.isEmpty else { return .absent }
        let duration = track.duration.map { Int($0.rounded()) }
        let key = [artist, track.title, track.album ?? "", duration.map(String.init) ?? ""]
            .map { $0.lowercased() }.joined(separator: "\u{1F}")
        let file = cacheFolder.appendingPathComponent(
            SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".lrc")
        // ponytail: the cache is never pruned; entries are a few KB, add a cleanup if it ever matters.
        if let cached = try? String(contentsOf: file, encoding: .utf8) { return answer(cached) }
        guard let text = await fetch(artist: artist, title: track.title, album: track.album, duration: duration) else { return .failed }
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        try? text.write(to: file, atomically: true, encoding: .utf8)
        return answer(text)
    }

    private static func answer(_ text: String) -> LyricsLookup {
        guard !text.isEmpty else { return .absent }
        let lyrics = Lyrics.parse(text)
        return lyrics.texts.isEmpty ? .absent : .found(lyrics)
    }

    private struct Record: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        var text: String { syncedLyrics ?? plainLyrics ?? "" }
    }

    /// The lyrics' text, "" when LRCLIB has none (an instrumental included); nil when the request
    /// failed, so nothing is cached and the next play asks again.
    private static func fetch(artist: String, title: String, album: String?, duration: Int?) async -> String? {
        // `get` needs all four fields; without an album or duration, `search` takes the best match.
        let exact = album?.isEmpty == false && duration != nil
        var components = URLComponents(string: "https://lrclib.net/api/\(exact ? "get" : "search")")!
        components.queryItems = [URLQueryItem(name: "artist_name", value: artist), URLQueryItem(name: "track_name", value: title)]
        if exact, let album, let duration {
            components.queryItems! += [URLQueryItem(name: "album_name", value: album), URLQueryItem(name: "duration", value: "\(duration)")]
        }
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("NullPlayer/\(BundleHelper.appVersion)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            NSLog("Lyrics: LRCLIB %@ answered %d", exact ? "get" : "search", status)
            if status == 404 { return "" }
            guard status == 200 else { return nil }
            if exact { return try JSONDecoder().decode(Record.self, from: data).text }
            return try JSONDecoder().decode([Record].self, from: data).lazy.map(\.text).first { !$0.isEmpty } ?? ""
        } catch {
            NSLog("Lyrics: LRCLIB request failed: %@", error.localizedDescription)
            return nil
        }
    }
}
