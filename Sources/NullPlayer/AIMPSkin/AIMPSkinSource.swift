import Foundation

/// What a binding reads: a link's `Source` and `SourcePin`, resolved once as the skin loads against
/// what the skin names (`AIMPSkinIndex.Names`), so a frame evaluates it with one exhaustive switch
/// (`AIMPSkinDataflow.value`) rather than matching strings. Scripts naming a source at run time
/// (`BindingsGetDataAsInteger`) resolve the same way. Anything not modelled, including a typo, is
/// `.value(0)`: what AIMP's own unknown pins read (`reference/layout.md` § *Visibility*).
indirect enum AIMPSkinSource: Sendable, Equatable {
    /// A tabbed group's page (`ActivePage`).
    case page(group: String)
    /// A quick search box's state (a `SearchEdit`'s `Focused`: being typed into; `Text`: a search is
    /// set). A skin's hint over the box shows while neither holds (Soot's `SearchStateAIO`).
    case searchBox(AIMPSkinList, SearchPin)
    /// `IsActive`: whether the pointer is over a named item or control as last drawn; where the
    /// window has no pointer or has not drawn it (the probe), what the rest of the pin reads.
    case pointerOver(String, otherwise: AIMPSkinSource)
    /// `AnimationFrameIndex` of an animator that keeps its own frame; else what the rest reads.
    case animatorFrame(String, otherwise: AIMPSkinSource)
    /// A form's `Active`: whether its window is the key one (`AIMPSkinHostState.keyForm`).
    case formActive(String)
    /// An item's or form's visibility (any pin of it but `Maximize` and `Docked`).
    case item(String)
    /// A form's `Docked`: whether it is in its dock site (`AIMPSkinDataflow.isDocked`), not its
    /// visibility: AIMP Modern v3.63's library window hides its caption while docked.
    case docked(String)
    case value(Double)
    /// The player (`AIMPSkinHostState`).
    case player(PlayerPin)
    /// Whether the playlist runs past its window: its scroll bar shows only then (Onkyo TA-2250's
    /// `PlaylistScrollBarHost`).
    case playlistScrolls
    /// The library table's totals: NullPlayer's library browser shows its own, so these read
    /// nothing (`AIMPSkinDataflow`).
    case table(TablePin)
    case libraryScanning
    /// `prvVisual.DisplayValue` as a number: whether the visualization display runs a mode
    /// (`AIMPVisualMode`, off until chosen, as AIMP's is). A4's placeholder icon shows while it is 0.
    case visualizationOn
    /// A text of NullPlayer's own, 0 as a number. Empty where it has none: the library's grouping
    /// preset (its browser shows its own).
    case text(String)
    /// The playing track's lyrics (`AIMPSkinPlayerSnapshot.lyrics`) as a text, 1 as a number while
    /// there are any: Chroma shows its no-lyrics panel at `NOT Value`, and Soot its current line
    /// blurred over the cover while it is not empty (read as "0", that was always).
    case lyrics(LyricsPin)
    /// The queue's name, as the player's snapshot has it (`prvPlaylistManager`'s `ActivePlaylistName`):
    /// AIMP's first playlist's, "Default", until the queue is loaded or saved under a name.
    case playlistName
    /// The skin's own providers (`Schema.xml`): a commutator's `Result`, a concatenator's `Result`,
    /// a counter's `Position`.
    case commutator(String)
    case concatenator(String)
    case counter(String)
    /// An equalizer band as another provider reads it (`prvEqualizer.Band7` into a commutator's
    /// `Value1`), 0–100: AIMP's band `aimp`, found on NullPlayer's scale by the skin's dialect.
    case equalizerBand(aimp: Int)
    enum TablePin: Sendable { case count, duration, size }
    /// `Cancel` reads as `Text`: something typed, which the box's clear key clears (Soot's ✕ shows by it).
    enum SearchPin: String, Sendable { case focused, text, cancel }

    /// `prvPlayingFileInfo.LiveLyrics`, the whole text (Chroma's and Telos's scrolled lyrics), and
    /// `LiveLyricsCurrentLine`, the line sung now (Soot's).
    enum LyricsPin: Sendable { case all, currentLine }

    /// A player pin, as `AIMPSkinHostState.value(_:)` reads it.
    enum PlayerPin: Sendable, Equatable {
        /// `prvVolume`'s `Position` as 0–1 (scripts set it so: Sony TC-MR2), its other pins 0–100.
        case volumeFraction, volume, balance, playState, timeOfDay, duration, elapsed, progress, hasCoverArt
        case playlistCount, playlistDuration, playlistSize
        case bitrate, sampleRate, channels, rating, ratingAvailable
        /// A blink phase, non-zero in the dark half: the clock's colons blink twice a second (AIMP
        /// 5.40, Glass_AIMP's clock: `16:56:30`, `16 56 30`, `16:56:31`; Revox B-710's colon picture).
        case clockFlash
        case tracksStarted, tracksFinished, remaining
        /// NullPlayer's sleep timer (`SleepTimerManager`), AIMP's scheduler: the seconds a timed one
        /// has left (`prvSleepTime.Time`, `prvScheduler.Time`; A4 shows its countdown while
        /// `prvScheduler.DisplayValue` is above 0), whether one is set (`acOptionShutdown.State`,
        /// `prvScheduler.State`), and its blink phase (`Flashing`): non-zero on the even seconds of
        /// a timed one's countdown, when AIMP 5.40 hides 8-bit v21's `SleepTime` colons
        /// (`02:59:57`, `02 59 56`), else 0.
        case sleepTimer, sleepTimerOn, sleepTimerFlash
        /// `prvPlayingFileInfo.Source`: 0 for a file, 1 for a stream. A4 Negative hides its rating
        /// and shows its stream label while it is not 0; A4 opens the file's folder only at 0.
        case stream
        case levelL, levelR
        case nightMode, shuffle, repeatAll, stayOnTop, muted, equalizerOn
        /// The Mini Player's children pinned shown (`TrayControl.PinChildren`).
        case miniPlayerPinned
        /// A value a knob moves, read by a display or another provider (`prvSpeed.Progress`,
        /// `prvTrueBass.Progress`, `prvEqualizer.Preamp`): the provider's 0–1 on AIMP's 0–100.
        case level(AIMPSkinProvider)
        /// A knob's `Position`, in the units its setter takes (`AIMPSkinProvider.script(value:)`), so
        /// a script that reads it and writes it back changes nothing.
        case levelPosition(AIMPSkinProvider)
        /// EQ Profiles on (`prvEqualizer.Auto`).
        case equalizerAuto
        /// The EQ preset's name (`prvEqualizer.Preset`): a text, 0 as a number (`AIMPSkinDataflow.formatted`).
        case equalizerPreset
        /// `prvPlayerState`'s `Action` read as a value: on while a track is playing or paused, off when
        /// stopped. AIMP 5.40 shows Golden Lady's cover art and visualization displays, bound to it as
        /// `Visibility`, playing and paused, and hides them stopped (2026-12-21, row 96).
        case trackLoaded
        /// `acPlayerPlayPause`'s `State`: on while playing (M5's simplified keys show pause then).
        case playing
        /// `acPlayerRadioCapture`'s `State`: on while `AudioRecorder` records.
        case recording
        /// Whether the playing track's waveform is worked out (M5 swaps its plain seek bar for the wave one).
        case waveformEnabled
        /// NullPlayer's window for a form the skin does not draw (`AIMPFormRole.windowStand`).
        case window(AIMPFormRole.WindowStand)

        /// The pin `source`.`pin` of the player, nil for anything else. AIMP reads a pin's name
        /// without regard to case (`prvPlayerState.trackposition` is the position, not 0), so the
        /// pins below are matched in lower case.
        init?(_ source: String, _ pin: String) {
            switch (source, pin.lowercased()) {
            // Scripts ask an action whether it is on as `Checked`: Denon Classic Style's speakers
            // script mutes when its speakers go off unless already muted, and read as never muted it
            // took every mute straight back.
            case (_, "checked"): self.init(source, "state")
            // AIMP reads pin names without regard to case, and the two volume pins differ in unit.
            case ("prvVolume", "position"): self = .volumeFraction
            case ("prvVolume", _): self = .volume
            case ("prvBalance", _): self = .balance
            case ("prvPlayerState", "state"): self = .playState
            case ("prvSystemTime", "time"): self = .timeOfDay
            case ("prvPlayerState", "trackduration"), ("prvPlayerState", "positionmax"), ("prvPlayingFileInfo", "duration"): self = .duration
            case ("prvPlayerState", "trackposition"), ("prvPlayerState", "position"): self = .elapsed
            case ("prvPlayerState", "progress"): self = .progress
            case ("prvPlayerState", "action"): self = .trackLoaded
            case ("prvPlayingFileInfo", "coverart"): self = .hasCoverArt
            case ("Playlist", "count"): self = .playlistCount
            case ("Playlist", "duration"): self = .playlistDuration
            case ("Playlist", "size"): self = .playlistSize
            // AIMP reads pin names without regard to case; skins spell this one both ways.
            case ("prvPlayingFileInfo", "bitrate"): self = .bitrate
            case ("prvPlayingFileInfo", "samplerate"): self = .sampleRate
            case ("prvPlayingFileInfo", "channels"): self = .channels
            case ("prvPlayingFileInfo", "mark"): self = .rating
            case ("prvPlayingFileInfo", "markavailable"): self = .ratingAvailable
            case ("prvSystemTime", "flashing"): self = .clockFlash
            case ("prvSleepTime", "time"), ("prvScheduler", "time"), ("prvScheduler", "displayvalue"): self = .sleepTimer
            case ("prvSleepTime", "flashing"), ("prvScheduler", "flashing"): self = .sleepTimerFlash
            case ("prvScheduler", "state"), ("acOptionShutdown", "state"): self = .sleepTimerOn
            case ("prvPlayingFileInfo", "source"), ("prvQFI", "source"): self = .stream
            case ("prvPlayerState", "ontrackstarted"): self = .tracksStarted
            case ("prvPlayerState", "ontrackfinished"): self = .tracksFinished
            case ("prvPlayerState", "trackpositionremaining"): self = .remaining
            case ("prvVisual", "levell"): self = .levelL
            case ("prvVisual", "levelr"): self = .levelR
            case ("prvPlayerPosition", _): self = .elapsed
            case (let knob, "position") where AIMPSkinProvider.isPlayerKnob(knob):
                guard let provider = AIMPSkinProvider(player: source) else { return nil }
                self = .levelPosition(provider)
            case (let knob, _) where AIMPSkinProvider.isPlayerKnob(knob):
                guard let provider = AIMPSkinProvider(player: source) else { return nil }
                self = .level(provider)
            case ("prvEqualizer", "preamp"): self = .level(.preamp)
            case ("prvEqualizer", "enabled"): self = .equalizerOn
            case ("prvEqualizer", "auto"): self = .equalizerAuto
            case ("prvEqualizer", "preset"): self = .equalizerPreset
            case (AIMPFormRole.mainForm, "nightmode"): self = .nightMode
            case ("acPlayerShuffle", "state"), ("acPlayerShuffleMode", "state"): self = .shuffle
            case ("acPlayerRepeat", "state"), ("acPlayerRepeatPlaylist", "state"): self = .repeatAll
            case ("acMainStayOnTop", "state"): self = .stayOnTop
            case ("acPlayerPlayPause", "state"): self = .playing
            case ("acPlayerRadioCapture", "state"), ("acPlayerRadioCaptureSingleTrack", "state"): self = .recording
            case ("prvPlayingFileInfo", "waveformenabled"): self = .waveformEnabled
            case ("acPlayerVolumeMute", "state"): self = .muted
            case ("acEqualizerSwitch", "state"): self = .equalizerOn
            case (let frame, "visible"):
                // NullPlayer's windows, under whatever prefix the skin gives them (`TA2066_PlaylistWindow`).
                guard let stand = AIMPFormRole(frame).windowStand else { return nil }
                self = .window(stand)
            default: return nil
            }
        }
    }

    /// `source`.`pin`, as the skin's `names` make it.
    init(_ source: String, _ pin: String, names: AIMPSkinIndex.Names) {
        if names.groups.contains(source), pin == "ActivePage" {
            self = .page(group: source)
            return
        }
        let rest = Self.rest(source, pin, names: names)
        switch pin {
        case "IsActive": self = .pointerOver(source, otherwise: rest)
        case "AnimationFrameIndex": self = .animatorFrame(source, otherwise: rest)
        default: self = rest
        }
    }

    /// The player's knobs and EQ pins a skin may declare under the same name (`PlayerPin`).
    private static func isPlayerKnobOrEqualizer(_ name: String) -> Bool {
        name == "prvEqualizer" || AIMPSkinProvider.isPlayerKnob(name)
    }

    private static func rest(_ source: String, _ pin: String, names: AIMPSkinIndex.Names) -> AIMPSkinSource {
        // A form's window is not maximized (Sony Media Tower Reborn's restore glyph showed). A list's
        // totals are the list's, though the skin names an item after it (Dark Blocks' `Playlist`), as
        // is whether its rows scroll. A pin's name is read without regard to case (`PlayerPin`).
        let listTotal = AIMPSkinList(rawValue: source) != nil && ["count", "duration", "size", "scrolling"].contains(pin.lowercased())
        // NullPlayer draws a skin pixel as AIMP's at 96 DPI, on every form: Flo 4K divides the
        // screen's width it keeps by `CurrentDPI / 96`, which read as 0 was a division by zero, and
        // Soot reads it of each of its forms, companions included (items by name).
        if pin == "CurrentDPI" { return .value(96) }
        // The Mini Player's keys: its StayOnTop sets the player's, its PinChildren pins its bar, and its
        // window is in use while it shows (Red House's shadow and frame drawn lit).
        if source == AIMPFormRole.miniPlayerForm, names.items.contains(source) {
            switch pin.lowercased() {
            case "stayontop": return .player(.stayOnTop)
            case "pinchildren": return .player(.miniPlayerPinned)
            case "active": return .value(1)
            default: break
            }
        }
        // A form's `Active` is whether its window is the key one, as Delphi's `TForm.Active`: AIMP
        // 5.40 opens Analogue with the main window active and its playlist in it, where read as 0
        // (and the tray playlist's as its visibility, 1) the tray's placement script ran last and
        // took the list to its hidden window (ad-repo/nullplayer#1121). The Mini Player's is the
        // exception, read above: 1 while it shows, as Red House draws it lit; not yet measured in AIMP
        // with its window behind another.
        if pin.lowercased() == "active", source == AIMPFormRole.mainForm || names.companions.contains(source) {
            return .formActive(source)
        }
        if names.items.contains(source), !listTotal {
            switch pin {
            case "Maximize": return .value(0)
            // Nor kept on top: NullPlayer keeps no companion window (nor any item) on top of the
            // others, and AIMP starts with none (Euphoria Lux Compact's and W8 Vanilla Two's on-top
            // keys, ZiX's equalizer close key, lit as the window's `Visibility`). The main form,
            // not an item, reads the player's setting below; the Mini Player's is above.
            case "StayOnTop": return .value(0)
            case "Docked": return .docked(source)
            default: return .item(source)
            }
        }
        if let list = names.searchBoxes[source], let searchPin = SearchPin(rawValue: pin.lowercased()) {
            return .searchBox(list, searchPin)
        }
        switch (source, pin) {
        case ("Main", "IsActive"), (AIMPFormRole.mainForm, "Visible"), (AIMPFormRole.mainForm, "IsActive"): return .value(1)
        case (AIMPFormRole.mainForm, "StayOnTop"): return .player(.stayOnTop)
        // AIMP 5: skins hide their speakers and warn below 4.6 (`< 4600`, or `< 460`).
        case ("acMainAbout", "Version"): return .value(5_000)
        case ("prvMusicLibraryManager", "BackgroundTaskCount"): return .libraryScanning
        case ("prvMusicLibraryManager", "GroupingPresets"): return .text("")
        case ("prvPlayingFileInfo", "LiveLyrics"): return .lyrics(.all)
        case ("prvPlayingFileInfo", "LiveLyricsCurrentLine"): return .lyrics(.currentLine)
        case ("prvPlaylistManager", "ActivePlaylistName"): return .playlistName
        default: break
        }
        switch (source, pin.lowercased()) {
        case ("Playlist", "scrolling"): return .playlistScrolls
        case ("MLTable", "count"): return .table(.count)
        case ("MLTable", "duration"): return .table(.duration)
        case ("MLTable", "size"): return .table(.size)
        case ("prvVisual", "displayvalue"): return .visualizationOn
        // An action's `Action` read as a value: whether it can be taken now, always 1.
        case (let action, "action") where action.hasPrefix("ac"): return .value(1)
        default: break
        }
        // A knob's provider the skin declares is the skin's own counter: its pins are read below.
        let declaredKnob = names.providers[source] != nil && Self.isPlayerKnobOrEqualizer(source)
        if !declaredKnob, let player = PlayerPin(source, pin) { return .player(player) }
        if source == "prvEqualizer", pin.lowercased().hasPrefix("band"), let band = Int(pin.dropFirst(4)) {
            return .equalizerBand(aimp: band)
        }
        // Without regard to case, as AIMP reads them: Himera 1.1's tone scripts read their sliders'
        // counters as `Get('position')`, and AIMP 5.40's curve counts the middle one at its 15.
        switch (names.providers[source], pin.lowercased()) {
        case (.commutator?, "result"), (.multiplexer?, "result"): return .commutator(source)
        case (.concatenator?, "result"): return .concatenator(source)
        case (.counter?, "position"): return .counter(source)
        default: return .value(0)
        }
    }
}
