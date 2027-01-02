import AppKit
import ImageIO

/// `AudioEngine` to a skin's inputs and content each frame, and a skin's actions back to NullPlayer's
/// own (decision record § *No new player behaviour for a skin*). An action NullPlayer has no
/// counterpart for is hidden through its `…Control` input, as the spec lets a host do.
@MainActor
final class PlexampSkinHost {
    /// The listener's choice of the queue beside the player, read as `beside`.
    static let besideKey = "plexampQueueBeside"
    /// The light theme in place of Plexamp's default dark one (the `dark` input).
    static let lightThemeKey = "plexampLightTheme"

    /// The app's theme as the `dark` input: Plexamp's own, Dark unless the listener picks Light (its default,
    /// whatever the Mac's appearance: measured against the oracle on a Light Mac).
    nonisolated static func applyTheme(to machine: PlexampMachine) {
        machine.inputs["dark"] = .bool(!UserDefaults.standard.bool(forKey: lightThemeKey))
    }

    /// The desktop state Plexamp opens in: the queue beside the player, as its Side by Side is by default.
    nonisolated static func registerDefaults() {
        UserDefaults.standard.register(defaults: [besideKey: true, PlexampSkinSounds.key: true])
    }

    private var engine: AudioEngine { WindowManager.shared.audioEngine }
    private var covers: [String: PlexampCover] = [:]
    private var pendingCovers: Set<String> = []
    /// When each cover that didn't come was asked for, by its key: it is asked for again after `coverRetry`, not
    /// every frame (a server that is down, a track with no picture). Only the playing track's is looked up `online`: one
    /// missed without is asked for again as its track plays.
    private var failedCovers: [String: (at: Date, online: Bool)] = [:]
    /// Fetches a track's cover, looked up online too when asked to. A skin draws its cover up to the window's size, a
    /// backdrop at full screen: ask the server for enough pixels (a local file's art is as large as the file holds).
    var fetchCover: (_ track: Track, _ online: Bool) async -> CGImage? = { track, online in
        if online, track.url.isFileURL {
            return await LocalArtwork.imageOrWeb(for: track)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return await TrackArtworkLoader.loadArtwork(for: track, size: 1200)
    }
    private static let coverRetry: TimeInterval = 60, ratingRetry: TimeInterval = 60
    private var lastTrackID: UUID?
    private var trackChangedAt = Date()
    private var start = Date()
    private var lastFrame = Date()
    /// The skin last updated, so a skin going on restarts the clocks it reads.
    private weak var lastMachine: PlexampMachine?
    private var skinClock = 0.0
    /// The queue's entries and ratings as last seen, and how many times they have changed (`queueVersion`).
    private var queueSignature: Int?
    private var queueVersion = 0
    /// The cover shown, and how many times it has become another (`artId`).
    private(set) var shownCover: CGImage?
    var onCover: (() -> Void)?
    private var artID = 0
    /// The last track that played, how many times another has taken its place (`queueMoves`) and which way (`queueStep`).
    private var lastEntry: UUID?
    private var queueMoves = 0.0, queueStep = 0.0
    private var clockSpeed = 1.0
    private var frameCount = 0
    /// The newest write of each track's rating: only it may go out after a dial's pause, or take its rating back when it fails.
    private var ratingWrites: [UUID: UUID] = [:]
    /// How many times the player has come into view, and whether it is in view now (`noteVisibility`).
    private(set) var opens = 0
    private var isSeen = false
    private let audio = PlexampSkinAudio()
    private var audioObserver: NSObjectProtocol?
    private var bars = [Double](repeating: 0, count: 64)
    private var peaks = [Double](repeating: 0, count: 64)
    /// How fast each peak is falling, in heights a second.
    private var peakFalls = [Double](repeating: 0, count: 64)
    private let details = PlexampSkinTrackDetails()
    let lyrics = PlexampSkinLyrics()
    let owners = PlexampSkinOwners()
    /// Whether the skin reads how often its rows were played, and that by track.
    var readsPlays = false
    /// The playing artist's picture-track, and its picture held as the cover is (`setArtist`).
    private var artist: Track?
    private var artistCover: CGImage?
    private var shownArtist: CGImage?
    private var artistArtID = 0
    private var plays: [UUID: PlexampPlays] = [:]
    /// When a track's plays are to be read again.
    private var playsDue: [UUID: Date] = [:]
    /// The tracks whose plays are being read now, so one is not read twice over.
    private var playsReading: Set<UUID> = []
    private var playsObserver: NSObjectProtocol?
    /// How long a server has to count a play before it is asked. Not measured.
    private static let serverCounts: TimeInterval = 5
    /// The lists of the library the skin asks for.
    let library = PlexampSkinLibrary()
    /// The playing track's loudness along its length, for a shape made of it (`PlexampShapeMoment`).
    var loudness: [Double] { details.loudness }
    /// The volume `mute` put aside, given back by the next `mute`.
    private var mutedVolume: Float?
    /// Each track's rating as last read or written.
    private var ratings: [UUID: PlexampRatingState] = [:]
    private var ratingObserver: NSObjectProtocol?
    var spectrum: [Float] = []
    /// Asked to draw again when a cover arrives.
    var onContentChange: (() -> Void)?

    /// The quality light's colour (`qualityColor`, opaque ARGB): lossless as Plexamp draws it in its dark
    /// theme, measured from the oracle (Wheel's LED); 0 with no grade.
    nonisolated static func qualityColor(_ grade: Int) -> UInt32 {
        switch grade {
        case 4: return 0xFF4C_D07D
        // ponytail: lossy's colour not yet measured (no lossy track in the oracle's capture); a neutral grey.
        case 1: return 0xFF9A_9A9A
        default: return 0
        }
    }

    /// `{end}` shows the time left rather than the whole length (`endFormat`, a tap on a text showing it).
    static let endFormatKey = "plexampEndShowsRemaining"
    private var showsRemaining: Bool { UserDefaults.standard.bool(forKey: Self.endFormatKey) }

    /// How far the skip keys go, Plexamp's own defaults, which the icons they draw say (`track-skip-back-10`,
    /// `track-skip-forward-30`).
    nonisolated static let skipBackSecs: TimeInterval = 10, skipForwardSecs: TimeInterval = 30

    /// The seek bar's drag, shown in place of the player's position until it is let go.
    var scrubPosition: Double?

    private static let consumerID = "plexampSkin"

    /// The tap's full-rate stereo buffers and its 576-sample waves, taken where they are posted (the audio thread): only
    /// `PlexampSkinAudio`'s and the wave tap's locks are touched there, never the main actor.
    init() {
        WindowManager.shared.audioEngine.addFullStereoConsumer(Self.consumerID)
        audio.wave.start()
        let audio = audio
        audioObserver = NotificationCenter.default.addObserver(forName: .audioStereoPCMFullDataUpdated, object: nil,
                                                               queue: nil) { note in
            guard let left = note.userInfo?["left"] as? [Float], let right = note.userInfo?["right"] as? [Float] else { return }
            audio.process(left: left, right: right, sampleRate: note.userInfo?["sampleRate"] as? Double ?? 44_100)
        }
        playsObserver = NotificationCenter.default.addObserver(forName: MediaLibraryStore.playHistoryDidChangeNotification, object: nil,
                                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playHasEnded() }
        }
        // A local file rated in another window: its rating here is read again, the old one shown until it comes.
        ratingObserver = NotificationCenter.default.addObserver(forName: MediaLibrary.trackRatingDidChangeNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for t in self.engine.playlist where t.url.isFileURL {
                    if case .known? = self.ratings[t.id] { self.readRating(t) }
                }
            }
        }
    }

    isolated deinit {
        for observer in [audioObserver, ratingObserver, playsObserver].compactMap({ $0 }) { NotificationCenter.default.removeObserver(observer) }
        WindowManager.shared.audioEngine.removeFullStereoConsumer(Self.consumerID)
        audio.wave.stop()
    }

    /// What a frame's inputs and its content are both told of the music.
    private struct Moment {
        let track: Track?
        /// What the library or the server knows of it.
        let library: PlexampSkinTrackDetails.Details
        let duration: Double, position: Double
        let codec: String, sampleRate: Int, bitrate: Int, lossless: Bool
        /// The playlist positions the skin's queue holds.
        let loaded: Range<Int>
    }

    private func moment() -> Moment {
        let track = engine.currentTrack
        details.onChange = onContentChange
        details.follow(track)
        owners.follow(track, onChange: onContentChange)
        let library = details.current
        // The server's length where it keeps one, as Plexamp shows it, else the decoded one.
        let duration = track == nil ? 0 : library.duration > 0 ? library.duration : max(0, engine.duration.isFinite ? engine.duration : 0)
        let bitrate = library.bitrate > 0 ? library.bitrate : (track?.bitrate ?? 0)
        return Moment(track: engine.playingTrack, library: library, duration: duration,
                      position: scrubPosition.map { $0 * duration } ?? max(0, engine.currentTime.isFinite ? engine.currentTime : 0),
                      codec: library.codec.isEmpty ? (track?.url.pathExtension.uppercased() ?? "") : library.codec,
                      sampleRate: library.sampleRate > 0 ? library.sampleRate : (track?.sampleRate ?? 0), bitrate: bitrate,
                      lossless: track.map { PlexampSkinTrackDetails.isLossless(codec: library.codec, url: $0.url, bitrate: bitrate) } ?? false,
                      loaded: Self.loadedPositions(count: engine.playlist.count, current: engine.currentIndex))
    }

    /// Coming into view counts one more of the skin's `opens` (the rule: `skills/plexamp-skin-guide/reference/format.md`).
    func noteVisibility(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        if seen { opens += 1 }
    }

    /// Fills the machine's inputs and returns the content for one frame.
    func update(_ machine: PlexampMachine, window: CGSize, holds: (String) -> Bool = { _ in true }) -> PlexampSkinContent {
        let m = moment()
        lyrics.follow(engine.currentTrack, duration: m.duration, onChange: onContentChange)
        let realDt = setClocks(machine, m)
        setInputs(machine, m, window: window)
        updateBands(machine, realDt: realDt)
        var content = content(m)
        lyrics.show(at: m.position, machine, &content)
        machine.inputs["player"] = PlexampSkinInputs.player(reducedMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        library.follow(engine.currentTrack, onChange: onContentChange)
        library.followScreen(holds: holds, place: { [lists = machine.inputs["lists"]] in PlexampBuiltins.member(PlexampBuiltins.member(lists, $0), "at").whole })
        library.show(&content) { [weak self] in
            self?.loadCover($0, online: false)
            return self?.covers[Self.coverKey($0)]?.image
        }
        loadPictures(m)
        let plays = readsPlays
        machine.queueEntry = { content.record($0, plays: plays) }
        return content
    }

    /// The skin's clocks and the music's, and the seconds since the last frame.
    private func setClocks(_ machine: PlexampMachine, _ m: Moment) -> Double {
        let now = Date()
        // A skin going on starts its clocks from 0, `changed` too (skins.md § Inputs: "from 0 when the skin goes
        // on"), as a new skin's program starts; the skin clock keeps its speed (running the clock of a skin worn
        // while paused for its wind-down was tried against the oracle and came out worse in 11 skins).
        if machine !== lastMachine {
            lastMachine = machine
            start = now; trackChangedAt = now; skinClock = 0
        }
        let realDt = min(0.25, now.timeIntervalSince(lastFrame))
        lastFrame = now
        frameCount += 1
        let playing = engine.state == .playing
        // The skin's clock winds down over 0.4 s when the music pauses, and back up when it plays.
        clockSpeed = playing ? min(1, clockSpeed + realDt / 0.4) : max(0, clockSpeed - realDt / 0.4)
        skinClock += realDt * clockSpeed
        if m.track?.id != lastTrackID { lastTrackID = m.track?.id; trackChangedAt = now }
        if let id = m.track?.id, id != lastEntry {
            if let lastEntry {
                queueMoves += 1
                queueStep = step(from: lastEntry)
            }
            lastEntry = id
        }
        machine.inputs["queueMoves"] = .float(queueMoves); machine.inputs["queueStep"] = .float(queueStep)
        machine.inputs["time"] = .float(skinClock); machine.inputs["dt"] = .float(realDt * clockSpeed)
        machine.inputs["realTime"] = .float(now.timeIntervalSince(start)); machine.inputs["realDt"] = .float(realDt)
        machine.inputs["frame"] = .int(frameCount); machine.inputs["opens"] = .int(opens)
        machine.inputs["changed"] = .float(now.timeIntervalSince(trackChangedAt))
        machine.inputs["playing"] = .bool(playing)
        machine.inputs["position"] = .float(m.position); machine.inputs["duration"] = .float(m.duration)
        machine.inputs["progress"] = .float(m.duration > 0 ? min(1, m.position / m.duration) : 0)
        return realDt
    }

    /// Which way the music moved from `entry` to the playing one (`queueStep`): 1 on, -1 back, 0 when they aren't
    /// neighbours (language.md § *Inputs*: "0 when it can't tell").
    // ponytail: a jump reads 0, not measured in Plexamp; nu-metal opens its cover over the neighbour a 1 or -1 names.
    private func step(from entry: UUID) -> Double {
        func holds(_ i: Int) -> Bool { engine.playlist.indices.contains(i) && engine.playlist[i].id == entry }
        return holds(engine.currentIndex - 1) ? 1 : holds(engine.currentIndex + 1) ? -1 : 0
    }

    private func setInputs(_ machine: PlexampMachine, _ m: Moment, window: CGSize) {
        let track = m.track, library = m.library
        machine.inputs["scrubbing"] = .float(scrubPosition == nil ? 0 : 1)
        machine.inputs["skipBackSecs"] = .float(Self.skipBackSecs)
        machine.inputs["skipForwardSecs"] = .float(Self.skipForwardSecs)
        machine.inputs["volume"] = .float(Double(engine.volume))
        // A volume raised while muted ends the mute: the next `mute` puts the new one aside.
        if engine.volume > 0 { mutedVolume = nil }
        machine.inputs["muted"] = .bool(mutedVolume != nil)
        // Read each frame, so the theme's change reaches the skin live.
        Self.applyTheme(to: machine)
        machine.inputs["buffering"] = .bool(engine.isLoading)
        machine.inputs["eq"] = .bool(engine.isEQEnabled())
        machine.inputs["seekprint"] = .array(details.seekprint)
        machine.inputs["lossless"] = .bool(m.lossless)
        machine.inputs["bitDepth"] = .int(m.lossless ? library.bitDepth : 0)
        // Plexamp grades a track's signal path even on a plain player (its quality light): lossless or lossy.
        let grade = track == nil ? 0 : (m.lossless ? 4 : 1)
        machine.inputs["quality"] = .int(grade)
        machine.inputs["qualityColor"] = .color(Self.qualityColor(grade))
        machine.inputs["shuffled"] = .bool(engine.shuffleEnabled)
        machine.inputs["repeat"] = .int(engine.repeatEnabled ? 2 : 0)
        machine.inputs["queuePosition"] = .int(engine.currentIndex >= 0 ? engine.currentIndex + 1 : 0)
        machine.inputs["queueLength"] = .int(engine.playlist.count)
        // Only the tracks round the playing one are loaded, so a frame costs the same however long the playlist is.
        let loaded = m.loaded
        machine.inputs["queueLoadedAhead"] = .int(max(0, loaded.upperBound - engine.currentIndex - 1))
        machine.inputs["queueLoadedBehind"] = .int(max(0, engine.currentIndex - loaded.lowerBound))
        // `queueVersion` (language.md § Inputs): up by 1 each time the loaded entries change (added, removed,
        // moved, rated, or shifted as the music moves on), from 1 for the first queue seen, so a program that looks the queue over on a change
        // does (Cassette's album sides: never, at 0).
        var hasher = Hasher()
        for t in engine.playlist[loaded] {
            hasher.combine(t.id); hasher.combine(ratings[t.id]?.rating)
            // A local file's plays arrive after its first frame (`loadPlays`); a skin that reads them must see that change too.
            if readsPlays { hasher.combine(plays[t.id]?.count); hasher.combine(plays[t.id]?.last) }
        }
        let signature = hasher.finalize()
        if signature != queueSignature { queueSignature = signature; queueVersion += 1 }
        machine.inputs["queueVersion"] = .int(queueVersion)
        machine.inputs["seed"] = .float(track.map { PlexampBuiltins.stableHash($0.url.absoluteString) } ?? 0)
        machine.inputs["sampleRate"] = .float(Double(m.sampleRate))
        machine.inputs["bitrate"] = .float(Double(m.bitrate))
        machine.inputs["channels"] = .int(track?.channels ?? 0)
        // The last cover stays up until the playing track's own has come, or is known not to (skins.md § Inputs: `artCurrent`).
        let key = track.map(Self.coverKey), own = key.flatMap { covers[$0]?.image }
        let missing = key.map { failedCovers[$0]?.online == true } ?? true
        if own != nil || missing, own !== shownCover { shownCover = own; artID += 1; onCover?() }
        machine.inputs["artId"] = .int(artID)
        machine.inputs["artCurrent"] = .bool(own != nil)
        setArtist(machine, track, coverCurrent: own != nil)
        machine.inputs["awake"] = .float(1)
        machine.inputs["beside"] = .bool(UserDefaults.standard.bool(forKey: Self.besideKey))
        machine.inputs["hasBattery"] = .bool(false)
        machine.inputs["track"] = .record(["title": .string(track?.title ?? ""), "artist": .string(PlexampTextLink.line(track?.artist ?? "", credits: library.artists)),
                              "album": .string(track?.album ?? ""), "addedBy": .string(""), "dj": .string(""),
                              "number": .float(Double(library.trackNumber)), "disc": .float(Double(library.discNumber))])
        owners.setInputs(machine)
        machine.inputs["playingFrom"] = .record(["title": .string(playingFrom.title), "kind": .string(playingFrom.kind)])
        // What NullPlayer has no counterpart for is hidden (2), as a host may (skins.md § *Transport controls*).
        for hidden in ["roomControl", "djControl"] { machine.inputs[hidden] = .int(2) }
        // What it wouldn't take now is disabled (1): a skip with nothing queued, a seek in a stream. Next at the queue's end
        // goes round to its first track, so it stays.
        let isEmpty = engine.playlist.isEmpty
        machine.inputs["previousControl"] = .int(isEmpty ? 1 : 0)
        machine.inputs["nextControl"] = .int(isEmpty ? 1 : 0)
        machine.inputs["seekControl"] = .int(track == nil || track?.isRadioOrigin == true && m.duration <= 0 ? 1 : 0)
        // `cast` is NullPlayer's output and cast menu, always there; `speakers` its Sonos rooms, while there are some.
        let sonos = !CastManager.shared.sonosDevices.isEmpty
        machine.inputs["castControl"] = .int(0)
        machine.inputs["speakersControl"] = .int(sonos ? 0 : 2)
        machine.inputs["mesh"] = .bool(sonos)
        machine.inputs["casting"] = .bool(engine.isAnyCastingActive)
        // Stars, as NullPlayer rates (`TrackRatingService`).
        machine.inputs["ratingStyle"] = .int(1)
        machine.inputs["stars"] = .bool(true)
        if let track { loadRating(track) }
        machine.inputs["rating"] = .int(PlexampSkinRating.input(track.flatMap { ratings[$0.id]?.rating }))
    }

    /// What the queue plays from, where NullPlayer knows: a radio station or a playlist. Plexamp 5.1.0-beta.6 has no name for an album either.
    private var playingFrom: (title: String, kind: String) {
        if let playlist = playingFromPlaylist { return (playlist.name, "playlist") }
        if engine.currentTrack?.isRadioOrigin == true { return (RadioManager.shared.currentStation?.name ?? "", "radio") }
        return ("", "")
    }

    /// The playlist the queue was loaded from, where it has a page: not while a station plays.
    private var playingFromPlaylist: QueuePlaylist? { engine.currentTrack?.isRadioOrigin == true ? nil : engine.queuePlaylist }

    /// The words, the pictures and the queue a frame draws.
    private func content(_ m: Moment) -> PlexampSkinContent {
        let track = m.track, library = m.library
        var content = PlexampSkinContent()
        content.queueStart = m.loaded.lowerBound
        content.queue = engine.playlist[m.loaded].map { t in
            // Whole seconds, nearest: a row reads its length as Plexamp's queue does.
            .init(title: t.title, artist: t.artist ?? "", album: t.album ?? "",
                  duration: (t.id == track?.id ? m.duration : (t.duration ?? 0)).rounded(),
                  rating: PlexampSkinRating.input(ratings[t.id]?.rating),
                  albumID: PlexampBuiltins.stableHash(t.album ?? ""), artistID: PlexampBuiltins.stableHash(t.artist ?? ""),
                  cover: covers[Self.coverKey(t)]?.image, plays: plays[t.id] ?? .init())
        }
        content.current = engine.currentIndex >= 0 ? engine.currentIndex : nil
        content.cover = shownCover
        content.artistCover = artistCover
        content.credits = library.artists
        content.playingFromOpens = playingFromPlaylist != nil
        let remaining = max(0, m.duration - m.position), from = playingFrom
        let rate = PlexampSkinTrackDetails.bitrate(m.bitrate), hz = PlexampSkinTrackDetails.sampleRate(m.sampleRate)
        content.fields = [
            "title": track?.title ?? "", "artist": PlexampTextLink.line(track?.artist ?? "", credits: library.artists), "album": track?.album ?? "",
            "albumYear": PlexampSkinTrackDetails.albumYear(album: track?.album ?? "", year: library.year),
            "year": library.year > 0 ? String(library.year) : "",
            "trackNumber": library.trackNumber > 0 ? String(library.trackNumber) : "",
            "discNumber": library.discNumber > 0 ? String(library.discNumber) : "",
            "label": library.label, "guestDjName": "", "playingFrom.title": from.title,
            // No other server to name: empty, as the spec has it.
            "quality": m.lossless ? "Lossless" : (track == nil ? "" : "Lossy"), "source": "",
            "time": PlexampTemplate.format(.float(m.position), "time"),
            // The end of the bar as the listener chose it; Plexamp shows the whole length until a tap on it
            // (`endFormat`) switches to the time left (skins.md § `text`, measured against the oracle).
            "end": showsRemaining ? "-" + PlexampTemplate.format(.float(remaining), "time") : PlexampTemplate.format(.float(m.duration.rounded()), "time"),
            "duration": PlexampTemplate.format(.float(m.duration.rounded()), "time"),
            "remaining": "-" + PlexampTemplate.format(.float(remaining), "time"),
            "codec": m.codec,
            "format": PlexampSkinTrackDetails.format(codec: m.codec, lossless: m.lossless, sampleRate: m.sampleRate,
                                                     bitDepth: library.bitDepth, bitrate: m.bitrate),
            "bitrate": rate.value.isEmpty ? "" : "\(rate.value) \(rate.unit)", "bitrateValue": rate.value, "bitrateUnit": rate.unit,
            "sampleRate": hz.value.isEmpty ? "" : "\(hz.value) \(hz.unit)", "sampleRateValue": hz.value, "sampleRateUnit": hz.unit,
            "bitDepth": m.lossless && library.bitDepth > 0 ? "\(library.bitDepth)-bit" : "",
            "bitDepthValue": m.lossless && library.bitDepth > 0 ? String(library.bitDepth) : "",
            "channels": track?.channels.map { $0 == 1 ? "Mono" : $0 == 2 ? "Stereo" : "\($0) ch" } ?? "",
            "queuePosition": engine.currentIndex >= 0 ? "\(engine.currentIndex + 1)" : "",
            "queueLength": engine.playlist.isEmpty ? "" : "\(engine.playlist.count)",
            "app": "NullPlayer", "player": "This Mac",
        ]
        return content
    }

    /// Fetches the playing track's cover, then each entry's a repeat draws and its rating (a queue row's stars,
    /// `item.rating`), nearest the playing one first.
    // ponytail: a server's ratings are fetched one track at a time; `fetchTrackDetails(trackIDs:)` batches Plex's.
    private func loadPictures(_ m: Moment) {
        guard let track = m.track else { return }
        loadCover(track, online: true)
        let playing = engine.currentIndex
        let near = m.loaded.sorted(by: { abs($0 - playing) < abs($1 - playing) }).map { engine.playlist[$0] }
        for t in near {
            loadCover(t, online: false)
            loadRating(t)
        }
        if readsPlays { loadPlays(near) }
    }

    /// The tracks' plays, each read while it is in the queue, one after another: 0 and never until then, and read again once
    /// it has been played (`playHasEnded`) or a while after a read that couldn't be made (`ratingRetry`).
    private func loadPlays(_ tracks: [Track]) {
        let due = tracks.filter { !playsReading.contains($0.id) && (playsDue[$0.id].map { $0 <= Date() } ?? (plays[$0.id] == nil)) }
        guard !due.isEmpty else { return }
        for t in due { plays[t.id] = plays[t.id] ?? PlexampPlays(); playsDue[t.id] = nil; playsReading.insert(t.id) }
        // The library's reads don't wait behind a server that stalls; the servers' go one after another.
        for batch in [due.filter { $0.url.isFileURL }, due.filter { !$0.url.isFileURL }] where !batch.isEmpty {
            Task { [weak self] in
                for track in batch {
                    let held: PlexampPlays?
                    do { held = try await PlexampPlays.read(track) ?? PlexampPlays() } catch { held = nil }
                    guard let self else { return }
                    self.playsReading.remove(track.id)
                    if let held { self.plays[track.id] = held } else { self.playsDue[track.id] = Date() + Self.ratingRetry }
                    self.onContentChange?()
                }
            }
        }
    }

    /// A track's plays as last read.
    func plays(of track: Track) -> PlexampPlays? { plays[track.id] }

    /// The player has just recorded that the playing track ended, and is still on it, as a notification from the main thread reaches
    /// this before its `post` returns: its plays are read again, in every row it has. A server is
    /// given a moment, as it is told of the play at the same time.
    private func playHasEnded() {
        guard let ended = engine.currentTrack else { return }
        for t in engine.playlist where t.url == ended.url && plays[t.id] != nil {
            playsDue[t.id] = Date() + (t.url.isFileURL ? 0 : Self.serverCounts)
        }
        onContentChange?()
    }

    /// The playlist positions a skin's queue holds: the playing one and 30 either side, as Plexamp loads them
    /// (language.md § *The queue's entries*). NullPlayer's playlist window still shows them all.
    nonisolated static func loadedPositions(count: Int, current: Int, reach: Int = 30) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let i = min(max(current, 0), count - 1)
        return max(0, i - reach)..<min(count, i + reach + 1)
    }

    /// The playing artist's picture, held as the cover is: the last one until theirs has come, or is known not to.
    /// `coverCurrent`: whether the cover is the playing track's own, which an artist without a picture shows instead.
    private func setArtist(_ machine: PlexampMachine, _ track: Track?, coverCurrent: Bool) {
        let thumb = library.readsArtistPicture ? details.current.artistThumb : nil, server = track?.plexServerId
        // Rebuilt only when the thumb or the server changes: this runs every frame.
        if artist?.artworkThumb != thumb || artist?.plexServerId != server {
            artist = PlexampSkinLibrary.Item.artist(track?.artist, thumb: thumb, server: server)
        }
        let own = artist.flatMap { covers[Self.coverKey($0)]?.image }
        // Only Plex names an artist's picture, so for any other source's track there is none to wait for.
        let missing = artist.map { failedCovers[Self.coverKey($0)] != nil }
            ?? (!library.readsArtistPicture || track?.plexRatingKey == nil || details.isRead)
        if own != nil || missing { artistCover = own }
        let shown = artistCover ?? shownCover
        if shown !== shownArtist { shownArtist = shown; artistArtID += 1 }
        machine.inputs["artistArtId"] = .int(artistArtID)
        machine.inputs["artistArtCurrent"] = .bool(own != nil || missing && coverCurrent)
        if let artist { loadCover(artist, online: false) }
    }

    /// One picture per cover, not per track: an album's tracks share their server's thumb.
    private static func coverKey(_ track: Track) -> String {
        if let thumb = track.artworkThumb { return "\(track.plexServerId ?? track.subsonicServerId ?? track.jellyfinServerId ?? track.embyServerId ?? "")|\(thumb)" }
        return track.url.absoluteString
    }

    /// The track's rating read the first time it is asked for, and again a while after its source couldn't be reached.
    private func loadRating(_ track: Track) {
        switch ratings[track.id] {
        case .reading?, .known?: return
        case .unread(let at)? where Date().timeIntervalSince(at) < Self.ratingRetry: return
        case .unread?, nil: break
        }
        ratings[track.id] = .reading
        readRating(track)
    }

    /// Off the main thread: a local file's from the library, a server's over the network.
    private func readRating(_ track: Track) {
        Task { [weak self] in
            let state: PlexampRatingState
            do { state = .known(try await TrackRatingService.shared.readRating(for: track)) } catch { state = .unread(Date()) }
            guard let self else { return }
            self.ratings[track.id] = state
            self.onContentChange?()
        }
    }

    /// The playing track's rating, 0–10; nil when unrated or not known.
    var rating: Int? { engine.currentTrack.flatMap { ratings[$0.id]?.rating } }

    /// A rating key: the playing track's rating made another, shown at once and written to its source. Only from a
    /// rating that is known: a step from one still being read, or that couldn't be, would write over the real one.
    /// `settle`: a dial's step, written once the dial has stood still (`stepRating`).
    private func rate(settle: Bool = false, _ change: (Int?) -> Int?) -> Bool {
        guard let track = engine.currentTrack, TrackRatingService.isRateable(track),
              case .known(let current)? = ratings[track.id] else { return false }
        let rating = change(current)
        guard rating != current else { return true }
        ratings[track.id] = .known(rating)
        // A newer write replaces a dial's step still waiting on this track, so the step can't land after it.
        let write = UUID()
        ratingWrites[track.id] = write
        Task { [weak self] in
            if settle {
                guard (try? await Task.sleep(for: Self.ratingSettle)) != nil, self?.ratingWrites[track.id] == write else { return }
            }
            do { try await TrackRatingService.shared.setRating(rating, for: track) } catch {
                // Not written: what the source holds is read again, unless a newer write has been asked for since.
                if self?.ratingWrites[track.id] == write { self?.ratings[track.id] = nil }
            }
        }
        return true
    }

    private func rate(_ rated: PlexampRated, _ change: (Int?) -> Int?) -> Bool {
        rated == .track ? rate(change) : owners.rate(rated, change)
    }

    /// How long a dial's step of the rating waits for the dial to stop: longer than the pause between two of its steps.
    private static let ratingSettle = Duration.seconds(0.6)

    /// A dial's steps of the rating, a star each, from unrated to five, as `rate` makes them. Shown at once, and written
    /// once the dial has stood still: a write for each star passed could reach the source out of order.
    func stepRating(by stars: Int) {
        _ = rate(settle: true) { current in
            let now = min(5, max(0, TrackRatingService.stars(fromRating: current ?? 0) + stars))
            return now == 0 ? nil : TrackRatingService.rating(fromStars: now)
        }
    }

    /// Whole steps of a dial, for its target: the volume a 32nd each, the position 2 s, the rating a star, a variable one.
    /// `previews`: a drag, which moves `dialTurn` itself, and whose position only shows until the dial is let go
    /// (`PlexampSkinMainView`). Returns whether the steps came to an end of what it turns, or were already there.
    @discardableResult
    func turnDial(_ dial: PlexampDial, by steps: Double, _ machine: PlexampMachine, previews: Bool) -> Bool {
        if !previews { machine.inputs["dialTurn"] = .float(machine.inputs["dialTurn"].number + steps) }
        machine.inputs["dialTick"] = .float(1)
        machine.inputs["dialDir"] = .float(steps > 0 ? 1 : -1)
        let target = dial.target(machine)
        switch target {
        case "volume":
            setVolume(volume + steps / 32)
            return steps > 0 ? volume >= 1 : volume <= 0
        case "rate":
            stepRating(by: Int(steps))
            let stars = TrackRatingService.stars(fromRating: engine.currentTrack.flatMap { ratings[$0.id]?.rating } ?? 0)
            return steps > 0 ? stars >= 5 : stars <= 0
        case "seek":
            let duration = machine.inputs["duration"].number
            guard duration > 0 else { return false }
            let share = min(1, max(0, (scrubPosition ?? machine.inputs["position"].number / duration) + steps * 2 / duration))
            if previews { scrubPosition = share } else { seek(toShare: share) }
            return steps > 0 ? share >= 1 : share <= 0
        default:
            guard target.hasPrefix("var:") else { return false }
            let name = String(target.dropFirst(4)), low = dial.node.number("min", machine: machine), high = dial.node.number("max", machine: machine)
            machine[name] = .float(min(high ?? .infinity, max(low ?? -.infinity, machine[name].number + steps)))
            return machine[name].number == (steps > 0 ? high : low)
        }
    }

    /// `online`: look one up on the iTunes Store when a local file has none, as the library's background and Now Playing do.
    private func loadCover(_ track: Track, online: Bool) {
        let key = Self.coverKey(track)
        guard covers[key] == nil, !pendingCovers.contains(key) else { return }
        if let failed = failedCovers[key], failed.online || !online, Date().timeIntervalSince(failed.at) < Self.coverRetry { return }
        pendingCovers.insert(key)
        Task { [weak self] in
            guard let fetch = self?.fetchCover else { return }
            let image = await fetch(track, online)
            let cover: PlexampCover?
            if let image { cover = await PlexampCover.decode(image) } else { cover = nil }
            guard let self else { return }
            self.pendingCovers.remove(key)
            self.failedCovers[key] = cover == nil ? (Date(), online) : nil
            if let cover {
                #if DEBUG
                // The oracle comparison's fixture takes the very cover the window shows (harness.md § The oracle).
                if let path = ProcessInfo.processInfo.environment["PLEXAMP_DUMP_COVER"], track.id == WindowManager.shared.audioEngine.currentTrack?.id,
                   let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, cover.image, nil)
                    CGImageDestinationFinalize(dest)
                }
                #endif
                // Past 96 pictures, those the queue no longer loads go; never the one shown.
                if self.covers.count > 96 {
                    let loaded = Self.loadedPositions(count: self.engine.playlist.count, current: self.engine.currentIndex)
                    let keep = Set((self.engine.playlist[loaded] + [self.engine.currentTrack, self.artist].compactMap { $0 } + self.library.inView).map(Self.coverKey))
                    self.covers = self.covers.filter { keep.contains($0.key) }
                }
                // An album's files each hold a copy of its cover: a copy is the same picture, not another (`artId`).
                self.covers[key] = self.covers.values.first { $0.isCopy(of: cover) } ?? cover
            }
            // A failed online lookup clears the cover shown (`setInputs`), so a frame is due either way.
            self.onContentChange?()
        }
    }

    /// What the music sounds like this frame (language.md § *Inputs*): the display spectrum (the app's
    /// own bars) with peak caps, and everything `PlexampSkinAudio` takes from the tap.
    private func updateBands(_ machine: PlexampMachine, realDt: Double) {
        let levels = spectrum.map(Double.init)
        if !levels.isEmpty {
            // The levels come with the audio's buffers, fewer than the frames: each bar glides to its new one, or it steps.
            let glide = 1 - exp(-realDt / 0.035)
            // Dropped from where the bar last lifted them, slow at first: the bars ease down at up to about a height a
            // second, and caps that eased or fell at a steady rate hardly left them.
            // ponytail: the fall is by eye, not measured in Plexamp.
            for i in 0..<64 {
                bars[i] += (levels[min(levels.count - 1, i * levels.count / 64)] - bars[i]) * glide
                peakFalls[i] += realDt
                peaks[i] -= peakFalls[i] * realDt
                if bars[i] >= peaks[i] { (peaks[i], peakFalls[i]) = (bars[i], 0) }
            }
            machine.inputs["spectrum"] = .array(bars)
            machine.inputs["peaks"] = .array(peaks)
            machine.inputs["peakmax"] = .float(peaks.max() ?? 0)
        }
        let now = ProcessInfo.processInfo.systemUptime
        let f = audio.take(now: now), wave = audio.waves(at: now)
        machine.inputs["levelL"] = .float(f.levelL)
        machine.inputs["levelR"] = .float(f.levelR)
        machine.inputs["waveL"] = .array(wave.left)
        machine.inputs["waveR"] = .array(wave.right)
        machine.inputs["fft"] = .array(f.fft)
        for (i, name) in ["bass", "mid", "treb"].enumerated() {
            machine.inputs[name] = .float(f.bands[i])
            machine.inputs[name + "_att"] = .float(f.attack[i])
            machine.inputs[name + "_beat"] = .bool(f.bandBeats[i])
        }
        machine.inputs["vol"] = .float((f.bands.x + f.bands.y + f.bands.z) / 3)
        machine.inputs["vol_att"] = .float((f.attack.x + f.attack.y + f.attack.z) / 3)
        machine.inputs["beat"] = .bool(f.beat)
        // After the listener's volume, as the output would clip (the tap is before it).
        machine.inputs["overload"] = .bool(f.peak * Double(engine.volume) >= 0.999)
    }

    // MARK: - Actions

    /// A skin's action, a key's or its program's, as NullPlayer's own; false for one it can't do now. `menuAt` opens a
    /// menu over the key: the player's (nil) or the one given.
    @discardableResult
    func perform(_ action: PlexampAction, menuAt: (NSMenu?) -> Void, queue: () -> Void) -> Bool {
        switch action {
        case .play: engine.play()
        case .pause: engine.pause()
        case .toggle: engine.state == .playing ? engine.pause() : engine.play()
        case .next: engine.next()
        case .nextAlbum: engine.nextAlbum()
        case .previous: engine.previous()
        case .shuffle: engine.shuffleEnabled.toggle()
        case .repeatMode: engine.repeatEnabled.toggle()
        case .skipBack: engine.seekBy(seconds: -Self.skipBackSecs)
        case .skipForward: engine.seekBy(seconds: Self.skipForwardSecs)
        case .seek(let seconds): engine.seek(to: max(0, seconds))
        case .setVolume(let level): setVolume(level)
        case .mute:
            if let kept = mutedVolume {
                engine.volume = kept
                mutedVolume = nil
            } else {
                mutedVolume = engine.volume
                engine.volume = 0
            }
        case .equalizer: WindowManager.shared.toggleEqualizer()
        case .lyrics: lyrics.toggle()
        case .show(let name): library.showScreen(name)
        // Past the last step back is the way out of the player.
        case .back: if !library.back() { WindowManager.shared.toggleMediaLibrary() }
        case .unpick: library.unpick()
        case .picked(let key):
            guard let pick = library.picks.last else { return false }
            return library.perform(key, on: pick.item, in: nil)
        case .playEntry(let index):
            guard engine.playlist.indices.contains(index) else { return false }
            engine.playTrack(at: index)
        case .stepRating(let rated): return rate(rated, PlexampSkinRating.stepped)
        case .setRating(let n, let rated): return rate(rated) { PlexampSkinRating.set(n, current: $0) }
        case .endFormat: UserDefaults.standard.set(!showsRemaining, forKey: Self.endFormatKey)
        case .menu: menuAt(nil)
        case .outputs: menuAt(ContextMenuBuilder.buildOutputDevicesMenu())
        case .queue: queue()
        // The signal path's nearest NullPlayer counterpart: the audio analysis of what plays.
        case .signalPath: WindowManager.shared.toggleAudioAnalysis()
        // Plexamp's own leaves the player for its main view, the library; NullPlayer's is a window beside the player.
        case .close: WindowManager.shared.toggleMediaLibrary()
        case .showPlayingFrom:
            guard let playlist = playingFromPlaylist else { return false }
            WindowManager.shared.showInMediaLibrary(playlist)
        case .showCredit(let name):
            guard let track = engine.currentTrack else { return false }
            WindowManager.shared.showInMediaLibrary(artist: name, of: track)
        case .showAlbum, .showArtist:
            guard let track = engine.currentTrack else { return false }
            WindowManager.shared.showInMediaLibrary(track, album: action == .showAlbum)
        // No haptics on a Mac; the variables' are the machine's (`PlexampMachine.change`).
        case .haptic, .flip, .set, .cycle: return false
        }
        return true
    }

    /// Whether the playing track has a length to seek along: a stream has none.
    var canSeek: Bool { engine.currentTrack != nil && engine.duration.isFinite && engine.duration > 0 }
    var currentTrackID: UUID? { engine.currentTrack?.id }

    func seek(toShare share: Double) {
        guard canSeek else { return }
        engine.seek(to: share * engine.duration)
    }

    func seek(toSeconds seconds: Double) {
        guard canSeek else { return }
        engine.seek(to: seconds)
    }

    func setVolume(_ share: Double) { engine.volume = Float(min(1, max(0, share))) }
    var volume: Double { Double(engine.volume) }
}
