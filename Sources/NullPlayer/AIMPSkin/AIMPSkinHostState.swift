import CoreGraphics
import CoreText
import Foundation

/// What a frame and the skin's scripts read beyond the skin's own state, in four parts by owner:
/// the player (`player`, the engine's snapshot), what the window drawing the frame adds of its own
/// (`feedback`: its clock, meters and pointer, and what its last frame measured), the quick
/// search's matches (`playlistMatches`, the runtime's cache), and where the skin's form windows are
/// (`places`, the runtime's views).
struct AIMPSkinHostState: Sendable {
    var player = AIMPSkinPlayerSnapshot()
    var feedback = AIMPSkinFrameFeedback()
    /// The quick search's matches, worked out once by the runtime when the playlist or the search
    /// changes: the window asks every frame.
    var playlistMatches: PlaylistMatches?
    /// Each form window's place, by form name (the main form's `AIMPMainForm`), as a script reads it
    /// with `Get('Left')`…: its top-left corner on its screen's visible area and its size, in skin
    /// pixels. A form with no window on a screen (the probe's) is not here.
    var places: [String: CGRect] = [:]
    /// The forms of `places` whose window is maximized: `Get('WindowState')` reads `wsMaximized`.
    var maximized: Set<String> = []
    /// The form whose window is the key one, by form name, which its `Active` reads 1
    /// (`AIMPSkinSource.formActive`); nil while none is (NullPlayer behind another app). With no
    /// window to go by (the probe, a measure), the main form's, as AIMP opens.
    var keyForm: String? = AIMPFormRole.mainForm
    /// The size of each form window's screen, in skin pixels, by form name, as a script reads it with
    /// `Get('Monitor.Width')` and `Get('Monitor.Height')`: Soot turns on its small-screen layout below
    /// 750 px; read as 0, it always did.
    var monitors: [String: CGSize] = [:]

    /// The rows `search` leaves of the playlist build `generation` (`Playlist.generation`).
    struct PlaylistMatches: Equatable, Sendable {
        let search: String
        let generation: Int
        let indices: [Int]
    }

    /// The rows a quick search leaves, as indices into the playlist: those holding every word of
    /// it, any case; all of them with no search.
    func playlistIndices(matching search: String) -> [Int] {
        let rows = player.playlist.rows
        let words = search.lowercased().split(separator: " ")
        // The empty search is not cached: its indices are every row, and a cache keyed on the generation
        // would trust it across a row removal that does not bump the generation (AIMPSkinPlaylistFocusTests).
        guard !words.isEmpty else { return Array(rows.indices) }
        if let playlistMatches, playlistMatches.search == search, playlistMatches.generation == player.playlist.generation {
            return playlistMatches.indices
        }
        return rows.indices.filter { index in
            let title = rows[index].title.lowercased()
            return words.allSatisfy { title.contains($0) }
        }
    }

    /// A player provider's pin (`AIMPSkinSource.PlayerPin`), nil for anything else (the skin's own
    /// providers are `AIMPSkinDataflow`'s).
    func pin(_ source: String, _ pin: String) -> Double? {
        AIMPSkinSource.PlayerPin(source, pin).map(value)
    }

