import AVFoundation
import AppKit
import Accelerate
import CoreAudio
import AudioToolbox
import NullPlayerCore
import Foundation

// MARK: - Notifications

extension Notification.Name {
    /// Posted when new PCM audio data is available for visualization
    /// userInfo contains: "pcm" ([Float]), "sampleRate" (Double)
    static let audioPCMDataUpdated = Notification.Name("audioPCMDataUpdated")

    /// Posted when new stereo PCM audio data is available for analysis (decimated to 512 samples)
    /// userInfo contains: "left" ([Float]), "right" ([Float]), "sampleRate" (Double)
    static let audioStereoPCMDataUpdated = Notification.Name("audioStereoPCMDataUpdated")

    /// Posted when new full-rate stereo PCM audio data is available for analysis (full 2048 samples)
    /// userInfo contains: "left" ([Float]), "right" ([Float]), "sampleRate" (Double)
    static let audioStereoPCMFullDataUpdated = Notification.Name("audioStereoPCMFullDataUpdated")

    /// Posted when new spectrum data is available for visualization
    /// userInfo contains: "spectrum" ([Float]) - 75 bands normalized 0-1
    static let audioSpectrumDataUpdated = Notification.Name("audioSpectrumDataUpdated")

    /// Posted when raw FFT magnitudes are available for octave band analysis
    /// userInfo contains: "magnitudes" ([Float]) - linear magnitudes (fftSize/2 elements), "sampleRate" (Double), "fftSize" (Int)
    static let audioFFTMagnitudesUpdated = Notification.Name("audioFFTMagnitudesUpdated")

    /// Posted when playback state changes (playing, paused, stopped)
    /// userInfo contains: "state" (PlaybackState)
    static let audioPlaybackStateChanged = Notification.Name("audioPlaybackStateChanged")

    /// Posted when playback option state changes (repeat, shuffle, gapless, normalization, crossfade)
    static let audioPlaybackOptionsChanged = Notification.Name("audioPlaybackOptionsChanged")
    
    /// Posted when the current track changes
    /// userInfo contains: "track" (Track?) - may be nil when playback stops
    static let audioTrackDidChange = Notification.Name("audioTrackDidChange")
    
    /// Posted when a track fails to load
    /// userInfo contains: "track" (Track), "error" (Error), "message" (String)
    static let audioTrackDidFailToLoad = Notification.Name("audioTrackDidFailToLoad")
    
    /// Posted when BPM detection updates
    /// userInfo contains: "bpm" (Int) - 0 means no confident reading
    static let bpmUpdated = Notification.Name("bpmUpdated")
    /// Posted on the audio thread once per tap buffer the BPM detector heard: "beats" ([Bool]),
    /// whether aubio placed a beat in each consecutive hop, and "hopMs" (Double), a hop's length.
    static let audioBeatsUpdated = Notification.Name("audioBeatsUpdated")

    /// Posted when a track finishes playing naturally (not skipped by user).
    /// Always delivered on the main thread.
    /// Fired from `trackDidFinish()` and crossfade-complete paths BEFORE `currentTrack` advances.
    /// userInfo contains: "track" (Track) - the track that just finished
    static let audioTrackDidFinishNaturally = Notification.Name("audioTrackDidFinishNaturally")

    /// Posted when the last track in the queue finishes naturally (queue exhausted).
    /// Always delivered on the main thread.
    /// Fired from `trackDidFinish()` immediately before `stop()` when no next track exists.
    static let audioQueueDidExhaust = Notification.Name("audioQueueDidExhaust")

}

#if DEBUG
// Kept out of release builds: recovery tests need to drive a real AVAudioEngine
// graph without making test controls part of AudioEngine's production surface.
extension AudioEngine {
    func setAudioGraphFileForTesting(_ file: AVAudioFile, state: PlaybackState, position: TimeInterval) {
        audioFile = file
        self.state = state
        _currentTime = position
        playbackStartDate = nil
    }

    var normalizationGainForTesting: Float { normalizationGain }
    var outputFadeGainForTesting: Float { outputFades.gain }
    var hasLocalAudioFileForTesting: Bool { audioFile != nil }
    var isPreparingLocalFileForTesting: Bool { localTrackPreparation.payload != nil }
    var preparedCrossfadeTrackIDForTesting: UUID? {
        localCrossfadePreparation.preparedTrackID
    }

    var scheduledGaplessTrackIDForTesting: UUID? { localGaplessSuccessor?.trackID }
    var scheduledGaplessSourceForTesting: URL? { localGaplessSuccessor.map { LocalAudioFile.sourceURL(of: $0.file) } }
    var pendingGaplessTrackIDForTesting: UUID? { gaplessPreparation.payload }
    func debugQueueStreamingSuccessorForTesting(_ id: UUID?) { streamingGaplessSuccessorID = id }

    var isLocalGraphPlayingForTesting: Bool {
        engine.isRunning && playerNode.isPlaying
    }

    /// What `playTrack(at:)` and `castNewTrack` leave behind when a track is picked mid-cast:
    /// the selection moves, the open local file does not.
    func selectTrackDuringCastForTesting(at index: Int) {
        currentIndex = index
        currentTrack = playlist[index]
    }
}
#endif

#if DEBUG
// The engine's half of the live-QA playback snapshot (`PlaybackSnapshot`), which formats it. The
// output level is measured with a brief tap, never inferred: a player node reports playing, its
// clock advances and the output device runs while it renders silence from an empty schedule.
extension AudioEngine {
    /// Reads every field now, then measures the main-mixer level for 0.3 s before completing.
    /// Only one reading may be in flight: the mixer bus takes a single tap.
    func readPlaybackSnapshot(completion: @escaping (PlaybackSnapshot.EngineReading) -> Void) {
        let activeNode = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
        let mixer = engine.mainMixerNode
        let mixerFormat = mixer.outputFormat(forBus: 0)
        var reading = PlaybackSnapshot.EngineReading(
            state: state, trackTitle: currentTrack?.title, index: currentIndex, playlistCount: playlist.count,
            time: currentTime, isStreaming: isStreamingPlayback, hasAudioFile: audioFile != nil,
            isRunning: engine.isRunning, playerIsPlaying: activeNode.isPlaying,
            playerSampleTime: activeNode.lastRenderTime.flatMap { activeNode.playerTime(forNodeTime: $0) }?.sampleTime,
            crossfadeActive: crossfadePlayerIsActive,
            volume: volume, mainMixerOutputVolume: mixer.outputVolume, playerVolume: activeNode.volume,
            eqBypass: eqNode.bypass, pitchRate: tuningController.localPitchNode.rate,
            recoveryState: audioGraphRecovery.state, pendingIntent: audioGraphRecovery.pendingIntent,
            needsReplacement: audioGraphNeedsReplacement, retryScheduled: audioGraphRecovery.hasScheduledWork,
            engineDeviceID: engineOutputDeviceID(),
            systemDefaultDeviceID: AudioOutputManager.shared.getDefaultOutputDeviceID(),
            selectedDeviceID: currentOutputDeviceID,
            sampleRate: mixerFormat.sampleRate, channelCount: mixerFormat.channelCount,
            // Streaming renders on AudioStreaming's own engine, so the local mixer says nothing about it.
            level: .unavailable(isStreamingPlayback ? "streaming pipeline" : "engine not running"))

        guard engine.isRunning, !isStreamingPlayback else {
            completion(reading)
            return
        }
        let peak = SnapshotPeak()
        mixer.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, _ in
            guard let channels = buffer.floatChannelData else { return }
            for channel in 0..<Int(buffer.format.channelCount) {
                var channelPeak: Float = 0
                vDSP_maxmgv(channels[channel], 1, &channelPeak, vDSP_Length(buffer.frameLength))
                peak.record(channelPeak)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            mixer.removeTap(onBus: 0)
            reading.level = peak.value.map { .measured($0) } ?? .noBuffers
            completion(reading)
        }
    }

