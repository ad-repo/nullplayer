import AppKit
import NullPlayerCore

/// Manages saving and restoring the complete application state.
/// When "Save State on Quit" is enabled (context menu toggle), saves app state
/// on quit and restores on launch.
///
/// ## Saved State (AppState struct, v2)
/// - **Window visibility**: playlist, EQ, browser, ProjectM, spectrum, waveform
/// - **Window frames**: main, playlist, EQ, browser, ProjectM, spectrum, waveform; ProjectM fullscreen
/// - **Audio**: volume, balance, shuffle, repeat, gapless, normalization
/// - **Sweet Fades**: enabled, duration
/// - **EQ**: enabled, auto, preamp, active-layout bands (10 classic / 21 modern)
/// - **Playlist**: all tracks (local, Plex, Subsonic, Jellyfin, radio) with metadata
/// - **Playback state**: playlist only; the current track is intentionally not saved
/// - **Skins**: timeDisplayMode, isAlwaysOnTop, UI Size
/// - **Skin**: classic custom skin path, modern skin name, metal skin name
/// - **Visualization**: engine type, ProjectM preset index, fullscreen state
/// - **Audio output**: selected device UID
/// - **Browser**: browse mode (artists/albums/tracks/etc.)
/// - **UI mode**: which mode (classic/modern/metal) the state was saved in
///
/// ## Restoration Flow
/// 1. `restoreSettingsState()` - called early in launch (skin, volume, EQ, windows, v2 fields)
/// 2. `restorePlaylistState()` - called after app is ready (tracks, current position)
///
/// Streaming tracks (Plex/Subsonic/Jellyfin) are initially loaded as placeholders with
/// saved metadata (title/artist/album/duration), then filled in asynchronously when the
/// real tracks are fetched from their servers.
///
/// When the exact UI mode changes between save and restore (including Modern <-> Metal),
/// window frames and UI Size are NOT restored because they affect incompatible geometry.
/// Audio, playlist, and other mode-independent settings are still restored normally.
///
/// ## State Policy
/// `AppState` is the quit-session snapshot: window visibility/layout, playlist contents,
/// and audio/EQ state that should be restored only when Remember State is enabled.
/// Durable preferences that should survive independently of Remember State remain in
/// `UserDefaults` and should expose their own reset path when needed.
///
/// ## Independent UserDefaults (persist regardless of Remember State)
/// Visualization modes, browser columns, radio stations, hide title bars, server credentials,
/// and other preferences are saved to UserDefaults on every change and are NOT part of AppState.
class AppStateManager {
    
    // MARK: - Singleton
    
    static let shared = AppStateManager()

    static func restoredUIMode(rawValue: String?, savedInModernMode: Bool) -> PlayerUIMode {
        if let rawValue, let mode = PlayerUIMode(rawValue: rawValue) {
            return mode
        }
        return savedInModernMode ? .modern : .classic
    }

    static func shouldRestoreGeometry(
        savedMode: PlayerUIMode,
        runningMode: PlayerUIMode
    ) -> Bool {
        savedMode == runningMode
    }
    
    // MARK: - UserDefaults Keys
    
    private enum Keys {
        static var rememberStateEnabled: String {
            AppPersistence.key("rememberStateEnabled")
        }

        static var savedAppState: String {
            AppPersistence.key("savedAppState")
        }
    }

    // MARK: - State Structure
    
    /// Represents a saved track that can be restored
    struct SavedTrack: Codable, Equatable {
        // For local files
        var localURL: String?
        
        // For Plex tracks
        var plexRatingKey: String?
        var plexServerId: String?
        
        // For Subsonic tracks
        var subsonicId: String?
        var subsonicServerId: String?
        
        // For Jellyfin tracks
        var jellyfinId: String?
        var jellyfinServerId: String?

        // For Emby tracks
        var embyId: String?
        var embyServerId: String?

        // For radio tracks (internet radio streams)
        var radioURL: String?
        var radioStationName: String?

        // True when this local file originated from a YouTube download, so play-history
        // analytics keep attributing it to the YouTube source across restarts (otherwise
        // restored YouTube downloads are indistinguishable from generic local files).
        var isYouTubeOrigin: Bool?

        // Display metadata (shown while loading streaming tracks)
        var title: String
        var artist: String?
        var album: String?
        var duration: Double?

        // A local file's format, so a restored row is not read from disk again to fill it in
        var bitrate: Int?
        var sampleRate: Int?
        var channels: Int?

        // MIME content type hint for casting (e.g. "audio/flac")
        // Preserves content type across restarts so Sonos casting doesn't default to audio/mpeg
        var contentType: String?
        
        /// Create from a Track. `radioStations` names a radio stream; it is passed in rather than
        /// read from `RadioManager` because saving runs off the main thread.
        static func from(_ track: Track, radioStations: [RadioStation]) -> SavedTrack {
            if track.url.isFileURL {
                return SavedTrack(
                    localURL: track.url.absoluteString,
                    isYouTubeOrigin: track.isYouTubeOrigin ? true : nil,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration,
                    bitrate: track.bitrate,
                    sampleRate: track.sampleRate,
                    channels: track.channels
                )
            } else if let plexKey = track.plexRatingKey {
                return SavedTrack(
                    plexRatingKey: plexKey,
                    plexServerId: track.plexServerId,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration
                )
            } else if let subId = track.subsonicId {
                return SavedTrack(
                    subsonicId: subId,
                    subsonicServerId: track.subsonicServerId,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration,
                    contentType: track.contentType
                )
            } else if let jfId = track.jellyfinId {
                return SavedTrack(
                    jellyfinId: jfId,
                    jellyfinServerId: track.jellyfinServerId,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration,
                    contentType: track.contentType
                )
            } else if let embyId = track.embyId {
                return SavedTrack(
                    embyId: embyId,
                    embyServerId: track.embyServerId,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration,
                    contentType: track.contentType
                )
            } else if !track.url.isFileURL {
                // Non-file URL without streaming service IDs = radio/internet stream
                // Match against known radio stations for station name
                let stationName = radioStations.first(where: { $0.url == track.url })?.name
                return SavedTrack(
                    radioURL: track.url.absoluteString,
                    radioStationName: stationName ?? track.title,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration
                )
            } else {
                // Unknown source - save as local URL fallback
                return SavedTrack(
                    localURL: track.url.absoluteString,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    duration: track.duration
                )
            }
        }
        
        /// Whether this is a local file
        var isLocal: Bool { localURL != nil }
        
        /// Whether this is a Plex track
        var isPlex: Bool { plexRatingKey != nil }
        
        /// Whether this is a Subsonic track
        var isSubsonic: Bool { subsonicId != nil }
        
        /// Whether this is a Jellyfin track
        var isJellyfin: Bool { jellyfinId != nil }

        /// Whether this is an Emby track
        var isEmby: Bool { embyId != nil }

        /// Whether this is a radio/internet stream track
        var isRadio: Bool { radioURL != nil }
    }
    
    /// Complete application state that can be saved/restored
    struct AppState: Codable {
        // Window visibility
        var isPlaylistVisible: Bool
        var isEqualizerVisible: Bool
        var isPlexBrowserVisible: Bool
        var isProjectMVisible: Bool
        var isSpectrumVisible: Bool = false
        var isAudioAnalysisVisible: Bool = false
        var isPeppyMeterVisible: Bool = false
        var isArtVisible: Bool = false
        var isNetworkMonitorVisible: Bool = false
        var isCavaVisible: Bool = false
        var isSonosVisible: Bool = false
        var isRipVisible: Bool = false
        var isLyricsVisible: Bool = false
        var isWaveformVisible: Bool = false
        var isEqualizerStudioVisible: Bool = false
        var isVizCubeVisible: Bool = false

        // Window frames (as strings for NSRect compatibility)
        var mainWindowFrame: String?
        /// The `.wal` skin `mainWindowFrame` was saved under, or nil outside `winampModern` mode.
        ///
        /// A `.wal` skin's window *is* the skin: Big Bento Modern's main layout is 1536×878 and
        /// winampmodern566's is 354×280, and each declares its own resize range. The frame is one
        /// global key, so a size saved under one skin was restored under the next — and a skin whose
        /// layout permits it (566 declares `max=16384x16384`) accepted Bento's 1536×878 without a
        /// clamp, which spread its top-anchored titlebar and bottom-anchored player bar to opposite
        /// ends of an empty window. Only the size is skin-specific; the position is the user's and
        /// restores either way.
        var winampModernSkinName: String?
        /// The skin's canvas behind `mainWindowFrame` in `winampModern` mode, in skin pixels: the frame
        /// is this at the UI Size in force, rounded, which below 100% does not divide back. nil with no
        /// skin loaded, and in a state from before it was recorded. Read through `winampModernCanvas`.
        /// Whole pixels, since a fractional canvas costs a frame script a pixel per read
        /// (`hostWindowDidResize`): a size dragged above 100% can come back a point off, once.
        var winampModernMainCanvas: String?
        /// The same for a Media Player skin's window in `wmp` mode. Read through `wmpRestoredFrame`.
        var wmpMainCanvas: String?
        var playlistWindowFrame: String?
        var equalizerWindowFrame: String?
        var plexBrowserWindowFrame: String?
        var projectMWindowFrame: String?
        var spectrumWindowFrame: String?
        var audioAnalysisWindowFrame: String?
        var peppyMeterWindowFrame: String?
        var artWindowFrame: String?
        var networkMonitorWindowFrame: String?
        var cavaWindowFrame: String?
        var sonosWindowFrame: String?
        var ripWindowFrame: String?
        var lyricsWindowFrame: String?
        var waveformWindowFrame: String?
        var equalizerStudioWindowFrame: String?
        /// Each sound effect window open at quit (`SoundEffect.rawValue` → frame). Plain macOS
        /// windows, not the skin's, so they reopen whatever the UI mode.
        var soundEffectWindowFrames: [String: String]?
        var isProjectMFullscreen: Bool = false
        
