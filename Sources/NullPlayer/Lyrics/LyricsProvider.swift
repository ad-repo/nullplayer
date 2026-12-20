import Foundation

/// Finds a track's lyrics. The sources, first hit wins: the media server's own lyrics, a `.lrc`
/// beside the file, the file's lyrics tag, then LRCLIB when **Search Online** is on. Results, a
/// miss included, are kept in memory for the session.
@MainActor
enum LyricsProvider {
    private static var cache: [UUID: Lyrics?] = [:]

    /// Whether a track with no lyrics of its own is looked up on lrclib.net. Off until turned on.
    static var onlineLookup: Bool {
        get { UserDefaults.standard.bool(forKey: "lyrics.onlineLookup") }
        set {
            UserDefaults.standard.set(newValue, forKey: "lyrics.onlineLookup")
            cache.removeAll()
        }
    }

    static func lyrics(for track: Track) async -> Lyrics? {
        if let cached = cache[track.id] { return cached }
        let found = await resolve(track)
        cache[track.id] = found
        return found
    }

    private static func resolve(_ track: Track) async -> Lyrics? {
        guard track.mediaType != .video, !track.isRadioStream else { return nil }
        if let lyrics = await ServerLyrics.lyrics(for: track) { return lyrics }
        if track.url.isFileURL, let file = await Task.detached(operation: { localLyrics(for: track.url) }).value {
            // A cue track's lyrics are timed against the whole source file.
            guard let start = track.cueStartOffset else { return file }
            return file.clipped(from: start, to: track.cueEndOffset)
        }
        return onlineLookup ? await LRCLib.lyrics(for: track) : nil
    }

    /// The sidecar `.lrc`, else the file's lyrics tag. TagLib maps ID3 USLT, MP4 ©lyr and Vorbis
    /// LYRICS to `LYRICS`; a described USLT reads as `LYRICS:<description>`, and some taggers
    /// write `UNSYNCEDLYRICS` or a `LYRICS-…` text frame.
    nonisolated static func localLyrics(for file: URL) -> Lyrics? {
        let sidecar = sidecarURL(for: file)
        if let text = (try? String(contentsOf: sidecar, encoding: .utf8)) ?? (try? String(contentsOf: sidecar, encoding: .isoLatin1)),
           let lyrics = nonEmpty(Lyrics.parse(text)) {
            return lyrics
        }
        guard let tags = FileTags.read(file),
              let text = tags["LYRICS"] ?? tags["UNSYNCEDLYRICS"] ?? tags.first(where: { $0.key.hasPrefix("LYRICS") })?.value
        else { return nil }
        return nonEmpty(Lyrics.parse(text))
    }

    nonisolated static func sidecarURL(for file: URL) -> URL {
        file.deletingPathExtension().appendingPathExtension("lrc")
    }

    // MARK: - Save Lyrics to File

    /// Where **Save Lyrics to File** writes `track`'s lyrics: the `.lrc` beside a local file, in a
    /// folder NullPlayer can write to. Nil for a cue track (one file holds many), and when a `.lrc`
    /// is already there: the user's own is never replaced.
    static func saveTarget(for track: Track) -> URL? {
        guard track.url.isFileURL, !track.isCueTrack else { return nil }
        let target = sidecarURL(for: track.url)
        guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path),
              !FileManager.default.fileExists(atPath: target.path) else { return nil }
        return target
    }

    /// Writes `lyrics` as LRC to `target`; throws, writing nothing, if a file got there first.
    nonisolated static func save(_ lyrics: Lyrics, to target: URL) throws {
        try Data(lyrics.lrcText.utf8).write(to: target, options: .withoutOverwriting)
    }

    nonisolated private static func nonEmpty(_ lyrics: Lyrics) -> Lyrics? {
        lyrics.lines.contains { !$0.text.isEmpty } ? lyrics : nil
    }
}
