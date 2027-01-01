import Foundation

/// Finds a track's lyrics. The sources, first hit wins: the media server's own lyrics, a `.lrc`
/// beside the file, the file's lyrics tag, then LRCLIB when **Search Online** is on. Found and absent
/// answers are kept in memory for the session; a failed request is not, so the next play asks again.
@MainActor
enum LyricsProvider {
    private static var cache: [UUID: LyricsLookup] = [:]
    /// Bumped by `forgetAnswers()`, so a lookup that was already in flight does not cache its answer.
    private static var cacheGeneration = 0
    /// The lookups under way, by track: a second request for a track (the Lyrics window and a skin both
    /// ask as it plays) waits for the first rather than sending its own.
    private static var pending: [UUID: Task<LyricsLookup, Never>] = [:]

    /// Posted by `forgetAnswers()`, so whoever shows lyrics asks again.
    static let answersForgotten = Notification.Name("LyricsProvider.answersForgotten")

    /// Whether a track with no lyrics of its own is looked up on lrclib.net. Off until turned on.
    static var onlineLookup: Bool {
        get { UserDefaults.standard.bool(forKey: "lyrics.onlineLookup") }
        set { UserDefaults.standard.set(newValue, forKey: "lyrics.onlineLookup") }
    }

    /// Forgets the answers kept for this session, so the next play asks the sources again.
    static func forgetAnswers() {
        cacheGeneration += 1
        cache.removeAll()
        pending.removeAll()
        NotificationCenter.default.post(name: answersForgotten, object: nil)
    }

    static func lyrics(for track: Track) async -> Lyrics? { await answer(for: track).lyrics }

    /// The same, telling a track with none from one whose sources couldn't be asked.
    static func answer(for track: Track) async -> LyricsLookup {
        if let cached = cache[track.id] { return cached }
        if let lookup = pending[track.id] { return await lookup.value }
        let generation = cacheGeneration
        let lookup = Task { await resolve(track) }
        pending[track.id] = lookup
        let answer = await lookup.value
        if pending[track.id] == lookup { pending[track.id] = nil }
        if case .failed = answer { return answer }
        guard generation == cacheGeneration else { return answer }
        cache[track.id] = answer
        return answer
    }

    private static func resolve(_ track: Track) async -> LyricsLookup {
        guard track.mediaType != .video, !track.isRadioStream else { return .absent }
        let server = await ServerLyrics.lyrics(for: track)
        if case .found = server { return server }
        if track.url.isFileURL, let file = await Task.detached(operation: {
            localLyrics(for: track.url, cue: track.cueStartOffset.map { ($0, track.cueEndOffset) })
        }).value {
            return .found(file)
        }
        guard onlineLookup else { return server }
        let online = await LRCLib.lyrics(for: track)
        // Nothing answered anywhere, and the server's request failed: that is not a settled miss.
        if case .absent = online, case .failed = server { return .failed }
        return online
    }

    /// The sidecar `.lrc`, else the file's lyrics tag. TagLib maps ID3 USLT, MP4 ©lyr and Vorbis
    /// LYRICS to `LYRICS`; a described USLT reads as `LYRICS:<description>`, and some taggers
    /// write `UNSYNCEDLYRICS` or a `LYRICS-…` text frame. For a cue track (`cue` = its start and
    /// end), each candidate is clipped to its span, and one with no lines left is skipped.
    nonisolated static func localLyrics(for file: URL, cue: (start: TimeInterval, end: TimeInterval?)? = nil) -> Lyrics? {
        func fit(_ lyrics: Lyrics) -> Lyrics? {
            guard let cue else { return nonEmpty(lyrics) }
            return nonEmpty(lyrics.clipped(from: cue.start, to: cue.end))
        }
        let sidecar = sidecarURL(for: file)
        if let text = (try? String(contentsOf: sidecar, encoding: .utf8)) ?? (try? String(contentsOf: sidecar, encoding: .isoLatin1)),
           let lyrics = fit(Lyrics.parse(text)) {
            return lyrics
        }
        guard let tags = FileTags.read(file),
              let text = tags["LYRICS"] ?? tags["UNSYNCEDLYRICS"] ?? tags.first(where: { $0.key.hasPrefix("LYRICS") })?.value
        else { return nil }
        return fit(Lyrics.parse(text))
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
        lyrics.texts.contains { !$0.isEmpty } ? lyrics : nil
    }
}