        // Audio settings
        var volume: Float
        var balance: Float
        var shuffleEnabled: Bool
        var repeatEnabled: Bool
        var gaplessPlaybackEnabled: Bool
        var volumeNormalizationEnabled: Bool
        
        // Sweet Fades (crossfade) settings
        // Default values ensure backward compatibility with saved states from older versions
        var sweetFadeEnabled: Bool = false
        var sweetFadeDuration: Double = 5.0
        
        // EQ settings
        var eqEnabled: Bool
        var eqAutoEnabled: Bool = false
        var eqPreamp: Float
        /// The active layout's bands only, copied from `eqBandsByLayout`. Written for older builds
        /// alone, which decode it as required — without it a downgrade would lose the whole saved
        /// session. This build never reads it except to upgrade a state with no `eqBandsByLayout`.
        var eqBands: [Float]
        /// Every EQ layout's own curve, keyed by `EQConfiguration.name` — the engine's
        /// `canonicalGains`, so Classic's 10 bands and Original's 21 each survive a relaunch in the
        /// other family exactly instead of being remapped from one another.
        var eqBandsByLayout: [String: [Float]]

        // Playback state
        var playlistTracks: [SavedTrack]  // All tracks including streaming
        var playlistURLs: [String]?  // Legacy - for backward compatibility reading old saved states
        var currentTrackIndex: Int
        var playbackPosition: Double  // Position in seconds
        var wasPlaying: Bool
        
        // UI preferences
        var timeDisplayMode: String
        var isAlwaysOnTop: Bool
        
        // Skin
        var customSkinPath: String?
        
        // Visualization window state
        var projectMPresetIndex: Int?
        
        // -- v2 fields (added for comprehensive state restoration) --
        
        // UI size mode (both modes)
        var uiScaleLevel: UIScaleLevel = .p100

        /// A free scale dragged between the levels (`WindowManager.freeUIScale`), over `uiScaleLevel`;
        /// nil when a level is in force. Only a family that `drawsPixelArt` has one.
        var uiFreeScale: Double?

        /// The rolled-up Classic windows and the height each goes back to
        /// (`WindowManager.classicFullHeights`); their frames are saved rolled up.
        var rolledUpWindows: [String: Double]?

        // Legacy double size mode (both modes)
        var isDoubleSize: Bool = false
        
        // Modern-family skin names
        var modernSkinName: String?
        var metalSkinName: String?
        var wmpSkinName: String?
        var wmpViewID: String?
        /// The face on screen, recorded only in Audion mode.
        var audionFaceName: String?
        
        // Audio output device
        var selectedOutputDeviceUID: String?
        
        // Library browser state
        var browserBrowseMode: Int?  // Raw value of LibraryBrowseMode
        
        // UI mode the state was saved in (used to skip frame restoration on mode mismatch)
        var uiMode: String?
        var savedInModernMode: Bool = false
        
        // Version for future compatibility
        var stateVersion: Int = 4
        
        // MARK: - Custom Decoding for Backward Compatibility
        
        enum CodingKeys: String, CodingKey {
            case isPlaylistVisible, isEqualizerVisible, isPlexBrowserVisible, isProjectMVisible, isSpectrumVisible, isAudioAnalysisVisible, isPeppyMeterVisible, isArtVisible, isNetworkMonitorVisible, isCavaVisible, isSonosVisible, isRipVisible, isLyricsVisible, isWaveformVisible, isEqualizerStudioVisible, isVizCubeVisible
            case mainWindowFrame, playlistWindowFrame, equalizerWindowFrame, plexBrowserWindowFrame, projectMWindowFrame, spectrumWindowFrame, audioAnalysisWindowFrame, peppyMeterWindowFrame, artWindowFrame, networkMonitorWindowFrame, cavaWindowFrame, sonosWindowFrame, ripWindowFrame, lyricsWindowFrame, waveformWindowFrame, equalizerStudioWindowFrame, soundEffectWindowFrames, isProjectMFullscreen
            case volume, balance, shuffleEnabled, repeatEnabled, gaplessPlaybackEnabled, volumeNormalizationEnabled
            case sweetFadeEnabled, sweetFadeDuration
            case eqEnabled, eqAutoEnabled, eqPreamp, eqBands, eqBandsByLayout
            case playlistTracks, playlistURLs, currentTrackIndex, playbackPosition, wasPlaying
            case timeDisplayMode, isAlwaysOnTop
            case customSkinPath
            case projectMPresetIndex
            // v2 fields
            case uiScaleLevel, uiFreeScale, rolledUpWindows, isDoubleSize, modernSkinName, metalSkinName, wmpSkinName, wmpViewID, audionFaceName, selectedOutputDeviceUID
            case browserBrowseMode, uiMode, savedInModernMode
            case winampModernSkinName, winampModernMainCanvas, wmpMainCanvas
            case stateVersion
        }

        var restoredUIMode: PlayerUIMode {
            AppStateManager.restoredUIMode(
                rawValue: uiMode,
                savedInModernMode: savedInModernMode
            )
        }
        
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            
            // Window visibility
            isPlaylistVisible = try container.decode(Bool.self, forKey: .isPlaylistVisible)
            isEqualizerVisible = try container.decode(Bool.self, forKey: .isEqualizerVisible)
            isPlexBrowserVisible = try container.decode(Bool.self, forKey: .isPlexBrowserVisible)
            isProjectMVisible = try container.decode(Bool.self, forKey: .isProjectMVisible)
            isSpectrumVisible = try container.decodeIfPresent(Bool.self, forKey: .isSpectrumVisible) ?? false
            isAudioAnalysisVisible = try container.decodeIfPresent(Bool.self, forKey: .isAudioAnalysisVisible) ?? false
            isPeppyMeterVisible = try container.decodeIfPresent(Bool.self, forKey: .isPeppyMeterVisible) ?? false
            isArtVisible = try container.decodeIfPresent(Bool.self, forKey: .isArtVisible) ?? false
            isNetworkMonitorVisible = try container.decodeIfPresent(Bool.self, forKey: .isNetworkMonitorVisible) ?? false
            isCavaVisible = try container.decodeIfPresent(Bool.self, forKey: .isCavaVisible) ?? false
            isSonosVisible = try container.decodeIfPresent(Bool.self, forKey: .isSonosVisible) ?? false
            isRipVisible = try container.decodeIfPresent(Bool.self, forKey: .isRipVisible) ?? false
            isLyricsVisible = try container.decodeIfPresent(Bool.self, forKey: .isLyricsVisible) ?? false
            isWaveformVisible = try container.decodeIfPresent(Bool.self, forKey: .isWaveformVisible) ?? false
            isEqualizerStudioVisible = try container.decodeIfPresent(Bool.self, forKey: .isEqualizerStudioVisible) ?? false
            isVizCubeVisible = try container.decodeIfPresent(Bool.self, forKey: .isVizCubeVisible) ?? false
            
            // Window frames
            mainWindowFrame = try container.decodeIfPresent(String.self, forKey: .mainWindowFrame)
            // Absent in every state written before this key existed, which is read as "we do not know
            // which skin that frame came from" — the safe answer, since it makes the size fall back
            // to the skin's own.
            winampModernSkinName = try container.decodeIfPresent(String.self, forKey: .winampModernSkinName)
            winampModernMainCanvas = try container.decodeIfPresent(String.self, forKey: .winampModernMainCanvas)
            wmpMainCanvas = try container.decodeIfPresent(String.self, forKey: .wmpMainCanvas)
            playlistWindowFrame = try container.decodeIfPresent(String.self, forKey: .playlistWindowFrame)
            equalizerWindowFrame = try container.decodeIfPresent(String.self, forKey: .equalizerWindowFrame)
            plexBrowserWindowFrame = try container.decodeIfPresent(String.self, forKey: .plexBrowserWindowFrame)
            projectMWindowFrame = try container.decodeIfPresent(String.self, forKey: .projectMWindowFrame)
            spectrumWindowFrame = try container.decodeIfPresent(String.self, forKey: .spectrumWindowFrame)
            audioAnalysisWindowFrame = try container.decodeIfPresent(String.self, forKey: .audioAnalysisWindowFrame)
            peppyMeterWindowFrame = try container.decodeIfPresent(String.self, forKey: .peppyMeterWindowFrame)
            artWindowFrame = try container.decodeIfPresent(String.self, forKey: .artWindowFrame)
            networkMonitorWindowFrame = try container.decodeIfPresent(String.self, forKey: .networkMonitorWindowFrame)
            cavaWindowFrame = try container.decodeIfPresent(String.self, forKey: .cavaWindowFrame)
            sonosWindowFrame = try container.decodeIfPresent(String.self, forKey: .sonosWindowFrame)
            ripWindowFrame = try container.decodeIfPresent(String.self, forKey: .ripWindowFrame)
            lyricsWindowFrame = try container.decodeIfPresent(String.self, forKey: .lyricsWindowFrame)
            waveformWindowFrame = try container.decodeIfPresent(String.self, forKey: .waveformWindowFrame)
            equalizerStudioWindowFrame = try container.decodeIfPresent(String.self, forKey: .equalizerStudioWindowFrame)
            soundEffectWindowFrames = try container.decodeIfPresent([String: String].self, forKey: .soundEffectWindowFrames)
            isProjectMFullscreen = try container.decodeIfPresent(Bool.self, forKey: .isProjectMFullscreen) ?? false
            