    private func engineOutputDeviceID() -> AudioDeviceID? {
        guard let unit = engine.outputNode.audioUnit else { return nil }
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                          kAudioUnitScope_Global, 0, &deviceID, &size)
        return status == noErr ? deviceID : nil
    }
}

/// Largest sample magnitude seen by the snapshot's tap, written on the render thread.
private final class SnapshotPeak: @unchecked Sendable {
    private let lock = NSLock()
    private var peak: Float?

    func record(_ sample: Float) {
        lock.lock()
        peak = max(peak ?? 0, sample)
        lock.unlock()
    }

    var value: Float? {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }
}
#endif

/// Audio playback state
enum PlaybackState {
    case stopped
    case playing
    case paused
}

/// Delegate protocol for audio engine events
protocol AudioEngineDelegate: AnyObject {
    func audioEngineDidChangeState(_ state: PlaybackState)
    func audioEngineDidUpdateTime(current: TimeInterval, duration: TimeInterval)
    func audioEngineDidChangeTrack(_ track: Track?)
    func audioEngineDidUpdateSpectrum(_ levels: [Float])
    func audioEngineDidChangePlaylist()
    /// The queue is the same tracks in the same order, but some rows' details were filled in: a
    /// repaint, not a reload, so no playlist loses its scroll position or selection.
    func audioEngineDidUpdatePlaylistRows()
    func audioEngineDidFailToLoadTrack(_ track: Track, error: Error)
    /// Fired when the streaming player enters an error state, immediately before
    /// `state` is set to `.stopped`. Lets observers distinguish an error-induced
    /// stop from a natural end-of-playlist stop (both surface as `.stopped`).
    func audioEngineDidEncounterPlaybackError()
    /// A play the user asked for — Play Now from a library, or a playlist double-click — failed
    /// and left nothing playing. Automatic advance never calls it.
    func audioEngineUserPlayRequestDidFail(_ track: Track, error: Error, fileIsMissing: Bool)
}

extension AudioEngineDelegate {
    // Default no-op: only a delegate that draws a playlist repaints one.
    func audioEngineDidUpdatePlaylistRows() {}
    // Default no-op: only observers that care about error-vs-natural stops
    // (e.g. the headless CLI) need to implement this.
    func audioEngineDidEncounterPlaybackError() {}
    // Default no-op: only the app puts a failed request in front of the user.
    func audioEngineUserPlayRequestDidFail(_ track: Track, error: Error, fileIsMissing: Bool) {}
}

/// A local file that would not open, as `loadTrack(at:)` reports it to a caller that has to act on
/// the failure rather than only display it.
struct TrackLoadFailure {
    let track: Track
    let error: Error
}

/// A film VLC could not play, when the file is not simply missing — VLC reports no reason of its own.
struct VideoOpenError: LocalizedError {
    var errorDescription: String? { "The video could not be played" }
}

/// A user-requested play whose file failed, held until the queue shows whether it can skip on.
struct UserPlayRequestFailure {
    let failure: TrackLoadFailure
    let fileIsMissing: Bool
}

/// Core audio engine using AVAudioEngine for playback and DSP
class AudioEngine {

    static var isHeadless = false

    struct LocalPlaybackSleepClockState: Equatable {
        let currentTime: TimeInterval
        let playbackStartDate: Date?
        let suspendedForSleep: Bool
    }

    struct ShufflePlaybackStateSnapshot {
        let order: [Int]
        let position: Int
        let pendingRepeatOrder: [Int]?
        let byAlbum: Bool
    }

    struct RadioSession {
        let track: Track
        let stationURL: URL
        var startedAt: Date
        var pausedAccumulator: TimeInterval
        var lastPauseStartedAt: Date?
    }

    static func freezeLocalPlaybackClockForSleep(
        currentTime: TimeInterval,
        playbackStartDate: Date,
        playbackRate: Float = 1.0,
        now: Date
    ) -> LocalPlaybackSleepClockState {
        LocalPlaybackSleepClockState(
            currentTime: currentTime + now.timeIntervalSince(playbackStartDate) * TimeInterval(playbackRate),
            playbackStartDate: nil,
            suspendedForSleep: true
        )
    }

    static func resumeLocalPlaybackClockAfterSleep(
        currentTime: TimeInterval,
        suspendedForSleep: Bool,
        state: PlaybackState,
        now: Date
    ) -> LocalPlaybackSleepClockState {
        guard suspendedForSleep, state == .playing else {
            return LocalPlaybackSleepClockState(
                currentTime: currentTime,
                playbackStartDate: nil,
                suspendedForSleep: false
            )
        }

        return LocalPlaybackSleepClockState(
            currentTime: currentTime,
            playbackStartDate: now,
            suspendedForSleep: false
        )
    }

    // MARK: - Properties

    weak var delegate: AudioEngineDelegate?
    
    /// The AVAudioEngine instance
    var engine = AVAudioEngine()
    
    /// Audio player node
    var playerNode = AVAudioPlayerNode()
    
    /// Active EQ layout. Classic mode keeps the legacy 10-band layout; modern mode uses 21 bands.
    /// The underlying `eqNode` is always a fixed 21-band node; this describes which layout's
    /// bands are currently active. Switching layouts reprograms the live node in place.
    var activeEQConfiguration: EQConfiguration

    /// Canonical per-layout gain arrays keyed by `EQConfiguration.name`.
    /// Each layout keeps its own exact gains so a round-trip switch
    /// (classic→modern→classic) restores bit-identical gains instead of repeatedly
    /// remapping through the lossy `EQBandRemapper`. The remapper seeds a layout only
    /// the first time it is used.
    ///
    /// The source of truth for the live node's gains, not a cache of them: the active layout always
    /// has an entry (`programEQNode` records the one it applies) and `setEQBand` writes both. Saved
    /// with the session as `eqBandsByLayout`.
    var canonicalGains: [String: [Float]] = [:]

    /// Equalizer — a fixed 21-band layout; replaced only during graph failure recovery.
    var eqNode: AVAudioUnitEQ
    
    /// Mixer node to combine player nodes (class property for graph rebuilding)
    var mixerNode = AVAudioMixerNode()

    /// Reference Tuning controller. Owns the pitch-shift nodes used in both the
    /// local AVAudioEngine graph and the AudioStreaming graph.
    let tuningController = PitchTuningController()
    /// Echo, reverb, flanger and chorus (Playback ▸ Effects), between the EQ and WOW.
    let soundEffectsController = SoundEffectsController(defaults: .standard)
    let wmpWOWController = WMPWOWController(defaults: .standard)
    /// EQ profiles: the current track's assigned curve (or the Studio's edit), before pitch and EQ.
    let eqProfileController = EQProfileController()

    /// Current audio file (for local files)
    var audioFile: AVAudioFile?
    
    /// Streaming audio player (for HTTP URLs like Plex) - uses AudioStreaming library
    /// This routes audio through AVAudioEngine so EQ affects streaming audio
    var streamingPlayer: StreamingAudioPlayer?
    var isStreamingPlayback: Bool = false
    var streamingPlaybackConfirmed: Bool = false
    var isLoadingNewStreamingTrack: Bool = false
    