    /// A player pin's value: 0–100 for the volume, balance and progress as bindings read them,
    /// seconds for times, 1 or 0 for switches.
    func value(_ pin: AIMPSkinSource.PlayerPin) -> Double {
        let player = self.player
        switch pin {
        case .volumeFraction: return player.volume
        // A whole number, as AIMP gives it: Soot's volume wheel shows it as text ("53", not
        // "53.1072…") and its script steps it by integers.
        case .volume: return (player.volume * 100).rounded()
        case .balance: return player.balance * 100
        case .playState: return Double(player.playState.rawValue)
        case .playing: return player.playState == .playing ? 1 : 0
        case .trackLoaded: return player.playState == .stopped ? 0 : 1
        case .recording: return player.recording ? 1 : 0
        case .waveformEnabled: return player.waveform.isEmpty ? 0 : 1
        case .timeOfDay: return Double(player.timeOfDay)
        case .duration: return Double(player.durationSeconds)
        case .elapsed: return Double(player.elapsedSeconds)
        case .progress: return player.position * 100
        case .hasCoverArt: return player.coverArt == nil ? 0 : 1
        case .playlistCount: return Double(player.playlist.rows.count)
        case .playlistDuration: return Double(player.playlist.rows.reduce(0) { $0 + $1.seconds })
        case .playlistSize: return Double(player.playlist.rows.reduce(Int64(0)) { $0 + $1.bytes })
        case .bitrate: return Double(player.bitrate)
        // In kHz: Sony Media Tower labels it so.
        case .sampleRate: return Double(player.sampleRate / 1_000)
        case .channels: return Double(player.channels)
        case .rating: if case .stars(let stars) = player.mark { return Double(stars) } else { return 0 }
        case .ratingAvailable: return player.mark == .unavailable ? 0 : 1
        // ponytail: the frame's free-running clock, so the blink's rate is AIMP's but not its
        // alignment to the second; a sub-second time of day in the snapshot would align it.
        case .clockFlash: return Double(Int(feedback.clock * 2) % 2)
        case .tracksStarted: return Double(player.tracksStarted)
        case .tracksFinished: return Double(player.tracksFinished)
        // Negative, as AIMP counts it down: 5.40 writes it `-00:50` in a clock and through `%time` alike, and skins
        // tell it from the elapsed time by its sign (`max(value1,value2)`, Romantik-201 and a dozen decks).
        case .remaining: return Double(min(0, player.elapsedSeconds - player.durationSeconds))
        case .sleepTimer: return Double(player.sleepTimerSeconds)
        case .sleepTimerOn: return player.sleepTimerOn ? 1 : 0
        // A timed timer's only: one set to the end of the track or queue has no seconds to blink by.
        case .sleepTimerFlash: return player.sleepTimerSeconds > 0 && player.sleepTimerSeconds % 2 == 0 ? 1 : 0
        case .stream: return player.isStream ? 1 : 0
        case .equalizerPreset: return 0
        // AIMP's level runs to about 145 (Cassette-3D scales it by 0.69 to its 0–100 gauge).
        case .levelL: return feedback.levelL * AIMPSkinFrameFeedback.levelFullScale
        case .levelR: return feedback.levelR * AIMPSkinFrameFeedback.levelFullScale
        case .nightMode: return player.nightMode ? 1 : 0
        case .shuffle: return player.shuffle ? 1 : 0
        case .repeatAll: return player.repeatAll ? 1 : 0
        case .stayOnTop: return player.stayOnTop ? 1 : 0
        case .miniPlayerPinned: return player.miniPlayerPinsChildren ? 1 : 0
        case .muted: return player.muted ? 1 : 0
        case .equalizerOn: return player.eqEnabled ? 1 : 0
        case .equalizerAuto: return player.eqProfiles ? 1 : 0
        // AIMP's providers count 0–100 as bindings read them.
        case .level(let provider): return player.value(for: provider) * 100
        case .levelPosition(let provider): return provider.script(value: player.value(for: provider))
        case .window(let stand): return stand.flag.isOpen(in: player) ? 1 : 0
        }
    }
}

/// The player, as the window fills it from `AudioEngine` (`AIMPSkinAudioEngineHost.snapshot`): an
/// idle one by default, nothing loaded and every control at rest. The probe fills its own.
struct AIMPSkinPlayerSnapshot: Equatable, Sendable {
    /// AIMP's first playlist's name: what a skin's tabs and labels show for a queue with no name.
    static let defaultPlaylistName = "Default"

    /// The playing playlist entry: one per entry, entries that share a file (a cue sheet's tracks,
    /// a file queued twice) each their own, and the same for an entry replaced where it stands (its
    /// tags read again, its address refreshed). Nil with nothing loaded.
    var playingEntry: UUID?

