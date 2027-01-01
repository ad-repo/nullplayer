import Foundation

/// The playing track's timed lyrics for a skin that reads them, from NullPlayer's own sources (`skills/lyrics`), and whether the
/// listener has them up.
@MainActor
final class PlexampSkinLyrics {
    /// Whether a skin's `lyrics` key has them up (`lyricsOn`): kept for every skin.
    static let shownKey = "plexampLyricsOn"

    /// Whether the skin reads them (`PlexampSkin.readsLyrics`): for no other are they looked up.
    var isRead = false
    private var track: Track?
    private var found: Lyrics?
    private var lookup: Task<Void, Never>?
    /// `found` as a skin reads it, and the track's length it was made for.
    private var made: (lyrics: PlexampLyrics?, duration: Double)?
    private var observer: NSObjectProtocol?
    /// When the sources couldn't be asked, which is tried again `retry` seconds on.
    private var failedAt: Date?
    static let retry: TimeInterval = 60
    private let ask: @MainActor (Track) async -> LyricsLookup

    init(ask: @escaping @MainActor (Track) async -> LyricsLookup = { await LyricsProvider.answer(for: $0) }) {
        self.ask = ask
        observer = NotificationCenter.default.addObserver(forName: LyricsProvider.answersForgotten, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.forget() }
        }
    }

    isolated deinit {
        lookup?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func forget() {
        lookup?.cancel()
        (track, found, lookup, made, failedAt) = (nil, nil, nil, nil, nil)
    }

    /// Looks the track's lyrics up once, and again a while after its sources couldn't be asked; only for a skin that reads any.
    func follow(_ now: Track?, duration: Double, at date: Date = Date(), onChange: (() -> Void)?) {
        guard isRead else { return }
        if now?.id != track?.id || failedAt.map({ date.timeIntervalSince($0) >= Self.retry }) == true {
            forget()
            track = now
            if let now {
                lookup = Task { [weak self, ask] in
                    let answer = await ask(now)
                    guard !Task.isCancelled, let self else { return }
                    (self.found, self.made) = (answer.lyrics, nil)
                    if case .failed = answer { self.failedAt = Date() }
                    onChange?()
                }
            }
        }
        if made?.duration != duration { made = (found.flatMap { PlexampLyrics($0, duration: duration) }, duration) }
    }

    func show(at position: Double, _ machine: PlexampMachine, _ content: inout PlexampSkinContent) {
        Self.show(isRead ? made?.lyrics.map { PlexampLyricsMoment($0, at: position, track: track?.id) } : nil, at: position,
                  isShown: UserDefaults.standard.bool(forKey: Self.shownKey), machine, &content)
    }

    /// The inputs and the words of this moment (language.md § *Lyrics*). Without timed lyrics a text's `{line}` is the title and
    /// its `{next}` the artist, and `lineAge` the song's position (measured in Plexamp 5.1.0-beta.6).
    static func show(_ moment: PlexampLyricsMoment?, at position: Double, isShown: Bool, _ machine: PlexampMachine, _ content: inout PlexampSkinContent) {
        content.lyrics = moment
        machine.inputs["lyrics"] = .float(moment == nil ? 0 : 1)
        machine.inputs["lyricsControl"] = .int(moment == nil ? 2 : 0)
        machine.inputs["lyricsOn"] = .bool(moment != nil && isShown)
        let line = moment.flatMap { m in m.lyrics.lines.indices.contains(m.line) ? m.lyrics.lines[m.line] : nil }
        machine.inputs["line"] = .int(moment?.line ?? -1)
        machine.inputs["linep"] = .float(line.map { PlexampLyrics.progress($0.start, $0.end, at: position) } ?? 0)
        machine.inputs["lineAge"] = .float(position - (line?.start ?? 0))
        content.fields["line"] = moment.map { $0.text($0.line) } ?? content.fields["title"] ?? ""
        content.fields["next"] = moment.map { $0.text($0.line + 1) } ?? content.fields["artist"] ?? ""
        content.fields["prev"] = moment.map { $0.text($0.line - 1) } ?? ""
    }

    func toggle() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: Self.shownKey), forKey: Self.shownKey)
    }
}