            // Audio settings
            volume = try container.decode(Float.self, forKey: .volume)
            balance = try container.decode(Float.self, forKey: .balance)
            shuffleEnabled = try container.decode(Bool.self, forKey: .shuffleEnabled)
            repeatEnabled = try container.decode(Bool.self, forKey: .repeatEnabled)
            gaplessPlaybackEnabled = try container.decode(Bool.self, forKey: .gaplessPlaybackEnabled)
            volumeNormalizationEnabled = try container.decode(Bool.self, forKey: .volumeNormalizationEnabled)
            
            // Sweet Fades - use defaults for backward compatibility with older saved states
            sweetFadeEnabled = try container.decodeIfPresent(Bool.self, forKey: .sweetFadeEnabled) ?? false
            sweetFadeDuration = try container.decodeIfPresent(Double.self, forKey: .sweetFadeDuration) ?? 5.0
            
            // EQ settings
            eqEnabled = try container.decode(Bool.self, forKey: .eqEnabled)
            eqAutoEnabled = try container.decodeIfPresent(Bool.self, forKey: .eqAutoEnabled) ?? false
            eqPreamp = try container.decode(Float.self, forKey: .eqPreamp)
            let activeBands = try container.decode([Float].self, forKey: .eqBands)
            eqBands = activeBands
            // States written before each layout kept its own curve carry only the active one.
            eqBandsByLayout = try container.decodeIfPresent([String: [Float]].self, forKey: .eqBandsByLayout)
                ?? EQConfiguration.persistedLayout(forBandCount: activeBands.count).map { [$0.name: activeBands] }
                ?? [:]
            
            // Playback state - try new format first, fall back to legacy
            if let tracks = try container.decodeIfPresent([SavedTrack].self, forKey: .playlistTracks) {
                playlistTracks = tracks
            } else if let urls = try container.decodeIfPresent([String].self, forKey: .playlistURLs) {
                // Convert legacy URLs to SavedTrack
                playlistTracks = urls.map { url in
                    SavedTrack(localURL: url, title: URL(string: url)?.lastPathComponent ?? "Unknown")
                }
            } else {
                playlistTracks = []
            }
            playlistURLs = nil  // Legacy field, not used anymore
            currentTrackIndex = try container.decode(Int.self, forKey: .currentTrackIndex)
            playbackPosition = try container.decode(Double.self, forKey: .playbackPosition)
            wasPlaying = try container.decode(Bool.self, forKey: .wasPlaying)
            
            // UI preferences
            timeDisplayMode = try container.decode(String.self, forKey: .timeDisplayMode)
            isAlwaysOnTop = try container.decode(Bool.self, forKey: .isAlwaysOnTop)
            
            // Skin
            customSkinPath = try container.decodeIfPresent(String.self, forKey: .customSkinPath)
            // baseSkinIndex from older saved states is silently ignored (base skins no longer bundled)
            
            // Visualization window state - nil/default for backward compatibility with older saved states
            projectMPresetIndex = try container.decodeIfPresent(Int.self, forKey: .projectMPresetIndex)
            
            // v2 fields - all use decodeIfPresent for backward compatibility
            let legacyDoubleSize = try container.decodeIfPresent(Bool.self, forKey: .isDoubleSize) ?? false
            let decodedScaleLevel = try container.decodeIfPresent(String.self, forKey: .uiScaleLevel)
                .flatMap(UIScaleLevel.init(storedRawValue:))
                ?? (legacyDoubleSize ? .p150 : .p100)
            uiScaleLevel = decodedScaleLevel
            uiFreeScale = try container.decodeIfPresent(Double.self, forKey: .uiFreeScale)
            rolledUpWindows = try container.decodeIfPresent([String: Double].self, forKey: .rolledUpWindows)
            isDoubleSize = decodedScaleLevel.legacyDoubleSizeFlag
            modernSkinName = try container.decodeIfPresent(String.self, forKey: .modernSkinName)
            metalSkinName = try container.decodeIfPresent(String.self, forKey: .metalSkinName)
            wmpSkinName = try container.decodeIfPresent(String.self, forKey: .wmpSkinName)
            wmpViewID = try container.decodeIfPresent(String.self, forKey: .wmpViewID)
            audionFaceName = try container.decodeIfPresent(String.self, forKey: .audionFaceName)
            selectedOutputDeviceUID = try container.decodeIfPresent(String.self, forKey: .selectedOutputDeviceUID)
            browserBrowseMode = try container.decodeIfPresent(Int.self, forKey: .browserBrowseMode)
            uiMode = try container.decodeIfPresent(String.self, forKey: .uiMode)
            savedInModernMode = try container.decodeIfPresent(Bool.self, forKey: .savedInModernMode) ?? false
            
            // Version
            stateVersion = try container.decodeIfPresent(Int.self, forKey: .stateVersion) ?? 1
        }
        
        /// The canvas a `.wal` main window of `frameSize` showed. A state that recorded none has only
        /// the frame, at the user's UI Size. One the skin had raised (`setUIScaleLevelForSkin`) went
        /// unrecorded, so such a state can open too large once.
        func winampModernCanvas(frameSize: NSSize) -> NSSize {
            canvas(recorded: winampModernMainCanvas, frameSize: frameSize)
        }

        /// The Media Player main window `frame` at the skin's own size, its top-left kept: the skin is laid
        /// out at the size it is restored to, and UI Size is applied over that.
        func wmpRestoredFrame(_ frame: NSRect) -> NSRect {
            let size = canvas(recorded: wmpMainCanvas, frameSize: frame.size)
            return NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
        }

        private func canvas(recorded: String?, frameSize: NSSize) -> NSSize {
            if let recorded { return NSSizeFromString(recorded) }
            let scale = uiScaleLevel.scaleFactor
            return NSSize(width: (frameSize.width / scale).rounded(), height: (frameSize.height / scale).rounded())
        }