    enum PlayState: Int, Sendable {
        case stopped = 0, playing = 1, paused = 2
    }

    var title = ""
    var artist = ""
    var album = ""
    /// The playing file's details, for info pages (`%Y`, `%B`, `%H`, `%C`, `%S`, `%G`), and its mark.
    var year = 0
    var bitrate = 0
    var sampleRate = 0
    var channels = 0
    var fileSize: Int64 = 0
    var genre = ""
    var mark = Mark.unavailable
    /// The file's type, as AIMP's `%E` gives it (`MP3`, `FLAC`).
    var fileType = ""
    /// The playing file's name without its extension (`%FileName`) and its folder (`%FileDir`),
    /// both empty for a stream.
    var fileName = ""
    var fileDirectory = ""
    /// The playing track is a stream (radio, a server's track), not a local file.
    var isStream = false
    /// The library's play count and last play of the playing track (`%PlayCount`, `%LastPlayDate`),
    /// its track and disc numbers (`%TrackNumber`, `%DiskNumber`, 0 when unknown), and the file's
    /// own dates (`%FileCreatedDate`, `%FileModifiedDate`).
    var playCount: Int?
    var lastPlayed: Date?
    var trackNumber = 0
    var discNumber = 0
    var fileCreated: Date?
    var fileModified: Date?
    var tags = Tags()

    /// The playing file's tags `Track` does not carry, read once per track (`AIMPSkinAudioEngineHost`).
    struct Tags: Hashable, Sendable {
        var composer = ""
        var comment = ""
        var bpm = 0
        var publisher = ""
    }