    /// Guard against concurrent loadTrack() calls which can cause both local and streaming players to be active
    var isLoadingTrack: Bool = false
    /// Whether a track, local or streamed, is still loading: what a player shows as buffering.
    var isLoading: Bool { isLoadingTrack || isLoadingNewStreamingTrack }

    /// Background queue for normalization analysis and failure filesystem checks.
    let deferredIOQueue = DispatchQueue(label: "NullPlayer.AudioEngine.deferredIO", qos: .userInitiated)

    /// Token used to invalidate stale in-flight normalization analyses.
    var normalizationAnalysisToken: UInt64 = 0

    let gaplessPreparation = CancellablePreparation<UUID>()
    let localTrackPreparation = CancellablePreparation<LocalTrackPreparation.Request>()

    /// Failed-track advances use their own generation; cancellation of a local worker is explicit.
    var deferredLocalTrackLoadToken: UInt64 = 0
    var localPlaybackIntent: PlaybackState { localTrackPreparation.payload?.intent ?? state }

    func cancelPendingLocalLoad() {
        deferredLocalTrackLoadToken &+= 1
        localTrackPreparation.reset()
    }

    /// The Play Now whose film is with the video window. The film fails after `startPlayNowLocally`
    /// has returned, so the request's bound and rollback are held here until the film ends; the
    /// next film hand-off (`loadTrack`) replaces it.
    var videoPlayNow: PlayNowRequest?

    /// The video `loadTrack` has handed to the video player but which has not reached it yet: the
    /// hand-off runs on the next main-queue turn, so until then `isVideoActivePlayback` is false.
    var pendingVideoHandOffTrackID: UUID?

    /// Tracks whether the local playback clock was intentionally frozen for a sleep cycle.
    var suspendedLocalPlaybackClockForSleep = false

    /// In-flight placeholder resolution tasks keyed by the placeholder's track ID, which a queue
    /// edit cannot move.
    var placeholderResolutionTasks: [UUID: Task<Void, Never>] = [:]

    /// One-shot stale URL refresh guard for the current playback attempt.
    var staleStreamingRefreshRetriedServiceIdentity: String?
    
    /// Current playback state
    var state: PlaybackState = .stopped {
        didSet {
            delegate?.audioEngineDidChangeState(state)
            // Post notification for visualization and other observers
            NotificationCenter.default.post(
                name: .audioPlaybackStateChanged,
                object: self,
                userInfo: ["state": state]
            )
            handleRadioSessionPlaybackStateChange(from: oldValue, to: state)
        }
    }
    
    var currentTrackStorage: Track?

    /// The playing track. Setting it is a track change: everything that reacts to a new song runs.
    /// A format filled in on the same track goes through `applyFormatUpdates` instead.
    var currentTrack: Track? {
        get { currentTrackStorage }
        set {
            // Only a different track: re-setting the same one (a placeholder resolved, a cast
            // hand-back) must not cancel a pause that is still fading out.
            if newValue?.id != currentTrackStorage?.id { outputFades.trackDidChange() }
            currentTrackStorage = newValue
            delegate?.audioEngineDidChangeTrack(currentTrack)
            eqProfileController.trackDidChange(currentTrack)
            // Reset BPM detector for new track
            bpmDetector.reset()
            // Post notification for views that need to observe track changes
            NotificationCenter.default.post(
                name: .audioTrackDidChange,
                object: self,
                userInfo: currentTrack != nil ? ["track": currentTrack!] : nil
            )
        }
    }
    
    /// Playlist of tracks
    var playlist: [Track] = [] { didSet { playlistVersion &+= 1 } }

    /// Moves with every write to `playlist`, so a poll can tell that nothing changed without reading the rows.
    private(set) var playlistVersion = 0

    /// The playlist the queue was loaded from or saved as (`TrackVerb.playAndReplaceQueue`,
    /// `promptLoadPlaylist`, `promptSaveQueue`); nil for a queue built on the fly. Kept through appends;
    /// any replacement of the tracks that is not a playlist clears it (`replaceQueue(with:)`).
    var queuePlaylist: QueuePlaylist?
    
    /// Current track index in playlist
    var currentIndex: Int = -1

    /// Base index for cue boundary detection (reset each load, used to detect boundary crossings within same file)
    var cueBoundaryBaseIndex: Int = -1

    /// Stable shuffled traversal state used for auto-advance and manual next/previous.
    var shufflePlaybackOrder: [Int] = []
    private var shufflePlaybackPosition: Int = -1
    var pendingRepeatShuffleOrder: [Int]?
    
    /// Volume level (0.0 - 1.0)
    var volume: Float = 0.2 {
        didSet {
            // Apply volume with normalization gain for local playback
            applyNormalizationGain()
            streamingPlayer?.volume = volume
            
            // Apply volume to video player
            if !AudioEngine.isHeadless {
                WindowManager.shared.setVideoVolume(volume)
            }
            
            // Send volume to cast device if any casting is active (audio or video)
            if isAnyCastingActive {
                Task {
                    try? await CastManager.shared.setVolume(volume)
                }
            }
        }
    }
    
