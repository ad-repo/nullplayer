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
    private(set) var lookup: Task<Void, Never>?
    /// The answer once the lookup settles (nil while it runs), and when it did. A failed one is asked again `retry` seconds on.
    private var settled: (answer: LyricsLookup, at: Date)?
    /// `found` as a skin reads it, and the track's length it was made for.
    private var made: (lyrics: PlexampLyrics?, duration: Double)?
    private var observer: NSObjectProtocol?
    static let retry: TimeInterval = 60
    private let ask: @MainActor (Track) async -> LyricsLookup
    private let clock: () -> Date

    init(ask: @escaping @MainActor (Track) async -> LyricsLookup = { await LyricsProvider.answer(for: $0) },
         clock: @escaping () -> Date = { Date() }) {
        self.ask = ask
        self.clock = clock
        observer = NotificationCenter.default.addObserver(forName: LyricsProvider.answersForgotten, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.forget() }
        }
    }

    isolated deinit {
        lookup?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private var found: Lyrics? { settled?.answer.lyrics }

    private func forget() {
        lookup?.cancel()
        (track, lookup, settled, made) = (nil, nil, nil, nil)
    }

    /// A new track, or a failed answer that is `retry` seconds old.
    private func isDue(for now: Track?) -> Bool {
        if now?.id != track?.id { return true }
        guard let settled, case .failed = settled.answer else { return false }
        return clock().timeIntervalSince(settled.at) >= Self.retry
    }

    /// Looks the track's lyrics up once, and again a while after its sources couldn't be asked; only for a skin that reads any.
    func follow(_ now: Track?, duration: Double, onChange: (() -> Void)?) {
        guard isRead else { return }
        if isDue(for: now) {
            forget()
            track = now
            if let now {
                lookup = Task { [weak self, ask] in
                    let answer = await ask(now)
                    guard !Task.isCancelled, let self else { return }
                    self.settled = (answer, self.clock())
                    self.made = nil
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