    /// A hash of every field above a template can show (`AIMPSkinTemplate`), which a concatenator's
    /// text changes with (`AIMPSkinDataflow.inputs(of:)`): a field added above belongs in it too.
    /// The playing row (`%IN`, `%Index`, in any case), the clock (`%TC`) and the day (`%DC`) count where
    /// `template` shows them: the clock moves every second, and would run every script watching a title.
    func templateFingerprint(_ template: String) -> Int {
        var hasher = Hasher()
        let fields = AIMPSkinTemplate.fieldNames(in: template)
        if AIMPSkinTemplate.readsPlayingRow(template) { hasher.combine(playlistIndex) }
        if fields.contains(where: { $0.name == "TC" }) { hasher.combine(timeOfDay) }
        if fields.contains(where: { $0.name == "DC" }) {
            hasher.combine(today.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) })
        }
        for text in [title, artist, album, genre, fileType, fileName, fileDirectory, playlistName] { hasher.combine(text) }
        for number in [year, bitrate, sampleRate, channels, durationSeconds, trackNumber, discNumber] { hasher.combine(number) }
        hasher.combine(fileSize)
        hasher.combine(mark)
        hasher.combine(playCount)
        hasher.combine(tags)
        for date in [lastPlayed, fileCreated, fileModified] { hasher.combine(date) }
        return hasher.finalize()
    }

    /// The playing track's mark, as AIMP's `prvPlayingFileInfo` gives it (`Mark`, `MarkAvailable`):
    /// none for what carries no mark (a stream), else unrated or its stars, 1–5. AIMP 5.40 shows its
    /// unrated sample track's strip as five empty stars (hm Touch's display).
    enum Mark: Hashable, Sendable {
        case unavailable, unrated
        case stars(Int)
    }

    var playState = PlayState.stopped
    /// 0…1.
    var volume = 0.7
    /// 0…1, the playback position seek bars show.
    var position = 0.0
    var elapsedSeconds = 0
    var durationSeconds = 0
    /// Seconds since local midnight, for clock displays.
    var timeOfDay = 0
    /// Today, for the date AIMP 3's skins show beside the clock (`%DC`); nil reads empty.
    var today: Date?
    /// 0…1, left to right.
    var balance = 0.5
    /// 0…1, for every other bound value (effects): the middle, unless a knob has been turned
    /// (`otherValues`: NullPlayer has no TrueBass or flanger, so the knob only keeps its place).
    static let otherValue = 0.5
    var otherValues: [String: Double] = [:]
    /// The system's dark appearance, as AIMP's `NightMode` reads Windows': the theme a modern skin
    /// picks when left on automatic (Tascam Fireone's, Soot's).
    var nightMode = false
    var shuffle = false
    var repeatAll = false
    var stayOnTop = false
    /// The Mini Player's children pinned shown (`AIMPAction.miniPlayerPinChildren`).
    var miniPlayerPinsChildren = false
    /// The skin playlist's rows show their number, second line and rating, as AIMP's do by default
    /// (`AIMPSkinStore.playlistShowsDetails`); without, each is its title and length on one line.
    var playlistShowsDetails = true
    var muted = false
    var eqEnabled = false
    var recording = false
    /// NullPlayer's sleep timer: set or not, and a timed one's whole seconds left (0 for one set to
    /// the end of the track or queue).
    var sleepTimerOn = false
    var sleepTimerSeconds = 0
    var playlistVisible = false
    var libraryVisible = false
    /// How many tracks have started and finished, for `OnTrackStarted`/`OnTrackFinished` handlers.
    var tracksStarted = 0
    var tracksFinished = 0
    var equalizerVisible = false
    var visualizationVisible = false
    var lyricsVisible = false
    /// The equalizer: each NullPlayer band's gain and the preamp, 0…1 over −12…+12 dB. AIMP's band
    /// sliders are spread over the bands (`eqBand`).
    var eqGains = Array(repeating: 0.5, count: 10)
    var preamp = 0.5
    /// The name of the preset the EQ is set to, "Custom" for a curve no preset makes
    /// (`prvEqualizer.Preset`; AIMP 5.40 names its flat default "General"). Flat at rest.
    var eqPreset = "Flat"
    /// The playback speed, 0…1 over 0.5×…1.5×: the middle is normal speed.
    var speed = 0.5
    /// The pitch shift, 0–1 over ±1,200 cents, 0.5 none.
    var pitch = 0.5
    /// The WOW effect's TruBass and WOW levels, 0–1, 0 while it is off (AIMP's True Bass and Enhancer).
    var trueBass = 0.0
    var enhancer = 0.0
    /// Each sound effect's level, 0 while off (`SoundEffectSettings.level`).
    var soundEffects: [SoundEffect: Double] = [:]
    /// Whether EQ Profiles apply (AIMP's automatic equalizer).
    var eqProfiles = false
    /// The playing track's artwork, for cover-art displays (SL-1200's record label).
    var coverArt: CGImage?
    /// The playing track's waveform, its peaks in columns (`AIMPSkinMainWindowController`); empty
    /// while it is worked out, or for a stream.
    var waveform: [UInt16] = []
    /// The playing track's lyrics (NullPlayer's `LyricsProvider`), a line to a line, and the timed line
    /// sung now: empty with none, before a timed track's first line, and for untimed lyrics' line.
    /// Looked up only for a skin that shows them (`AIMPSkinIndex.showsLiveLyrics`).
    var lyrics = ""
    var lyricsLine = ""
    /// A hash of both, set with them when the snapshot is taken, so a signature reads it without hashing the text.
    var lyricsKey = 0

    func lyricsText(for pin: AIMPSkinSource.LyricsPin) -> String {
        switch pin {
        case .all: lyrics
        case .currentLine: lyricsLine
        }
    }
    /// NullPlayer's playlist, for a skin's own playlist (Akai GX-F90's screen), and the playing row.
    var playlist = Playlist()
    var playlistIndex = -1
    /// The queue's name (`AudioEngine.queuePlaylist`), `defaultPlaylistName` for one that has none.
    var playlistName = AIMPSkinPlayerSnapshot.defaultPlaylistName
    /// The playlists of the source the library is on, for a skin's playlist tabs, after the queue's own
    /// (`SourcePlaylists`), by `QueuePlaylist.id`; and the one the queue was loaded from, which
    /// may be none of them, nil for no playlist: only then has the queue no name of its own.
    var sourcePlaylists: [SourcePlaylists.Name] = []
    var openPlaylist: String?
    /// The one being opened, its tracks still on their way.
    var openingPlaylist: String?

    struct PlaylistTab: Equatable, Sendable {
        /// Nil for the queue's own.
        let id: String?
        let name: String
        let lit: Bool
        let isLoading: Bool
    }

    /// The playlist tabs a skin shows: the source's playlists, the one the queue was loaded from lit,
    /// or the one on its way. A queue from none of them has its own tab before them, "Now Playing" as a
    /// `.wmz` skin's playlist list says: its name (`playlistName`) would read as one of the source's playlists.
    var playlistTabs: [PlaylistTab] {
        let lit = litPlaylist
        let queue = PlaylistTab(id: nil, name: "Now Playing", lit: lit == nil, isLoading: false)
        let queueHasTab = !sourcePlaylists.contains { $0.id == openPlaylist }
        return (queueHasTab ? [queue] : []) + sourcePlaylists.map {
            PlaylistTab(id: $0.id, name: $0.name, lit: $0.id == lit, isLoading: $0.id == openingPlaylist)
        }
    }

    /// The playlist whose tab is lit, by ID; nil for the queue's own.
    var litPlaylist: String? {
        [openingPlaylist, openPlaylist].compactMap { $0 }.first { id in sourcePlaylists.contains { $0.id == id } }
    }

    /// Whether NullPlayer's music library is scanning (`prvMusicLibraryManager`'s background tasks).
    var libraryScanning = false

    /// The playlist's rows, and which build of them they are: a snapshot is taken about ten times
    /// a second and compared with the last, so two playlists are the same when their builds are,
    /// not row by row.
    struct Playlist: Equatable, Sendable {
        struct Row: Equatable, Sendable {
            var title: String
            var seconds: Int
            var bytes: Int64 = 0
            /// What AIMP groups it under: its folder's name (a stream's album).
            var group: String = ""
            /// Its format, as AIMP's second line gives it: the codec (`MP3`), Hz and kbps.
            var codec: String = ""
            var sampleRate: Int = 0
            var bitrate: Int = 0

            /// AIMP's second line: `MP3 :: 22 kHz, 32 kbps, 614.13 KB`, each part it knows.
            var details: String {
                var parts: [String] = []
                if sampleRate > 0 { parts.append("\(sampleRate / 1000) kHz") }
                if bitrate > 0 { parts.append("\(bitrate) kbps") }
                if bytes > 0 { parts.append(AIMPSkinFormat.size(Double(bytes))) }
                let rest = parts.joined(separator: ", ")
                return codec.isEmpty ? rest : rest.isEmpty ? codec : "\(codec) :: \(rest)"
            }

        }

        var rows: [Row] = []
        /// Moves whenever the rows do.
        var generation = 0
        /// Moves whenever the tracks in the rows or their order do, whatever the rows show: two
        /// entries of one file swapped read the same row by row.
        var order = 0

        /// By identity, not by value: two playlists are the same while their build is
        /// (`generation`), so comparing snapshots never walks the rows.
        static func == (lhs: Playlist, rhs: Playlist) -> Bool { lhs.generation == rhs.generation }
    }

    /// A script's `Set` of the volume or balance, read back at once, as AIMP 5.40 reads it, rather
    /// than after the player reports it (K-2's two volume scripts each read what the other set).
    /// Held as `AIMPSkinAudioEngineHost` stores them (a `Float`, the balance as −1…1), so the
    /// player's next snapshot reads the same. A volume set ends a held mute, as the host does. The
    /// other values wait for the player: the host snaps speed and pitch to their middle, and gates
    /// the effects on their switch.
    mutating func readBack(_ command: AIMPSkinCommand) {
        guard case .set(let provider, let asked) = command else { return }
        let value = min(1, max(0, asked))
        switch provider {
        case .volume:
            volume = Double(Float(value))
            muted = false
        case .balance: balance = (Double(Float(value * 2 - 1)) + 1) / 2
        default: break
        }
    }

    /// The NullPlayer band at the same place along the scale as AIMP band `n`: AIMP 4 has 18
    /// (`Band1`–`Band18`), AIMP 5 has 20 (`Band0`–`Band19`); a ten-band NullPlayer EQ takes them in pairs.
    func eqBand(aimp n: Int, aimp5: Bool) -> Int? {
        guard eqGains.count > 1 else { return nil }
        let (first, count) = aimp5 ? (0, 20) : (1, 18)
        // Held to the scale before `first` comes off: a script may ask for any band (`Int.min`).
        let fraction = Double(min(max(n, first), first + count - 1) - first) / Double(count - 1)
        return Int((fraction * Double(eqGains.count - 1)).rounded())
    }

    /// The value a control bound to this data provider shows.
    func value(for provider: AIMPSkinProvider?) -> Double {
        switch provider {
        case .volume: return volume
        case .balance: return balance
        case .position: return position
        case .preamp: return preamp
        case .speed: return speed
        case .pitch: return pitch
        case .trueBass: return trueBass
        case .enhancer: return enhancer
        case .soundEffect(let effect): return soundEffects[effect] ?? 0
        case .equalizerBand(let band): return eqGains.indices.contains(band) ? eqGains[band] : 0.5
        case .named(let name): return otherValues[name] ?? Self.otherValue
        case nil: return Self.otherValue
        }
    }
}