        // Standard memberwise initializer for saving state
        init(
            isPlaylistVisible: Bool,
            isEqualizerVisible: Bool,
            isPlexBrowserVisible: Bool,
            isProjectMVisible: Bool,
            mainWindowFrame: String?,
            playlistWindowFrame: String?,
            equalizerWindowFrame: String?,
            plexBrowserWindowFrame: String?,
            projectMWindowFrame: String?,
            isProjectMFullscreen: Bool = false,
            volume: Float,
            balance: Float,
            shuffleEnabled: Bool,
            repeatEnabled: Bool,
            gaplessPlaybackEnabled: Bool,
            volumeNormalizationEnabled: Bool,
            sweetFadeEnabled: Bool,
            sweetFadeDuration: Double,
            eqEnabled: Bool,
            eqAutoEnabled: Bool,
            eqPreamp: Float,
            eqBands: [Float],
            eqBandsByLayout: [String: [Float]],
            playlistTracks: [SavedTrack],
            currentTrackIndex: Int,
            playbackPosition: Double,
            wasPlaying: Bool,
            timeDisplayMode: String,
            isAlwaysOnTop: Bool,
            customSkinPath: String? = nil,
            projectMPresetIndex: Int? = nil,
            uiScaleLevel: UIScaleLevel = .p100,
            uiFreeScale: Double? = nil,
            isDoubleSize: Bool = false,
            modernSkinName: String? = nil,
            metalSkinName: String? = nil,
            wmpSkinName: String? = nil,
            wmpViewID: String? = nil,
            audionFaceName: String? = nil,
            selectedOutputDeviceUID: String? = nil,
            browserBrowseMode: Int? = nil,
            uiMode: String? = nil,
            savedInModernMode: Bool = false,
            winampModernSkinName: String? = nil,
            stateVersion: Int = 4
        ) {
            self.isPlaylistVisible = isPlaylistVisible
            self.isEqualizerVisible = isEqualizerVisible
            self.isPlexBrowserVisible = isPlexBrowserVisible
            self.isProjectMVisible = isProjectMVisible
            self.mainWindowFrame = mainWindowFrame
            self.winampModernSkinName = winampModernSkinName
            self.playlistWindowFrame = playlistWindowFrame
            self.equalizerWindowFrame = equalizerWindowFrame
            self.plexBrowserWindowFrame = plexBrowserWindowFrame
            self.projectMWindowFrame = projectMWindowFrame
            self.isProjectMFullscreen = isProjectMFullscreen
            self.volume = volume
            self.balance = balance
            self.shuffleEnabled = shuffleEnabled
            self.repeatEnabled = repeatEnabled
            self.gaplessPlaybackEnabled = gaplessPlaybackEnabled
            self.volumeNormalizationEnabled = volumeNormalizationEnabled
            self.sweetFadeEnabled = sweetFadeEnabled
            self.sweetFadeDuration = sweetFadeDuration
            self.eqEnabled = eqEnabled
            self.eqAutoEnabled = eqAutoEnabled
            self.eqPreamp = eqPreamp
            self.eqBands = eqBands
            self.eqBandsByLayout = eqBandsByLayout
            self.playlistTracks = playlistTracks
            self.playlistURLs = nil  // Legacy, not used
            self.currentTrackIndex = currentTrackIndex
            self.playbackPosition = playbackPosition
            self.wasPlaying = wasPlaying
            self.timeDisplayMode = timeDisplayMode
            self.isAlwaysOnTop = isAlwaysOnTop
            self.customSkinPath = customSkinPath
            self.projectMPresetIndex = projectMPresetIndex
            let effectiveScaleLevel = uiScaleLevel == .p100 && isDoubleSize ? UIScaleLevel.p150 : uiScaleLevel
            self.uiScaleLevel = effectiveScaleLevel
            self.uiFreeScale = uiFreeScale
            self.isDoubleSize = effectiveScaleLevel.legacyDoubleSizeFlag
            self.modernSkinName = modernSkinName
            self.metalSkinName = metalSkinName
            self.wmpSkinName = wmpSkinName
            self.wmpViewID = wmpViewID
            self.audionFaceName = audionFaceName
            self.selectedOutputDeviceUID = selectedOutputDeviceUID
            self.browserBrowseMode = browserBrowseMode
            self.uiMode = uiMode
            self.savedInModernMode = savedInModernMode
            self.stateVersion = stateVersion
        }
    }
    
    // MARK: - Properties
    
    /// Whether the "Remember State" feature is enabled
    var isEnabled: Bool {
        get {
            UserDefaults.standard.bool(forKey: Keys.rememberStateEnabled)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.rememberStateEnabled)
            NSLog("AppStateManager: Remember State %@", newValue ? "enabled" : "disabled")
        }
    }

    var hasSavedState: Bool {
        UserDefaults.standard.data(forKey: Keys.savedAppState) != nil
    }
    
    // MARK: - Initialization
    
    private init() {
        // On by default: a player that forgets its EQ and playlist on every quit reads as broken.
        // An explicit choice in the menu still wins over this registered default.
        UserDefaults.standard.register(defaults: [
            Keys.rememberStateEnabled: true
        ])
    }

    // MARK: - Autosave

    private var autosaveTimer: Timer?

    /// Quitting is not the only way the app ends: a dead battery, a crash or a force quit never
    /// reach `applicationWillTerminate`. Save periodically and before the machine sleeps, so the
    /// session survives those too. The launch starts it once both restores have applied — never
    /// earlier, or it overwrites the saved session with the empty one the app starts with.
    func startAutosave() {
        guard autosaveTimer == nil else { return }
        autosaveTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.saveState()
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.willPowerOffNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.saveStateAndWait()
            }
        }
    }

    // MARK: - Save State

    /// Encodes, compares and writes the saved state, so none of it runs on the main thread.
    private let saveQueue = DispatchQueue(label: "AppStateManager.save", qos: .utility)
    /// The last state written. Read and written only on `saveQueue`.
    private var lastSavedStateData: Data?

    /// Save the current application state. Only capturing it runs here, on the main thread, and
    /// that costs the same however long the playlist is; turning the playlist into `SavedTrack`s,
    /// encoding and writing happen on `saveQueue`. Writes, and logs, only when the state changed
    /// since the last save, so idle autosave ticks write nothing.
    func saveState() {
        guard isEnabled else { return }

        let wm = WindowManager.shared
        let engine = wm.audioEngine

        func visibility(_ key: String, _ current: Bool) -> Bool {
            wm.visibilityForStateSaving(key, current: current)
        }
        
        // Capture browser browse mode from the active browser window (if visible)
        var browserBrowseMode: Int? = nil
        if visibility("plexBrowser", wm.isPlexBrowserVisible) {
            browserBrowseMode = wm.plexBrowserBrowseMode
        }
        
        // Copies of value-type arrays: O(1) here, and safe to read on `saveQueue`.
        let playlist = engine.playlist
        let radioStations = RadioManager.shared.stations
        let eqGains = engine.canonicalGains

        // Capture window visibility
        var state = AppState(
            // Window visibility
            isPlaylistVisible: visibility("playlist", wm.isPlaylistVisible),
            isEqualizerVisible: visibility("equalizer", wm.isEqualizerVisible),
            isPlexBrowserVisible: visibility("plexBrowser", wm.isPlexBrowserVisible),
            isProjectMVisible: visibility("projectM", wm.isProjectMVisible),
            
            // Window frames
            mainWindowFrame: wm.mainWindowController?.window.map { NSStringFromRect($0.frame) },
            playlistWindowFrame: wm.playlistWindowController?.window.map { NSStringFromRect($0.frame) },
            equalizerWindowFrame: wm.equalizerWindowController?.window.map { NSStringFromRect($0.frame) },
            plexBrowserWindowFrame: wm.plexBrowserFrameForPersistence.map { NSStringFromRect($0) },
            // Don't save frame when fullscreen (it would be screen bounds)
            projectMWindowFrame: wm.isProjectMVisible && !wm.isProjectMFullscreen ? wm.projectMWindowFrame.map { NSStringFromRect($0) } : nil,
            isProjectMFullscreen: wm.isProjectMFullscreen,
            
            // Audio settings
            volume: engine.volume,
            balance: engine.balance,
            shuffleEnabled: engine.shuffleEnabled,
            repeatEnabled: engine.repeatEnabled,
            gaplessPlaybackEnabled: engine.gaplessPlaybackEnabled,
            volumeNormalizationEnabled: engine.volumeNormalizationEnabled,
            
            // Sweet Fades settings
            sweetFadeEnabled: engine.sweetFadeEnabled,
            sweetFadeDuration: engine.sweetFadeDuration,
            
            // EQ settings
            eqEnabled: engine.isEQEnabled(),
            eqAutoEnabled: UserDefaults.standard.bool(forKey: "EQAutoEnabled"),
            eqPreamp: engine.getPreamp(),
            eqBands: eqGains[engine.eqConfiguration.name] ?? [],
            eqBandsByLayout: eqGains,

            // Playback state - save all tracks with metadata for restoration,
            // but do not save the selected/current track. Setting the index to -1
            // keeps startup from loading a track solely because state was restored.
            // Filled from `playlist` on `saveQueue`.
            playlistTracks: [],
            currentTrackIndex: -1,
            playbackPosition: 0,
            wasPlaying: false,
            
            // UI preferences
            timeDisplayMode: wm.timeDisplayMode.rawValue,
            isAlwaysOnTop: wm.isAlwaysOnTop,
            
            // Skin - save path if using a custom skin
            customSkinPath: getCustomSkinPath(),
            
            // Visualization window state
            projectMPresetIndex: wm.visualizationPresetIndex,
            
            // v2 fields
            // The user's level: one a `.wal` skin asked for is the skin's, and dies with it (B238).
            uiScaleLevel: wm.userUIScaleLevel,
            uiFreeScale: wm.freeUIScale.map(Double.init),
            isDoubleSize: wm.userUIScaleLevel != .p100,
            modernSkinName: UserDefaults.standard.string(forKey: ModernSkinFamily.modern.skinNameKey),
            metalSkinName: UserDefaults.standard.string(forKey: ModernSkinFamily.metal.skinNameKey),
            wmpSkinName: wm.uiMode == .wmp
                ? WMPSkinImporter().selection.name : nil,
            wmpViewID: wm.uiMode == .wmp
                ? UserDefaults.standard.string(forKey: WMPSkinImporter.selectedViewIDKey) : nil,
            audionFaceName: wm.uiMode == .audion ? AudionFaceImporter().selection.name : nil,
            selectedOutputDeviceUID: UserDefaults.standard.string(forKey: "selectedOutputDeviceUID"),
            browserBrowseMode: browserBrowseMode,
            uiMode: wm.uiMode.rawValue,
            savedInModernMode: wm.uiMode.usesModernControllers,
            // Which skin `mainWindowFrame` above belongs to. Recorded only in `winampModern` mode,
            // where the window's size is the skin's rather than the app's. The skin on screen, not the
            // stored selection: a stale key loads the bundled default, and a debug launch can load
            // another skin entirely.
            winampModernSkinName: (wm.mainWindowController as? WinampModernMainWindowController)?.loadedSkinName
        )
        state.winampModernMainCanvas = (wm.mainWindowController as? WinampModernMainWindowController)?
            .mainWindowSize(atScale: 1).map(NSStringFromSize)
        state.wmpMainCanvas = (wm.mainWindowController as? WMPMainWindowController)?
            .mainWindowSize(atScale: 1).map(NSStringFromSize)
        for feature in WindowManager.CenterStackFeature.allCases {
            state[keyPath: feature.savedVisibility] =
                wm.visibilityForStateSaving(feature, current: wm.isCenterStackWindowVisible(feature))
            state[keyPath: feature.savedFrame] = wm.centerStackWindow(feature).map { NSStringFromRect($0.frame) }
        }
        state.isEqualizerStudioVisible = wm.isEqualizerStudioVisible
        state.isVizCubeVisible = VizCubeWindowController.isWantedOpen
        state.rolledUpWindows = wm.rolledUpWindowsForSaving
        state.equalizerStudioWindowFrame = wm.equalizerStudioWindowFrame.map { NSStringFromRect($0) }
        state.soundEffectWindowFrames = SoundEffectWindowController.savedFrames

        saveQueue.async { [self, state] in
            var state = state
            state.playlistTracks = playlist.map { SavedTrack.from($0, radioStations: radioStations) }
            write(state)
        }
    }

    /// `saveState`, returning only once the write is done — for quit, sleep and power-off, after
    /// which the process may not run again.
    func saveStateAndWait() {
        saveState()
        saveQueue.sync {}
    }

    /// Encode and store `state` unless it is what was last stored. Runs on `saveQueue`.
    private func write(_ state: AppState) {
        dispatchPrecondition(condition: .onQueue(saveQueue))
        do {
            let encoder = JSONEncoder()
            // Dictionary keys otherwise encode in an unstable order, defeating the change check.
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(state)
            if data == lastSavedStateData { return }
            UserDefaults.standard.set(data, forKey: Keys.savedAppState)
            lastSavedStateData = data
            NSLog("AppStateManager: Saved state - playlist: %d tracks, trackIndex: %d, position: %.1fs, volume: %.2f, doubleSize: %d",
                  state.playlistTracks.count, state.currentTrackIndex, state.playbackPosition, state.volume, state.isDoubleSize ? 1 : 0)
        } catch {
            NSLog("AppStateManager: Failed to save state: %@", error.localizedDescription)
        }
    }
    
    // MARK: - Restore State
    
    /// Restore the previously saved application state
    /// Call this after windows are created but before showing them
    /// - Returns: true if state was restored (has playlist), false otherwise
    @discardableResult
    func restoreState() -> Bool {
        guard isEnabled else {
            NSLog("AppStateManager: Remember State disabled, skipping restore")
            return false
        }
        
        guard let data = UserDefaults.standard.data(forKey: Keys.savedAppState) else {
            NSLog("AppStateManager: No saved state found")
            return false
        }
        
        do {
            let decoder = JSONDecoder()
            let state = try decoder.decode(AppState.self, from: data)
            let hasPlaylist = !state.playlistTracks.isEmpty
            applyState(state)
            return hasPlaylist
        } catch {
            NSLog("AppStateManager: Failed to restore state: %@", error.localizedDescription)
            return false
        }
    }
    
    /// Restore only settings state (skin, volume, EQ, windows)
    /// Called early in launch before playlist state is restored
    func restoreSettingsState(completion: (() -> Void)? = nil) {
        guard isEnabled else {
            NSLog("AppStateManager: Remember State disabled, skipping settings restore")
            DispatchQueue.main.async { completion?() }
            return
        }
        
        guard let data = UserDefaults.standard.data(forKey: Keys.savedAppState) else {
            NSLog("AppStateManager: No saved state found for settings restore")
            DispatchQueue.main.async { completion?() }
            return
        }
        
        do {
            let decoder = JSONDecoder()
            let state = try decoder.decode(AppState.self, from: data)
            applySettingsState(state, completion: completion)
        } catch {
            NSLog("AppStateManager: Failed to restore settings state: %@", error.localizedDescription)
            DispatchQueue.main.async { completion?() }
        }
    }
    
    /// Restore only playlist state (tracks, position, playback)
    func restorePlaylistState() {
        guard isEnabled else {
            NSLog("AppStateManager: Remember State disabled, skipping playlist restore")
            return
        }
        
        guard let data = UserDefaults.standard.data(forKey: Keys.savedAppState) else {
            NSLog("AppStateManager: No saved state found for playlist restore")
            return
        }
        
        do {
            let decoder = JSONDecoder()
            let state = try decoder.decode(AppState.self, from: data)
            applyPlaylistState(state)
        } catch {
            NSLog("AppStateManager: Failed to restore playlist state: %@", error.localizedDescription)
        }
    }

    /// Apply settings state (skin, volume, EQ, windows) - no playlist
    private func applySettingsState(_ state: AppState, completion: (() -> Void)? = nil) {
        let wm = WindowManager.shared
        // The session never switches the UI mode or a family's skin selection. Those preferences
        // (or a `-uiMode` launch argument) already chose them, and each is written on every change;
        // the session's copy can be older — a run under `-rememberStateEnabled NO`, or a crash
        // inside the autosave interval, changes them without saving the session — and restoring it
        // would undo the change. The session still records them for older builds.
        let runningMode = wm.uiMode
        let engine = wm.audioEngine

        NSLog("AppStateManager: Restoring settings state - volume: %.2f", state.volume)
        
        // Restore audio settings
        engine.volume = state.volume
        engine.balance = state.balance
        engine.shuffleEnabled = state.shuffleEnabled
        engine.repeatEnabled = state.repeatEnabled
        engine.gaplessPlaybackEnabled = state.gaplessPlaybackEnabled
        engine.volumeNormalizationEnabled = state.volumeNormalizationEnabled
        
        // Restore Sweet Fades settings
        engine.sweetFadeEnabled = state.sweetFadeEnabled
        engine.sweetFadeDuration = state.sweetFadeDuration
        
        // Restore EQ settings
        engine.setEQEnabled(state.eqEnabled)
        UserDefaults.standard.set(state.eqAutoEnabled, forKey: "EQAutoEnabled")
        engine.setPreamp(state.eqPreamp)
        engine.restoreEQGains(state.eqBandsByLayout)

        // Restore UI preferences
        if let mode = TimeDisplayMode(rawValue: state.timeDisplayMode) {
            wm.timeDisplayMode = mode
        }
        NSLog("AppStateManager: Restoring isAlwaysOnTop = %d", state.isAlwaysOnTop ? 1 : 0)
        wm.isAlwaysOnTop = state.isAlwaysOnTop
        
        // Restore the classic skin only while running the classic UI. Loading it in
        // modern mode applies classic visualization defaults and couples the two
        // otherwise-independent skin systems.
        if runningMode.controllerFamily == .classic, let skinPath = state.customSkinPath {
            let skinURL = URL(fileURLWithPath: skinPath)
            if FileManager.default.fileExists(atPath: skinPath) {
                wm.restoreClassicSkin(from: skinURL)
            }
        }
        
        if let family = runningMode.modernSkinFamily {
            ModernSkinEngine.shared.loadPreferredSkin(for: family)
        }
        if runningMode == .wmp {
            (wm.mainWindowController as? WMPMainWindowController)?.reloadSelectedSkin()
        }
        (wm.mainWindowController as? any SkinFileMainWindow)?.reloadSelectedSkin()
        
        // Restore audio output device
        if let deviceUID = state.selectedOutputDeviceUID {
            UserDefaults.standard.set(deviceUID, forKey: "selectedOutputDeviceUID")
        }

        // Check whether the saved state's exact UI mode matches the current mode.
        // Modern and Metal share controller families but still have incompatible geometry,
        // so a mismatch skips both window-frame and UI Size restoration.
        let savedMode = state.restoredUIMode
        let modeMatches = Self.shouldRestoreGeometry(
            savedMode: savedMode,
            runningMode: runningMode
        )
        if !modeMatches {
            NSLog("AppStateManager: UI mode changed (saved=%@, current=%@) - skipping window frame restoration",
                  savedMode.displayName,
                  runningMode.displayName)
        }
        
        // Every saved frame is decoded here, before any of it is applied, because the correction
        // below has to see the main window and all of its sub-windows *together*: the session was
        // docked as a unit and only a single shared offset brings it back as one. Only pass saved
        // frames if the UI mode matches; otherwise use nil (default positions).
        var savedFrames: [String: NSRect] = [:]
        var closedKeys = Set<String>()
        if modeMatches {
            let sources: [(String, String?, Bool)] = [
                ("main", state.mainWindowFrame, true),
                ("playlist", state.playlistWindowFrame, state.isPlaylistVisible),
                ("equalizer", state.equalizerWindowFrame, state.isEqualizerVisible),
                ("browser", state.plexBrowserWindowFrame, state.isPlexBrowserVisible),
                ("projectM", state.projectMWindowFrame, state.isProjectMVisible),
                ("equalizerStudio", state.equalizerStudioWindowFrame, state.isEqualizerStudioVisible)
            ] + WindowManager.CenterStackFeature.allCases.map {
                ($0.stateKey, state[keyPath: $0.savedFrame], state[keyPath: $0.savedVisibility])
            }
            for (key, string, isOpen) in sources {
                guard let rect = string.flatMap({ NSRectFromString($0) }), rect != .zero else { continue }
                savedFrames[key] = rect
                if !isOpen { closedKeys.insert(key) }
            }
        }

        // Every family. Only a session with a window whose top-left corner is off every screen is
        // touched, so a window parked mostly past an edge is restored verbatim.
        let restoredFrames = Self.correctedRestoredFrames(savedFrames,
                                                          screens: Self.currentScreenFrames(),
                                                          closed: closedKeys)
        if restoredFrames != savedFrames {
            NSLog("AppStateManager: restored session was off screen — corrected %d frame(s)",
                  restoredFrames.filter { savedFrames[$0.key] != $0.value }.count)
        }

        // Restore window frames (only if mode matches)
        if modeMatches {
            wm.restoreRolledUpWindows(state.rolledUpWindows)
            restoreWindowFrames(state, correctedMainFrame: restoredFrames["main"])
        }
        
        // Restore window visibility (after a short delay to ensure proper positioning)
        // Parse frames before the closure to avoid capturing state
        let playlistFrame = restoredFrames["playlist"]
        let equalizerFrame = restoredFrames["equalizer"]
        let browserFrame = restoredFrames["browser"]
        let projectMFrame = restoredFrames["projectM"]
        let projectMPresetIndex = state.projectMPresetIndex
        let visualizationEngineType = UserDefaults.standard.string(forKey: "visualizationEngineType")
            .flatMap(VisualizationType.init(rawValue:)) ?? .projectM
        let projectMFullscreen = state.isProjectMFullscreen
        let savedBrowseMode = state.browserBrowseMode
        let savedScaleLevel = modeMatches ? state.uiScaleLevel : .p100
        let savedFreeScale = modeMatches ? state.uiFreeScale : nil
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            // Restore UI size BEFORE showing sub-windows so applyDoubleSize
            // doesn't re-scale frames that are already at their saved sizes.
            // At this point only the main window is visible, so applyDoubleSize
            // correctly updates its minSize/frame without touching sub-window heights.
            // A mode switch can land during the delay: an AIMP-only step is clamped to what the live family offers.
            let scaleLevel = savedScaleLevel.offered(by: wm.uiMode.controllerFamily)
            if scaleLevel != .p100 {
                wm.uiScaleLevel = scaleLevel
                NSLog("AppStateManager: Restored UI scale level: %@", scaleLevel.rawValue)
            }
            // A free scale goes on top of the level, before the sub-windows show, for the same
            // reason; `setFreeUIScale` ignores it in a family without one. A mode switch during the
            // delay drops it, as a switch drops a live one.
            if let savedFreeScale, wm.uiMode == savedMode {
                wm.setFreeUIScale(CGFloat(savedFreeScale), settle: true)
            }
            
            if state.isEqualizerVisible {
                wm.showEqualizer(at: equalizerFrame)
            }
            if state.isPlaylistVisible {
                wm.showPlaylist(at: playlistFrame)
            }
            for feature in WindowManager.CenterStackFeature.allCases where state[keyPath: feature.savedVisibility] {
                wm.centerStackFeatureWindow(feature).show(restoredFrames[feature.stateKey])
            }
            if state.isPlexBrowserVisible {
                wm.showPlexBrowser(at: browserFrame)

                // Restore browse mode after the browser window is shown and view is ready
                if let browseMode = savedBrowseMode {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        // A skin still holding the library open (AIMP, until it loads) holds the mode
                        // with it, after the held open.
                        let restore = {
                            wm.plexBrowserBrowseMode = browseMode
                            NSLog("AppStateManager: Restored browser browse mode: %d", browseMode)
                        }
                        if wm.skinSurfaceRouter?.deferUntilSkinLoads(.library, restore) != true { restore() }
                    }
                }
            } else {
                // Library was closed at quit: seed the remembered frame so the next open
                // reuses the saved position instead of the default right-of-stack layout.
                wm.seedPlexBrowserFrame(browserFrame)
            }
            if state.isEqualizerStudioVisible {
                wm.showEqualizerStudio(at: restoredFrames["equalizerStudio"])
            }
            SoundEffectWindowController.restore(state.soundEffectWindowFrames ?? [:])
            if state.isProjectMVisible {
                wm.showProjectM(at: projectMFrame)
                wm.switchVisualizationEngine(to: visualizationEngineType)
                NSLog("AppStateManager: Restored visualization engine: %@", visualizationEngineType.rawValue)
                
                // Restore fullscreen state BEFORE preset
                if projectMFullscreen {
                    wm.toggleProjectMFullscreen()
                }
                
                // Restore ProjectM preset after engine is initialized on render thread
                // The engine setup is deferred and takes ~200ms to complete
                if visualizationEngineType == .projectM, let presetIndex = projectMPresetIndex {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        wm.selectVisualizationPreset(at: presetIndex)
                        NSLog("AppStateManager: Restored ProjectM preset index: %d", presetIndex)
                    }
                }
            }
            // One-time self-heal for classic sessions affected by cross-mode frame contamination.
            self.repairClassicDockedStackWidthsIfNeeded()
            completion?()

            // One visualization window at a time: read live after the completion, so a visualization it or the
            // ProjectM restore above brought up (a `.wal` skin's AVS window) wins over a saved cube.
            if state.isVizCubeVisible && !wm.isProjectMVisible {
                VizCubeWindowController.show()
            }

            // Launch has settled: the player is at its restored frame, every sub-window the session
            // had open is up at its final size, and for `.wal` the completion above has run the
            // arrangement. This is the first and last moment the whole layout can be checked at
            // once — anything the frame correction could not anticipate (a skin clamping its own
            // size after the fact, a stack that grew when UI Size was restored) is caught here.
            wm.ensureAllWindowsOnScreen()
        }
        
        NSLog("AppStateManager: Settings state restored (eqAutoEnabled: %d, doubleSize: %d)", state.eqAutoEnabled ? 1 : 0, state.isDoubleSize ? 1 : 0)
    }
    
    /// Apply playlist state: populates the playlist preserving original order,
    /// selects the current track, and seeks to saved position.
    /// Streaming tracks start as placeholders (with saved metadata for display)
    /// and are filled in with the real tracks as async fetches complete.
    private func applyPlaylistState(_ state: AppState) {
        let wm = WindowManager.shared
        let engine = wm.audioEngine
        
        guard !state.playlistTracks.isEmpty else {
            NSLog("AppStateManager: No playlist to restore")
            return
        }
        
        NSLog("AppStateManager: Restoring playlist state - %d tracks, trackIndex: %d",
              state.playlistTracks.count, state.currentTrackIndex)
        
        // Build the complete track list in original order.
        // Local and radio tracks are fully resolved immediately.
        // Streaming tracks get placeholder Track objects carrying service IDs,
        // then those placeholders are filled in as async fetches complete.
        var allTracks: [Track] = []
        var skippedIndices: Set<Int> = []
        
        for (index, savedTrack) in state.playlistTracks.enumerated() {
            if savedTrack.isRadio, let urlString = savedTrack.radioURL, let url = URL(string: urlString) {
                // Radio track - create from saved URL and metadata
                let track = Track(
                    url: url,
                    title: savedTrack.radioStationName ?? savedTrack.title,
                    artist: savedTrack.artist,
                    album: savedTrack.album,
                    duration: savedTrack.duration,
                    isRadioOrigin: true
                )
                allTracks.append(track)
            } else if let urlString = savedTrack.localURL, let url = URL(string: urlString) {
                // Local file - verify it still exists
                if FileManager.default.fileExists(atPath: url.path) {
                    // Use saved metadata to avoid synchronous file I/O on the main thread.
                    // Re-reading each file via AVAudioFile/AVAsset on NAS volumes blocks
                    // applicationDidFinishLaunching for minutes with large playlists.
                    allTracks.append(Track(
                        url: url,
                        title: savedTrack.title,
                        artist: savedTrack.artist,
                        album: savedTrack.album,
                        duration: savedTrack.duration,
                        bitrate: savedTrack.bitrate,
                        sampleRate: savedTrack.sampleRate,
                        channels: savedTrack.channels,
                        // SavedTrack doesn't persist mediaType and this initializer defaults it
                        // to .audio, so re-derive it from the file extension (cheap, no file I/O)
                        // — otherwise restored local videos come back as audio and misroute to
                        // the audio engine (AVAudioFile fails to decode the video container).
                        mediaType: AudioFileValidator.isVideoFile(url: url) ? .video : .audio,
                        contentType: savedTrack.contentType,
                        isYouTubeOrigin: savedTrack.isYouTubeOrigin ?? false
                    ))
                } else {
                    // File no longer exists - add a placeholder that will display but won't play
                    NSLog("AppStateManager: Local file missing, skipping: %@", savedTrack.title)
                    skippedIndices.insert(index)
                    continue
                }
            } else if savedTrack.isPlex {
                // Plex track - create placeholder with saved metadata
                // Use about:blank as placeholder URL; will be filled in by async fetch
                let placeholder = Track(
                    url: URL(string: "about:blank")!,
                    title: savedTrack.title,
                    artist: savedTrack.artist,
                    album: savedTrack.album,
                    duration: savedTrack.duration,
                    plexRatingKey: savedTrack.plexRatingKey,
                    plexServerId: savedTrack.plexServerId,
                    contentType: savedTrack.contentType
                )
                allTracks.append(placeholder)
            } else if savedTrack.isSubsonic {
                let placeholder = Track(
                    url: URL(string: "about:blank")!,
                    title: savedTrack.title,
                    artist: savedTrack.artist,
                    album: savedTrack.album,
                    duration: savedTrack.duration,
                    subsonicId: savedTrack.subsonicId,
                    subsonicServerId: savedTrack.subsonicServerId,
                    contentType: savedTrack.contentType
                )
                allTracks.append(placeholder)
            } else if savedTrack.isJellyfin {
                let placeholder = Track(
                    url: URL(string: "about:blank")!,
                    title: savedTrack.title,
                    artist: savedTrack.artist,
                    album: savedTrack.album,
                    duration: savedTrack.duration,
                    jellyfinId: savedTrack.jellyfinId,
                    jellyfinServerId: savedTrack.jellyfinServerId,
                    contentType: savedTrack.contentType
                )
                allTracks.append(placeholder)
            } else if savedTrack.isEmby {
                let placeholder = Track(
                    url: URL(string: "about:blank")!,
                    title: savedTrack.title,
                    artist: savedTrack.artist,
                    album: savedTrack.album,
                    duration: savedTrack.duration,
                    embyId: savedTrack.embyId,
                    embyServerId: savedTrack.embyServerId,
                    contentType: savedTrack.contentType
                )
                allTracks.append(placeholder)
            } else {
                // Unknown type - skip
                skippedIndices.insert(index)
            }
        }
        
        // Set the full playlist at once, preserving original order
        engine.setPlaylistTracks(allTracks)
        NSLog("AppStateManager: Set playlist with %d tracks (%d skipped)", allTracks.count, skippedIndices.count)
        
        // Do not restore a current track. Even selecting a track for display updates
        // audioEngine.currentTrack, which causes observers like the waveform window
        // to load that song on startup.
        
        // Fetch streaming tracks asynchronously and fill in the placeholders
        let placeholders = allTracks.filter(\.isStreamingPlaceholder)
        let plexPlaceholders = placeholders.filter { $0.plexRatingKey != nil }
        let otherPlaceholders = placeholders.filter { $0.plexRatingKey == nil }
        if !otherPlaceholders.isEmpty {
            Task { await StreamingTrackResolver.resolveQueue(otherPlaceholders) { engine.fillPlaceholders($0) } }
        }
        // On their own, as taking up a Plex player needs only these and the other services take far longer.
        if !plexPlaceholders.isEmpty {
            Task {
                await StreamingTrackResolver.resolveQueue(plexPlaceholders) { engine.fillPlaceholders($0) }
                await CastManager.shared.rejoinPlexPlayer()
            }
        }
        
        NSLog("AppStateManager: Playlist state restoration initiated")
    }

    /// Apply the restored state to the app (full restore - used by restoreState())
    private func applyState(_ state: AppState) {
        // Apply settings first (skin, volume, EQ, windows, v2 fields)
        applySettingsState(state)
        
        // Then apply playlist state (tracks, position, current track)
        if !state.playlistTracks.isEmpty {
            applyPlaylistState(state)
        }
        
        NSLog("AppStateManager: State restored successfully")
    }
    
    /// Which main-window frame a restore should actually apply, given what was saved and which skin
    /// is now loaded.
    ///
    /// A `.wal` window's *size* is the skin's, not the app's: Big Bento Modern's main layout is
    /// 1536×878 and winampmodern566's is 354×280, and each declares its own resize range.
    /// `mainWindowFrame` is a single global key, so a size saved under one skin was being restored
    /// under the next — and because winampmodern566 declares `max=16384x16384`, the caller's clamp
    /// had nothing to catch. Its top-anchored titlebar and bottom-anchored player bar then sat at
    /// opposite ends of a near-fullscreen window, which reads on screen as the skin having come apart
    /// into two windows.
    ///
    /// Only the size is skin-specific. The **position** is the user's and restores either way, which
    /// is why a mismatch keeps the saved origin and substitutes the skin's own size — anchored at the
    /// same top-left, the corner Winamp anchors to.
    ///
    /// A state written before the skin name was recorded decodes as `nil`, which never matches a
    /// loaded skin, so old saved states fall back to the skin's own size — the safe direction.
    ///
    /// With no skin loaded the window is the error placeholder, whose size is its own at any UI Size.
    ///
    /// This runs before UI Size is restored, which then multiplies the canvas. So `savedCanvas` is what
    /// comes back, at the scale in force now: with the saved size taken verbatim, a window at 150%
    /// opened 1.5× larger at every launch.
    static func mainFrameForRestore(saved: NSRect, ownSize: NSSize, savedUnderSkin: String?,
                                    loadedSkin: String?, isWinampModern: Bool,
                                    savedCanvas: NSSize, currentScale: CGFloat) -> NSRect {
        guard isWinampModern else { return saved }
        let size: NSSize
        if let loadedSkin, savedUnderSkin == loadedSkin {
            size = NSSize(width: (savedCanvas.width * currentScale).rounded(),
                          height: (savedCanvas.height * currentScale).rounded())
        } else {
            size = ownSize
        }
        return NSRect(x: saved.minX, y: saved.maxY - size.height, width: size.width, height: size.height)
    }

    /// Every attached screen's visible frame, in the coordinate space saved frames are in.
    static func currentScreenFrames() -> [NSRect] {
        NSScreen.screens.map(\.visibleFrame)
    }

    /// Bring a whole restored session back onto the screen it is being restored onto.
    ///
    /// Restore used to validate a saved frame against the *skin's* min/max size and against nothing
    /// else. A resolution change, a resized Dock, or an unplugged monitor therefore stranded the
    /// entire session at coordinates that no longer exist, with no visible way back.
    ///
    /// The correction is computed over every frame **together**, and applied as one offset, because
    /// clamping window by window is what would destroy the docking: two windows flush against each
    /// other, clamped independently against the same edge, come back overlapping instead of touching.
    /// Only what one offset cannot save is then rescued on its own, accepting overlap.
    ///
    /// Nothing moves unless some frame fails `WindowPlacement.isReachable`, so a session whose
    /// windows are all reachable — parked ones included — comes back exactly as saved.
    ///
    /// `closed` names frames remembered for windows that will not open with the session. They are
    /// not part of the docked group, so each is corrected on its own and never moves an open one.
    static func correctedRestoredFrames(_ frames: [String: NSRect],
                                        screens: [NSRect],
                                        closed: Set<String> = []) -> [String: NSRect] {
        guard !screens.isEmpty, !frames.isEmpty else { return frames }
        if !closed.isEmpty {
            var corrected = correctedRestoredFrames(frames.filter { !closed.contains($0.key) }, screens: screens)
            for (key, frame) in frames where closed.contains(key) {
                corrected[key] = correctedRestoredFrames([key: frame], screens: screens)[key]
            }
            return corrected
        }

        let stranded = frames.values.contains { !WindowPlacement.isReachable($0, screens: screens) }
        guard stranded else { return frames }

        var union = frames.values.first!
        for frame in frames.values.dropFirst() { union = union.union(frame) }

        var corrected = frames
        if let host = WindowPlacement.hostScreen(for: union, screens: screens) {
            let offset = WindowPlacement.groupOffset(union: union, into: host)
            if offset != .zero {
                corrected = corrected.mapValues { $0.offsetBy(dx: offset.x, dy: offset.y) }
            }
        }

        // A cluster wider or taller than the screen cannot be saved by one offset — its far members
        // are still outside. Those, and only those, are moved individually.
        for (key, frame) in corrected where !WindowPlacement.isReachable(frame, screens: screens) {
            guard let host = WindowPlacement.hostScreen(for: frame, screens: screens) else { continue }
            corrected[key] = WindowPlacement.rescued(frame, into: host)
        }

        return corrected
    }

    /// Restore window frames from saved state
    /// Note: Only the main window frame is restored here since it exists at restore time.
    /// Playlist, EQ, Browser, and ProjectM frames are passed to their show methods
    /// in applyState() since those windows are created lazily.
    private func restoreWindowFrames(_ state: AppState, correctedMainFrame: NSRect? = nil) {
        let wm = WindowManager.shared
        
        // Main window exists at this point, so we can restore its frame directly
        if let frameString = state.mainWindowFrame,
           let controller = wm.mainWindowController as? WMPMainWindowController {
            // The session-wide correction, not the raw saved rect. It differs only in position, and
            // only when the session came back stranded — the size is still the skin's to decide,
            // inside `restoreFrame`.
            controller.restoreFrame(state.wmpRestoredFrame(correctedMainFrame ?? NSRectFromString(frameString)),
                                    skinName: state.wmpSkinName, viewID: state.wmpViewID)
        } else if let frameString = state.mainWindowFrame,
                  let controller = wm.mainWindowController as? any SkinFileMainWindow {
            // The face or skin decides the size; the saved frame places its top-left.
            controller.restoreFrame(correctedMainFrame ?? NSRectFromString(frameString))
        } else if let frameString = state.mainWindowFrame,
           let controller = wm.mainWindowController,
           let window = controller.window {
            // `correctedMainFrame` is the saved rect after the whole-session on-screen correction;
            // it differs only in position, and only when the session came back stranded.
            let stored = correctedMainFrame ?? NSRectFromString(frameString)
            if stored != .zero {
                let isWinampModern = wm.uiMode == .winampModern
                let walController = controller as? WinampModernMainWindowController
                let loadedSkin = walController?.loadedSkinName
                // The skin has already sized this window to its own layout by now, so its current
                // size is the one to keep when the saved frame belongs to a different skin.
                let saved = Self.mainFrameForRestore(saved: stored,
                                                     ownSize: window.frame.size,
                                                     savedUnderSkin: state.winampModernSkinName,
                                                     loadedSkin: loadedSkin,
                                                     isWinampModern: isWinampModern,
                                                     savedCanvas: state.winampModernCanvas(frameSize: stored.size),
                                                     currentScale: walController?.skinScale ?? 1)
                if saved != stored {
                    NSLog("AppStateManager: main frame %@ saved under skin %@ restores as %@ under %@",
                          NSStringFromRect(stored), state.winampModernSkinName ?? "(unknown)",
                          NSStringFromRect(saved), loadedSkin ?? "(none)")
                }
                // Restoring verbatim is what brought a 500×500 `.wal` window back as 376×182 (R1):
                // the saved frame is honoured for position, but the window that owns it decides which
                // sizes it can actually render.
                var frame = controller.clampRestoredFrame(saved)
                if frame != saved {
                    NSLog("AppStateManager: clamped restored main frame %@ → %@",
                          NSStringFromRect(saved), NSStringFromRect(frame))
                }
                // A saved *size* the skin has to resize to be legal was never a size this skin had.
                //
                // `mainFrameForRestore` above only distrusts a frame saved under a **different**
                // skin. A frame saved under this same skin in a session where it failed to load is
                // trusted instead — and it is self-perpetuating, because restoring it is what the
                // next save records. cPro2 Dark Aluminum graded "did not load" until B93, so every
                // frame it ever saved is the unskinned 275×116 default; the skin sized its window to
                // 800×600 on load and this restore put it back into a 275×200 box, on every launch.
                //
                // Position is still honoured — only the size is rejected, and only when the clamp
                // proves the saved one could not have come from this skin. Winamp Modern only: the
                // Classic and Original windows are not sized by a skin's own layout, so the signal
                // does not exist there and their behaviour is untouched.
                if isWinampModern, frame.size != saved.size {
                    NSLog("AppStateManager: saved main size %@ is not one %@ can render — keeping its own %@",
                          NSStringFromSize(saved.size), loadedSkin ?? "(none)",
                          NSStringFromSize(window.frame.size))
                    frame = NSRect(x: frame.minX, y: frame.maxY - window.frame.height,
                                   width: window.frame.width, height: window.frame.height)
                }
                window.setFrame(frame, display: true)
            }
        }

        // Modern HT sessions may contain stale full-height frames from older runs.
        // Normalize immediately so launch never reserves titlebar space in HT mode.
        if wm.isRunningModernUI {
            wm.normalizeModernMainWindowForHTIfNeeded()
        }
        
        // Note: Playlist, EQ, Browser, and ProjectM frames are passed directly to their
        // show methods in applyState() since those windows are created lazily and don't
        // exist yet when this function is called.
    }

    struct ClassicCenterStackRepairResult {
        let mainFrame: NSRect
        /// Every frame passed in, repaired or as it was.
        let frames: [WindowManager.CenterStackWindowKind: NSRect]
        let repaired: Bool
    }

    /// Pure geometry helper for restoring classic center-stack windows: `frames` holds the visible
    /// ones. Repairs near-docked gaps and snaps repaired windows flush below the current anchor in
    /// `CenterStackWindowKind.columnOrder`. Width is preserved for windows that support horizontal
    /// stretching — every one but the equalizer.
    ///
    /// `floorsMainHeight` grows a main window shorter than Classic's 145pt strip to it. A hosted
    /// skin's player size is the skin's — iTunes Miniplayer's is 58pt — so those modes pass `false`: the
    /// skin snapped the window straight back, but its shadow was rebuilt at 145pt and drew a box
    /// under the player on every mouse-up, and docked windows were anchored 87pt too low.
    ///
    /// `stripHeight`, the lowest rolled-up window's in the stack, keeps the repair from reaching across it:
    /// a strip is lower than the gap repaired otherwise, and the window docked under one was pulled over it.
    static func repairClassicCenterStackFrames(
        mainFrame: NSRect,
        frames: [WindowManager.CenterStackWindowKind: NSRect],
        scale: CGFloat,
        floorsMainHeight: Bool = true,
        stripHeight: CGFloat? = nil
    ) -> ClassicCenterStackRepairResult {
        let widthEpsilon: CGFloat = 0.5
        let minMainHeight = Skin.mainWindowSize.height * scale
        let nearDockTolerance = max(20.0, 24.0 * scale)
        let gapTolerance = stripHeight.map { min(nearDockTolerance, $0 / 2) } ?? nearDockTolerance

        var repaired = false
        var adjustedMain = mainFrame
        if floorsMainHeight, adjustedMain.height + widthEpsilon < minMainHeight {
            let topY = adjustedMain.maxY
            adjustedMain.size.height = minMainHeight
            adjustedMain.origin.y = topY - minMainHeight
            repaired = true
        }

        var anchorFrame = adjustedMain

        func shouldRepairCandidate(_ candidate: NSRect, below anchor: NSRect) -> Bool {
            let verticalGap = abs(candidate.maxY - anchor.minY)
            let horizontalOverlap = candidate.minX < anchor.maxX && candidate.maxX > anchor.minX
            let leftAligned = abs(candidate.minX - anchor.minX) <= nearDockTolerance
            return verticalGap <= gapTolerance && horizontalOverlap && leftAligned
        }

        func normalizedFlushFrame(
            for candidate: NSRect,
            below anchor: NSRect,
            preserveWidth: Bool = false,
            targetHeight: CGFloat? = nil
        ) -> NSRect {
            let height = targetHeight ?? candidate.height
            return NSRect(
                x: adjustedMain.minX,
                y: anchor.minY - height,
                width: preserveWidth ? candidate.width : adjustedMain.width,
                height: height
            )
        }

        func frameChanged(_ lhs: NSRect, _ rhs: NSRect) -> Bool {
            abs(lhs.minX - rhs.minX) > widthEpsilon ||
            abs(lhs.minY - rhs.minY) > widthEpsilon ||
            abs(lhs.width - rhs.width) > widthEpsilon ||
            abs(lhs.height - rhs.height) > widthEpsilon
        }

        func repairCandidate(_ candidate: NSRect?, preserveWidth: Bool = false, targetHeight: CGFloat? = nil) -> NSRect? {
            guard let candidate else { return nil }
            guard shouldRepairCandidate(candidate, below: anchorFrame) else { return candidate }

            let repairedFrame = normalizedFlushFrame(
                for: candidate,
                below: anchorFrame,
                preserveWidth: preserveWidth,
                targetHeight: targetHeight
            )
            if frameChanged(candidate, repairedFrame) {
                repaired = true
            }
            anchorFrame = repairedFrame
            return repairedFrame
        }

        var adjusted: [WindowManager.CenterStackWindowKind: NSRect] = [:]
        for kind in WindowManager.CenterStackWindowKind.columnOrder {
            // Collapse only the previous double-height default to the current 1.75x floor; otherwise
            // preserve the saved (possibly user-stretched) height so PeppyMeter remembers its size.
            let targetHeight = kind == .peppyMeter ? frames[kind].flatMap { frame -> CGFloat? in
                let legacyDoubleHeight = (SkinElements.SpectrumWindow.windowSize.height * 2 * scale).rounded()
                let floor = (SkinElements.PeppyMeterWindow.windowSize.height * scale).rounded()
                return abs(frame.height - legacyDoubleHeight) <= 2 ? floor : nil
            } : nil
            adjusted[kind] = repairCandidate(frames[kind], preserveWidth: kind != .equalizer,
                                             targetHeight: targetHeight)
        }

        return ClassicCenterStackRepairResult(mainFrame: adjustedMain, frames: adjusted, repaired: repaired)
    }

    /// Repair classic-mode docked stack geometry if corrupted by cross-mode frame restore.
    /// Applies only to near-docked center-stack windows directly below main.
    private func repairClassicDockedStackWidthsIfNeeded() {
        let wm = WindowManager.shared
        guard !wm.isRunningModernUI else { return }
        guard let mainWindow = wm.mainWindowController?.window else { return }

        let windows = wm.visibleCenterStackColumn(routingFeatureWindows: true)
        let repairedFrames = Self.repairClassicCenterStackFrames(
            mainFrame: mainWindow.frame,
            frames: windows.mapValues(\.frame),
            scale: wm.classicScaleMultiplier,
            floorsMainHeight: !wm.runningControllerFamily.hostsForeignSkin && !wm.isRolledUp(.main),
            stripHeight: wm.stackedStripHeight
        )

        if repairedFrames.mainFrame != mainWindow.frame {
            mainWindow.setFrame(repairedFrames.mainFrame, display: true)
        }
        for kind in WindowManager.CenterStackWindowKind.columnOrder {
            if let window = windows[kind], let repairedFrame = repairedFrames.frames[kind],
               repairedFrame != window.frame {
                window.setFrame(repairedFrame, display: true)
            }
        }

        if repairedFrames.repaired {
            NSLog("AppStateManager: Repaired classic docked stack geometry to remove near-docked gaps")
            wm.updateDockedChildWindows()
        }
    }
    
    // MARK: - Helpers

    /// Get the custom skin path if a non-default skin is loaded
    private func getCustomSkinPath() -> String? {
        // Return the currently loaded custom skin path tracked by WindowManager
        return WindowManager.shared.currentSkinPath
    }
    
    // MARK: - Clear State
    
    /// Clear the saved state
    func clearSavedState() {
        // On `saveQueue`, after any save already queued, so the clear is not overwritten by one.
        saveQueue.sync {
            UserDefaults.standard.removeObject(forKey: Keys.savedAppState)
            // The next save must write even though the session itself has not changed.
            lastSavedStateData = nil
        }
        NSLog("AppStateManager: Cleared saved state")
    }
}