    /// Balance (-1.0 left, 0.0 center, 1.0 right).
    /// Intentionally not persisted — playback always starts centered on each launch.
    var balance: Float = 0.0 {
        didSet {
            balance = Self.clampedBalance(balance)
            // Apply to both players since they alternate during crossfades
            playerNode.pan = balance
            crossfadePlayerNode.pan = balance
            streamingPlayer?.balance = balance
            crossfadeStreamingPlayer?.balance = balance
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// Shuffle enabled
    var shuffleEnabled: Bool = false {
        didSet {
            clearCrossfadeDeclineLatch()
            if shuffleEnabled {
                rebuildShufflePlaybackOrder(anchoredAt: currentIndex)
            } else {
                clearShufflePlaybackState()
            }
            reconcileLocalSuccessorWithPlaybackOrder()
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// The CLI's `--repeat-all` on a cast. Local playback repeats by reloading the queue when it runs out, but
    /// by then a cast has stopped its device.
    var repeatsCastQueue = false

    /// Repeat mode
    var repeatEnabled: Bool = false {
        didSet {
            clearCrossfadeDeclineLatch()
            reconcileLocalSuccessorWithPlaybackOrder()
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// Gapless playback mode - pre-schedules next track for seamless transitions
    var gaplessPlaybackEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(gaplessPlaybackEnabled, forKey: "gaplessPlaybackEnabled")
            // If enabling and currently playing, schedule next track
            if gaplessPlaybackEnabled && state == .playing {
                scheduleNextTrackForGapless()
            }
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// Volume normalization - analyzes and normalizes track loudness
    var volumeNormalizationEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(volumeNormalizationEnabled, forKey: "volumeNormalizationEnabled")
            // Recalculate normalization for current track
            if volumeNormalizationEnabled {
                applyNormalizationGain()
            } else {
                normalizationGain = 1.0
                applyNormalizationGain()
            }
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// Current normalization gain factor (1.0 = no change)
    var normalizationGain: Float = 1.0
    
    /// Target loudness level for normalization (in dB, typical is -14 LUFS for streaming)
    let targetLoudnessDB: Float = -14.0
    
    // MARK: - Sweet Fades (Crossfade)
    
    /// Sweet Fades (crossfade) enabled - smooth transition between tracks
    var sweetFadeEnabled: Bool = false {
        didSet {
            clearCrossfadeDeclineLatch()
            UserDefaults.standard.set(sweetFadeEnabled, forKey: "sweetFadeEnabled")
            if !sweetFadeEnabled { localCrossfadePreparation.reset() }
            NSLog("AudioEngine: Sweet Fades %@", sweetFadeEnabled ? "enabled" : "disabled")
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// Crossfade duration in seconds (default 5s)
    var sweetFadeDuration: TimeInterval = 5.0 {
        didSet {
            clearCrossfadeDeclineLatch()
            UserDefaults.standard.set(sweetFadeDuration, forKey: "sweetFadeDuration")
            NSLog("AudioEngine: Sweet Fades duration set to %.1fs", sweetFadeDuration)
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// Fade out only: instead of overlapping, the track fades out over its last
    /// `sweetFadeDuration` seconds and the next one starts after it, at full volume from 0:00,
    /// so an intro that opens on a kick keeps it. Off is the two-sided crossfade.
    var sweetFadeOutOnly: Bool = false {
        didSet {
            UserDefaults.standard.set(sweetFadeOutOnly, forKey: "sweetFadeOutOnly")
            if sweetFadeOutOnly { localCrossfadePreparation.reset() }
            notifyPlaybackOptionsChanged()
        }
    }

    /// Sweet Fades as the two-player crossfade, or as Fade Out Only's plain fade-out. Gapless
    /// still asks `sweetFadeEnabled`: it stays off in both modes.
    var crossfadesTracks: Bool { sweetFadeEnabled && !sweetFadeOutOnly }
    private var fadesOutTrackEnds: Bool { sweetFadeEnabled && sweetFadeOutOnly }

    /// Fade on Pause/Resume: pause and resume ramp over `TransportFade.duration` instead of cutting.
    var pauseFadeEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(pauseFadeEnabled, forKey: "pauseFadeEnabled")
            notifyPlaybackOptionsChanged()
        }
    }

    /// The pause/resume fade and Fade Out Only's end fade, applied on the output stage:
    /// `mainMixerNode` for local playback (through `applyNormalizationGain`), the streaming
    /// player's `fadeGain` for streams.
    lazy var outputFades = OutputFades { [weak self] in self?.applyOutputFades() }

    private func applyOutputFades() {
        applyNormalizationGain()
        streamingPlayer?.fadeGain = outputFades.gain
    }

    /// Fade Out Only's gain at `position`. Starting the clock and its tick refresh it, and so does a seek, since
    /// the tick does not run while paused.
    func refreshEndFade(at position: TimeInterval) {
        let trackDuration = duration
        let fades = fadesOutTrackEnds && !isCastingActive && trackDuration > 0
        outputFades.updateEndFade(remaining: trackDuration - position, over: fades ? sweetFadeDuration : nil)
    }

    /// Resume the players with `resumePlayers`, fading in from silence; a pause still fading out
    /// is taken over instead, so it never lands. Only a resume from pause fades in: a start from
    /// stopped plays at full level.
    func fadeInResume(_ resumePlayers: () -> Void) {
        if state == .paused, pauseFadeEnabled, outputFades.transport.gain == 1 { outputFades.transport.set(0) }
        resumePlayers()
        outputFades.transport.ramp(to: 1)
    }

    /// Whether a crossfade is currently in progress
    var isCrossfading: Bool = false
    
    /// Timer for volume ramping during crossfade
    var crossfadeTimer: Timer?
    
    /// Secondary player node for crossfade (local files)
    var crossfadePlayerNode = AVAudioPlayerNode()
    
    /// Audio file for crossfade player
    var crossfadeAudioFile: AVAudioFile?
    
    /// Secondary streaming player for crossfade
    var crossfadeStreamingPlayer: StreamingAudioPlayer?
    
    /// The incoming crossfade track. Its row is looked up when the fade completes, so any queue
    /// edit meanwhile (drag, Sort, Reverse, Remove, an insert) still marks the track that plays.
    var crossfadeTargetID: UUID?
    
    /// Track whether primary or crossfade player is currently "active" for local playback
    /// When a crossfade completes, the crossfade player becomes the primary
    var crossfadePlayerIsActive: Bool = false

    /// Wall-clock time when the incoming local crossfade node started rendering.
    var crossfadeIncomingStartDate: Date?

    /// Boundary where Sweet Fades was declined, to avoid re-checking every timer tick.
    var crossfadeDeclinedForBoundary: (index: Int, count: Int)?

    let localCrossfadePreparation = LocalCrossfadePreparation()

    /// The local file pre-scheduled behind the current one for gapless playback. Held by track ID,
    /// as the streaming successor is: a drag that only moves its row keeps it scheduled (M105).
    var localGaplessSuccessor: (file: AVAudioFile, trackID: UUID)?
    /// The streaming track queued for gapless playback. AudioStreaming cannot take a queued URL
    /// back, so a queue edit leaves it queued; the handoff looks its row up by ID (M74).
    var streamingGaplessSuccessorID: UUID?

    func clearGaplessSuccessor() {
        gaplessPreparation.reset()
        localGaplessSuccessor = nil
        streamingGaplessSuccessorID = nil
    }

    /// The row of the queued streaming successor, or nil once it has left the queue. Either way the
    /// ID is spent: a nil row sends the advance down the normal path, which loads the next row.
    func takeStreamingGaplessSuccessorRow() -> Int? {
        let row = playlistRow(of: streamingGaplessSuccessorID, preferring: calculateNextTrackIndex())
        streamingGaplessSuccessorID = nil
        return row
    }

    /// The row a queued successor or fade target holds now, or nil once it has left the queue. A
    /// library track added twice keeps one ID, so `expected` wins while it still holds that track.
    // ponytail: a duplicate that is also dragged can still resolve to its twin; per-row IDs fix it.
    func playlistRow(of id: UUID?, preferring expected: Int? = nil) -> Int? {
        guard let id else { return nil }
        if let expected, playlist.indices.contains(expected), playlist[expected].id == id { return expected }
        return playlist.firstIndex { $0.id == id }
    }
    
    /// Generation counter to track which completion handler is valid
    /// Incremented on each seek/load to invalidate old completion handlers
    var playbackGeneration: Int = 0

    /// Counts `stop()` calls. Unlike `playbackGeneration`, a cast teardown does not move it, so a
    /// handoff that waits on a teardown can tell that a newer Stop arrived.
    var stopCount: Int = 0

    /// Debounce work item for streaming seeks to prevent rapid seek overload
    var streamingSeekWorkItem: DispatchWorkItem?
    
    /// Work item for resetting the seeking flag after a delay
    var streamingSeekResetWorkItem: DispatchWorkItem?
    
    /// Flag to track if we're in the middle of a seek operation
    var isSeekingStreaming: Bool = false
    
    /// Timer for time updates
    var timeUpdateTimer: Timer?

    let radioSessionCheckpointInterval: TimeInterval = 30 * 60
    var activeRadioSession: RadioSession?
    
    /// Spectrum analyzer data (75 bands for classic skin-style visualization)
    var spectrumData: [Float] = Array(repeating: 0, count: 75)
    
    /// Running peak averages for adaptive spectrum normalization (per frequency region)
    /// Index 0 = bass (bands 0-24), 1 = mid (bands 25-49), 2 = treble (bands 50-74)
    var spectrumRegionPeaks: [Float] = [0.0, 0.0, 0.0]
    
    /// Smoothed reference levels for each region (prevents pulsing from max() jumps)
    var spectrumRegionReferenceLevels: [Float] = [0.0, 0.0, 0.0]
    
    /// Global adaptive peak for adaptive normalization mode
    var spectrumGlobalPeak: Float = 0.0
    
    /// Smoothed global reference level (prevents pulsing from max() jumps)
    var spectrumGlobalReferenceLevel: Float = 0.0
    
    /// Current spectrum normalization mode (cached from UserDefaults, updated via notification)
    var spectrumNormalizationMode: SpectrumNormalizationMode = .accurate
    
    /// Real-time BPM detector for tempo display
    let bpmDetector = BPMDetector()
    
    
    /// Raw PCM audio data for waveform visualization (mono, normalized -1 to 1)
    var pcmData: [Float] = Array(repeating: 0, count: 512)
    
    /// PCM sample rate for visualization timing
    var pcmSampleRate: Double = 44100
    
    /// Reusable userInfo dict for PCM notifications (avoids per-callback allocation)
    var pcmUserInfo: [String: Any] = [:]

    /// Reusable 576-sample stereo waveform buffers for vis_classic exact mode
    var waveformLeftU8 = [UInt8](repeating: 128, count: 576)
    var waveformRightU8 = [UInt8](repeating: 128, count: 576)
    var waveformUserInfo: [String: Any] = [:]
    var waveformLeftRing = [Float](repeating: 0, count: 8192)
    var waveformRightRing = [Float](repeating: 0, count: 8192)
    var waveformRingReadIndex = 0
    var waveformRingWriteIndex = 0
    var waveformRingCount = 0

    /// FFT setup for spectrum analysis
    var fftSetup: vDSP_DFT_Setup?
    let fftSize: Int = 2048  // Match streaming FFT for consistent display
    
    // MARK: - Spectrum Update Throttling (Memory Optimization)
    
    /// Last time spectrum notification was posted (throttle to 60Hz max)
    var lastSpectrumUpdateTime: CFAbsoluteTime = 0
    let spectrumUpdateInterval: CFAbsoluteTime = 1.0 / 60.0  // 60Hz max
    
    /// Flag to coalesce main queue PCM dispatches
    var pendingPcmUpdate = false

    /// Latest spectrum frame waiting for the main queue. Protected because FFT runs
    /// off-main while UI consumers read on main.
    let spectrumUpdateLock = NSLock()
    var pendingSpectrumFrame: [Float]?
    var spectrumUpdateScheduled = false
    
    // MARK: - Spectrum Consumer Tracking

    /// Consumer registrations are **ref-counted** (id → live count), not a plain set.
    /// This makes registration order-independent during a live UI teardown/rebuild: if an
    /// old view (e.g. `"spectrumView"`) deinitializes — and removes its registration —
    /// *after* its replacement has already registered the same id, the count merely drops
    /// from 2→1 and the producer stays alive. A plain `Set` would have the late `remove`
    /// wipe the new view's registration. See `WindowManager.teardownModeDependentWindows()`.

    /// Spectrum consumers — FFT is skipped entirely when this is empty
    private var spectrumConsumers: [String: Int] = [:]

    /// Live waveform consumers — 576-sample waveform chunk generation is skipped entirely when this is empty.
    private var waveformConsumers: [String: Int] = [:]

    /// Stereo PCM consumers — stereo tap is skipped entirely when this is empty
    private var stereoConsumers: [String: Int] = [:]

    /// Full-rate stereo PCM consumers — full-rate stereo tap is skipped entirely when this is empty
    private var fullStereoConsumers: [String: Int] = [:]

    /// Magnitudes consumers — raw FFT magnitude posting is skipped entirely when this is empty
    private var magnitudesConsumers: [String: Int] = [:]

    /// Beat consumers — keep the BPM detector running for `.audioBeatsUpdated` with no spectrum shown
    private var beatConsumers: [String: Int] = [:]

    /// Decrement a ref-counted consumer id, removing the key when it reaches zero.
    private func releaseConsumer(_ id: String, from consumers: inout [String: Int]) {
        guard let count = consumers[id] else { return }
        if count <= 1 {
            consumers[id] = nil
        } else {
            consumers[id] = count - 1
        }
    }

    var eqConfiguration: EQConfiguration {
        activeEQConfiguration
    }

    func addSpectrumConsumer(_ id: String) {
        spectrumConsumers[id, default: 0] += 1
        streamingPlayer?.spectrumNeeded = !spectrumConsumers.isEmpty
    }

    func removeSpectrumConsumer(_ id: String) {
        releaseConsumer(id, from: &spectrumConsumers)
        streamingPlayer?.spectrumNeeded = !spectrumConsumers.isEmpty
    }

    var spectrumNeeded: Bool { !spectrumConsumers.isEmpty }

    func addWaveformConsumer(_ id: String) {
        waveformConsumers[id, default: 0] += 1
        streamingPlayer?.waveformNeeded = !waveformConsumers.isEmpty
    }

    func removeWaveformConsumer(_ id: String) {
        releaseConsumer(id, from: &waveformConsumers)
        streamingPlayer?.waveformNeeded = !waveformConsumers.isEmpty
    }

    var waveformNeeded: Bool { !waveformConsumers.isEmpty }

    func addStereoConsumer(_ id: String) {
        stereoConsumers[id, default: 0] += 1
        streamingPlayer?.stereoNeeded = !stereoConsumers.isEmpty
    }

    func removeStereoConsumer(_ id: String) {
        releaseConsumer(id, from: &stereoConsumers)
        streamingPlayer?.stereoNeeded = !stereoConsumers.isEmpty
    }

    var stereoNeeded: Bool { !stereoConsumers.isEmpty }

    func addFullStereoConsumer(_ id: String) {
        fullStereoConsumers[id, default: 0] += 1
        streamingPlayer?.fullStereoNeeded = !fullStereoConsumers.isEmpty
    }

    func removeFullStereoConsumer(_ id: String) {
        releaseConsumer(id, from: &fullStereoConsumers)
        streamingPlayer?.fullStereoNeeded = !fullStereoConsumers.isEmpty
    }

    var fullStereoNeeded: Bool { !fullStereoConsumers.isEmpty }

    func addMagnitudesConsumer(_ id: String) {
        magnitudesConsumers[id, default: 0] += 1
        streamingPlayer?.magnitudesNeeded = !magnitudesConsumers.isEmpty
    }

    func removeMagnitudesConsumer(_ id: String) {
        releaseConsumer(id, from: &magnitudesConsumers)
        streamingPlayer?.magnitudesNeeded = !magnitudesConsumers.isEmpty
    }

    var magnitudesNeeded: Bool { !magnitudesConsumers.isEmpty }

    func addBeatConsumer(_ id: String) {
        beatConsumers[id, default: 0] += 1
        streamingPlayer?.beatsNeeded = !beatConsumers.isEmpty
    }

    func removeBeatConsumer(_ id: String) {
        releaseConsumer(id, from: &beatConsumers)
        streamingPlayer?.beatsNeeded = !beatConsumers.isEmpty
    }

    var beatsNeeded: Bool { !beatConsumers.isEmpty }

    // MARK: - Pre-allocated FFT Buffers (Memory Optimization)

    /// Pre-allocated buffers to avoid per-callback allocations
    var fftSamples = [Float](repeating: 0, count: 2048)
    var fftWindow = [Float](repeating: 0, count: 2048)
    var fftRealIn = [Float](repeating: 0, count: 2048)
    var fftImagIn = [Float](repeating: 0, count: 2048)
    var fftRealOut = [Float](repeating: 0, count: 2048)
    var fftImagOut = [Float](repeating: 0, count: 2048)
    var fftMagnitudes = [Float](repeating: 0, count: 1024)
    var fftLogMagnitudes = [Float](repeating: 0, count: 1024)
    var fftNewSpectrum = [Float](repeating: 0, count: 75)
    var fftPcmSamples = [Float](repeating: 0, count: 512)
    /// Pre-allocated stereo PCM buffers (512 samples each for left and right channels)
    var stereoPcmLeft = [Float](repeating: 0, count: 512)
    var stereoPcmRight = [Float](repeating: 0, count: 512)
    /// Pre-allocated full-rate stereo PCM buffers (2048 samples each for left and right channels)
    var fullStereoPcmLeft = [Float](repeating: 0, count: 2048)
    var fullStereoPcmRight = [Float](repeating: 0, count: 2048)

    /// Pre-computed frequency weights for spectrum analyzer (light compensation)
    let spectrumFrequencyWeights: [Float] = {
        // Generate weights for 75 bands spanning 20Hz-20kHz logarithmically
        // Keep this shared producer conservative; visualizers apply their own shaping.
        let bandCount = 75
        let minFreq: Float = 20
        let maxFreq: Float = 20000
        
        return (0..<bandCount).map { band in
            let freqRatio = Float(band) / Float(bandCount - 1)
            let freq = minFreq * pow(maxFreq / minFreq, freqRatio)

            if freq < 40 {
                return 0.70
            } else if freq < 100 {
                return 0.85
            } else if freq < 300 {
                return 0.92
            } else {
                return 1.0
            }
        }
    }()
    
    /// Pre-computed bandwidth scale factors for flat pink noise display
    /// Pink noise has magnitude ∝ 1/sqrt(f), bandwidth ∝ f for log bands
    /// Scaling by sqrt(bandwidth) gives: 1/sqrt(f) × sqrt(f) = constant (flat)
    let spectrumBandwidthScales: [Float] = {
        let bandCount = 75
        let minFreq: Float = 20
        let maxFreq: Float = 20000
        let ratio = pow(maxFreq / minFreq, 1.0 / Float(bandCount))
        
        // Reference bandwidth at 1000 Hz for normalization
        let refBandwidth = 1000.0 * (ratio - 1.0)
        
        return (0..<bandCount).map { band in
            let startFreq = minFreq * pow(maxFreq / minFreq, Float(band) / Float(bandCount))
            let endFreq = minFreq * pow(maxFreq / minFreq, Float(band + 1) / Float(bandCount))
            let bandwidth = endFreq - startFreq
            return sqrt(bandwidth / refBandwidth)
        }
    }()
    
    /// Tap for audio analysis
    private var analysisTap: AVAudioNodeTapBlock?
    
    /// Current output device ID (nil = system default)
    var currentOutputDeviceID: AudioDeviceID? {
        didSet { routeStreamingPlayers() }
    }

    @objc private func handleOutputRoutingChanged() {
        routeStreamingPlayers()
    }

    /// Streams have their own output unit, which `setOutputDevice` never reaches; point both at
    /// the selected device, or at the macOS default when System Default is selected or the
    /// selected device has been unplugged.
    func routeStreamingPlayers() {
        let outputs = AudioOutputManager.shared
        let selected = currentOutputDeviceID.flatMap { id in outputs.outputDevices.contains { $0.id == id } ? id : nil }
        let deviceID = selected ?? outputs.getDefaultOutputDeviceID()
        streamingPlayer?.outputDeviceID = deviceID
        crossfadeStreamingPlayer?.outputDeviceID = deviceID
    }

    /// Audio route/configuration changes can arrive in bursts while macOS is switching
    /// devices, Zoom routes, AirPlay/Sonos, or Wi-Fi-backed outputs.
    let audioGraphRecovery: AudioGraphRecoveryCoordinator
    var audioGraphNeedsReplacement = false

    /// Set while `rebuildAudioGraph()` mutates the graph on main, and read from the
    /// AVAudioEngineConfigurationChange delivery thread (an unspecified thread) so that
    /// notifications our own mutation provokes are dropped rather than queued. Guarded
    /// because of that cross-thread access; `engine` itself is never read off main.
    private let audioGraphRebuildFlagLock = NSLock()
    private var _isRebuildingAudioGraph = false
    private var _audioConfigChangeArrivedDuringRebuild = false
    var isRebuildingAudioGraph: Bool {
        get {
            audioGraphRebuildFlagLock.lock()
            defer { audioGraphRebuildFlagLock.unlock() }
            return _isRebuildingAudioGraph
        }
        set {
            audioGraphRebuildFlagLock.lock()
            defer { audioGraphRebuildFlagLock.unlock() }
            _isRebuildingAudioGraph = newValue
        }
    }

    /// Records a configuration change that arrived mid-rebuild and reports whether a
    /// rebuild is in flight. Checking and recording under one lock acquisition keeps a
    /// notification from slipping between the test and the note.
    func noteConfigChangeIfRebuilding() -> Bool {
        audioGraphRebuildFlagLock.lock()
        defer { audioGraphRebuildFlagLock.unlock() }
        guard _isRebuildingAudioGraph else { return false }
        _audioConfigChangeArrivedDuringRebuild = true
        return true
    }

    func takeConfigChangeArrivedDuringRebuild() -> Bool {
        audioGraphRebuildFlagLock.lock()
        defer { audioGraphRebuildFlagLock.unlock() }
        defer { _audioConfigChangeArrivedDuringRebuild = false }
        return _audioConfigChangeArrivedDuringRebuild
    }
    
    /// Whether audio casting is currently active (playback controlled by CastManager)
    var isCastingActive: Bool {
        CastManager.shared.isCasting
    }

    /// True while natural cast auto-advance is handing a new track to the cast device.
    /// Prevents the time-update timer from reusing the previous track's near-end clock
    /// against the next track's duration during the async Sonos/DLNA handoff.
    var isAdvancingCastTrack = false

    /// Counts each cast of a row the engine starts (`castCurrentRow`). A queue-end stop that is still
    /// running compares it to see whether a newer cast has taken over.
    var castRowAttempt = 0
    
    /// Whether video casting is active (from video player)
    var isVideoCastingActive: Bool {
        if AudioEngine.isHeadless { return false }
        return WindowManager.shared.isVideoCastingActive
    }

    /// Whether an audio cast session should receive track changes.
    /// Chromecast starts in .loaded before the first status promotes it to .casting.
    var isAudioCastRoutingActive: Bool {
        guard CastManager.shared.currentCast == .audio,
              let state = CastManager.shared.activeSession?.state else { return false }
        return state == .loaded || state == .casting
    }
    
    /// Whether any casting (audio or video) is active
    var isAnyCastingActive: Bool {
        isAudioCastRoutingActive || isVideoCastingActive
    }
    
    // MARK: - Initialization
    
    init(audioGraphRecovery: AudioGraphRecoveryCoordinator = AudioGraphRecoveryCoordinator()) {
        self.audioGraphRecovery = audioGraphRecovery
        activeEQConfiguration = EQConfiguration.forModernUI(
            PlayerUIMode.stored().usesModernEQLayout
        )
        // Always build the node with the full physical band count so it can host
        // either layout without being rebuilt when the UI mode switches at runtime.
        eqNode = AVAudioUnitEQ(numberOfBands: EQBandProgram.physicalBandCount)

        // Initialize cached normalization mode from UserDefaults
        if let saved = UserDefaults.standard.string(forKey: "spectrumNormalizationMode"),
           let mode = SpectrumNormalizationMode(rawValue: saved) {
            spectrumNormalizationMode = mode
        }

        LocalAudioStaging.cleanupStaleCopies()
        
        // Observe audio device configuration changes FIRST
        // This handles format mismatches when output device changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioConfigChange),
            name: .AVAudioEngineConfigurationChange,
            object: engine
        )
        
        // Observe spectrum settings changes to update cached normalization mode
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSpectrumSettingsChanged),
            name: NSNotification.Name("SpectrumSettingsChanged"),
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOutputRoutingChanged),
            name: AudioOutputManager.routingDidChangeNotification,
            object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemWillSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        
        setupAudioEngine()
        setupEqualizer()
        setupSpectrumAnalyzer()
        
        // Restore saved output device (notification handler will rebuild graph if needed)
        restoreSavedOutputDevice()
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        timeUpdateTimer?.invalidate()
        mixerNode.removeTap(onBus: 0)  // Changed from playerNode - tap is now on mixerNode
        engine.stop()
        // FFT setup is automatically released when set to nil
        fftSetup = nil
    }

    /// The queue changed. `rowsOnly`: the same tracks in the same order with details filled in, which
    /// the playlists repaint rather than reload, so none loses its scroll position or selection.
    func playlistDidChange(rowsOnly: Bool = false) {
        refreshLocalGaplessSuccessor()
        prepareNextLocalCrossfade()
        if rowsOnly { delegate?.audioEngineDidUpdatePlaylistRows() } else { delegate?.audioEngineDidChangePlaylist() }
    }

    func notifyPlaybackOptionsChanged() {
        prepareNextLocalCrossfade()
        NotificationCenter.default.post(name: .audioPlaybackOptionsChanged, object: self)
    }

    private static func clampedBalance(_ value: Float) -> Float {
        max(-1.0, min(1.0, value))
    }

    func captureShufflePlaybackState() -> ShufflePlaybackStateSnapshot {
        ShufflePlaybackStateSnapshot(
            order: shufflePlaybackOrder,
            position: shufflePlaybackPosition,
            pendingRepeatOrder: pendingRepeatShuffleOrder,
            byAlbum: shuffleByAlbum
        )
    }

    /// Puts back the order a failed cast moved on from, once `currentIndex` is back. If Shuffle by Album
    /// was switched meanwhile, that order is of the other kind and a new one is drawn instead.
    func restoreShufflePlaybackState(_ snapshot: ShufflePlaybackStateSnapshot) {
        guard snapshot.byAlbum == shuffleByAlbum else { return rebuildShufflePlaybackOrder(anchoredAt: currentIndex) }
        shufflePlaybackOrder = snapshot.order
        shufflePlaybackPosition = snapshot.position
        pendingRepeatShuffleOrder = snapshot.pendingRepeatOrder
    }

    func clearShufflePlaybackState() {
        shufflePlaybackOrder.removeAll()
        shufflePlaybackPosition = -1
        pendingRepeatShuffleOrder = nil
    }

    func isValidShuffleOrder(_ order: [Int], count: Int) -> Bool {
        guard order.count == count else { return false }
        return Set(order) == Set(0..<count)
    }

    func rebuildShufflePlaybackOrder(anchoredAt index: Int?) {
        guard shuffleEnabled, !playlist.isEmpty else {
            clearShufflePlaybackState()
            return
        }

        if let index, playlist.indices.contains(index) {
            // An album anchored part-way in goes on from there; the rows before it are behind the position.
            let run = shuffleRun(around: index)
            let others = playlist.indices.filter { !run.contains($0) }
            shufflePlaybackOrder = Array(run) + shuffledRuns(of: others).flatMap { $0 }
            shufflePlaybackPosition = index - run.lowerBound
        } else {
            shufflePlaybackOrder = shuffledRuns(of: Array(playlist.indices)).flatMap { $0 }
            shufflePlaybackPosition = -1
        }

        pendingRepeatShuffleOrder = nil
    }

    func startShufflePlaybackCycle(preferredIndices: [Int]? = nil) -> Int? {
        guard shuffleEnabled, !playlist.isEmpty else { return nil }

        let validPreferredIndices = (preferredIndices ?? Array(playlist.indices))
            .filter { $0 >= 0 && $0 < playlist.count }
        let deduplicatedPreferredIndices = Array(NSOrderedSet(array: validPreferredIndices)) as? [Int] ?? validPreferredIndices
        let preferredPool = deduplicatedPreferredIndices.isEmpty ? Array(playlist.indices) : deduplicatedPreferredIndices
        let preferredSet = Set(preferredPool)
        let others = playlist.indices.filter { !preferredSet.contains($0) }

        shufflePlaybackOrder = (shuffledRuns(of: preferredPool) + shuffledRuns(of: others)).flatMap { $0 }
        shufflePlaybackPosition = 0
        pendingRepeatShuffleOrder = nil
        return shufflePlaybackOrder.first
    }

    func invalidateShufflePlaybackStateAfterPlaylistMutation() {
        clearCrossfadeDeclineLatch()

        guard shuffleEnabled else {
            clearShufflePlaybackState()
            return
        }

        rebuildShufflePlaybackOrder(anchoredAt: currentIndex)
    }

    func ensureShufflePlaybackOrderAligned(anchoredAt index: Int?) {
        guard shuffleEnabled else {
            clearShufflePlaybackState()
            return
        }
        guard !playlist.isEmpty else {
            clearShufflePlaybackState()
            return
        }

        if !isValidShuffleOrder(shufflePlaybackOrder, count: playlist.count) {
            rebuildShufflePlaybackOrder(anchoredAt: index)
            return
        }

        if let index, index >= 0, index < playlist.count {
            guard let position = shufflePlaybackOrder.firstIndex(of: index) else {
                rebuildShufflePlaybackOrder(anchoredAt: index)
                return
            }
            shufflePlaybackPosition = position
        }

        if let pendingRepeatShuffleOrder,
           !isValidShuffleOrder(pendingRepeatShuffleOrder, count: playlist.count) {
            self.pendingRepeatShuffleOrder = nil
        }
    }

    private func makeRepeatedShuffleOrder(avoidingImmediateRepeatOf index: Int?) -> [Int] {
        var runs = shuffledRuns(of: Array(playlist.indices))
        if let index, runs.count > 1, runs[0].contains(index) {
            runs.swapAt(0, Int.random(in: 1..<runs.count))
        }
        return runs.flatMap { $0 }
    }

    private func preparedRepeatShuffleOrder() -> [Int] {
        if let pendingRepeatShuffleOrder,
           isValidShuffleOrder(pendingRepeatShuffleOrder, count: playlist.count) {
            return pendingRepeatShuffleOrder
        }

        let order = makeRepeatedShuffleOrder(avoidingImmediateRepeatOf: currentIndex)
        pendingRepeatShuffleOrder = order
        return order
    }

    func alignShufflePlaybackPositionForSelectedTrack(_ index: Int) {
        guard shuffleEnabled else { return }

        ensureShufflePlaybackOrderAligned(anchoredAt: index)
        if let position = shufflePlaybackOrder.firstIndex(of: index) {
            shufflePlaybackPosition = position
            pendingRepeatShuffleOrder = nil
        } else {
            rebuildShufflePlaybackOrder(anchoredAt: index)
        }
    }

    func anchorShufflePlaybackOrder(at index: Int) {
        guard shuffleEnabled else { return }
        rebuildShufflePlaybackOrder(anchoredAt: index)
    }

    /// Goes on from `index` in `order` instead of drawing a new order. No-op without shuffle.
    func adoptShuffleOrder(_ order: [Int], at index: Int) {
        guard shuffleEnabled, isValidShuffleOrder(order, count: playlist.count),
              let position = order.firstIndex(of: index) else { return }
        shufflePlaybackOrder = order
        shufflePlaybackPosition = position
        pendingRepeatShuffleOrder = nil
    }

    func commitShufflePlaybackAdvance(to index: Int) {
        guard shuffleEnabled else { return }
        guard index >= 0 && index < playlist.count else {
            clearShufflePlaybackState()
            return
        }

        ensureShufflePlaybackOrderAligned(anchoredAt: currentIndex)

        if shufflePlaybackPosition >= 0,
           shufflePlaybackPosition + 1 < shufflePlaybackOrder.count,
           shufflePlaybackOrder[shufflePlaybackPosition + 1] == index {
            shufflePlaybackPosition += 1
            pendingRepeatShuffleOrder = nil
            return
        }

        if let pendingRepeatShuffleOrder,
           isValidShuffleOrder(pendingRepeatShuffleOrder, count: playlist.count),
           pendingRepeatShuffleOrder.first == index {
            shufflePlaybackOrder = pendingRepeatShuffleOrder
            shufflePlaybackPosition = 0
            self.pendingRepeatShuffleOrder = nil
            return
        }

        if let position = shufflePlaybackOrder.firstIndex(of: index) {
            shufflePlaybackPosition = position
            pendingRepeatShuffleOrder = nil
        } else {
            rebuildShufflePlaybackOrder(anchoredAt: index)
        }
    }

    func nextShuffleIndexForPlaybackAdvance() -> Int? {
        guard !playlist.isEmpty else { return nil }

        ensureShufflePlaybackOrderAligned(anchoredAt: currentIndex)

        if currentIndex < 0 || currentIndex >= playlist.count {
            if shufflePlaybackOrder.isEmpty {
                rebuildShufflePlaybackOrder(anchoredAt: nil)
            }
            guard let first = shufflePlaybackOrder.first else { return nil }
            shufflePlaybackPosition = 0
            pendingRepeatShuffleOrder = nil
            return first
        }

        if shufflePlaybackPosition >= 0,
           shufflePlaybackPosition + 1 < shufflePlaybackOrder.count {
            shufflePlaybackPosition += 1
            pendingRepeatShuffleOrder = nil
            return shufflePlaybackOrder[shufflePlaybackPosition]
        }

        guard repeatEnabled else { return nil }

        let nextOrder = preparedRepeatShuffleOrder()
        guard let first = nextOrder.first else { return nil }
        shufflePlaybackOrder = nextOrder
        shufflePlaybackPosition = 0
        pendingRepeatShuffleOrder = nil
        return first
    }

    /// The row a manual Next goes to from `index`: past the end of the order the first of another round,
    /// with or without Repeat. Looks only: `commitShufflePlaybackAdvance` moves the position.
    func nextShuffleIndexForManualNavigation(from index: Int) -> Int? {
        guard !playlist.isEmpty else { return nil }

        ensureShufflePlaybackOrderAligned(anchoredAt: currentIndex)

        guard let position = shufflePlaybackOrder.firstIndex(of: index) else { return shufflePlaybackOrder.first }
        guard position + 1 < shufflePlaybackOrder.count else { return preparedRepeatShuffleOrder().first }
        return shufflePlaybackOrder[position + 1]
    }

    /// The row a manual Previous goes to from `index`, round to the last of the order. Looks only.
    func previousShuffleIndexForManualNavigation(from index: Int) -> Int? {
        guard !playlist.isEmpty else { return nil }

        ensureShufflePlaybackOrderAligned(anchoredAt: currentIndex)

        guard let position = shufflePlaybackOrder.firstIndex(of: index), position > 0 else { return shufflePlaybackOrder.last }
        return shufflePlaybackOrder[position - 1]
    }

    func peekNextShuffleIndexForPlayback() -> Int? {
        guard !playlist.isEmpty else { return nil }

        ensureShufflePlaybackOrderAligned(anchoredAt: currentIndex)

        if currentIndex < 0 || currentIndex >= playlist.count {
            return shufflePlaybackOrder.first
        }

        if shufflePlaybackPosition >= 0,
           shufflePlaybackPosition + 1 < shufflePlaybackOrder.count {
            return shufflePlaybackOrder[shufflePlaybackPosition + 1]
        }

        guard repeatEnabled else { return nil }
        return preparedRepeatShuffleOrder().first
    }

    /// The tracks still to play, in play order: the rest of the shuffle order (or of the list).
    /// Repeat without shuffle is repeat-one, so only the current track. Shuffle with repeat stops at
    /// the end: the wrap draws a new order (`preparedRepeatShuffleOrder`). Reads only — nothing is realigned.
    var upcomingIndices: [Int] {
        if repeatEnabled && !shuffleEnabled { return playlist.indices.contains(currentIndex) ? [currentIndex] : [] }
        let order = playOrder
        let position = min(max(hasShuffleOrder ? shufflePlaybackPosition : currentIndex, -1), order.count - 1)
        return Array(order[(position + 1)...])
    }

    /// Every row in play order: the shuffle order, or the list's own.
    var playOrder: [Int] { hasShuffleOrder ? shufflePlaybackOrder : Array(playlist.indices) }

    private var hasShuffleOrder: Bool { shuffleEnabled && shufflePlaybackOrder.count == playlist.count }

    @objc private func handleSpectrumSettingsChanged() {
        if let saved = UserDefaults.standard.string(forKey: "spectrumNormalizationMode"),
           let mode = SpectrumNormalizationMode(rawValue: saved) {
            spectrumNormalizationMode = mode
        }
    }

    @objc private func handleSystemWillSleep() {
        guard state == .playing,
              !isStreamingPlayback,
              !isCastingActive,
              let startDate = playbackStartDate else {
            return
        }

        let clockState = Self.freezeLocalPlaybackClockForSleep(
            currentTime: _currentTime,
            playbackStartDate: startDate,
            playbackRate: playbackSpeed,
            now: Date()
        )
        _currentTime = clockState.currentTime
        lastReportedTime = clockState.currentTime
        playbackStartDate = clockState.playbackStartDate
        suspendedLocalPlaybackClockForSleep = clockState.suspendedForSleep
        stopTimeUpdates()
    }

    @objc private func handleSystemDidWake() {
        guard suspendedLocalPlaybackClockForSleep else { return }

        let clockState = Self.resumeLocalPlaybackClockAfterSleep(
            currentTime: _currentTime,
            suspendedForSleep: suspendedLocalPlaybackClockForSleep,
            state: state,
            now: Date()
        )
        let shouldRestartTimeUpdates = state == .playing && clockState.playbackStartDate != nil
        _currentTime = clockState.currentTime
        lastReportedTime = clockState.currentTime
        playbackStartDate = clockState.playbackStartDate
        suspendedLocalPlaybackClockForSleep = clockState.suspendedForSleep

        if shouldRestartTimeUpdates {
            startTimeUpdates()
        }
    }

    // MARK: - Playback position and load-failure state

    /// Last time reported to delegate (updated every 0.1s by timer)
    var lastReportedTime: TimeInterval = 0

    /// Track the current playback position (updated during seek)
    var _currentTime: TimeInterval = 0

    /// Reference date when playback started/resumed (for manual time tracking)
    var playbackStartDate: Date?

    /// Tracks that failed to open back to back since the last successful load.
    ///
    /// The only thing that terminates `advancePastFailedTrack`: one bad file is skipped, but an
    /// unmounted volume fails *every* entry, and without this the queue would walk itself forever.
    var consecutiveTrackLoadFailures = 0
}