/// What the window drawing a frame adds to the player's snapshot: the clock it draws at, its meters,
/// and what its last frame showed (`AIMPSkinRuntime.host(drawnBy:clock:)`). Empty for a script run outside a
/// frame (a click's handler); the probe's still renders set meters and a spectrum of their own.
struct AIMPSkinFrameFeedback: Sendable {
    /// Seconds on a free-running clock, for animators and timers.
    var clock = 0.0
    /// 0…1 output level per channel (AIMP's `LevelL`/`LevelR` over 145: `level(rms:)`), for meters, and
    /// the spectrum, 0…1 per band, for visualization handlers and spectrum displays.
    var levelL = 0.0
    var levelR = 0.0

    /// AIMP's `LevelL`/`LevelR` runs to this value; the 0–1 feedback is that over it.
    static let levelFullScale = 145.0

    /// A channel's 0–1 level from a `BlockLevelMeter` `.rms` block: AIMP's level is about 200 × RMS.
    /// The fit and its evidence are in `AIMPSkinWindowTests.testTheMetersLevelIsTwoHundredTimesEachBlocksRMS`.
    static func level(rms: Double) -> Double { min(1, rms * 200 / levelFullScale) }
    /// The mono mix, and each channel alone for a spectrum whose `Source` names one (`spectra[source]`).
    var spectra = AIMPSkinAnalyzer.Spectra.empty
    /// The spectrum over the last seconds, for spectrograms; empty unless the skin has one.
    var spectrogram = AIMPSkinSpectrumHistory()
    /// Where the pointer is, in skin pixels, and where each named item and control was last drawn:
    /// `IsActive` is the pointer over one (Cassette-3D's keys show while it is over the cassette).
    var pointer = Pointer.anywhere

    enum Pointer: Sendable, Equatable {
        /// No pointer to go by (the probe, a measure of everything it reveals): everything reads active.
        case anywhere
        /// Outside the window: nothing is under it.
        case outside
        case at(CGPoint)
    }
    var hoverRects: [String: CGRect] = [:]
    /// How many rows the skin's playlist showed in the last frame, for `Playlist.Scrolling`: nil
    /// before it has been drawn.
    var playlistRowsShown: Int?
    /// Where each gauge's needle or bar stands, 0–100, as the window eases it after its value
    /// (`ReactionSpeedLevelUp`/`Down`); a gauge not here shows its value as it is.
    var gaugeLevels: [AIMPSkinControl.ID: Double] = [:]
}
