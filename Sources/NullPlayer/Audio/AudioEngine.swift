import AVFoundation
import AppKit
import Accelerate
import CoreAudio
import AudioToolbox
import AudioStreaming
import NullPlayerCore
import ObjCExceptionCatcher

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
    func rebuildAudioGraphForTesting() {
        rebuildAudioGraph()
    }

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

    private struct ShufflePlaybackStateSnapshot {
        let order: [Int]
        let position: Int
        let pendingRepeatOrder: [Int]?
    }

    private struct RadioSession {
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
    private var engine = AVAudioEngine()
    
    /// Audio player node
    private var playerNode = AVAudioPlayerNode()
    
    /// Active EQ layout. Classic mode keeps the legacy 10-band layout; modern mode uses 21 bands.
    /// The underlying `eqNode` is always a fixed 21-band node; this describes which layout's
    /// bands are currently active. Switching layouts reprograms the live node in place.
    private var activeEQConfiguration: EQConfiguration

    /// Canonical per-layout gain arrays keyed by `EQConfiguration.name`.
    /// Each layout keeps its own exact gains so a round-trip switch
    /// (classic→modern→classic) restores bit-identical gains instead of repeatedly
    /// remapping through the lossy `EQBandRemapper`. The remapper seeds a layout only
    /// the first time it is used.
    ///
    /// The source of truth for the live node's gains, not a cache of them: the active layout always
    /// has an entry (`programEQNode` records the one it applies) and `setEQBand` writes both. Saved
    /// with the session as `eqBandsByLayout`.
    private(set) var canonicalGains: [String: [Float]] = [:]

    /// Equalizer — a fixed 21-band layout; replaced only during graph failure recovery.
    private var eqNode: AVAudioUnitEQ
    
    /// Mixer node to combine player nodes (class property for graph rebuilding)
    private var mixerNode = AVAudioMixerNode()

    /// Reference Tuning controller. Owns the pitch-shift nodes used in both the
    /// local AVAudioEngine graph and the AudioStreaming graph.
    let tuningController = PitchTuningController()
    let wmpWOWController = WMPWOWController(defaults: .standard)
    /// EQ profiles: the current track's assigned curve (or the Studio's edit), before pitch and EQ.
    let eqProfileController = EQProfileController()

    /// Current audio file (for local files)
    private var audioFile: AVAudioFile?
    
    /// Streaming audio player (for HTTP URLs like Plex) - uses AudioStreaming library
    /// This routes audio through AVAudioEngine so EQ affects streaming audio
    private var streamingPlayer: StreamingAudioPlayer?
    private(set) var isStreamingPlayback: Bool = false
    private var streamingPlaybackConfirmed: Bool = false
    private var isLoadingNewStreamingTrack: Bool = false
    
    /// Guard against concurrent loadTrack() calls which can cause both local and streaming players to be active
    private var isLoadingTrack: Bool = false

    /// Background queue for normalization analysis and failure filesystem checks.
    private let deferredIOQueue = DispatchQueue(label: "NullPlayer.AudioEngine.deferredIO", qos: .userInitiated)

    /// Token used to invalidate stale in-flight normalization analyses.
    private var normalizationAnalysisToken: UInt64 = 0

    private let gaplessPreparation = CancellablePreparation<UUID>()
    private let localTrackPreparation = CancellablePreparation<LocalTrackPreparation.Request>()

    /// Failed-track advances use their own generation; cancellation of a local worker is explicit.
    private var deferredLocalTrackLoadToken: UInt64 = 0
    private var localPlaybackIntent: PlaybackState { localTrackPreparation.payload?.intent ?? state }

    private func cancelPendingLocalLoad() {
        deferredLocalTrackLoadToken &+= 1
        localTrackPreparation.reset()
    }

    /// The Play Now whose film is with the video window. The film fails after `startPlayNowLocally`
    /// has returned, so the request's bound and rollback are held here until the film ends; the
    /// next film hand-off (`loadTrack`) replaces it.
    private var videoPlayNow: PlayNowRequest?

    /// The video `loadTrack` has handed to the video player but which has not reached it yet: the
    /// hand-off runs on the next main-queue turn, so until then `isVideoActivePlayback` is false.
    private var pendingVideoHandOffTrackID: UUID?

    /// Tracks whether the local playback clock was intentionally frozen for a sleep cycle.
    private var suspendedLocalPlaybackClockForSleep = false

    /// In-flight placeholder resolution tasks keyed by the placeholder's track ID, which a queue
    /// edit cannot move.
    private var placeholderResolutionTasks: [UUID: Task<Void, Never>] = [:]

    /// One-shot stale URL refresh guard for the current playback attempt.
    private var staleStreamingRefreshRetriedServiceIdentity: String?
    
    /// Current playback state
    private(set) var state: PlaybackState = .stopped {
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
    
    private var currentTrackStorage: Track?

    /// The playing track. Setting it is a track change: everything that reacts to a new song runs.
    /// A format filled in on the same track goes through `applyFormatUpdates` instead.
    private(set) var currentTrack: Track? {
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
    private(set) var playlist: [Track] = []
    
    /// Current track index in playlist
    private(set) var currentIndex: Int = -1

    /// Base index for cue boundary detection (reset each load, used to detect boundary crossings within same file)
    private var cueBoundaryBaseIndex: Int = -1

    /// Stable shuffled traversal state used for auto-advance and manual next/previous.
    private var shufflePlaybackOrder: [Int] = []
    private var shufflePlaybackPosition: Int = -1
    private var pendingRepeatShuffleOrder: [Int]?
    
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
            notifyPlaybackOptionsChanged()
        }
    }
    
    /// Repeat mode
    var repeatEnabled: Bool = false {
        didSet {
            clearCrossfadeDeclineLatch()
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
    private var normalizationGain: Float = 1.0
    
    /// Target loudness level for normalization (in dB, typical is -14 LUFS for streaming)
    private let targetLoudnessDB: Float = -14.0
    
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
    private var crossfadesTracks: Bool { sweetFadeEnabled && !sweetFadeOutOnly }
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
    private lazy var outputFades = OutputFades { [weak self] in self?.applyOutputFades() }

    private func applyOutputFades() {
        applyNormalizationGain()
        streamingPlayer?.fadeGain = outputFades.gain
    }

    /// Fade Out Only's gain at `position`. Starting the clock and its tick refresh it, and so does a seek, since
    /// the tick does not run while paused.
    private func refreshEndFade(at position: TimeInterval) {
        let trackDuration = duration
        let fades = fadesOutTrackEnds && !isCastingActive && trackDuration > 0
        outputFades.updateEndFade(remaining: trackDuration - position, over: fades ? sweetFadeDuration : nil)
    }

    /// Resume the players with `resumePlayers`, fading in from silence; a pause still fading out
    /// is taken over instead, so it never lands. Only a resume from pause fades in: a start from
    /// stopped plays at full level.
    private func fadeInResume(_ resumePlayers: () -> Void) {
        if state == .paused, pauseFadeEnabled, outputFades.transport.gain == 1 { outputFades.transport.set(0) }
        resumePlayers()
        outputFades.transport.ramp(to: 1)
    }

    /// Whether a crossfade is currently in progress
    private var isCrossfading: Bool = false
    
    /// Timer for volume ramping during crossfade
    private var crossfadeTimer: Timer?
    
    /// Secondary player node for crossfade (local files)
    private var crossfadePlayerNode = AVAudioPlayerNode()
    
    /// Audio file for crossfade player
    private var crossfadeAudioFile: AVAudioFile?
    
    /// Secondary streaming player for crossfade
    private var crossfadeStreamingPlayer: StreamingAudioPlayer?
    
    /// The incoming crossfade track. Its row is looked up when the fade completes, so any queue
    /// edit meanwhile (drag, Sort, Reverse, Remove, an insert) still marks the track that plays.
    private var crossfadeTargetID: UUID?
    
    /// Track whether primary or crossfade player is currently "active" for local playback
    /// When a crossfade completes, the crossfade player becomes the primary
    private var crossfadePlayerIsActive: Bool = false

    /// Wall-clock time when the incoming local crossfade node started rendering.
    private var crossfadeIncomingStartDate: Date?

    /// Boundary where Sweet Fades was declined, to avoid re-checking every timer tick.
    private var crossfadeDeclinedForBoundary: (index: Int, count: Int)?

    private let localCrossfadePreparation = LocalCrossfadePreparation()

    /// The local file pre-scheduled behind the current one for gapless playback. Held by track ID,
    /// as the streaming successor is: a drag that only moves its row keeps it scheduled (M105).
    private var localGaplessSuccessor: (file: AVAudioFile, trackID: UUID)?
    /// The streaming track queued for gapless playback. AudioStreaming cannot take a queued URL
    /// back, so a queue edit leaves it queued; the handoff looks its row up by ID (M74).
    private var streamingGaplessSuccessorID: UUID?

    private func clearGaplessSuccessor() {
        gaplessPreparation.reset()
        localGaplessSuccessor = nil
        streamingGaplessSuccessorID = nil
    }

    /// The row of the queued streaming successor, or nil once it has left the queue. Either way the
    /// ID is spent: a nil row sends the advance down the normal path, which loads the next row.
    func takeStreamingGaplessSuccessorRow() -> Int? {
        let row = playlistRow(of: streamingGaplessSuccessorID)
        streamingGaplessSuccessorID = nil
        return row
    }

    /// The row a queued successor or fade target holds now, or nil once it has left the queue.
    private func playlistRow(of id: UUID?) -> Int? {
        id.flatMap { uuid in playlist.firstIndex { $0.id == uuid } }
    }
    
    /// Generation counter to track which completion handler is valid
    /// Incremented on each seek/load to invalidate old completion handlers
    private var playbackGeneration: Int = 0
    
    /// Debounce work item for streaming seeks to prevent rapid seek overload
    private var streamingSeekWorkItem: DispatchWorkItem?
    
    /// Work item for resetting the seeking flag after a delay
    private var streamingSeekResetWorkItem: DispatchWorkItem?
    
    /// Flag to track if we're in the middle of a seek operation
    private var isSeekingStreaming: Bool = false
    
    /// Timer for time updates
    private var timeUpdateTimer: Timer?

    private let radioSessionCheckpointInterval: TimeInterval = 30 * 60
    private var activeRadioSession: RadioSession?
    
    /// Spectrum analyzer data (75 bands for classic skin-style visualization)
    private(set) var spectrumData: [Float] = Array(repeating: 0, count: 75)
    
    /// Running peak averages for adaptive spectrum normalization (per frequency region)
    /// Index 0 = bass (bands 0-24), 1 = mid (bands 25-49), 2 = treble (bands 50-74)
    private var spectrumRegionPeaks: [Float] = [0.0, 0.0, 0.0]
    
    /// Smoothed reference levels for each region (prevents pulsing from max() jumps)
    private var spectrumRegionReferenceLevels: [Float] = [0.0, 0.0, 0.0]
    
    /// Global adaptive peak for adaptive normalization mode
    private var spectrumGlobalPeak: Float = 0.0
    
    /// Smoothed global reference level (prevents pulsing from max() jumps)
    private var spectrumGlobalReferenceLevel: Float = 0.0
    
    /// Current spectrum normalization mode (cached from UserDefaults, updated via notification)
    private var spectrumNormalizationMode: SpectrumNormalizationMode = .accurate
    
    /// Real-time BPM detector for tempo display
    private let bpmDetector = BPMDetector()
    
    
    /// Raw PCM audio data for waveform visualization (mono, normalized -1 to 1)
    private(set) var pcmData: [Float] = Array(repeating: 0, count: 512)
    
    /// PCM sample rate for visualization timing
    private(set) var pcmSampleRate: Double = 44100
    
    /// Reusable userInfo dict for PCM notifications (avoids per-callback allocation)
    private var pcmUserInfo: [String: Any] = [:]

    /// Reusable 576-sample stereo waveform buffers for vis_classic exact mode
    private var waveformLeftU8 = [UInt8](repeating: 128, count: 576)
    private var waveformRightU8 = [UInt8](repeating: 128, count: 576)
    private var waveformUserInfo: [String: Any] = [:]
    private var waveformLeftRing = [Float](repeating: 0, count: 8192)
    private var waveformRightRing = [Float](repeating: 0, count: 8192)
    private var waveformRingReadIndex = 0
    private var waveformRingWriteIndex = 0
    private var waveformRingCount = 0

    /// FFT setup for spectrum analysis
    private var fftSetup: vDSP_DFT_Setup?
    private let fftSize: Int = 2048  // Match streaming FFT for consistent display
    
    // MARK: - Spectrum Update Throttling (Memory Optimization)
    
    /// Last time spectrum notification was posted (throttle to 60Hz max)
    private var lastSpectrumUpdateTime: CFAbsoluteTime = 0
    private let spectrumUpdateInterval: CFAbsoluteTime = 1.0 / 60.0  // 60Hz max
    
    /// Flag to coalesce main queue PCM dispatches
    private var pendingPcmUpdate = false

    /// Latest spectrum frame waiting for the main queue. Protected because FFT runs
    /// off-main while UI consumers read on main.
    private let spectrumUpdateLock = NSLock()
    private var pendingSpectrumFrame: [Float]?
    private var spectrumUpdateScheduled = false
    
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
    private var fftSamples = [Float](repeating: 0, count: 2048)
    private var fftWindow = [Float](repeating: 0, count: 2048)
    private var fftRealIn = [Float](repeating: 0, count: 2048)
    private var fftImagIn = [Float](repeating: 0, count: 2048)
    private var fftRealOut = [Float](repeating: 0, count: 2048)
    private var fftImagOut = [Float](repeating: 0, count: 2048)
    private var fftMagnitudes = [Float](repeating: 0, count: 1024)
    private var fftLogMagnitudes = [Float](repeating: 0, count: 1024)
    private var fftNewSpectrum = [Float](repeating: 0, count: 75)
    private var fftPcmSamples = [Float](repeating: 0, count: 512)
    /// Pre-allocated stereo PCM buffers (512 samples each for left and right channels)
    private var stereoPcmLeft = [Float](repeating: 0, count: 512)
    private var stereoPcmRight = [Float](repeating: 0, count: 512)
    /// Pre-allocated full-rate stereo PCM buffers (2048 samples each for left and right channels)
    private var fullStereoPcmLeft = [Float](repeating: 0, count: 2048)
    private var fullStereoPcmRight = [Float](repeating: 0, count: 2048)

    /// Pre-computed frequency weights for spectrum analyzer (light compensation)
    private let spectrumFrequencyWeights: [Float] = {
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
    private let spectrumBandwidthScales: [Float] = {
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
    private(set) var currentOutputDeviceID: AudioDeviceID? {
        didSet { routeStreamingPlayers() }
    }

    @objc private func handleOutputRoutingChanged() {
        routeStreamingPlayers()
    }

    /// Streams have their own output unit, which `setOutputDevice` never reaches; point both at
    /// the selected device, or at the macOS default when System Default is selected or the
    /// selected device has been unplugged.
    private func routeStreamingPlayers() {
        let outputs = AudioOutputManager.shared
        let selected = currentOutputDeviceID.flatMap { id in outputs.outputDevices.contains { $0.id == id } ? id : nil }
        let deviceID = selected ?? outputs.getDefaultOutputDeviceID()
        streamingPlayer?.outputDeviceID = deviceID
        crossfadeStreamingPlayer?.outputDeviceID = deviceID
    }

    /// Audio route/configuration changes can arrive in bursts while macOS is switching
    /// devices, Zoom routes, AirPlay/Sonos, or Wi-Fi-backed outputs.
    private let audioGraphRecovery: AudioGraphRecoveryCoordinator
    private var audioGraphNeedsReplacement = false

    /// Set while `rebuildAudioGraph()` mutates the graph on main, and read from the
    /// AVAudioEngineConfigurationChange delivery thread (an unspecified thread) so that
    /// notifications our own mutation provokes are dropped rather than queued. Guarded
    /// because of that cross-thread access; `engine` itself is never read off main.
    private let audioGraphRebuildFlagLock = NSLock()
    private var _isRebuildingAudioGraph = false
    private var _audioConfigChangeArrivedDuringRebuild = false
    private var isRebuildingAudioGraph: Bool {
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
    private func noteConfigChangeIfRebuilding() -> Bool {
        audioGraphRebuildFlagLock.lock()
        defer { audioGraphRebuildFlagLock.unlock() }
        guard _isRebuildingAudioGraph else { return false }
        _audioConfigChangeArrivedDuringRebuild = true
        return true
    }

    private func takeConfigChangeArrivedDuringRebuild() -> Bool {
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
    private var isAdvancingCastTrack = false
    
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
    private func playlistDidChange(rowsOnly: Bool = false) {
        refreshLocalGaplessSuccessor()
        prepareNextLocalCrossfade()
        if rowsOnly { delegate?.audioEngineDidUpdatePlaylistRows() } else { delegate?.audioEngineDidChangePlaylist() }
    }

    private func notifyPlaybackOptionsChanged() {
        prepareNextLocalCrossfade()
        NotificationCenter.default.post(name: .audioPlaybackOptionsChanged, object: self)
    }

    private static func clampedBalance(_ value: Float) -> Float {
        max(-1.0, min(1.0, value))
    }

    private func captureShufflePlaybackState() -> ShufflePlaybackStateSnapshot {
        ShufflePlaybackStateSnapshot(
            order: shufflePlaybackOrder,
            position: shufflePlaybackPosition,
            pendingRepeatOrder: pendingRepeatShuffleOrder
        )
    }

    private func restoreShufflePlaybackState(_ snapshot: ShufflePlaybackStateSnapshot) {
        shufflePlaybackOrder = snapshot.order
        shufflePlaybackPosition = snapshot.position
        pendingRepeatShuffleOrder = snapshot.pendingRepeatOrder
    }

    private func clearShufflePlaybackState() {
        shufflePlaybackOrder.removeAll()
        shufflePlaybackPosition = -1
        pendingRepeatShuffleOrder = nil
    }

    private func isValidShuffleOrder(_ order: [Int], count: Int) -> Bool {
        guard order.count == count else { return false }
        return Set(order) == Set(0..<count)
    }

    private func rebuildShufflePlaybackOrder(anchoredAt index: Int?) {
        guard shuffleEnabled, !playlist.isEmpty else {
            clearShufflePlaybackState()
            return
        }

        var indices = Array(0..<playlist.count)
        if let index, index >= 0, index < playlist.count {
            indices.removeAll { $0 == index }
            indices.shuffle()
            shufflePlaybackOrder = [index] + indices
            shufflePlaybackPosition = 0
        } else {
            indices.shuffle()
            shufflePlaybackOrder = indices
            shufflePlaybackPosition = -1
        }

        pendingRepeatShuffleOrder = nil
    }

    private func startShufflePlaybackCycle(preferredIndices: [Int]? = nil) -> Int? {
        guard shuffleEnabled, !playlist.isEmpty else { return nil }

        let validPreferredIndices = (preferredIndices ?? Array(playlist.indices))
            .filter { $0 >= 0 && $0 < playlist.count }
        let deduplicatedPreferredIndices = Array(NSOrderedSet(array: validPreferredIndices)) as? [Int] ?? validPreferredIndices
        let preferredPool = deduplicatedPreferredIndices.isEmpty ? Array(playlist.indices) : deduplicatedPreferredIndices
        guard let startIndex = preferredPool.randomElement() else { return nil }

        let preferredSet = Set(preferredPool)
        var remainingPreferred = preferredPool.filter { $0 != startIndex }
        remainingPreferred.shuffle()

        var remainingOther = playlist.indices.filter { index in
            index != startIndex && !preferredSet.contains(index)
        }
        remainingOther.shuffle()

        shufflePlaybackOrder = [startIndex] + remainingPreferred + remainingOther
        shufflePlaybackPosition = 0
        pendingRepeatShuffleOrder = nil
        return startIndex
    }

    private func invalidateShufflePlaybackStateAfterPlaylistMutation() {
        clearCrossfadeDeclineLatch()

        guard shuffleEnabled else {
            clearShufflePlaybackState()
            return
        }

        rebuildShufflePlaybackOrder(anchoredAt: currentIndex)
    }

    private func ensureShufflePlaybackOrderAligned(anchoredAt index: Int?) {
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
        var order = Array(0..<playlist.count)
        order.shuffle()

        if let index, order.count > 1, order.first == index {
            let swapIndex = Int.random(in: 1..<order.count)
            order.swapAt(0, swapIndex)
        }

        return order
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

    private func alignShufflePlaybackPositionForSelectedTrack(_ index: Int) {
        guard shuffleEnabled else { return }

        ensureShufflePlaybackOrderAligned(anchoredAt: index)
        if let position = shufflePlaybackOrder.firstIndex(of: index) {
            shufflePlaybackPosition = position
            pendingRepeatShuffleOrder = nil
        } else {
            rebuildShufflePlaybackOrder(anchoredAt: index)
        }
    }

    private func anchorShufflePlaybackOrder(at index: Int) {
        guard shuffleEnabled else { return }
        rebuildShufflePlaybackOrder(anchoredAt: index)
    }

    private func commitShufflePlaybackAdvance(to index: Int) {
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

    private func nextShuffleIndexForPlaybackAdvance() -> Int? {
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

    private func nextShuffleIndexForManualNavigation() -> Int? {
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

        let nextOrder = makeRepeatedShuffleOrder(avoidingImmediateRepeatOf: currentIndex)
        guard let first = nextOrder.first else { return nil }
        shufflePlaybackOrder = nextOrder
        shufflePlaybackPosition = 0
        pendingRepeatShuffleOrder = nil
        return first
    }

    private func previousShuffleIndexForManualNavigation() -> Int? {
        guard !playlist.isEmpty else { return nil }

        ensureShufflePlaybackOrderAligned(anchoredAt: currentIndex)

        if currentIndex < 0 || currentIndex >= playlist.count {
            if shufflePlaybackOrder.isEmpty {
                rebuildShufflePlaybackOrder(anchoredAt: nil)
            }
            guard !shufflePlaybackOrder.isEmpty else { return nil }
            shufflePlaybackPosition = shufflePlaybackOrder.count - 1
            pendingRepeatShuffleOrder = nil
            return shufflePlaybackOrder[shufflePlaybackPosition]
        }

        if shufflePlaybackPosition > 0 {
            shufflePlaybackPosition -= 1
            pendingRepeatShuffleOrder = nil
            return shufflePlaybackOrder[shufflePlaybackPosition]
        }

        guard !shufflePlaybackOrder.isEmpty else { return nil }
        shufflePlaybackPosition = shufflePlaybackOrder.count - 1
        pendingRepeatShuffleOrder = nil
        return shufflePlaybackOrder[shufflePlaybackPosition]
    }

    private func peekNextShuffleIndexForPlayback() -> Int? {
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
        let shuffled = shuffleEnabled && shufflePlaybackOrder.count == playlist.count
        let order = shuffled ? shufflePlaybackOrder : Array(playlist.indices)
        let position = min(max(shuffled ? shufflePlaybackPosition : currentIndex, -1), order.count - 1)
        return Array(order[(position + 1)...])
    }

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

    // MARK: - Setup
    
    /// The local chain from the players' mixer on, in signal order; each node feeds the next and the
    /// last feeds `mainMixerNode`. Setup, rebuild and replacement all walk this, so a new stage is
    /// one entry here.
    ///
    ///     playerNode ─┐
    ///                 ├─► mixerNode ─► EQ profile ─► pitch ─► EQ ─► WMP enhancements ─► main mixer
    ///     crossfade ──┘
    ///
    /// Pitch sits AFTER the mixer so a single instance handles both player + crossfade, and the
    /// spectrum tap on mixerNode keeps capturing pre-profile, pre-pitch (source) frequencies.
    private var localEffectChain: [AVAudioNode] {
        [mixerNode, eqProfileController.localNode, tuningController.localPitchNode, eqNode, wmpWOWController.localNode]
    }

    private var localGraphNodes: [AVAudioNode] { [playerNode, crossfadePlayerNode] + localEffectChain }

    /// Attach whatever of the local graph is not attached: everything on a new engine, a replaced
    /// node, or one a failed rebuild detached.
    private func attachLocalGraph() {
        for node in localGraphNodes where !engine.attachedNodes.contains(node) {
            engine.attach(node)
        }
    }

    private func connectLocalGraph(format: AVAudioFormat) {
        engine.connect(playerNode, to: mixerNode, format: format)
        engine.connect(crossfadePlayerNode, to: mixerNode, format: format)
        let chain = localEffectChain
        for (node, next) in zip(chain, chain.dropFirst() + [engine.mainMixerNode as AVAudioNode]) {
            engine.connect(node, to: next, format: format)
        }
    }

    private func setupAudioEngine() {
        attachLocalGraph()
        // Get the standard format from the mixer
        let mixerFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        connectLocalGraph(format: mixerFormat)

        // Player nodes stay at unity gain (1.0) - volume applied at mainMixerNode
        // This ensures the spectrum tap captures volume-independent audio
        playerNode.volume = 1.0
        crossfadePlayerNode.volume = 0  // Still starts silent for crossfade
        playerNode.pan = balance
        crossfadePlayerNode.pan = balance
        
        // Apply initial volume to mainMixerNode (after EQ, before output)
        engine.mainMixerNode.outputVolume = volume
        
        // EQ is disabled (bypassed) by default - user must enable it
        eqNode.bypass = true
        
        // Load audio preferences
        loadAudioPreferences()
        
        // Prepare engine
        engine.prepare()
    }
    
    /// Load audio quality preferences from UserDefaults
    private func loadAudioPreferences() {
        gaplessPlaybackEnabled = UserDefaults.standard.bool(forKey: "gaplessPlaybackEnabled")
        volumeNormalizationEnabled = UserDefaults.standard.bool(forKey: "volumeNormalizationEnabled")
        sweetFadeEnabled = UserDefaults.standard.bool(forKey: "sweetFadeEnabled")
        // Load sweet fade duration with default of 5.0 seconds
        let savedDuration = UserDefaults.standard.double(forKey: "sweetFadeDuration")
        sweetFadeDuration = savedDuration > 0 ? savedDuration : 5.0
        sweetFadeOutOnly = UserDefaults.standard.bool(forKey: "sweetFadeOutOnly")
        pauseFadeEnabled = UserDefaults.standard.object(forKey: "pauseFadeEnabled") as? Bool ?? true
        tuningController.loadFromDefaults()
    }

    // MARK: - Reference Tuning

    /// Apply a Reference Tuning preset and persist it. Use `.off` to disable.
    func setTuningPreset(_ preset: PitchTuningController.Preset, persist: Bool = true) {
        tuningController.applyPreset(preset)
        if persist { tuningController.saveToDefaults() }
    }

    /// Direct cents override (used by --tuning-offset-cents). Source defaults to 440.
    /// Out-of-range cents are clamped by PitchTuningController.
    func setTuningOffsetCents(_ cents: Double, persist: Bool = true) {
        let source = 440.0
        let target = source * pow(2.0, cents / 1200.0)
        tuningController.applyPreset(.custom(source: source, target: target))
        if persist { tuningController.saveToDefaults() }
    }

    func setTuningEnabled(_ enabled: Bool, persist: Bool = true) {
        tuningController.setEnabled(enabled)
        if persist { tuningController.saveToDefaults() }
    }

    // MARK: - Playback Speed

    var playbackSpeed: Float {
        tuningController.rate
    }

    /// Apply tempo-preserving playback speed and persist it.
    func setPlaybackSpeed(_ value: Float, persist: Bool = true) {
        if !isStreamingPlayback, !isAnyCastingActive, state == .playing {
            _currentTime = currentTime
            lastReportedTime = _currentTime
            playbackStartDate = Date()
        }

        tuningController.setRate(value)
        if persist { tuningController.saveToDefaults() }

        let rate = tuningController.rate
        streamingPlayer?.rate = rate
        crossfadeStreamingPlayer?.rate = rate
        notifyPlaybackOptionsChanged()
    }
    
    // MARK: - Audio Configuration Change Handling
    
    /// Handle audio configuration changes (device format changes)
    /// Called when AVAudioEngine detects a configuration change (e.g., device sample rate changed)
    @objc private func handleAudioConfigChange(_ notification: Notification) {
        // This notification is delivered on an unspecified thread. `engine` is a `var`
        // reassigned on main by replaceFailedAudioGraph(), so its identity is compared on
        // main; only the lock-guarded rebuild flag is safe to read here.
        guard let notifyingEngine = notification.object as? AVAudioEngine,
              !noteConfigChangeIfRebuilding() else { return }
        NSLog("AudioEngine: Configuration change detected")

        DispatchQueue.main.async { [weak self] in
            guard let self, notifyingEngine === self.engine else { return }

            self.audioGraphRecovery.scheduleConfigurationChange { [weak self] in
                guard let self else { return }

                // Reset the recovery budget here rather than when the notification
                // arrived: until this point the graph is still unusable, and clearing the
                // deferred state early opens a window where playback paths see a ready
                // gate and schedule onto a graph that has not been rebuilt yet.
                self.audioGraphRecovery.startNewRecoveryCycle()

                guard CastManager.shared.activeSession == nil, !self.isAnyCastingActive else {
                    self.audioGraphRecovery.deferRebuild()
                    NSLog("AudioEngine: Deferring graph rebuild while cast routing is active")
                    return
                }

                self.rebuildAudioGraph()
            }
        }
    }

    /// Whether playing this track renders through the local AVAudioEngine graph.
    /// Streaming tracks run on AudioStreaming's own engine and EQ, so local graph
    /// recovery must never gate them.
    static func playbackUsesLocalAudioGraph(_ track: Track) -> Bool {
        track.playbackRoute == .local
    }

    /// True while the local graph must not carry playback: either recovery is pending, or a
    /// failed replacement left its audio units unusable. `audioGraphNeedsReplacement` is
    /// tracked separately from the coordinator's state and outlives a recovery-cycle reset,
    /// so both have to be consulted before scheduling onto the graph.
    private var isAudioGraphUnusableForPlayback: Bool {
        audioGraphRecovery.isDeferred || audioGraphNeedsReplacement
    }

    /// Applies a deferred local graph rebuild once cast routing has fully cleared.
    /// Returns false when callers should avoid starting or scheduling playback.
    @discardableResult
    private func rebuildAudioGraphIfDeferredAfterCast(clearPendingIntentOnSuccess: Bool = true) -> Bool {
        guard isAudioGraphUnusableForPlayback else { return true }
        guard CastManager.shared.activeSession == nil, !isAnyCastingActive else { return false }

        NSLog("AudioEngine: Applying deferred graph rebuild before local playback")
        rebuildAudioGraph()
        if clearPendingIntentOnSuccess, !isAudioGraphUnusableForPlayback {
            audioGraphRecovery.clearPendingIntent()
        }
        return !isAudioGraphUnusableForPlayback
    }

    private func deferPlaybackIntentUntilAudioGraphReady(_ intent: AudioGraphRecoveryIntent) {
        audioGraphRecovery.startNewRecoveryCycle()
        audioGraphRecovery.deferRebuild()
        audioGraphRecovery.replacePendingIntent(with: intent)
        scheduleDeferredAudioGraphRebuildRetry()
    }

    private func scheduleDeferredAudioGraphRebuildRetry() {
        audioGraphRecovery.scheduleRetry { [weak self] in
            guard let self else { return }

            guard self.isAudioGraphUnusableForPlayback else { return }
            guard self.rebuildAudioGraphIfDeferredAfterCast(clearPendingIntentOnSuccess: false) else {
                self.scheduleDeferredAudioGraphRebuildRetry()
                return
            }

            self.replayPendingDeferredAudioGraphPlaybackIntent()
        }
    }

    private func replayPendingDeferredAudioGraphPlaybackIntent() {
        guard let intent = audioGraphRecovery.takePendingIntent() else { return }

        switch intent {
        case .play:
            play()
        case .playTrack(let index):
            playTrack(at: index)
        case .playNow(let request):
            if request.isInPlace(in: playlist) {
                startPlayNowLocally(request)
                // A failed Play Now takes its tracks back out of the playlist.
                playlistDidChange()
            } else if let index = playlist.firstIndex(where: { $0.id == request.startTrackID }) {
                // The playlist was edited while the request was held, so its skip bound and
                // rollback no longer point at its tracks; play the chosen track as a plain Play.
                playTrack(at: index)
            }
        case .loadTrack(let index, let intent, let transport):
            loadTrack(at: index, intent: intent, transport: transport)
        case .loadLocalImmediate(let index):
            guard index >= 0, index < playlist.count else { return }
            loadLocalTrackForImmediatePlayback(playlist[index], at: index)
        }
    }

    private func moveToNonPlayingStateAfterGraphRebuildFailure(
        position: TimeInterval,
        fallbackState: PlaybackState = .paused
    ) {
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false
        _currentTime = position
        lastReportedTime = position
        state = fallbackState
        stopTimeUpdates()
    }

    private func reconnectAudioGraph(format mixerFormat: AVAudioFormat) -> Bool {
        var exceptionError: NSError?
        let connected = NPObjCExceptionCatch({
            #if DEBUG
            self.audioGraphRecovery.injectFaultForTesting(at: "connect")
            #endif
            self.attachLocalGraph()
            self.connectLocalGraph(format: mixerFormat)
        }, &exceptionError)

        guard connected else {
            let reason = exceptionError?.localizedFailureReason
                ?? exceptionError?.localizedDescription
                ?? "unknown Objective-C exception"
            NSLog("AudioEngine: AVAudioEngine graph reconnect failed; deferring rebuild: %@", reason)
            audioGraphRecovery.deferRebuild()
            return false
        }

        return true
    }

    private func disconnectAudioGraphForRebuild() -> Bool {
        var exceptionError: NSError?
        let disconnected = NPObjCExceptionCatch({
            #if DEBUG
            self.audioGraphRecovery.injectFaultForTesting(at: "disconnect")
            #endif
            let attached = self.engine.attachedNodes
            for node in self.localGraphNodes where attached.contains(node) {
                self.engine.disconnectNodeOutput(node)
            }
        }, &exceptionError)

        guard disconnected else {
            let reason = exceptionError?.localizedFailureReason
                ?? exceptionError?.localizedDescription
                ?? "unknown Objective-C exception"
            NSLog("AudioEngine: AVAudioEngine graph disconnect failed; deferring rebuild: %@", reason)
            audioGraphRecovery.deferRebuild()
            return false
        }

        return true
    }

    /// Replace every local node; none of the failed graph's audio units are reused.
    private func replaceFailedAudioGraph() -> Bool {
        audioGraphNeedsReplacement = true
        audioGraphRecovery.deferRebuild()
        NSLog("AudioEngine: Replacing failed local audio graph")
        let bypass = eqNode.bypass
        let preamp = eqNode.globalGain
        NotificationCenter.default.removeObserver(self, name: .AVAudioEngineConfigurationChange, object: engine)
        // This is the engine that just raised an Objective-C exception. `mainMixerNode`
        // realizes a connection on first access and `stop()` walks the same broken graph,
        // so neither may run unguarded. A failure here is not fatal — the engine is
        // discarded either way — but it must not take the process down.
        var outputVolume: Float = 1
        var teardownError: NSError?
        let torndown = NPObjCExceptionCatch({
            outputVolume = self.engine.mainMixerNode.outputVolume
            self.engine.stop()
        }, &teardownError)
        if !torndown {
            let reason = teardownError?.localizedFailureReason
                ?? teardownError?.localizedDescription
                ?? "unknown Objective-C exception"
            NSLog("AudioEngine: Failed graph teardown raised during replacement; continuing: %@", reason)
        }
        engine = AVAudioEngine()
        playerNode = AVAudioPlayerNode()
        crossfadePlayerNode = AVAudioPlayerNode()
        mixerNode = AVAudioMixerNode()
        eqNode = AVAudioUnitEQ(numberOfBands: EQBandProgram.physicalBandCount)
        tuningController.replaceLocalPitchNode()
        eqProfileController.replaceLocalNode()
        programEQNode(for: activeEQConfiguration)
        eqNode.bypass = bypass
        eqNode.globalGain = preamp

        defer {
            NotificationCenter.default.addObserver(self, selector: #selector(handleAudioConfigChange),
                                                  name: .AVAudioEngineConfigurationChange, object: engine)
        }
        var exceptionError: NSError?
        let attached = NPObjCExceptionCatch({
            self.attachLocalGraph()
        }, &exceptionError)
        guard attached else { return false }
        playerNode.volume = 1
        crossfadePlayerNode.volume = 0
        playerNode.pan = balance
        crossfadePlayerNode.pan = balance
        var volumeError: NSError?
        guard NPObjCExceptionCatch({
            self.engine.mainMixerNode.outputVolume = outputVolume
        }, &volumeError) else { return false }

        // Restore routing without changing the user's persisted device preference. A device
        // that went away is the most common cause of the failure being recovered from here,
        // so a rejected selection falls back to the system default (which the fresh engine
        // already uses) instead of failing every retry until the budget runs out.
        if var deviceID = currentOutputDeviceID {
            var status: OSStatus = -1
            if let unit = engine.outputNode.audioUnit {
                status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                              kAudioUnitScope_Global, 0, &deviceID,
                                              UInt32(MemoryLayout<AudioDeviceID>.size))
            }
            if status != noErr {
                NSLog("AudioEngine: Output device %u unavailable during graph replacement (status %d); falling back to the system default",
                      deviceID, status)
                currentOutputDeviceID = nil
            }
        }
        let format = engine.outputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              reconnectAudioGraph(format: format) else { return false }
        audioGraphNeedsReplacement = false
        return true
    }

    /// A configuration change delivered while `rebuildAudioGraph()` is mutating the graph is
    /// dropped by `handleAudioConfigChange` — most of them are provoked by that mutation.
    /// A genuine device change is not, so a completed rebuild re-reads its own output format
    /// and schedules one more rebuild when it no longer matches what was connected.
    /// Comparing formats is what makes this terminate: a self-provoked notification leaves
    /// the format the graph was just built with.
    private func rebuildAgainIfOutputFormatChangedDuringRebuild(connectedFormat: AVAudioFormat?) {
        guard takeConfigChangeArrivedDuringRebuild(), let connectedFormat else { return }
        let current = engine.mainMixerNode.outputFormat(forBus: 0)
        guard current.sampleRate > 0,
              current.sampleRate != connectedFormat.sampleRate
                || current.channelCount != connectedFormat.channelCount else { return }

        NSLog("AudioEngine: Output format changed during rebuild (%@ -> %@); rebuilding again",
              connectedFormat.description, current.description)
        audioGraphRecovery.scheduleConfigurationChange { [weak self] in
            self?.rebuildAudioGraph()
        }
    }

    /// Rebuild the audio graph with the new output format
    /// Called after a device change that affects the audio format
    private func rebuildAudioGraph() {
        audioGraphRecovery.beginRebuild()
        isRebuildingAudioGraph = true
        var connectedFormat: AVAudioFormat?
        defer {
            isRebuildingAudioGraph = false
            rebuildAgainIfOutputFormatChangedDuringRebuild(
                connectedFormat: audioGraphNeedsReplacement ? nil : connectedFormat
            )
        }

        let wasPlaying = state == .playing
        let wasPaused = state == .paused
        let wasStopped = state == .stopped
        let currentPosition = currentTime
        let shouldRescheduleLocalTrack = !isStreamingPlayback && audioFile != nil
        let resumePosition: TimeInterval = (wasPlaying || wasPaused) ? currentPosition : 0

        // Get new format from the updated output device
        let mixerFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        guard mixerFormat.sampleRate > 0, mixerFormat.channelCount > 0 else {
            // beginRebuild() cancelled any pending retry, so this path has to re-arm one or
            // a device that is still settling never gets rebuilt. The graph has not been
            // mutated yet and playback state is untouched, so no intent is recorded here —
            // the retry re-enters rebuildAudioGraph() and captures the state then.
            audioGraphRecovery.deferRebuild()
            NSLog("AudioEngine: Deferring graph rebuild because output format is not ready: %@", mixerFormat.description)
            scheduleDeferredAudioGraphRebuildRetry()
            return
        }

        NSLog("AudioEngine: Rebuilding graph with format: %@", mixerFormat.description)

        if engine.isRunning {
            engine.pause()
        }

        let tapWasInstalled = wasPlaying && !isStreamingPlayback
        mixerNode.removeTap(onBus: 0)
        playbackGeneration += 1 // Invalidate callbacks before stop releases scheduled buffers.
        playerNode.stop()
        crossfadePlayerNode.stop()
        if !isStreamingPlayback {
            clearGaplessSuccessor()
            crossfadeTimer?.invalidate()
            crossfadeTimer = nil
            isCrossfading = false
            localCrossfadePreparation.reset()
            crossfadeTargetID = nil
            crossfadePlayerNode.volume = 0
            crossfadeAudioFile = nil
            crossfadePlayerIsActive = false
            playerNode.volume = 1.0
        }

        // A caught exception can leave the graph partially disconnected. Retrying
        // mutations on that same graph indefinitely cannot repair its audio units.
        if audioGraphNeedsReplacement || !disconnectAudioGraphForRebuild() || !reconnectAudioGraph(format: mixerFormat) {
            guard replaceFailedAudioGraph() else {
                if wasPlaying && !isStreamingPlayback {
                    audioGraphRecovery.addPendingIntentIfAbsent(.play)
                }
                if !isStreamingPlayback {
                    moveToNonPlayingStateAfterGraphRebuildFailure(
                        position: resumePosition,
                        fallbackState: wasStopped ? .stopped : .paused
                    )
                }
                scheduleDeferredAudioGraphRebuildRetry()
                return
            }
        }
        audioGraphRecovery.finishRebuild()
        connectedFormat = engine.mainMixerNode.outputFormat(forBus: 0)

        if tapWasInstalled {
            installSpectrumTap(format: nil)
        }

        // Re-schedule current audio if a local file was loaded.
        if shouldRescheduleLocalTrack, let file = audioFile {
            do {
                if wasPlaying {
                    try engine.start()
                }
                
                // Increment generation to invalidate old completion handlers
                playbackGeneration += 1

                guard scheduleLocalFile(file, fromTrackPosition: resumePosition, generation: playbackGeneration) else {
                    NSLog("AudioEngine: No remaining frames after config change")
                    moveToNonPlayingStateAfterGraphRebuildFailure(
                        position: resumePosition,
                        fallbackState: wasStopped ? .stopped : .paused
                    )
                    return
                }
                if wasPlaying {
                    playerNode.play()
                    playbackStartDate = Date()
                    suspendedLocalPlaybackClockForSleep = false
                    state = .playing
                    startTimeUpdates()
                } else if wasPaused {
                    playbackStartDate = nil
                    suspendedLocalPlaybackClockForSleep = false
                    state = .paused
                    stopTimeUpdates()
                } else if wasStopped {
                    playbackStartDate = nil
                    suspendedLocalPlaybackClockForSleep = false
                    state = .stopped
                    stopTimeUpdates()
                }
                _currentTime = resumePosition
                lastReportedTime = resumePosition
                
                NSLog("AudioEngine: Re-scheduled local playback from %.2fs after config change (playing=%d)", resumePosition, wasPlaying ? 1 : 0)
            } catch {
                NSLog("AudioEngine: Failed to restart after config change: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                audioGraphNeedsReplacement = true
                if wasPlaying {
                    audioGraphRecovery.addPendingIntentIfAbsent(.play)
                }
                moveToNonPlayingStateAfterGraphRebuildFailure(
                    position: resumePosition,
                    fallbackState: wasStopped ? .stopped : .paused
                )
                audioGraphRecovery.deferRebuild()
                scheduleDeferredAudioGraphRebuildRetry()
            }
        }

    }
    
    /// Restore saved output device preference
    private func restoreSavedOutputDevice() {
        guard let savedDeviceUID = UserDefaults.standard.string(forKey: "selectedOutputDeviceUID") else {
            return
        }
        
        // Find device by UID
        let devices = AudioOutputManager.shared.outputDevices
        guard let device = devices.first(where: { $0.uid == savedDeviceUID }) else {
            NSLog("AudioEngine: Saved output device not found: %@", savedDeviceUID)
            return
        }
        
        NSLog("AudioEngine: Restoring saved output device: %@ (%@)", device.name, savedDeviceUID)
        setOutputDevice(device.id)
    }
    
    private func setupEqualizer() {
        // Program the live node for the boot layout (applies any canonical gains,
        // which start flat). EQ node is bypassed by default — user must enable via EQ window.
        programEQNode(for: activeEQConfiguration)
        eqNode.bypass = true
    }

    /// Program the shared 21-band EQ node for `config`: frequency, filter type,
    /// bandwidth, and bypass for every physical band, then apply that layout's
    /// canonical gains to its active bands. Re-runnable for live layout switching.
    ///
    /// Thread-safety: this mutates `frequency`/`filterType`/`bandwidth`/`bypass` on the
    /// live node while the render thread may be reading it. Layout switches are
    /// user-initiated and rare, so we accept a brief (~1 ms) reprogram artifact rather
    /// than gating on a buffer boundary. If it ever proves audible, pause/bypass the
    /// node around this call.
    private func programEQNode(for config: EQConfiguration) {
        let program = EQBandProgram.program(for: config)
        for (index, setting) in program.enumerated() {
            let band = eqNode.bands[index]
            switch setting.role {
            case .lowShelf: band.filterType = .lowShelf
            case .highShelf: band.filterType = .highShelf
            case .parametric, .bypassed: band.filterType = .parametric
            }
            band.frequency = setting.frequency
            band.bandwidth = setting.bandwidth
            band.bypass = setting.bypass
        }

        activeEQConfiguration = config

        // Apply this layout's canonical gains to its active bands (flat if unseeded), and record
        // them, so the active layout always has an entry.
        let gains = canonicalGains[config.name] ?? Array(repeating: 0, count: config.bandCount)
        canonicalGains[config.name] = gains
        for (index, gain) in gains.enumerated() {
            eqNode.bands[index].gain = gain
        }
    }

    /// A layout's first use starts from another layout's curve, remapped; from then on it keeps
    /// its own.
    private func seedGainsIfUnused(_ target: EQConfiguration, from source: EQConfiguration) {
        guard canonicalGains[target.name] == nil, let sourceGains = canonicalGains[source.name] else { return }
        canonicalGains[target.name] = EQBandRemapper.remap(gains: sourceGains, from: source, to: target)
    }

    /// Switch the active EQ layout (modern ↔ classic) on the live node without
    /// rebuilding it. Programs the new layout, restores its canonical gains (seeding
    /// from the previous layout only the first time a layout is used), and mirrors the
    /// change to the streaming player. Used by the live UI-mode switch.
    func applyEQLayout(forModernUI isModernUI: Bool) {
        let target = EQConfiguration.forModernUI(isModernUI)
        guard target != activeEQConfiguration else { return }

        seedGainsIfUnused(target, from: activeEQConfiguration)
        programEQNode(for: target)

        // Mirror the structural switch to both streaming graphs. The secondary player may be
        // actively fading in and can become primary immediately after this switch.
        streamingPlayer?.applyEQLayout(forModernUI: isModernUI)
        syncEQToStreamingPlayer()
        if let crossfadeStreamingPlayer {
            crossfadeStreamingPlayer.applyEQLayout(forModernUI: isModernUI)
            syncEQToStreamingPlayer(crossfadeStreamingPlayer)
        }
    }
    
    private func setupSpectrumAnalyzer() {
        // Create FFT setup
        fftSetup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fftSize), .FORWARD)
        
        // Note: The tap will be installed when loading a track with the correct format
        // Initial tap installation is deferred until we have an actual audio file
    }
    
    /// Install or reinstall the spectrum analyzer tap with the given format
    private func installSpectrumTap(format: AVAudioFormat?) {
        // Remove existing tap if any
        // Tap on mixerNode (not playerNode) to capture BOTH players during crossfade
        mixerNode.removeTap(onBus: 0)
        
        // Install new tap on mixerNode - captures combined audio from both player nodes
        // This ensures visualization works during crossfade and regardless of which player is active
        mixerNode.installTap(onBus: 0, bufferSize: AVAudioFrameCount(fftSize), format: nil) { [weak self] buffer, _ in
            self?.processAudioBuffer(buffer)
        }
    }
    
    #if DEBUG
    private static let tracesTap = ProcessInfo.processInfo.environment["WINAMP_MODERN_VIS_GAPS"] != nil
    private static let tapTraceLock = NSLock()
    private static var tapTraceCounts: [Int: Int] = [:]
    private static var tapTraceReported: CFAbsoluteTime = 0
    private static func traceTapBuffer(frames: Int) {
        guard tracesTap else { return }
        tapTraceLock.lock()
        tapTraceCounts[frames, default: 0] += 1
        let now = CFAbsoluteTimeGetCurrent()
        guard now - tapTraceReported >= 1 else { return tapTraceLock.unlock() }
        let elapsed = tapTraceReported > 0 ? now - tapTraceReported : 1
        let counts = tapTraceCounts
        tapTraceCounts.removeAll(keepingCapacity: true)
        tapTraceReported = now
        tapTraceLock.unlock()
        let total = counts.values.reduce(0, +)
        let short = counts.filter { $0.key < 2_048 }.values.reduce(0, +)
        let shape = counts.sorted { $0.key < $1.key }
            .map { "\($0.key)x\($0.value)" }.joined(separator: " ")
        NSLog("%@", "WM-VIS-GAP tap buffers=\(total) rate=\(Int(Double(total) / elapsed))/s "
              + "short(<2048)=\(short) frames=[\(shape)]")
    }
    #endif

    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard spectrumNeeded || waveformNeeded || stereoNeeded || fullStereoNeeded || magnitudesNeeded
              || beatsNeeded else { return }
        guard let channelData = buffer.floatChannelData else { return }

        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }
        #if DEBUG
        // `WINAMP_MODERN_VIS_GAPS` — what the mixer tap actually delivers, once a second: how many
        // buffers, the frame lengths among them, and how many were too short to publish full-rate
        // stereo. `installTap(bufferSize:)` is a *request*, not a contract, and a consumer that
        // needs a whole 2048 frames silently gets nothing from a shorter one.
        Self.traceTapBuffer(frames: frameCount)
        #endif
        let channelCount = Int(buffer.format.channelCount)
        let bufferSampleRate = buffer.format.sampleRate

        if waveformNeeded {
            enqueueWaveformSamplesAndPost(
                channelData: channelData,
                channelCount: channelCount,
                frameCount: frameCount,
                sampleRate: bufferSampleRate
            )
        }

        // Publish stereo PCM data when needed (independent of spectrum)
        if stereoNeeded && frameCount >= 512 {
            let pcmSize = 512
            let pcmStride = frameCount / pcmSize
            // Extract and downsample left and right channels
            if channelCount == 1 {
                // Mono: duplicate to both channels
                for i in 0..<pcmSize {
                    let sample = channelData[0][i * pcmStride]
                    stereoPcmLeft[i] = sample
                    stereoPcmRight[i] = sample
                }
            } else {
                // Stereo: separate channels
                for i in 0..<pcmSize {
                    stereoPcmLeft[i] = channelData[0][i * pcmStride]
                    stereoPcmRight[i] = channelData[1][i * pcmStride]
                }
            }

            // Post notification with left/right copies
            let leftCopy = Array(stereoPcmLeft)
            let rightCopy = Array(stereoPcmRight)
            NotificationCenter.default.post(
                name: .audioStereoPCMDataUpdated,
                object: self,
                userInfo: [
                    "left": leftCopy,
                    "right": rightCopy,
                    "sampleRate": bufferSampleRate
                ]
            )
        }

        // Publish full-rate (undecimated) stereo PCM data when needed
        if fullStereoNeeded && frameCount >= 2048 {
            // Extract exactly 2048 samples from the buffer
            let pcmSize = 2048
            if channelCount == 1 {
                // Mono: duplicate to both channels
                for i in 0..<pcmSize {
                    let sample = channelData[0][i]
                    fullStereoPcmLeft[i] = sample
                    fullStereoPcmRight[i] = sample
                }
            } else {
                // Stereo: separate channels
                for i in 0..<pcmSize {
                    fullStereoPcmLeft[i] = channelData[0][i]
                    fullStereoPcmRight[i] = channelData[1][i]
                }
            }

            // Post notification with left/right copies
            let leftCopy = Array(fullStereoPcmLeft)
            let rightCopy = Array(fullStereoPcmRight)
            NotificationCenter.default.post(
                name: .audioStereoPCMFullDataUpdated,
                object: self,
                userInfo: [
                    "left": leftCopy,
                    "right": rightCopy,
                    "sampleRate": bufferSampleRate
                ]
            )
        }

        // The FFT runs when spectrum OR raw magnitudes are demanded; the 75-band spectrum
        // work below is gated separately by `spectrumNeeded` so an octave-only (magnitudes)
        // consumer does not pay for it.
        // The BPM readout and beats hear every sample, ahead of the FFT's slice and throttle.
        if spectrumNeeded || magnitudesNeeded || beatsNeeded {
            bpmDetector.process(channels: channelData, channelCount: channelCount,
                                frameCount: frameCount, sampleRate: bufferSampleRate,
                                postBeats: beatsNeeded)
        }
        guard spectrumNeeded || magnitudesNeeded, frameCount >= fftSize, let fftSetup = fftSetup else { return }

        // Throttle updates to 60Hz max to prevent memory buildup
        let now = CFAbsoluteTimeGetCurrent()
        let shouldUpdate = now - lastSpectrumUpdateTime >= spectrumUpdateInterval
        guard shouldUpdate else { return }
        lastSpectrumUpdateTime = now

        // Get audio samples (mono mix if stereo) - use pre-allocated buffer
        if channelCount == 1 {
            memcpy(&fftSamples, channelData[0], fftSize * MemoryLayout<Float>.size)
        } else {
            // Mix stereo to mono
            for i in 0..<fftSize {
                fftSamples[i] = (channelData[0][i] + channelData[1][i]) / 2.0
            }
        }


        // Store raw PCM data for waveform visualization (before windowing)
        // Downsample to 512 samples for efficient storage and lowest latency
        let pcmSize = 512
        let pcmStride = fftSize / pcmSize
        for i in 0..<pcmSize {
            fftPcmSamples[i] = fftSamples[i * pcmStride]
        }

        // Post notification for low-latency visualization (direct from audio tap)
        // Copy to avoid data races since we reuse the buffer
        let pcmCopy = Array(fftPcmSamples)
        pcmUserInfo["pcm"] = pcmCopy
        pcmUserInfo["sampleRate"] = bufferSampleRate
        NotificationCenter.default.post(
            name: .audioPCMDataUpdated,
            object: self,
            userInfo: pcmUserInfo
        )

        // Also store in property for legacy access - coalesce dispatches
        if !pendingPcmUpdate {
            pendingPcmUpdate = true
            let pcmForMain = pcmCopy
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.pendingPcmUpdate = false
                self.pcmSampleRate = bufferSampleRate
                self.pcmData = pcmForMain
            }
        }

        // Apply Hann window - use pre-allocated buffers
        vDSP_hann_window(&fftWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        vDSP_vmul(fftSamples, 1, fftWindow, 1, &fftSamples, 1, vDSP_Length(fftSize))
        
        // Perform FFT - use pre-allocated buffers
        // Zero out imagIn (realIn gets samples)
        memset(&fftImagIn, 0, fftSize * MemoryLayout<Float>.size)
        memcpy(&fftRealIn, &fftSamples, fftSize * MemoryLayout<Float>.size)
        
        vDSP_DFT_Execute(fftSetup, &fftRealIn, &fftImagIn, &fftRealOut, &fftImagOut)
        
        // Calculate magnitudes - use pre-allocated buffer
        for i in 0..<fftSize / 2 {
            fftMagnitudes[i] = sqrt(fftRealOut[i] * fftRealOut[i] + fftImagOut[i] * fftImagOut[i])
        }

        // Post raw linear magnitudes for octave band analysis (gated by magnitudesNeeded)
        if magnitudesNeeded {
            let magnitudesCopy = Array(fftMagnitudes.prefix(fftSize / 2))
            NotificationCenter.default.post(
                name: .audioFFTMagnitudesUpdated,
                object: self,
                userInfo: [
                    "magnitudes": magnitudesCopy,
                    "sampleRate": buffer.format.sampleRate,
                    "fftSize": fftSize
                ]
            )
        }

        // Everything below is the 75-band spectrum path; skip it for magnitudes-only consumers.
        guard spectrumNeeded else { return }

        // Convert to dB and normalize - use pre-allocated buffer
        var one: Float = 1.0
        vDSP_vdbcon(fftMagnitudes, 1, &one, &fftLogMagnitudes, 1, vDSP_Length(fftSize / 2), 0)
        
        // Map to 75 bands (classic skin-style) using logarithmic frequency mapping
        // Zero out pre-allocated buffer
        let bandCount = 75
        memset(&fftNewSpectrum, 0, bandCount * MemoryLayout<Float>.size)
        
        let minFreq: Float = 20
        let maxFreq: Float = 20000
        let sampleRate = Float(buffer.format.sampleRate)
        let binWidth = sampleRate / Float(fftSize)
        let normMode = spectrumNormalizationMode
        
        for band in 0..<bandCount {
            // Calculate band edges and center frequency
            let startFreq = minFreq * pow(maxFreq / minFreq, Float(band) / Float(bandCount))
            let endFreq = minFreq * pow(maxFreq / minFreq, Float(band + 1) / Float(bandCount))
            let centerFreq = sqrt(startFreq * endFreq)
            
            if normMode == .accurate {
                // Accurate mode - sum total power across all bins in band, then convert to dB
                // High freq bands have more bins, so total power scales with bandwidth
                let startBin = max(1, Int(startFreq / binWidth))
                let endBin = max(startBin, min(fftSize / 2 - 1, Int(endFreq / binWidth)))
                
                // Peak aggregation per band (BeSpec approach).
                // RMS averaging dilutes treble: a high-freq band with 80 mostly-empty bins
                // averages to near zero. Peak picks the loudest component, giving treble
                // equal standing with bass.
                var peakMag: Float = 0
                for bin in startBin...endBin {
                    if fftMagnitudes[bin] > peakMag { peakMag = fftMagnitudes[bin] }
                }

                // BeSpec calibration: HANN_CORRECTION (2.0) × energy-preserving FFT scale (1/√N).
                let bespecFactor: Float = 2.0 / sqrt(Float(fftSize))
                let calibratedMag = peakMag * bespecFactor
                let dB = 20.0 * log10(max(calibratedMag, 1e-10))

                let ceiling: Float = 0.0
                let floor: Float = -20.0
                let normalized = (dB - floor) / (ceiling - floor)
                
                fftNewSpectrum[band] = max(0, min(1.0, normalized))
            } else {
                // Adaptive/Dynamic modes - interpolate at center frequency
                let exactBin = centerFreq / binWidth
                let lowerBin = max(0, Int(exactBin))
                let upperBin = min(lowerBin + 1, fftSize / 2 - 1)
                let fraction = exactBin - Float(lowerBin)
                let interpMag = fftMagnitudes[lowerBin] * (1.0 - fraction) + fftMagnitudes[upperBin] * fraction
                
                // Apply bandwidth scaling and frequency weighting
                let bandMagnitude = interpMag * spectrumBandwidthScales[band]
                fftNewSpectrum[band] = bandMagnitude * spectrumFrequencyWeights[band]
            }
        }
        
        // Apply normalization based on selected mode
        switch normMode {
        case .accurate:
            // dB scaling already applied above - no additional processing needed
            break
            
        case .adaptive:
            // Global adaptive normalization - adapts to overall loudness
            // Preserves relative levels between frequency regions
            var globalPeak: Float = 0
            for i in 0..<bandCount {
                globalPeak = max(globalPeak, fftNewSpectrum[i])
            }
            
            if globalPeak > 0 {
                // Update global adaptive peak (slow rise, slower decay)
                if globalPeak > spectrumGlobalPeak {
                    spectrumGlobalPeak = spectrumGlobalPeak * 0.92 + globalPeak * 0.08
                } else {
                    spectrumGlobalPeak = spectrumGlobalPeak * 0.995 + globalPeak * 0.005
                }
                
                // Target reference level based on adaptive peak
                let targetReferenceLevel = max(spectrumGlobalPeak * 0.5, globalPeak * 0.3)
                
                // Smooth the reference level to prevent pulsing from max() jumps
                spectrumGlobalReferenceLevel = spectrumGlobalReferenceLevel * 0.85 + targetReferenceLevel * 0.15
                let referenceLevel = max(spectrumGlobalReferenceLevel, 0.001)
                
                // Normalize all bands using global reference
                for i in 0..<bandCount {
                    let normalized = min(1.0, fftNewSpectrum[i] / referenceLevel)
                    fftNewSpectrum[i] = pow(normalized, 0.5)  // Square root curve for dynamics
                }
            }
            
        case .dynamic:
            // Per-region normalization - best visual appeal for music
            // Each frequency region (bass, mid, treble) normalizes independently
            let regionRanges = [(0, 25), (25, 50), (50, 75)]  // bass, mid, treble
            
            for (regionIndex, (start, end)) in regionRanges.enumerated() {
                // Find peak in this region
                var regionPeak: Float = 0.0
                for i in start..<end {
                    regionPeak = max(regionPeak, fftNewSpectrum[i])
                }
                
                guard regionPeak > 0 else { continue }
                
                // Update adaptive peak for this region
                if regionPeak > spectrumRegionPeaks[regionIndex] {
                    spectrumRegionPeaks[regionIndex] = spectrumRegionPeaks[regionIndex] * 0.92 + regionPeak * 0.08
                } else {
                    spectrumRegionPeaks[regionIndex] = spectrumRegionPeaks[regionIndex] * 0.995 + regionPeak * 0.005
                }
                
                // Target reference level for this region
                let targetReferenceLevel = max(spectrumRegionPeaks[regionIndex] * 0.5, regionPeak * 0.3)
                
                // Smooth the reference level to prevent pulsing from max() jumps
                spectrumRegionReferenceLevels[regionIndex] = spectrumRegionReferenceLevels[regionIndex] * 0.85 + targetReferenceLevel * 0.15
                let referenceLevel = max(spectrumRegionReferenceLevels[regionIndex], 0.001)
                
                // Normalize bands in this region
                for i in start..<end {
                    let normalized = min(1.0, fftNewSpectrum[i] / referenceLevel)
                    fftNewSpectrum[i] = pow(normalized, 0.5)  // Square root curve
                }
            }
        }
        
        // Smooth with previous values (decay) and update on main thread.
        // Keep only the latest frame while one main-queue update is pending.
        let spectrumCopy = Array(fftNewSpectrum)
        var shouldScheduleSpectrumUpdate = false
        spectrumUpdateLock.lock()
        pendingSpectrumFrame = spectrumCopy
        if !spectrumUpdateScheduled {
            spectrumUpdateScheduled = true
            shouldScheduleSpectrumUpdate = true
        }
        spectrumUpdateLock.unlock()

        if shouldScheduleSpectrumUpdate {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.spectrumUpdateLock.lock()
                let spectrumFrame = self.pendingSpectrumFrame
                self.pendingSpectrumFrame = nil
                self.spectrumUpdateScheduled = false
                self.spectrumUpdateLock.unlock()

                guard let spectrumFrame else { return }
                for i in 0..<bandCount {
                    // Fast attack, smooth decay for all modes
                    if spectrumFrame[i] > self.spectrumData[i] {
                        self.spectrumData[i] = spectrumFrame[i]
                    } else {
                        self.spectrumData[i] = self.spectrumData[i] * 0.90 + spectrumFrame[i] * 0.10
                    }
                }
                self.delegate?.audioEngineDidUpdateSpectrum(self.spectrumData)
                NotificationCenter.default.post(
                    name: .audioSpectrumDataUpdated,
                    object: self,
                    userInfo: ["spectrum": self.spectrumData]
                )
            }
        }
    }

    private func enqueueWaveformSamplesAndPost(
        channelData: UnsafePointer<UnsafeMutablePointer<Float>>,
        channelCount: Int,
        frameCount: Int,
        sampleRate: Double
    ) {
        guard channelCount > 0 else { return }
        for i in 0..<frameCount {
            let left = channelData[0][i]
            let right = channelCount > 1 ? channelData[1][i] : left
            appendWaveformSample(left: left, right: right)
        }
        postAvailableWaveformChunks(sampleRate: sampleRate)
    }

    private func appendWaveformSample(left: Float, right: Float) {
        if waveformRingCount == waveformLeftRing.count {
            waveformRingReadIndex = (waveformRingReadIndex + 1) % waveformLeftRing.count
            waveformRingCount -= 1
        }

        waveformLeftRing[waveformRingWriteIndex] = left
        waveformRightRing[waveformRingWriteIndex] = right
        waveformRingWriteIndex = (waveformRingWriteIndex + 1) % waveformLeftRing.count
        waveformRingCount += 1
    }

    private func postAvailableWaveformChunks(sampleRate: Double) {
        let chunkSize = waveformLeftU8.count
        while waveformRingCount >= chunkSize {
            var index = waveformRingReadIndex
            for i in 0..<chunkSize {
                let leftInt = Int((waveformLeftRing[index] * 127.0) + 128.0)
                let rightInt = Int((waveformRightRing[index] * 127.0) + 128.0)
                waveformLeftU8[i] = UInt8(clamping: leftInt)
                waveformRightU8[i] = UInt8(clamping: rightInt)
                index += 1
                if index == waveformLeftRing.count {
                    index = 0
                }
            }

            waveformRingReadIndex = index
            waveformRingCount -= chunkSize

            waveformUserInfo["left"] = waveformLeftU8
            waveformUserInfo["right"] = waveformRightU8
            waveformUserInfo["sampleRate"] = sampleRate
            NotificationCenter.default.post(
                name: .audioWaveform576DataUpdated,
                object: self,
                userInfo: waveformUserInfo
            )
        }
    }
    
    // MARK: - Playback Control
    
    func play() {
        // If video casting is active, forward to video player
        if isVideoCastingActive {
            guard !AudioEngine.isHeadless else { return }
            WindowManager.shared.toggleVideoCastPlayPause()
            return
        }

        // If local video playback is active, don't start audio playback
        // (video has its own playback controls via the video player window)
        if !AudioEngine.isHeadless && WindowManager.shared.isVideoActivePlayback {
            NSLog("play(): Local video is active - ignoring audio play request")
            return
        }
        
        // If audio casting is active, forward command to CastManager
        if isCastingActive {
            NSLog("CastManager(#304 diag): play() cast gate — sessionState=%@ isCasting=%d isCastingActive=%d selectedSonosRooms=%d",
                  String(describing: CastManager.shared.activeSession?.state), CastManager.shared.isCasting ? 1 : 0, isCastingActive ? 1 : 0, CastManager.shared.selectedSonosRooms.count)
            Task {
                try? await CastManager.shared.resume()
            }
            return
        }

        if state != .playing {
            staleStreamingRefreshRetriedServiceIdentity = nil
        }
        
        if localTrackPreparation.update({ $0.intent = .playing }) { return }
        guard currentTrack != nil || !playlist.isEmpty else { return }

        // No local-graph gate here: streaming renders through AudioStreaming's own engine
        // and EQ, so a broken local graph must not block it. The gate lives on the local
        // branch below and on the local load paths.
        
        if currentTrack == nil && !playlist.isEmpty {
            if shuffleEnabled {
                currentIndex = startShufflePlaybackCycle() ?? 0
            } else {
                currentIndex = 0
                alignShufflePlaybackPositionForSelectedTrack(currentIndex)
            }
            loadTrack(at: currentIndex, intent: .playing)
            return
        }

        if let track = currentTrack {
            // A video belongs to the video player, never to the audio pipeline below. Right after
            // `loadTrack` routed it (`loadTracks` and the playlist call `play()` straight behind
            // the load) it is on its way, so routing it again would start it twice (M22).
            // Otherwise, a film that was closed or ran out, it is routed again once.
            if track.playbackRoute == .video {
                if pendingVideoHandOffTrackID != track.id,
                   let index = playlist.firstIndex(where: { $0.id == track.id }) {
                    loadTrack(at: index)
                }
                return
            }

            if track.isStreamingPlaceholder,
               currentIndex >= 0 && currentIndex < playlist.count {
                resolvePlaceholderTrackAndOptionallyPlay(at: currentIndex, autoPlayOnSuccess: true)
                return
            }

            let trackIsStreaming = track.url.scheme == "http"
                || track.url.scheme == "https"
                || track.isStreamingPlaceholder
            let hasStreamingPlayer = streamingPlayer != nil
            let hasLocalAudioFile = audioFile != nil
            let needsPipelineReload = Self.shouldReloadPlaybackPipelineForCurrentTrack(
                trackURL: track.url,
                isStreamingPlayback: isStreamingPlayback,
                hasStreamingPlayer: hasStreamingPlayer,
                hasLocalAudioFile: hasLocalAudioFile,
                isStreamingPlaceholder: track.isStreamingPlaceholder
            )

            if needsPipelineReload {
                // Resolve stale playback pipeline state before resuming.
                // This prevents local/streaming mismatches after cast handoffs.
                let reloadIndex: Int
                if currentIndex >= 0 && currentIndex < playlist.count && playlist[currentIndex].id == track.id {
                    reloadIndex = currentIndex
                } else if let foundIndex = playlist.firstIndex(where: { $0.id == track.id }) {
                    currentIndex = foundIndex
                    reloadIndex = foundIndex
                } else {
                    NSLog("play(): unable to reload current track '%@' - not found in playlist", track.title)
                    return
                }

                NSLog("play(): reloading track due to pipeline mismatch (trackStreaming=%d, isStreamingPlayback=%d, hasStreamingPlayer=%d, hasAudioFile=%d)",
                      trackIsStreaming ? 1 : 0,
                      isStreamingPlayback ? 1 : 0,
                      hasStreamingPlayer ? 1 : 0,
                      hasLocalAudioFile ? 1 : 0)
                loadTrack(at: reloadIndex, intent: .playing)
                return
            }
        }
        
        if isStreamingPlayback {
            // Streaming playback via AudioStreaming (with EQ support), which owns its own
            // AVAudioEngine — deliberately not gated on local graph recovery.
            NSLog("play(): Starting streaming playback via AudioStreaming (state: %@)", String(describing: streamingPlayer?.state ?? .stopped))
            
            // If streaming player is stopped (not paused), we need to reload the URL
            // resume() only works on a paused player, not a stopped one
            if let playerState = streamingPlayer?.state, playerState == .stopped || playerState == .error {
                NSLog("play(): Streaming player is stopped/error - reloading track")
                // Reload the current track to restart playback
                if currentIndex >= 0 && currentIndex < playlist.count {
                    loadTrack(at: currentIndex)
                    // play() will be called again after loadTrack completes and starts playing
                    return
                }
            }
            
            fadeInResume { streamingPlayer?.resume() }
            playbackStartDate = Date()
            suspendedLocalPlaybackClockForSleep = false
            state = .playing
            startTimeUpdates()

            // Report resume to Plex
            if currentTrack != nil {
                PlexPlaybackReporter.shared.trackDidResume(at: currentTime)
            }
            
            // Report resume to Subsonic
            SubsonicPlaybackReporter.shared.trackResumed()
            
            // Report resume to Jellyfin
            JellyfinPlaybackReporter.shared.trackResumed()

            // Report resume to Emby
            EmbyPlaybackReporter.shared.trackResumed()
        } else {
            // Local file playback via AVAudioEngine
            guard rebuildAudioGraphIfDeferredAfterCast() else {
                deferPlaybackIntentUntilAudioGraphReady(.play)
                return
            }

            // Ensure we have a valid audio file loaded before attempting to play
            guard audioFile != nil else {
                NSLog("play(): No audio file loaded - cannot start local playback")
                return
            }
            
            do {
                if !engine.isRunning {
                    try engine.start()
                }
                
                // Reinstall spectrum tap if it was removed during pause
                // The tap is removed on pause to save CPU from FFT processing
                installSpectrumTap(format: nil)

                // #348: A redundant play() press while already playing must not rewind the
                // clock. playerNode.play() is a no-op here, but resetting playbackStartDate
                // below would collapse currentTime back to the stale _currentTime baseline.
                // Fold accumulated elapsed time in first (same idiom as setPlaybackSpeed()).
                // Gate on the active local node still playing so the pipeline-reload path —
                // which stops the node and resets _currentTime to 0 — is treated as a fresh
                // start, not a fold (state can still be .playing there). After a completed
                // Sweet Fades crossfade the active node is crossfadePlayerNode, so check
                // whichever node currently owns playback.
                let activeNode = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
                if state == .playing, activeNode.isPlaying {
                    _currentTime = currentTime
                    lastReportedTime = _currentTime
                }

                fadeInResume { activeNode.play() }
                playbackStartDate = Date()  // Start tracking time
                suspendedLocalPlaybackClockForSleep = false
                state = .playing
                startTimeUpdates()
                
                // Report resume to Plex (local files won't have plexRatingKey so this is a no-op)
                if currentTrack != nil {
                    PlexPlaybackReporter.shared.trackDidResume(at: currentTime)
                }
                
                // Report resume to Subsonic
                SubsonicPlaybackReporter.shared.trackResumed()

                // Report resume to Jellyfin
                JellyfinPlaybackReporter.shared.trackResumed()

                // Report resume to Emby
                EmbyPlaybackReporter.shared.trackResumed()
            } catch {
                print("Failed to start audio engine: \(error)")
            }
        }
    }
    
    func pause() {
        NSLog("AudioEngine.pause() called - isVideoCastingActive=%d, isCastingActive=%d", isVideoCastingActive ? 1 : 0, isCastingActive ? 1 : 0)
        
        // If video casting is active, forward to video player
        if isVideoCastingActive {
            guard !AudioEngine.isHeadless else { return }
            WindowManager.shared.toggleVideoCastPlayPause()
            return
        }

        // If audio casting is active, forward command to CastManager.
        // Use isAudioCastRoutingActive so the .loaded phase (before first status) is included.
        if isAudioCastRoutingActive {
            if !isCastingActive {
                NSLog("AudioEngine.pause() - routing through .loaded audio cast session")
            }
            NSLog("AudioEngine.pause() - forwarding to CastManager")
            Task {
                do {
                    try await CastManager.shared.pause()
                    NSLog("AudioEngine.pause() - CastManager.pause() completed")
                } catch {
                    NSLog("AudioEngine.pause() - CastManager.pause() failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                }
            }
            return
        }

        pauseLocalOnly(fadeOut: true)
    }
    
    /// Pause local playback only (used internally when casting takes over).
    ///
    /// `fadeOut` (a user pause) fades the output first and pauses the players when the fade ends;
    /// `state` and the clock change at once either way, since callers read them straight after.
    func pauseLocalOnly(fadeOut: Bool = false) {
        // Only the primary player is paused below, so a fade in flight would keep the incoming
        // track playing, and its timer would complete the fade while paused.
        cancelCrossfade()
        audioGraphRecovery.clearPendingIntent()
        if localTrackPreparation.update({ $0.intent = .paused }) {
            state = .paused
            return
        }
        let fadesOut = fadeOut && pauseFadeEnabled && state == .playing
        // Save current position before pausing. A local file plays on through the fade, and its
        // clock is manual, so the tail is added or every faded pause would put it further behind.
        let fadeTail = fadesOut && !isStreamingPlayback ? TransportFade.duration * TimeInterval(outputFades.transport.gain) : 0
        let pausePosition = currentTime + fadeTail
        _currentTime = pausePosition
        lastReportedTime = pausePosition
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false

        let pausePlayers = { [self] in
            if isStreamingPlayback {
                streamingPlayer?.pause()
            } else {
                let activeNode = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
                activeNode.pause()
                // Remove spectrum tap when paused to save CPU (FFT is expensive)
                // Tap will be reinstalled when playback resumes
                mixerNode.removeTap(onBus: 0)  // Changed from playerNode - tap is now on mixerNode
            }
        }
        if fadesOut {
            // A resume replaces the ramp, so this never runs; a seek, stop or track change bumps
            // the generation and has already set the players up itself. Either way the gain is
            // left where the ramp put it: a seek stays paused at 0 until the resume ramps it up,
            // and a stop or load resets it. A player pause lands a render cycle or more later (a
            // stream's later still), and restoring the gain here played that tail at full level (#699).
            let generation = playbackGeneration
            outputFades.transport.ramp(to: 0) { [weak self] in
                guard let self, self.state == .paused, self.playbackGeneration == generation else { return }
                pausePlayers()
            }
        } else {
            pausePlayers()
        }
        state = .paused
        stopTimeUpdates()
        
        // Report pause to Plex
        PlexPlaybackReporter.shared.trackDidPause(at: pausePosition)
        
        // Report pause to Subsonic
        SubsonicPlaybackReporter.shared.trackPaused()
        
        // Report pause to Jellyfin
        JellyfinPlaybackReporter.shared.trackPaused()

        // Report pause to Emby
        EmbyPlaybackReporter.shared.trackPaused()
    }

    func stop() {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        // If playing radio, notify RadioManager of manual stop (prevents auto-reconnect)
        if RadioManager.shared.isActive {
            RadioManager.shared.stop()
        }
        
        // If casting is active (or in .loaded pre-cast phase), apply the active device's stop policy.
        let castSession = CastManager.shared.activeSession
        NSLog("AudioEngine.stop(): isCastingActive=%d, activeSession=%@, currentCast=%@",
              isCastingActive ? 1 : 0,
              castSession.map { $0.device.name } ?? "nil",
              String(describing: CastManager.shared.currentCast))
        if isCastingActive || castSession != nil {
            Task {
                NSLog("AudioEngine.stop(): calling handleStopForActiveDevice")
                await CastManager.shared.handleStopForActiveDevice()
                NSLog("AudioEngine.stop(): handleStopForActiveDevice completed")
            }
        }
        
        stopLocalOnly()
    }
    
    /// Stop local playback without affecting cast session
    /// Used when loading new tracks while casting - we want to keep the cast session active
    private func stopLocalOnly() {
        audioGraphRecovery.clearPendingIntent()
        // Invalidate any in-flight deferred local loads so they cannot restart playback after stop.
        cancelPendingLocalLoad()

        // Capture position before stopping for Plex reporting
        let stopPosition = currentTime

        haltAudioOutput()
        resetStoppedTransportToStart()
        
        // Report stop to Plex (not finished - user manually stopped)
        PlexPlaybackReporter.shared.trackDidStop(at: stopPosition, finished: false)
        
        // Report stop to Subsonic
        SubsonicPlaybackReporter.shared.trackStopped()
        
        // Report stop to Jellyfin
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report stop to Emby
        EmbyPlaybackReporter.shared.trackStopped()

        // Clear spectrum analyzer
        clearSpectrum()
    }

    /// Stops both pipelines' primary players and both crossfade players, so no local audio is left
    /// running whichever pipeline was active; stopping the idle one is a no-op. The generation moves
    /// first: stopping a node fires its track's completion, which would otherwise run as a natural
    /// end and advance the playlist (a video double-clicked over playing audio loaded the next row).
    /// A streaming stop needs no guard: `AudioPlayer.stop()` records `.userAction` before its finish
    /// callback, and `StreamingAudioPlayer` forwards only `.eof` / `.none` as an end of stream.
    private func haltAudioOutput() {
        gaplessPreparation.reset()
        playbackGeneration += 1
        streamingPlayer?.stop()
        playerNode.stop()
        resetLocalCrossfadeStateForDirectPlayback()
    }

    /// Leaves playback whose players the caller has just stopped at 0:00, stopped, with a local
    /// file queued again from its start, so `play()` has audio to play: `playerNode.stop()`
    /// discards everything scheduled on it. Shared by Stop and Stop Casting.
    private func resetStoppedTransportToStart() {
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false
        _currentTime = 0
        lastReportedTime = 0
        state = .stopped
        stopTimeUpdates()
        delegate?.audioEngineDidUpdateTime(current: 0, duration: duration)
        if !isStreamingPlayback, let file = audioFile {
            scheduleLocalFile(file, generation: playbackGeneration)
        }
    }

    /// Queues `file` on the player node from `position` seconds into the current track to the
    /// end of the file, completing through `handlePlaybackComplete(generation:)`. A cue track
    /// sits at its `cueStartOffset` into the shared file; every local schedule goes through here
    /// so none of them can start a cue track at the file's first track. Returns false, queueing
    /// nothing, when that point is at or past the end of the file.
    @discardableResult
    private func scheduleLocalFile(_ file: AVAudioFile, fromTrackPosition position: TimeInterval = 0,
                                   generation: Int) -> Bool {
        let cueStart = currentTrack?.cueStartOffset ?? 0
        let startFrame = AVAudioFramePosition((position + cueStart) * file.processingFormat.sampleRate)
        guard startFrame < file.length else { return false }
        let completion: AVAudioPlayerNodeCompletionHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.handlePlaybackComplete(generation: generation)
            }
        }
        // A segment's frame count is 32-bit (about 24 hours at 48 kHz); the whole file has no
        // such limit.
        if startFrame == 0 {
            playerNode.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack,
                                    completionHandler: completion)
        } else {
            playerNode.scheduleSegment(file, startingFrame: startFrame,
                                       frameCount: AVAudioFrameCount(clamping: file.length - startFrame), at: nil,
                                       completionCallbackType: .dataPlayedBack, completionHandler: completion)
        }
        return true
    }
    
    /// Stop local playback when casting starts
    /// Fully stops streaming connections (important for Subsonic/Navidrome concurrent stream limits)
    /// but preserves track metadata and position for casting to use
    func stopLocalForCasting() {
        NSLog("AudioEngine: stopLocalForCasting - releasing streaming connection for cast")
        
        // Save current position before stopping
        let currentPosition = currentTime
        _currentTime = currentPosition
        lastReportedTime = currentPosition
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false

        haltAudioOutput()
        state = .stopped
        stopTimeUpdates()
        
        // Don't report to Plex/Subsonic as "stopped" - casting is taking over playback
        // Don't clear spectrum or reset track metadata - casting needs it
        
        NSLog("AudioEngine: Local playback stopped for casting, position preserved: %.1fs", currentPosition)
    }
    
    func previous() {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard !playlist.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: previous() blocked - local file cast in progress")
            return
        }
        
        // Capture previous index before changing (for rollback on cast failure)
        let previousIndex = currentIndex
        let previousTrack = currentTrack
        let shuffleSnapshot = captureShufflePlaybackState()
        
        if shuffleEnabled {
            guard let previousShuffleIndex = previousShuffleIndexForManualNavigation() else { return }
            currentIndex = previousShuffleIndex
        } else {
            currentIndex = (currentIndex - 1 + playlist.count) % playlist.count
        }
        
        // When casting, cast the new track instead of playing locally.
        // Use isAudioCastRoutingActive so the .loaded phase is included.
        if isAudioCastRoutingActive {
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL

            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }

            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("AudioEngine: previous() cast failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    await MainActor.run {
                        self.currentIndex = previousIndex
                        self.currentTrack = previousTrack
                        self.restoreShufflePlaybackState(shuffleSnapshot)
                    }
                }
            }
            return
        }
        
        loadTrack(at: currentIndex, intent: localPlaybackIntent)
    }
    
    func next() {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard !playlist.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: next() blocked - local file cast in progress")
            return
        }
        
        // Capture previous index before changing (for rollback on cast failure)
        let previousIndex = currentIndex
        let previousTrack = currentTrack
        let shuffleSnapshot = captureShufflePlaybackState()
        
        if shuffleEnabled {
            guard let nextShuffleIndex = nextShuffleIndexForManualNavigation() else { return }
            currentIndex = nextShuffleIndex
        } else {
            currentIndex = (currentIndex + 1) % playlist.count
        }
        
        // When casting, cast the new track instead of playing locally.
        // Use isAudioCastRoutingActive so the .loaded phase is included.
        if isAudioCastRoutingActive {
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL

            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }

            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("AudioEngine: next() cast failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    await MainActor.run {
                        self.currentIndex = previousIndex
                        self.currentTrack = previousTrack
                        self.restoreShufflePlaybackState(shuffleSnapshot)
                    }
                }
            }
            return
        }
        
        loadTrack(at: currentIndex, intent: localPlaybackIntent)
    }
    
    /// Seek relative to current position
    /// Uses the last reported time from the delegate (most accurate for UI sync)
    func seekBy(seconds: TimeInterval) {
        let newTime = max(0, min(duration, lastReportedTime + seconds))
        seek(to: newTime)
    }
    
    /// Last time reported to delegate (updated every 0.1s by timer)
    private(set) var lastReportedTime: TimeInterval = 0
    
    /// Skip multiple tracks forward or backward
    func skipTracks(count: Int) {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard !playlist.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: skipTracks() blocked - local file cast in progress")
            return
        }
        
        if shuffleEnabled {
            // In shuffle mode, skip one at a time (next/previous handle casting)
            for _ in 0..<abs(count) {
                if count > 0 { next() } else { previous() }
            }
            return
        }
        
        // Capture previous index before changing (for rollback on cast failure)
        let previousIndex = currentIndex
        
        // Calculate new index with wraparound
        var newIndex = currentIndex + count
        while newIndex < 0 { newIndex += playlist.count }
        newIndex = newIndex % playlist.count
        
        currentIndex = newIndex
        
        // When casting, cast the new track instead of playing locally.
        // Use isAudioCastRoutingActive so the .loaded phase is included.
        if isAudioCastRoutingActive {
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL

            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }
            
            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("AudioEngine: skipTracks() cast failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    // Restore index on failure to keep playlist navigation consistent
                    if isLocalFile {
                        await MainActor.run {
                            self.currentIndex = previousIndex
                        }
                    }
                }
            }
            return
        }
        
        loadTrack(at: currentIndex, intent: localPlaybackIntent)
    }
    
    /// Track the current playback position (updated during seek)
    private var _currentTime: TimeInterval = 0
    
    /// Reference date when playback started/resumed (for manual time tracking)
    private var playbackStartDate: Date?
    
    func seek(to time: TimeInterval) {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        clearCrossfadeDeclineLatch()

        // If casting is active, forward command to CastManager
        if isCastingActive {
            // CastManager will update activeSession position and playbackStartDate
            _currentTime = time
            lastReportedTime = time

            Task {
                try? await CastManager.shared.seek(to: time)
            }
            return
        }
        
        // Get duration for clamping
        let currentDuration = duration
        
        // Guard against seeking when duration is unknown
        guard currentDuration > 0 else {
            NSLog("AudioEngine: Cannot seek - duration is 0 or unknown")
            return
        }
        
        // Clamp time to valid range
        // Use 1.0s buffer for streaming (seeking too close to EOF can crash the player)
        // Use 0.5s buffer for local files
        let eofBuffer: TimeInterval = isStreamingPlayback ? 1.0 : 0.5

        // Seeking into the final EOF region of a fully-buffered stream drives the
        // AudioStreaming player into an error state (which stops playback). When a
        // forward seek reaches the end of a streaming track, let the track finish
        // playing instead of issuing a doomed seek — it will advance naturally.
        if isStreamingPlayback && time >= currentDuration - eofBuffer && time > currentTime {
            NSLog("AudioEngine: Ignoring forward streaming seek into EOF region (%.2f/%.2f) - letting track finish", time, currentDuration)
            return
        }

        let seekTime = max(0, min(time, currentDuration - eofBuffer))
        refreshEndFade(at: seekTime)
        
        if isStreamingPlayback {
            // Streaming playback - seek via AudioStreaming with debouncing
            // Cancel any pending seek and reset work items to prevent stale closures
            streamingSeekWorkItem?.cancel()
            streamingSeekResetWorkItem?.cancel()
            
            // Update UI immediately for responsiveness
            lastReportedTime = seekTime
            delegate?.audioEngineDidUpdateTime(current: seekTime, duration: currentDuration)

            // If already seeking, just update the target and return
            // The debounced work item will use the latest value
            if isSeekingStreaming {
                NSLog("AudioEngine: Seek debounced - already seeking, will seek to %.2f", seekTime)
                // Schedule the actual seek after a short delay
                let workItem = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    self.isSeekingStreaming = true
                    NSLog("AudioEngine: Executing debounced seek to %.2f", seekTime)
                    self.streamingPlayer?.seek(to: seekTime)
                    // Schedule reset with a cancellable work item
                    self.scheduleSeekingReset()
                }
                streamingSeekWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
                return
            }
            
            // First seek - execute immediately
            isSeekingStreaming = true
            NSLog("AudioEngine: Seeking streaming to %.2f", seekTime)
            streamingPlayer?.seek(to: seekTime)
            
            // Reset seeking flag after a delay to allow player to stabilize
            scheduleSeekingReset()
        } else {
            // Local file playback - seek via AVAudioEngine
            guard let file = audioFile else { return }

            let wasPlaying = state == .playing

            makePlayerNodePrimary()

            _currentTime = seekTime
            lastReportedTime = seekTime  // Keep in sync
            playbackStartDate = nil  // Will be set when play resumes
            suspendedLocalPlaybackClockForSleep = false

            // Increment generation to invalidate old completion handlers
            playbackGeneration += 1

            // Stop current playback
            playerNode.stop()

            // Schedule from the new position with a new completion handler
            guard scheduleLocalFile(file, fromTrackPosition: seekTime, generation: playbackGeneration) else { return }

            // Resume if was playing
            if wasPlaying {
                playbackStartDate = Date()  // Start tracking from seek position
                suspendedLocalPlaybackClockForSleep = false
                playerNode.play()
                startTimeUpdates()  // Ensure timer is running for UI updates
            } else {
                // Notify delegate of new position so UI updates while paused
                // (e.g. after seek-on-restore: playTrack→pause→seek, timer is stopped so no periodic update fires)
                delegate?.audioEngineDidUpdateTime(current: seekTime, duration: currentDuration)
            }
        }
    }
    
    /// Schedule a cancellable reset of the isSeekingStreaming flag
    /// This ensures old reset closures don't fire when new seeks come in
    private func scheduleSeekingReset() {
        // Cancel any existing reset work item
        streamingSeekResetWorkItem?.cancel()
        
        // Create a new cancellable reset work item
        let resetItem = DispatchWorkItem { [weak self] in
            self?.isSeekingStreaming = false
        }
        streamingSeekResetWorkItem = resetItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: resetItem)
    }
    
    // MARK: - Time Updates

    var currentTime: TimeInterval {
        // When casting, interpolate from start position
        if isCastingActive {
            guard let session = CastManager.shared.activeSession else {
                return 0
            }
            // If cast playback is active (startDate is set), interpolate
            if let startDate = session.playbackStartDate {
                let elapsed = Date().timeIntervalSince(startDate)
                let interpolated = session.position + elapsed
                let trackDuration = currentTrack?.duration ?? 0
                // Don't exceed duration
                return trackDuration > 0 ? min(interpolated, trackDuration) : interpolated
            }
            // Cast is paused - return the last saved position
            return session.position
        }
        
        if isStreamingPlayback {
            // Get time from streaming player
            return streamingPlayer?.currentTime ?? 0
        } else {
            // Use manual time tracking based on when playback started
            guard state == .playing, let startDate = playbackStartDate else {
                return _currentTime
            }
            
            let elapsed = Date().timeIntervalSince(startDate)
            return _currentTime + elapsed * TimeInterval(playbackSpeed)
        }
    }
    
    var duration: TimeInterval {
        // When casting, use track metadata
        if isCastingActive {
            return currentTrack?.duration ?? 0
        }

        if isStreamingPlayback {
            // Get duration from streaming player, fall back to track metadata
            let streamDuration = streamingPlayer?.duration ?? 0
            return streamDuration > 0 ? streamDuration : (currentTrack?.duration ?? 0)
        } else {
            // For cue tracks, return the duration between start and end offsets
            if let cueStart = currentTrack?.cueStartOffset {
                if let cueEnd = currentTrack?.cueEndOffset {
                    return cueEnd - cueStart
                } else {
                    // Last cue track: play to EOF
                    guard let file = audioFile else { return 0 }
                    let fileDuration = Double(file.length) / file.processingFormat.sampleRate
                    return fileDuration - cueStart
                }
            }

            guard let file = audioFile else { return 0 }
            return Double(file.length) / file.processingFormat.sampleRate
        }
    }
    
    /// Start cast playback time tracking (called when cast playback begins)
    /// Note: Prefer initializeCastPlayback() for new casts to avoid flash on slow networks
    /// Scan forward from currentIndex for the first Sonos-compatible track.
    /// Updates currentIndex and returns the track, or nil if none found.
    func advanceToFirstSonosCompatibleTrack() -> Track? {
        var idx = currentIndex + 1
        while idx < playlist.count {
            let candidate = playlist[idx]
            if CastManager.isSonosCompatible(candidate, allowUnknownSampleRate: true) {
                currentIndex = idx
                currentTrack = candidate
                return candidate
            }
            NSLog("AudioEngine: Skipping '%@' (%@) — not supported by Sonos",
                  candidate.title, candidate.url.pathExtension)
            idx += 1
        }
        return nil
    }

    func startCastPlayback(from position: TimeInterval = 0) {
        NSLog("AudioEngine: startCastPlayback from=%.1f track='%@'", position, currentTrack?.title ?? "nil")
        // CastManager has already updated activeSession with position and playbackStartDate
        _currentTime = position
        lastReportedTime = position
        suspendedLocalPlaybackClockForSleep = false

        // Update playback state and start UI updates
        state = .playing
        startTimeUpdates()

        // Report cast playback start to Plex (for dashboard "Now Playing" and scrobbling)
        if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: position)
        }

        // Notify delegate of track change
        delegate?.audioEngineDidChangeTrack(currentTrack)
        delegate?.audioEngineDidUpdateTime(current: position, duration: duration)
    }
    
    /// Initialize cast playback tracking without starting the timer
    /// Called when casting starts - actual playback timer begins when Chromecast reports PLAYING state
    /// This prevents clock sync issues when buffering (especially for 4K on slow networks)
    func initializeCastPlayback(from position: TimeInterval = 0) {
        NSLog("AudioEngine: initializeCastPlayback from=%.1f track='%@'", position, currentTrack?.title ?? "nil")
        // CastManager has already set activeSession position to 0 and playbackStartDate to nil
        _currentTime = position
        lastReportedTime = position
        suspendedLocalPlaybackClockForSleep = false

        // Set state to playing so UI shows cast mode, but timer won't advance until we get PLAYING status
        state = .playing
        startTimeUpdates()

        // Report cast playback start to Plex (for dashboard "Now Playing" and scrobbling)
        if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: position)
        }
        
        // Notify delegate of track change (but not time - wait for Chromecast status)
        delegate?.audioEngineDidChangeTrack(currentTrack)
    }
    
    /// Pause cast playback time tracking
    func pauseCastPlayback() {
        let castStartPosition = CastManager.shared.activeSession?.position ?? 0
        NSLog("AudioEngine: pauseCastPlayback at=%.1f", castStartPosition)
        PlexPlaybackReporter.shared.trackDidPause(at: castStartPosition)
        state = .paused
    }

    /// Sonos reported the transport stopped at/near the end of the current track — advance to the
    /// next track instead of pausing (GH #415). Delegates to the shared cast-advance path, which
    /// already guards against re-entrancy via `isAdvancingCastTrack`.
    func castPlaybackDidEndNaturally() {
        castTrackDidFinish()
    }
    
    /// Reset cast time to 0 but keep cast session active
    /// Used when user presses stop - allows playing another track without re-selecting device
    func resetCastTime() {
        // Get current position from activeSession and report to Plex
        let castStartPosition = CastManager.shared.activeSession?.position ?? 0
        PlexPlaybackReporter.shared.trackDidStop(at: castStartPosition, finished: false)

        state = .stopped
    }
    
    /// Resume cast playback time tracking
    func resumeCastPlayback() {
        let castStartPosition = CastManager.shared.activeSession?.position ?? 0
        NSLog("AudioEngine: resumeCastPlayback at=%.1f", castStartPosition)
        PlexPlaybackReporter.shared.trackDidResume(at: castStartPosition)
        state = .playing
    }
    
    /// Update cast position from Chromecast status updates
    /// This syncs the local time tracking with the actual position from the cast device
    func updateCastPosition(currentTime: TimeInterval, isPlaying: Bool, isBuffering: Bool) {
        guard isCastingActive else {
            NSLog("AudioEngine: updateCastPosition called but isCastingActive=false (state=%@) — ignoring",
                  String(describing: CastManager.shared.activeSession?.state))
            return
        }

        let prevState = state
        let isFirstStatus = CastManager.shared.activeSession?.state == .loaded

        // Only assign `state` when it actually changes. The cast status poll calls this
        // ~once per second for the whole cast session, and `state`'s didSet posts
        // .audioPlaybackStateChanged on *every* assignment (Swift didSet has no equality
        // check). Assigning the same value each poll fired a notification storm that made
        // NowPlayingManager re-push MPNowPlayingInfoCenter (and re-fetch remote artwork)
        // thousands of times, leaking network/dispatch objects into the gigabytes over a
        // long session. Guarding the assignment keeps the didSet firing only on real
        // transitions.
        let newState: PlaybackState = (isBuffering || isPlaying) ? .playing : .paused
        if newState != prevState {
            state = newState
        }

        if prevState != state || isFirstStatus {
            NSLog("AudioEngine: updateCastPosition t=%.1f playing=%d buffering=%d → state=%@ (firstStatus=%d)",
                  currentTime, isPlaying ? 1 : 0, isBuffering ? 1 : 0,
                  String(describing: state), isFirstStatus ? 1 : 0)
        }

        _currentTime = currentTime
        lastReportedTime = currentTime
        suspendedLocalPlaybackClockForSleep = false

        if isFirstStatus {
            delegate?.audioEngineDidUpdateTime(current: currentTime, duration: duration)
        }
    }
    
    /// Returns local control to where Stop leaves it once a cast has ended: stopped at 0:00 with
    /// the file queued again. Casting stopped the player node, which discarded its schedule;
    /// without queueing the file again Play would run an empty node and stay silent.
    func stopCastPlayback() {
        NSLog("AudioEngine: stopCastPlayback at=%.1f track='%@'", currentTime, currentTrack?.title ?? "nil")

        playbackGeneration += 1
        // A Stop pressed during the cast already queued the file; queueing it again on top would
        // play it twice.
        playerNode.stop()
        // A track picked during the cast only replaced `currentTrack`, never the open file, so the
        // file is the pre-cast track's. Drop it and Play reloads the track on screen.
        if let file = audioFile, LocalAudioFile.sourceURL(of: file) != currentTrack?.url {
            audioFile = nil
        }
        resetStoppedTransportToStart()
    }
    
    /// Decay spectrum to empty when not playing locally
    private func decaySpectrum() {
        var hasData = false
        for i in 0..<spectrumData.count {
            spectrumData[i] *= 0.85  // Gradual decay
            if spectrumData[i] > 0.01 {
                hasData = true
            } else {
                spectrumData[i] = 0
            }
        }
        
        // Only update delegate if there's still data decaying
        if hasData {
            delegate?.audioEngineDidUpdateSpectrum(spectrumData)
            NotificationCenter.default.post(
                name: .audioSpectrumDataUpdated,
                object: self,
                userInfo: ["spectrum": spectrumData]
            )
        }
    }
    
    /// Clear spectrum immediately
    private func clearSpectrum() {
        for i in 0..<spectrumData.count {
            spectrumData[i] = 0
        }
        spectrumRegionPeaks = [0.0, 0.0, 0.0]  // Reset adaptive peaks for new track
        spectrumRegionReferenceLevels = [0.0, 0.0, 0.0]
        spectrumGlobalPeak = 0.0  // Reset global adaptive peak
        spectrumGlobalReferenceLevel = 0.0
        delegate?.audioEngineDidUpdateSpectrum(spectrumData)
        NotificationCenter.default.post(
            name: .audioSpectrumDataUpdated,
            object: self,
            userInfo: ["spectrum": spectrumData]
        )
    }
    
    private func startTimeUpdates() {
        // Invalidate any existing timer before creating a new one to prevent duplicate timers
        stopTimeUpdates()
        // A restart of the same track (repeat one, Play after Stop) keeps the old end fade, which
        // can be near silence; set it now rather than at the first tick 0.1 s in.
        refreshEndFade(at: currentTime)

        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            
            // When casting, skip time updates until we've received first status from Chromecast
            // This prevents showing stale/incorrect time before sync (flash issue on slow networks)
            if self.isAdvancingCastTrack ||
               (self.isCastingActive && CastManager.shared.activeSession?.state == .loaded) {
                return
            }
            
            let current = self.currentTime
            let trackDuration = self.duration
            self.lastReportedTime = current
            self.delegate?.audioEngineDidUpdateTime(current: current, duration: trackDuration)
            self.checkpointActiveRadioSessionIfNeeded()
            
            // Update Plex playback position (for scrobble threshold detection)
            PlexPlaybackReporter.shared.updatePosition(current)
            
            // Update Subsonic playback position (for scrobbling)
            if let track = self.currentTrack,
               let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId {
                SubsonicPlaybackReporter.shared.updatePlayback(
                    trackId: subsonicId,
                    serverId: serverId,
                    position: current,
                    duration: trackDuration
                )
            }
            
            // Update Jellyfin playback position (for scrobbling)
            if let track = self.currentTrack,
               let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId {
                JellyfinPlaybackReporter.shared.updatePlayback(
                    trackId: jellyfinId,
                    serverId: serverId,
                    position: current,
                    duration: trackDuration
                )
            }

            // Update Emby playback position (for scrobbling)
            if let track = self.currentTrack,
               let embyId = track.embyId,
               let serverId = track.embyServerId {
                EmbyPlaybackReporter.shared.updatePlayback(
                    trackId: embyId,
                    serverId: serverId,
                    position: current,
                    duration: trackDuration
                )
            }
            
            // Decay spectrum when not playing locally (casting or stopped)
            if self.isCastingActive || self.state != .playing {
                self.decaySpectrum()
            }

            // Check for cue track boundary crossing (gapless within a single backing file)
            self.advanceCueTrackIfBoundaryCrossed()

            // Fade Out Only fades this track's end; the normal end-of-track advance plays the next.
            self.refreshEndFade(at: current)

            // Check if we should start crossfade (Sweet Fades)
            if self.crossfadesTracks && !self.isCrossfading && !self.isCastingActive && self.state == .playing {
                let timeRemaining = trackDuration - current
                if timeRemaining > 0 && timeRemaining <= self.sweetFadeDuration {
                    self.startCrossfade()
                }
            }
            
            // When casting, check if track has finished and auto-advance
            let isCastPlaying = CastManager.shared.activeSession?.playbackStartDate != nil
            if self.isCastingActive,
               isCastPlaying,  // Casting is playing (not paused)
               trackDuration > 0,
               current >= trackDuration - 0.5 {  // Within 0.5s of end
                NSLog("AudioEngine: Cast track finished, advancing to next")
                self.castTrackDidFinish()
            }
        }
        // Add to common modes so it runs during menu tracking and other modal states
        RunLoop.main.add(timer, forMode: .common)
        timeUpdateTimer = timer
    }

    /// Pure logic to determine if a cue boundary should be crossed.
    /// Separated from audio state for testability.
    /// Returns the next index if a boundary crossing should occur, or nil if not.
    static func shouldAdvanceCueTrackAtBoundary(
        currentIndex: Int,
        currentTime: TimeInterval,
        currentTrack: Track?,
        playlist: [Track],
        shuffleEnabled: Bool,
        repeatEnabled: Bool
    ) -> Int? {
        // Guard: shuffle and repeat-single disable gapless within cues
        guard !shuffleEnabled && !repeatEnabled else {
            return nil
        }

        // Guard: current track must have cue offsets. `currentTime` is track-relative
        // (reset to 0 on each cue advance), but cueEndOffset/cueStartOffset are absolute
        // positions in the backing file — so compare against the track-relative length.
        guard let cueStart = currentTrack?.cueStartOffset,
              let cueEnd = currentTrack?.cueEndOffset else {
            return nil
        }

        // Guard: next track must exist in playlist
        guard currentIndex + 1 < playlist.count else {
            return nil
        }

        let nextTrack = playlist[currentIndex + 1]

        // Only advance if next track is from the same backing file (same cueSourceURL)
        guard let currentCueSourceURL = currentTrack?.cueSourceURL,
              nextTrack.cueSourceURL == currentCueSourceURL else {
            return nil
        }

        // Check if we've crossed the boundary (track-relative time vs. track length)
        guard currentTime >= cueEnd - cueStart else {
            return nil
        }

        return currentIndex + 1
    }

    /// Advance to the next cue track if a boundary is crossed within a single backing file.
    /// This provides gapless playback across virtual cue tracks by detecting when the current
    /// playback time reaches the end of the current cue segment.
    private func advanceCueTrackIfBoundaryCrossed() {
        // Guard: only applies to local playback
        guard !isStreamingPlayback && audioFile != nil else {
            return
        }

        // Determine if we should advance using the pure decision function
        guard let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: currentIndex,
            currentTime: currentTime,
            currentTrack: currentTrack,
            playlist: playlist,
            shuffleEnabled: shuffleEnabled,
            repeatEnabled: repeatEnabled
        ) else {
            return
        }

        // Advance to next cue track and reset time tracking
        currentIndex = nextIndex
        currentTrack = playlist[nextIndex]
        _currentTime = 0
        lastReportedTime = 0
        playbackStartDate = Date()  // Critical: restart the 0-relative clock

        NSLog("AudioEngine: Advanced to cue track %d ('%@') at boundary", currentIndex, currentTrack?.title ?? "Unknown")
    }

    private func handleRadioSessionPlaybackStateChange(from oldState: PlaybackState, to newState: PlaybackState) {
        switch newState {
        case .playing:
            startOrResumeActiveRadioSessionIfNeeded()
        case .paused:
            if oldState == .playing {
                pauseActiveRadioSessionIfNeeded()
            }
        case .stopped:
            flushActiveRadioSession()
        }
    }

    private func startOrResumeActiveRadioSessionIfNeeded() {
        guard let track = currentTrack, track.playHistorySource == .radio else {
            flushActiveRadioSession()
            return
        }
        guard isRadioPlaybackAudibleNow else {
            pauseActiveRadioSessionIfNeeded()
            return
        }

        let now = Date()
        if let existing = activeRadioSession {
            guard existing.stationURL == track.url else {
                flushActiveRadioSession()
                activeRadioSession = RadioSession(
                    track: track,
                    stationURL: track.url,
                    startedAt: now,
                    pausedAccumulator: 0,
                    lastPauseStartedAt: nil
                )
                return
            }

            if let pauseStartedAt = existing.lastPauseStartedAt {
                activeRadioSession?.pausedAccumulator += now.timeIntervalSince(pauseStartedAt)
                activeRadioSession?.lastPauseStartedAt = nil
            }
            return
        }

        activeRadioSession = RadioSession(
            track: track,
            stationURL: track.url,
            startedAt: now,
            pausedAccumulator: 0,
            lastPauseStartedAt: nil
        )
    }

    private func pauseActiveRadioSessionIfNeeded() {
        guard activeRadioSession != nil,
              activeRadioSession?.lastPauseStartedAt == nil else { return }
        activeRadioSession?.lastPauseStartedAt = Date()
    }

    private var isRadioPlaybackAudibleNow: Bool {
        if let session = CastManager.shared.activeSession,
           CastManager.shared.currentCast == .audio {
            return session.playbackStartDate != nil
        }
        return !isStreamingPlayback || streamingPlaybackConfirmed
    }

    private func checkpointActiveRadioSessionIfNeeded() {
        guard state == .playing,
              let session = activeRadioSession,
              session.lastPauseStartedAt == nil else { return }

        let now = Date()
        let listened = max(0, now.timeIntervalSince(session.startedAt) - session.pausedAccumulator)
        guard listened >= radioSessionCheckpointInterval else { return }

        recordRadioPlayEvent(for: session, listened: listened, playedAt: now, skipped: false)
        activeRadioSession = RadioSession(
            track: session.track,
            stationURL: session.stationURL,
            startedAt: now,
            pausedAccumulator: 0,
            lastPauseStartedAt: nil
        )
    }

    func flushActiveRadioSession(skipped: Bool = false) {
        guard var session = activeRadioSession else { return }

        let now = Date()
        if let pauseStartedAt = session.lastPauseStartedAt {
            session.pausedAccumulator += now.timeIntervalSince(pauseStartedAt)
            session.lastPauseStartedAt = nil
        }

        let listened = max(0, now.timeIntervalSince(session.startedAt) - session.pausedAccumulator)
        activeRadioSession = nil
        guard listened >= 1.0 else { return }

        recordRadioPlayEvent(for: session, listened: listened, playedAt: now, skipped: skipped)
    }

    private func recordRadioPlayEvent(for session: RadioSession, listened: TimeInterval, playedAt: Date, skipped: Bool) {
        _ = MediaLibraryStore.shared.insertPlayEvent(
            trackId: nil,
            trackURL: session.stationURL.absoluteString,
            title: session.track.title,
            artist: nil,
            album: nil,
            genre: session.track.genre,
            playedAt: playedAt,
            durationListened: listened,
            source: PlayHistorySource.radio.rawValue,
            skipped: skipped,
            contentType: "radio",
            outputDevice: CastManager.currentPlaybackDeviceName
        )
    }
    
    /// Handle cast track completion - advance to next track
    private func castTrackDidFinish() {
        guard !isAdvancingCastTrack else { return }
        isAdvancingCastTrack = true

        // Report track finished to Plex (natural end)
        PlexPlaybackReporter.shared.trackDidStop(at: duration, finished: true)

        // Record to radio history (track actually finished playing via cast)
        if let finishedTrack = currentTrack {
            switch finishedTrack.playHistorySource {
            case .plex:      PlexRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .subsonic:  SubsonicRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .jellyfin:  JellyfinRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .emby:      EmbyRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .local, .radio, .youtube:
                LocalRadioHistory.shared.recordTrackPlayed(finishedTrack)
            }
        }

        // Play event (analytics) — inline to survive quit
        if let finishedTrack = currentTrack {
            let trackId = finishedTrack.playHistoryTrackIdentifier
            let eventId = MediaLibraryStore.shared.insertPlayEvent(
                trackId: trackId,
                trackURL: finishedTrack.url.isFileURL ? finishedTrack.url.absoluteString : nil,
                title: finishedTrack.title,
                artist: finishedTrack.artist,
                album: finishedTrack.album,
                genre: finishedTrack.genre,
                playedAt: Date(),
                durationListened: finishedTrack.duration ?? 0,
                source: finishedTrack.playHistorySource.rawValue,
                skipped: false,
                outputDevice: CastManager.currentPlaybackDeviceName)
            if let eventId, finishedTrack.genre == nil || finishedTrack.genre?.isEmpty == true {
                Task.detached(priority: .utility) { [track = finishedTrack] in
                    await GenreDiscoveryService.shared.enrichPlayEvent(
                        id: eventId, title: track.title, artist: track.artist, album: track.album)
                }
            }
        }

        // Capture previous index before any changes (for rollback on cast failure)
        let previousIndex = currentIndex
        let previousTrack = currentTrack
        let shuffleSnapshot = captureShufflePlaybackState()
        
        if repeatEnabled {
            if shuffleEnabled {
                // Repeat mode + shuffle: follow the shuffled cycle, skipping Sonos-incompatible formats
                let isSonos = CastManager.shared.isCastingToSonos
                var foundCompatibleTrack = false
                while let nextIndex = nextShuffleIndexForPlaybackAdvance() {
                    currentIndex = nextIndex
                    if !isSonos || CastManager.isSonosCompatible(playlist[nextIndex], allowUnknownSampleRate: true) {
                        foundCompatibleTrack = true
                        break
                    }
                    NSLog("AudioEngine: Skipping '%@' (%@) — not supported by Sonos",
                          playlist[nextIndex].title,
                          playlist[nextIndex].url.pathExtension)
                }
                if !foundCompatibleTrack {
                    Task {
                        await CastManager.shared.softStopForActiveDevice()
                        await MainActor.run { self.isAdvancingCastTrack = false }
                    }
                    return
                }
            }
            // Cast the same or new random track
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL
            
            // For local files, defer UI update until cast completes
            if !isLocalFile {
                currentTrack = track
            }
            
            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("castTrackDidFinish: failed to cast: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    await MainActor.run {
                        self.currentIndex = previousIndex
                        self.currentTrack = previousTrack
                        self.restoreShufflePlaybackState(shuffleSnapshot)
                    }
                }
                await MainActor.run { self.isAdvancingCastTrack = false }
            }
        } else if !playlist.isEmpty {
            if shuffleEnabled {
                // Shuffle without repeat: advance through the current shuffled cycle once
                let isSonos = CastManager.shared.isCastingToSonos
                var foundCompatibleTrack = false
                while let nextIndex = nextShuffleIndexForPlaybackAdvance() {
                    currentIndex = nextIndex
                    if !isSonos || CastManager.isSonosCompatible(playlist[nextIndex], allowUnknownSampleRate: true) {
                        foundCompatibleTrack = true
                        break
                    }
                    NSLog("AudioEngine: Skipping '%@' (%@) — not supported by Sonos",
                          playlist[nextIndex].title,
                          playlist[nextIndex].url.pathExtension)
                }
                if !foundCompatibleTrack {
                    Task {
                        await CastManager.shared.softStopForActiveDevice()
                        await MainActor.run { self.isAdvancingCastTrack = false }
                    }
                    return
                }
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes
                if !isLocalFile {
                    currentTrack = track
                }
                
                Task {
                    do {
                        try await CastManager.shared.castNewTrack(track)
                        if isLocalFile {
                            await MainActor.run {
                                self.currentTrack = track
                            }
                        }
                    } catch {
                        NSLog("castTrackDidFinish: failed to cast shuffle: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        await MainActor.run {
                            self.currentIndex = previousIndex
                            self.currentTrack = previousTrack
                            self.restoreShufflePlaybackState(shuffleSnapshot)
                        }
                    }
                    await MainActor.run { self.isAdvancingCastTrack = false }
                }
            } else if currentIndex < playlist.count - 1 {
                // More tracks to play — advance, skipping Sonos-incompatible formats
                currentIndex += 1
                let isSonos = CastManager.shared.isCastingToSonos
                while currentIndex < playlist.count {
                    if !isSonos || CastManager.isSonosCompatible(playlist[currentIndex], allowUnknownSampleRate: true) { break }
                    NSLog("AudioEngine: Skipping '%@' (%@) — not supported by Sonos",
                          playlist[currentIndex].title,
                          playlist[currentIndex].url.pathExtension)
                    currentIndex += 1
                }
                guard currentIndex < playlist.count else {
                    Task {
                        await CastManager.shared.softStopForActiveDevice()
                        await MainActor.run { self.isAdvancingCastTrack = false }
                    }
                    return
                }
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes
                if !isLocalFile {
                    currentTrack = track
                }
                
                Task {
                    do {
                        try await CastManager.shared.castNewTrack(track)
                        if isLocalFile {
                            await MainActor.run {
                                self.currentTrack = track
                            }
                        }
                    } catch {
                        NSLog("castTrackDidFinish: failed to cast next: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        await MainActor.run {
                            self.currentIndex = previousIndex
                            self.currentTrack = previousTrack
                            self.restoreShufflePlaybackState(shuffleSnapshot)
                        }
                    }
                    await MainActor.run { self.isAdvancingCastTrack = false }
                }
            } else {
                // End of playlist - apply the active device's stop policy.
                Task {
                    await CastManager.shared.softStopForActiveDevice()
                    await MainActor.run { self.isAdvancingCastTrack = false }
                }
            }
        } else {
            isAdvancingCastTrack = false
        }
    }
    
    private func stopTimeUpdates() {
        timeUpdateTimer?.invalidate()
        timeUpdateTimer = nil
    }
    
    // MARK: - File Loading
    
    func loadFiles(_ urls: [URL]) {
        NSLog("loadFiles: %d URLs", urls.count)
        let tracks = importableTracks(urls)
        loadTracks(tracks)
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }

    /// The playlist's Add ▸: `loadFiles` on an empty queue, otherwise appends behind it and leaves
    /// the current track playing.
    func appendFiles(_ urls: [URL]) {
        guard !playlist.isEmpty else { return loadFiles(urls) }
        let tracks = importableTracks(urls)
        appendTracks(tracks)
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }

    /// Lightweight tracks for the URLs that pass the quick existence-and-extension check; the rest
    /// are reported. Full format validation happens at playback time.
    private func importableTracks(_ urls: [URL]) -> [Track] {
        let validation = AudioFileValidator.quickValidate(urls: urls, includeVideo: true)
        if validation.hasInvalidFiles {
            AudioFileValidator.notifyInvalidFiles(validation.invalidFiles)
        }
        let tracks = validation.validURLs.compactMap { Track(lightweightURL: $0) }
        NSLog("importableTracks: %d tracks created (%d invalid)", tracks.count, validation.invalidFiles.count)
        return tracks
    }

    static func shouldStopRadioForIncomingTrack(
        isRadioActive: Bool,
        currentStationURL: URL?,
        incomingTrackURL: URL?
    ) -> Bool {
        guard isRadioActive else { return false }
        guard let stationURL = currentStationURL, let incomingTrackURL else { return true }
        return stationURL != incomingTrackURL
    }

    static func shouldReloadPlaybackPipelineForCurrentTrack(
        trackURL: URL,
        isStreamingPlayback: Bool,
        hasStreamingPlayer: Bool,
        hasLocalAudioFile: Bool,
        isStreamingPlaceholder: Bool = false
    ) -> Bool {
        let trackIsStreaming = isStreamingPlaceholder
            || trackURL.scheme == "http"
            || trackURL.scheme == "https"
        return (trackIsStreaming && (!isStreamingPlayback || !hasStreamingPlayer)) ||
            (!trackIsStreaming && (isStreamingPlayback || !hasLocalAudioFile))
    }

    static func shouldAttemptStreamingURLRefreshAfterError(
        track: Track?,
        isRadioActive: Bool,
        previouslyRetriedServiceIdentity: String?
    ) -> Bool {
        guard !isRadioActive,
              let track,
              !track.isStreamingPlaceholder,
              track.url.scheme == "http" || track.url.scheme == "https",
              let serviceIdentity = track.streamingServiceIdentity else {
            return false
        }
        return previouslyRetriedServiceIdentity != serviceIdentity
    }

    @discardableResult
    private func stopRadioIfLoadingNonRadioContent(incomingTrackURL: URL?, context: String) -> Bool {
        let shouldStopRadio = Self.shouldStopRadioForIncomingTrack(
            isRadioActive: RadioManager.shared.isActive,
            currentStationURL: RadioManager.shared.currentStation?.url,
            incomingTrackURL: incomingTrackURL
        )

        if shouldStopRadio {
            NSLog("%@: stopping RadioManager (loading non-radio content)", context)
            RadioManager.shared.stop()
        }

        return RadioManager.shared.isActive && !shouldStopRadio
    }
    
    /// Load tracks with metadata (for Plex and other sources with pre-populated info)
    func loadTracks(_ tracks: [Track]) {
        NSLog("loadTracks: %d tracks, currentTrack=%@", tracks.count, currentTrack?.title ?? "nil")
        
        // Filter out missing local files (remote URLs pass through)
        var missingCount = 0
        let validTracks = tracks.filter { track in
            // Remote URLs (Plex/Subsonic streams) don't need file existence check
            if track.url.scheme == "http" || track.url.scheme == "https" {
                return true
            }
            // Local file - check existence
            if FileManager.default.fileExists(atPath: track.url.path) {
                return true
            }
            missingCount += 1
            return false
        }
        
        // Show single alert if any files were missing
        if missingCount > 0 {
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Files Not Found"
                alert.informativeText = missingCount == 1
                    ? "1 file could not be found and was skipped."
                    : "\(missingCount) files could not be found and were skipped."
                alert.alertStyle = .warning
                alert.runModal()
            }
        }
        
        NSLog("loadTracks: %d valid tracks (%d skipped)", validTracks.count, missingCount)
        
        let isRadioContent = stopRadioIfLoadingNonRadioContent(
            incomingTrackURL: validTracks.first?.url,
            context: "loadTracks"
        )
        
        // Check if we're currently casting - we want to keep the cast session active
        let wasCasting = isCastingActive
        
        // Stop current playback. While casting, keep the cast session; for radio content, skip
        // stop(), whose RadioManager.stop() would break radio tracking.
        if wasCasting || isRadioContent {
            stopLocalOnly()
        } else {
            stop()
        }
        isStreamingPlayback = false
        
        playlist.removeAll()
        playlist.append(contentsOf: validTracks)

        enrichPlaylistFormatsAsync(for: validTracks.map(\.id))

        if !validTracks.isEmpty {
            if shuffleEnabled {
                currentIndex = startShufflePlaybackCycle() ?? 0
            } else {
                currentIndex = 0
                invalidateShufflePlaybackStateAfterPlaylistMutation()
            }
            
            if wasCasting {
                // When casting, don't set up local playback - just set the track metadata
                // and cast to the active device
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
                // For streaming, update immediately since there's no async delay
                if !isLocalFile {
                    currentTrack = track
                }
                _currentTime = 0
                lastReportedTime = 0
                
                NSLog("loadTracks: casting is active, casting new track '%@' (local=%d)", track.title, isLocalFile ? 1 : 0)
                Task {
                    do {
                        try await CastManager.shared.castNewTrack(track)
                        // For local files, update UI after successful cast
                        if isLocalFile {
                            await MainActor.run {
                                self.currentTrack = track
                            }
                        }
                    } catch {
                        NSLog("loadTracks: failed to cast new track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        // Fall back to local playback if casting fails
                        await MainActor.run {
                            self.loadTrack(at: self.currentIndex)
                            self.play()
                        }
                    }
                }
            } else {
                // Normal local playback
                NSLog("loadTracks: loading track at index %d", currentIndex)
                loadTrack(at: currentIndex)
                // A failed load leaves `currentTrack` nil, and `play()` reads nil as "start the
                // playlist from the top" — which started an unrelated track under the error.
                if currentTrack != nil { play() }
            }
        } else {
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        }
        
        playlistDidChange()
    }
    
    /// The context menu's Play Folder: audio only, like its Play File panel.
    func loadFolder(_ url: URL) {
        LocalFileDiscovery.discoverMediaURLsAsync(from: [url], includeVideo: false) { [weak self] urls in
            guard let self, !urls.isEmpty else { return }
            // loadFiles will call the delegate
            self.loadFiles(urls)
        }
    }

    /// Fills in what a lightweight import leaves out — duration, bitrate, sample rate and channels.
    /// Looks up each URL in the MediaLibrary in-memory index first (instant, no I/O).
    /// Falls back to AVAudioFile only for tracks not in the library — done off the main thread.
    private func enrichPlaylistFormatsAsync(for trackIDs: [UUID]) {
        guard !trackIDs.isEmpty else { return }
        let idsToEnrich = Set(trackIDs)

        // Snapshot tracks needing enrichment from the main actor.
        let snapshots: [(id: UUID, url: URL)] = playlist.compactMap { t in
            guard idsToEnrich.contains(t.id), t.lacksFormat, t.url.isFileURL else { return nil }
            return (id: t.id, url: t.url)
        }
        guard !snapshots.isEmpty else { return }

        // Try the MediaLibrary in-memory index first — O(1) per track, no disk I/O.
        var formats: [UUID: Track.Format] = [:]
        var needsFileIO: [(id: UUID, url: URL)] = []
        for item in snapshots {
            if let lib = MediaLibrary.shared.findTrack(byURL: item.url), lib.duration > 0,
               lib.bitrate != nil, lib.sampleRate != nil, lib.channels != nil {
                formats[item.id] = Track.Format(duration: lib.duration, bitrate: lib.bitrate,
                                                sampleRate: lib.sampleRate, channels: lib.channels)
            } else {
                needsFileIO.append(item)
            }
        }

        // Apply library hits immediately on the main thread.
        applyFormatUpdates(formats)

        // For anything not in the library, fall back to AVAudioFile on a background thread.
        guard !needsFileIO.isEmpty else { return }
        Task.detached(priority: .utility) { [weak self] in
            var fileFormats: [UUID: Track.Format] = [:]
            for item in needsFileIO {
                fileFormats[item.id] = await Track.Format.read(from: item.url)
            }
            guard !fileFormats.isEmpty else { return }
            // Snapshot before the actor hop: `MainActor.run`'s closure is @Sendable.
            let formatUpdates = fileFormats
            await MainActor.run { [weak self] in
                self?.applyFormatUpdates(formatUpdates)
            }
        }
    }

    /// Fills each unknown format field of the tracks whose UUIDs appear in `formats` — read from
    /// the file, or detected in the stream — in the playlist and on the playing track. Not a track
    /// change: the readouts redraw, and the BPM detector, the playlists' jump to the playing row,
    /// the artwork and Now Playing are left alone. Must be called on the main thread.
    private func applyFormatUpdates(_ formats: [UUID: Track.Format]) {
        guard !formats.isEmpty else { return }
        var changed = false
        for (idx, track) in playlist.enumerated() {
            guard let format = formats[track.id] else { continue }
            let filled = track.filling(format)
            guard filled != track else { continue }
            playlist[idx] = filled
            changed = true
        }
        if let track = currentTrack, let format = formats[track.id] {
            let filled = track.filling(format)
            if filled != track {
                currentTrackStorage = filled
                delegate?.audioEngineDidChangeTrack(filled)
            }
        }
        // A reload here snapped every playlist back to the playing row each time a server stream
        // reported its format.
        if changed { playlistDidChange(rowsOnly: true) }
    }

    /// Append tracks to the playlist without starting playback
    /// Used for restoring streaming tracks from saved state
    func appendTracks(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        playlist.append(contentsOf: tracks)
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        playlistDidChange()
    }
    
    /// Set the playlist from pre-built Track objects without starting playback.
    /// Unlike setPlaylistFiles (which takes URLs), this accepts Track objects directly,
    /// preserving metadata and streaming IDs. Used by state restoration to maintain
    /// playlist ordering when mixing local and streaming tracks.
    func setPlaylistTracks(_ tracks: [Track]) {
        NSLog("setPlaylistTracks: %d tracks", tracks.count)
        playlist.removeAll()
        playlist.append(contentsOf: tracks)
        currentIndex = -1  // No track selected
        // Cancels a pending failed-track advance: it would read `-1` as the failed position and
        // start the new playlist's first track, which this call promises not to do.
        cancelPendingLocalLoad()
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        playlistDidChange()
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }
    
    /// Select a track by index for display without loading or playing it.
    /// Used during state restoration when the real stream URL is pending an async fetch.
    func selectTrackForDisplay(at index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        clearCrossfadeDeclineLatch()
        currentIndex = index
        currentTrack = playlist[index]
        state = .stopped
        _currentTime = 0
        lastReportedTime = 0
        delegate?.audioEngineDidChangeTrack(currentTrack)
    }

    /// Replace the track with `id` by `track`, at whatever row it holds now, without affecting
    /// playback. Returns that row, or nil when the track has left the queue. By ID, never by row:
    /// a resolve takes seconds (minutes for a restored queue's pass), and a drag, Sort or Play Next
    /// meanwhile moves the row, so a row-keyed replace overwrote whatever track had moved in (M75).
    @discardableResult
    func replaceTrack(id: UUID, with track: Track) -> Int? {
        guard let index = playlistRow(of: id) else { return nil }
        clearCrossfadeDeclineLatch()
        playlist[index] = track
        // A resolve or refresh gives the track a fresh ID; a queued successor or fade target that
        // held the old one follows the replacement, so its handoff still finds the row.
        if streamingGaplessSuccessorID == id { streamingGaplessSuccessorID = track.id }
        if crossfadeTargetID == id { crossfadeTargetID = track.id }
        playlistDidChange()
        return index
    }

    private func resolvePlaceholderTrackAndOptionallyPlay(at index: Int, autoPlayOnSuccess: Bool) {
        guard index >= 0 && index < playlist.count else { return }
        let placeholder = playlist[index]
        guard placeholder.isStreamingPlaceholder else {
            if autoPlayOnSuccess {
                loadTrack(at: index)
                if state != .playing {
                    play()
                }
            }
            return
        }

        guard placeholder.isResolvableStreamingServiceTrack else {
            let message = "Cannot refresh streaming URL for \(placeholder.title)"
            let error = NSError(
                domain: "AudioEngine",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
            notifyTrackLoadFailure(track: placeholder, error: error, message: message)
            return
        }

        if placeholderResolutionTasks[placeholder.id] != nil {
            NSLog("AudioEngine: placeholder resolve already in progress for '%@'", placeholder.title)
            return
        }

        NSLog("AudioEngine: resolving placeholder track '%@' at index %d", placeholder.title, index)
        let task = Task { [weak self] in
            guard let self else { return }
            let resolvedTrack = await StreamingTrackResolver.resolve(placeholder)

            await MainActor.run {
                self.placeholderResolutionTasks[placeholder.id] = nil
                // Still a placeholder in the queue: a resolve gets a fresh track ID, so a row still
                // holding this ID is the placeholder. Edits since may have moved its row; `replaceTrack` finds it.
                guard self.playlist.first(where: { $0.id == placeholder.id })?.isStreamingPlaceholder == true else { return }

                guard let resolvedTrack else {
                    // The failure is shown in the readout of the track on screen; a placeholder a queue
                    // edit has moved behind the current track must not put its error there.
                    guard self.currentTrack?.id == placeholder.id else { return }
                    let message = "Cannot refresh streaming URL for \(placeholder.title)"
                    let error = NSError(
                        domain: "AudioEngine",
                        code: 1002,
                        userInfo: [NSLocalizedDescriptionKey: message]
                    )
                    self.notifyTrackLoadFailure(track: placeholder, error: error, message: message)
                    return
                }

                if let row = self.replaceTrack(id: placeholder.id, with: resolvedTrack), self.currentIndex == row {
                    self.loadTrack(at: row)
                    if autoPlayOnSuccess && self.state != .playing {
                        self.play()
                    }
                }
            }
        }

        placeholderResolutionTasks[placeholder.id] = task
    }
    
    /// Insert tracks immediately after the current position.
    /// If nothing is playing (currentIndex == -1), inserts at index 0.
    /// Starts playback if playlist was empty and startPlaybackIfEmpty is true.
    func insertTracksAfterCurrent(_ tracks: [Track], startPlaybackIfEmpty: Bool = true) {
        guard !tracks.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: insertTracksAfterCurrent() blocked - local file cast in progress")
            return
        }
        
        let wasEmpty = playlist.isEmpty
        let insertIndex = currentIndex >= 0 ? currentIndex + 1 : 0
        
        // Insert tracks at the calculated position
        playlist.insert(contentsOf: tracks, at: insertIndex)
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        
        // No need to adjust currentIndex - we're inserting AFTER current
        
        // Start playback if playlist was empty
        if wasEmpty && startPlaybackIfEmpty {
            if shuffleEnabled {
                let insertedIndices = Array(insertIndex..<(insertIndex + tracks.count))
                currentIndex = startShufflePlaybackCycle(preferredIndices: insertedIndices) ?? 0
            } else {
                currentIndex = 0
                alignShufflePlaybackPositionForSelectedTrack(currentIndex)
            }
            
            // Check if we're currently casting
            let wasCasting = isCastingActive
            
            if wasCasting {
                // When casting, don't set up local playback - just update track metadata and cast
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
                // For streaming, update immediately since there's no async delay
                if !isLocalFile {
                    currentTrack = track
                }
                _currentTime = 0
                lastReportedTime = 0
                
                NSLog("insertTracksAfterCurrent: casting is active, casting track at index %d (local=%d)", currentIndex, isLocalFile ? 1 : 0)
                Task {
                    do {
                        try await CastManager.shared.castNewTrack(track)
                        // For local files, update UI after successful cast
                        if isLocalFile {
                            await MainActor.run {
                                self.currentTrack = track
                            }
                        }
                    } catch {
                        NSLog("insertTracksAfterCurrent: failed to cast track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        // Fall back to local playback if casting fails
                        await MainActor.run {
                            self.loadTrack(at: self.currentIndex)
                            self.play()
                        }
                    }
                }
            } else {
                loadTrack(at: currentIndex)
                // A failed load leaves `currentTrack` nil; see `playNow`.
                if currentTrack != nil { play() }
            }
        }
        
        playlistDidChange()
    }
    
    /// Insert tracks after current position and immediately play the first inserted track.
    /// This is the "Play Now" / "Jump the Line" behavior - adds to queue and starts playing immediately.
    func playNow(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: playNow() blocked - local file cast in progress")
            return
        }

        _ = stopRadioIfLoadingNonRadioContent(
            incomingTrackURL: tracks.first?.url,
            context: "playNow"
        )
        
        let previousIndex = currentIndex
        let insertIndex = currentIndex >= 0 ? currentIndex + 1 : 0
        let insertedRange = insertIndex..<(insertIndex + tracks.count)
        
        // Insert tracks at the calculated position
        playlist.insert(contentsOf: tracks, at: insertIndex)
        
        // Jump to and play the first inserted track
        if shuffleEnabled {
            let insertedIndices = Array(insertedRange)
            currentIndex = startShufflePlaybackCycle(preferredIndices: insertedIndices) ?? insertIndex
        } else {
            currentIndex = insertIndex
            alignShufflePlaybackPositionForSelectedTrack(insertIndex)
        }
        
        // Check if we're currently casting
        let wasCasting = isCastingActive
        
        if wasCasting {
            // When casting, don't set up local playback - just update track metadata and cast
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL
            
            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }
            _currentTime = 0
            lastReportedTime = 0
            
            NSLog("playNow: casting is active, casting track at index %d (local=%d)", currentIndex, isLocalFile ? 1 : 0)
            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("playNow: failed to cast track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    // Fall back to local playback if casting fails
                    await MainActor.run {
                        self.loadTrack(at: self.currentIndex)
                        self.play()
                    }
                }
            }
        } else {
            startPlayNowLocally(PlayNowRequest(insertedRange: insertedRange,
                                               insertedTrackIDs: tracks.map(\.id),
                                               startIndex: currentIndex,
                                               previousIndex: previousIndex))
        }
        
        playlistDidChange()
    }

    private func startPlayNowLocally(_ request: PlayNowRequest) {
        // The graph is still settling after a cast. Hold the whole Play Now: `loadTrack` would
        // hold it as a load only, and a `play()` for the track loaded before the cast would then
        // overwrite that, so recovery resumed the old track.
        if AudioEngine.playbackUsesLocalAudioGraph(playlist[request.startIndex]),
           !rebuildAudioGraphIfDeferredAfterCast() {
            NSLog("playNow: audio graph not ready after cast — holding Play Now for index %d", request.startIndex)
            deferPlaybackIntentUntilAudioGraphReady(.playNow(request))
            return
        }

        currentIndex = request.startIndex
        // A bad file is skipped only as far as the last inserted track: past it lies the queue
        // the user already had, and starting that would play something they did not ask for.
        loadTrack(at: currentIndex, intent: .playing,
                  transport: .init(lastSkippable: request.insertedRange.upperBound - 1, playNow: request))
    }

    /// Nothing the Play Now inserted could play, so the request is taken back out of the queue:
    /// left in, every retried double-click on a missing file added another dead copy of it.
    private func withdrawPlayNow(_ request: PlayNowRequest, failure: TrackLoadFailure, fileIsMissing: Bool) {
        playlist.removeSubrange(request.insertedRange)
        currentIndex = request.previousIndex
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        // An asynchronous failure arrives after the Play Now's own `playlistDidChange`.
        playlistDidChange()
        delegate?.audioEngineUserPlayRequestDidFail(failure.track, error: failure.error, fileIsMissing: fileIsMissing)
    }

    /// A Play Now film that failed in the video window, after `startPlayNowLocally` returned:
    /// carried on as that function's own skip would — to the next inserted track and never past
    /// the last, into the queue the user already had — or the request is taken back out.
    private func continuePlayNow(_ request: PlayNowRequest, pastFailedFilm failure: TrackLoadFailure,
                                 fileIsMissing: Bool, folderIsPresent: Bool) {
        guard request.isInPlace(in: playlist), request.insertedRange.contains(currentIndex),
              playlist[currentIndex].id == failure.track.id else {
            // Edited while the film opened, so the bound no longer points at its tracks: fail it as
            // a plain row, as a held Play Now is played as a plain Play.
            handleLocalTrackLoadFailure(track: failure.track, error: failure.error, advanceToNextTrack: folderIsPresent)
            return
        }
        let nextIndex = currentIndex + 1
        handleLocalTrackLoadFailure(track: failure.track, error: failure.error)
        if folderIsPresent && nextIndex < request.insertedRange.upperBound {
            startPlayNowLocally(PlayNowRequest(insertedRange: request.insertedRange,
                                               insertedTrackIDs: request.insertedTrackIDs,
                                               startIndex: nextIndex,
                                               previousIndex: request.previousIndex))
        } else {
            withdrawPlayNow(request, failure: failure, fileIsMissing: fileIsMissing)
        }
        playlistDidChange()
    }
    
    /// Set the playlist files without starting playback (for state restoration)
    /// This clears the existing playlist and populates it with the given files,
    /// but does NOT load or play any track.
    func setPlaylistFiles(_ urls: [URL]) {
        NSLog("setPlaylistFiles: %d URLs", urls.count)
        
        // Filter out missing local files (remote URLs pass through)
        var missingCount = 0
        let validURLs = urls.filter { url in
            // Remote URLs (Plex/Subsonic streams) don't need file existence check
            if url.scheme == "http" || url.scheme == "https" {
                return true
            }
            // Local file - check existence
            if FileManager.default.fileExists(atPath: url.path) {
                return true
            }
            missingCount += 1
            return false
        }
        
        NSLog("setPlaylistFiles: %d valid URLs (%d missing)", validURLs.count, missingCount)
        
        let tracks = validURLs.compactMap { Track(lightweightURL: $0) }

        // Clear and set playlist without loading or playing
        playlist.removeAll()
        playlist.append(contentsOf: tracks)
        currentIndex = -1  // No track selected
        // Cancels a pending failed-track advance: it would read `-1` as the failed position and
        // start the new playlist's first track, which this call promises not to do.
        cancelPendingLocalLoad()
        invalidateShufflePlaybackStateAfterPlaylistMutation()

        playlistDidChange()
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }
    
    /// Routes a selection once. Local success/failure publication shares one completion seam;
    /// a transport's bound and Play Now rollback travel together through any failed-file skip.
    /// `intent` is the state the loaded track is left in: `.playing` starts it, `.paused` holds it.
    private func loadTrack(at index: Int, intent: PlaybackState = .stopped,
                           transport: TrackLoadTransport = .init()) {
        guard index >= 0 && index < playlist.count else { return }
        clearCrossfadeDeclineLatch()

        // Any explicit track load supersedes pending deferred local-load completions.
        cancelPendingLocalLoad()
        
        // Prevent concurrent loads - skip if already loading to avoid dual playback
        guard !isLoadingTrack else {
            NSLog("loadTrack: Blocked - already loading a track")
            return
        }
        isLoadingTrack = true
        defer { isLoadingTrack = false }
        
        let track = playlist[index]
        if staleStreamingRefreshRetriedServiceIdentity != nil,
           staleStreamingRefreshRetriedServiceIdentity != track.streamingServiceIdentity {
            staleStreamingRefreshRetriedServiceIdentity = nil
        }

        let route = track.playbackRoute

        _ = stopRadioIfLoadingNonRadioContent(
            incomingTrackURL: track.url,
            context: "loadTrack"
        )

        // Route video tracks to the video player
        if route == .video {
            NSLog("AudioEngine: Routing video track to video player: %@", track.title)
            videoPlayNow = transport.playNow
            // A film replaces the outgoing track: stop it, while it is still current, so its
            // reporters hear a stop at its real position and the engine hands over at 0:00,
            // stopped. The film reports through the video window's reporter.
            stopLocalOnly()
            currentTrack = track
            currentIndex = index
            isStreamingPlayback = false  // Reset to neutral state for video playback
            
            // Route to video player via WindowManager
            guard !AudioEngine.isHeadless else { return }
            pendingVideoHandOffTrackID = track.id
            DispatchQueue.main.async {
                if self.pendingVideoHandOffTrackID == track.id { self.pendingVideoHandOffTrackID = nil }
                WindowManager.shared.playVideoTrack(track)
            }
            return
        }

        stopVideoBeforeLoadingAudio(logPrefix: "loadTrack")

        // An about:blank placeholder still waits on its async URL fetch. It becomes current, with
        // the outgoing track stopped, so the caller's `play()` resolves it; left out, `play()`
        // resumed the outgoing track while the playlist highlight moved on (#583).
        if route == .unresolved {
            NSLog("loadTrack: placeholder track '%@' — current, awaiting async URL fetch", track.title)
            stopLocalOnly()
            currentTrack = track
            currentIndex = index
            if intent == .playing { play() }
            return
        }

        if route == .streaming {
            loadStreamingTrack(track)
        } else {
            guard rebuildAudioGraphIfDeferredAfterCast() else {
                deferPlaybackIntentUntilAudioGraphReady(.loadTrack(index: index, intent: intent, transport: transport))
                return
            }

            loadLocalTrack(track, intent: intent, transport: transport)
        }
    }

    /// Immediate selections and automatic advances share the same preparation owner, with
    /// the existing delayed-skip policy instead of a bounded transport/Play Now request.
    private func loadLocalTrackForImmediatePlayback(_ track: Track, at index: Int, userInitiated: Bool = false) {
        stopVideoBeforeLoadingAudio(logPrefix: "loadLocalTrackForImmediatePlayback")
        cancelPendingLocalLoad()
        guard rebuildAudioGraphIfDeferredAfterCast() else {
            deferPlaybackIntentUntilAudioGraphReady(.loadLocalImmediate(index: index))
            return
        }
        playbackGeneration += 1
        prepareForLocalTrackLoad()
        prepareLocalTrack(LocalTrackPreparation.Request(track: track, index: index,
            playbackGeneration: playbackGeneration, policy: .immediate(userInitiated: userInitiated), intent: .playing))
    }

    /// Shows the track as current, with no reader, while its file prepares off main. A Pause
    /// intent shows as paused; a Play intent stays stopped until there is audio to start.
    private func prepareLocalTrack(_ request: LocalTrackPreparation.Request) {
        audioFile = nil
        currentTrack = request.track
        _currentTime = 0
        lastReportedTime = 0
        state = request.intent == .paused ? .paused : .stopped
        stopTimeUpdates()
        let url = request.track.url
        localTrackPreparation.start(request, priority: .userInitiated) {
            try await LocalTrackPreparation.prepare(url)
        } publish: { [weak self] request, outcome in
            // `prepare` throws only cancellation, which is never published.
            // Matched by ID: an edit above the row moves `currentIndex` with it while the file prepares.
            guard let self, let result = try? outcome.get(),
                  self.playlist.indices.contains(self.currentIndex),
                  self.playlist[self.currentIndex].id == request.track.id else { return }
            var request = request
            request.index = self.currentIndex
            // The playlist was edited while the file prepared, so the Play Now's skip bound and
            // rollback no longer point at its tracks; finish as a plain load, as graph recovery does.
            if case .transport(let transport) = request.policy,
               let playNow = transport.playNow, !playNow.isInPlace(in: self.playlist) {
                request.policy = .transport(.init())
            }
            self.finishLocalTrackLoad(request, result: result)
        }
    }

    /// Both the native open and asynchronous preparation publish here; neither re-enters
    /// loadTrack to install a prepared file. Only a failed selection can advance to another row.
    private func finishLocalTrackLoad(_ request: LocalTrackPreparation.Request,
                                     result: Result<AVAudioFile, LocalTrackPreparation.Failure>,
                                     reuseExistingFile: Bool = false) {
        switch result {
        case .success(let file):
            commitShufflePlaybackAdvance(to: request.index)
            commitLoadedLocalTrack(file, track: request.track,
                generation: request.playbackGeneration, reuseExistingFile: reuseExistingFile)
            guard currentTrack != nil else { return }
            switch request.intent {
            case .playing: play()
            case .paused: state = .paused
            default: break
            }
        case .failure(let failure):
            let underlying = failure.underlying
            let reported = UserPlayRequestFailure(failure: TrackLoadFailure(track: request.track, error: underlying),
                                                  fileIsMissing: failure.fileIsMissing)
            switch request.policy {
            case .immediate(let userInitiated):
                handleLocalTrackLoadFailure(track: request.track, error: underlying,
                    advanceToNextTrack: failure.folderIsPresent,
                    userRequest: userInitiated && failure.folderIsPresent ? reported : nil)
                if userInitiated && !failure.folderIsPresent {
                    delegate?.audioEngineUserPlayRequestDidFail(request.track, error: underlying,
                                                                fileIsMissing: failure.fileIsMissing)
                }
            case .transport(var transport):
                let first = transport.firstFailure ?? reported
                handleLocalTrackLoadFailure(track: request.track, error: underlying)
                if failure.folderIsPresent,
                   request.index + 1 <= min(transport.lastSkippable ?? .max, playlist.count - 1) {
                    transport.firstFailure = first
                    currentIndex = request.index + 1
                    isLoadingTrack = false
                    loadTrack(at: currentIndex, intent: request.intent, transport: transport)
                } else if let playNow = transport.playNow {
                    withdrawPlayNow(playNow, failure: first.failure, fileIsMissing: first.fileIsMissing)
                } else if failure.folderIsPresent {
                    // Nothing after it would open: the queue ran out, as `advancePastFailedTrack`'s end does.
                    stopAfterQueueExhausted()
                }
            }
        }
    }

    /// Closes a local film before an audio track loads in its place. Runs before the load takes
    /// its `deferredLocalTrackLoadToken` and `playbackGeneration`: closing the film stops the
    /// engine it paused (`videoPlaybackDidStop`), which bumps both, so a load that captured them
    /// first dropped its own open and the audio never started (M14).
    /// Skipped while casting — cast() handles video→audio teardown via its mismatch check, so
    /// stopping here would race with castNewTrack. `isVideoContentActive`, not
    /// `isVideoActivePlayback`: the latter goes false at end of media, and a film that has run out
    /// still owns its window, which would be left hanging over the app while the audio plays.
    private func stopVideoBeforeLoadingAudio(logPrefix: String) {
        guard !AudioEngine.isHeadless && WindowManager.shared.isVideoContentActive && !isAnyCastingActive else { return }
        NSLog("%@: Stopping video playback before loading audio track", logPrefix)
        WindowManager.shared.stopVideo()
    }

    /// Only `loadTrack` calls this, after it has cancelled any pending local load.
    private func loadLocalTrack(_ track: Track, intent: PlaybackState, transport: TrackLoadTransport) {
        playbackGeneration += 1
        let request = LocalTrackPreparation.Request(track: track, index: currentIndex,
            playbackGeneration: playbackGeneration, policy: .transport(transport), intent: intent)

        // Cue neighbours reuse the reader and its backing owner/normalization.
        if !isStreamingPlayback, let openFile = audioFile, currentTrack?.url == track.url {
            makePlayerNodePrimary()
            clearGaplessSuccessor()
            finishLocalTrackLoad(request, result: .success(openFile), reuseExistingFile: true)
            return
        }
        prepareForLocalTrackLoad()
        do {
            if let file = try LocalAudioFile.openNatively(track.url) {
                finishLocalTrackLoad(request, result: .success(file))
            } else {
                prepareLocalTrack(request)
            }
        } catch {
            // The stats are on this thread only because the native open just read the same path on it.
            finishLocalTrackLoad(request, result: .failure(.init(error, url: track.url)))
        }
    }

    private func prepareForLocalTrackLoad() {
        // Clear any pre-scheduled gapless track (we're loading a new track explicitly).
        clearGaplessSuccessor()
        clearCrossfadeDeclineLatch()

        // Stop any streaming playback.
        streamingPlayer?.stop()
        isStreamingPlayback = false
        suspendedLocalPlaybackClockForSleep = false

        // Reset crossfade state and force local primary node to audible unity gain.
        // Rapid source switches can otherwise leave playerNode.volume at 0.
        resetLocalCrossfadeStateForDirectPlayback()
        playerNode.stop()

        // Reset AudioEngine's adaptive normalization peaks for clean start.
        // When streaming was active, AudioEngine just forwarded StreamingAudioPlayer's
        // pre-normalized data without updating its own peaks. These stale peaks
        // would cause erratic spectrum levels when switching back to local.
        spectrumGlobalPeak = 0.0
        spectrumGlobalReferenceLevel = 0.0
        spectrumRegionPeaks = [0.0, 0.0, 0.0]
        spectrumRegionReferenceLevels = [0.0, 0.0, 0.0]

        // Reset spectrum analyzer state when switching sources.
        NotificationCenter.default.post(name: NSNotification.Name("ResetSpectrumState"), object: nil)
    }

    private func commitLoadedLocalTrack(_ newAudioFile: AVAudioFile, track: Track, generation: Int, reuseExistingFile: Bool = false) {
        NSLog("loadLocalTrack: file loaded successfully, format: %@", newAudioFile.processingFormat.description)
        clearCrossfadeDeclineLatch()

        // Install spectrum analyzer tap.
        installSpectrumTap(format: nil)

        audioFile = newAudioFile
        currentTrack = track
        _currentTime = 0
        lastReportedTime = 0
        consecutiveTrackLoadFailures = 0

        // Volume normalization gain is a property of the backing file. When reusing the
        // already-open file (an adjacent cue track, or re-selecting the current track),
        // the gain is unchanged — keep it and skip the whole-file re-analysis. Otherwise
        // analyze asynchronously to avoid blocking UI/playback startup on slow disks/NAS.
        if reuseExistingFile {
            // Keep existing normalizationGain (already analyzed + applied for this file).
        } else if volumeNormalizationEnabled {
            analyzeAndApplyNormalization(file: newAudioFile, generation: generation)
        } else {
            normalizationGain = 1.0
            applyNormalizationGain()
        }

        NSLog("loadLocalTrack: Stopping playerNode and scheduling file...")
        playerNode.stop()

        // A cue track plays from its start offset to EOF (cueEndOffset is enforced via duration getter and seek bounds)
        guard scheduleLocalFile(newAudioFile, generation: generation) else {
            NSLog("loadLocalTrack: Track start offset beyond file length")
            handleLocalTrackLoadFailure(track: track, error: NSError(domain: "CueSheet", code: -1, userInfo: ["message": "Cue offset out of range"]))
            return
        }

        // Reset cue boundary detector for fresh load
        cueBoundaryBaseIndex = currentIndex

        // Pre-schedule next track for gapless playback.
        if gaplessPlaybackEnabled {
            scheduleNextTrackForGapless()
        }

        // Report track start to Plex (no-op for local files without plexRatingKey).
        PlexPlaybackReporter.shared.trackDidStart(track, at: 0)

        // Report track start to Subsonic.
        if let subsonicId = track.subsonicId,
           let serverId = track.subsonicServerId,
           let trackDuration = track.duration {
            SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
        }

        // Report track start to Jellyfin.
        if let jellyfinId = track.jellyfinId,
           let serverId = track.jellyfinServerId,
           let trackDuration = track.duration {
            JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
        }

        // Report track start to Emby.
        if let embyId = track.embyId,
           let serverId = track.embyServerId,
           let trackDuration = track.duration {
            EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
        }

        prepareNextLocalCrossfade()
        NSLog("loadLocalTrack: file scheduled, EQ bypass = %d, normGain = %.2f", eqNode.bypass, normalizationGain)
    }

    /// Tracks that failed to open back to back since the last successful load.
    ///
    /// The only thing that terminates `advancePastFailedTrack`: one bad file is skipped, but an
    /// unmounted volume fails *every* entry, and without this the queue would walk itself forever.
    private var consecutiveTrackLoadFailures = 0

    /// Whether the folder holding `url` is on disk and non-empty — what separates "this one file is
    /// bad" from "the volume it lives on is not there". An unmounted NAS leaves either no folder or
    /// an empty mount point, and skipping through a queue of tracks that are all on it would only
    /// walk the whole playlist error by error; stopping, as before, is the offline behaviour.
    /// Stats the filesystem, so never call it on the main thread. A server URL has no folder to lose.
    static func containingFolderIsPresent(_ url: URL) -> Bool {
        guard url.isFileURL else { return true }
        let folder = url.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return false }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return !entries.isEmpty
    }

    /// `advanceToNextTrack` is opt-in because `loadTrack(at:)` runs its own synchronous skip on a
    /// `false` return; only the asynchronous immediate-playback path — which is what `playTrack` and
    /// the natural end-of-track advance both use — dead-ended on an unreadable file. That path
    /// passes it only when the file's folder is present (`containingFolderIsPresent`), so a
    /// disconnected volume still stops playback instead of skipping. `userRequest` is carried into
    /// the advance so a double-clicked file with nothing after it is reported, not just stopped on.
    private func handleLocalTrackLoadFailure(track: Track, error: Error, advanceToNextTrack: Bool = false,
                                             userRequest: UserPlayRequestFailure? = nil) {
        let fileExtension = track.url.pathExtension.lowercased()
        var errorMessage = "Failed to load '\(track.url.lastPathComponent)': \(error.localizedDescription)"

        // Add format-specific hints.
        if fileExtension == "wav" {
            errorMessage += " (WAV files with compressed audio or unusual formats may not be supported)"
        }

        NSLog("loadLocalTrack: FAILED to load file")
        NSLog("  File: %@", track.url.path)
        NSLog("  Extension: %@", fileExtension)
        NSLog("  Error: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
        if let nsError = error as NSError? {
            NSLog("  Error domain: %@, code: %d", nsError.domain, nsError.code)
        }

        stopPlaybackOnError()
        notifyTrackLoadFailure(track: track, error: error, message: errorMessage)

        if advanceToNextTrack {
            // Delayed so the message this just posted is actually readable in the marquee before
            // the next track's title replaces it — the same half-second the streaming codec-error
            // fallback already uses for the same reason. Anything the user starts inside that
            // window bumps the load token and wins — `stopLocalOnly` bumps it too, so a manual
            // Stop cancels the advance rather than being overridden by it. The failed position is
            // read when the timer fires, not captured now: removing or moving other rows inside the
            // window shifts `currentIndex` without bumping the token, and a captured index would
            // then skip a good track or land on the wrong neighbour.
            let token = deferredLocalTrackLoadToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.deferredLocalTrackLoadToken == token,
                      self.state == .stopped else { return }
                self.advancePastFailedTrack(at: self.currentIndex, userRequest: userRequest)
            }
        }
    }

    /// Continue the queue past a track that could not be opened, rather than ending it.
    ///
    /// One unreadable file used to stop the player dead with the rest of the playlist still ahead
    /// of it — the whole-playlist symptom a single bad pair of entries produced.
    ///
    /// `userRequest` is the double-click that failed; when nothing is left to advance to, the queue
    /// ends on it and it is reported. An automatic advance passes none and ends silently.
    private func advancePastFailedTrack(at failedIndex: Int, userRequest: UserPlayRequestFailure? = nil) {
        guard !playlist.isEmpty else { return }

        func endQueue() {
            consecutiveTrackLoadFailures = 0
            stopAfterQueueExhausted()
            if let userRequest {
                delegate?.audioEngineUserPlayRequestDidFail(userRequest.failure.track,
                                                            error: userRequest.failure.error,
                                                            fileIsMissing: userRequest.fileIsMissing)
            }
        }

        consecutiveTrackLoadFailures += 1
        guard consecutiveTrackLoadFailures < playlist.count else {
            NSLog("AudioEngine: %d consecutive load failures — ending queue rather than looping it",
                  consecutiveTrackLoadFailures)
            endQueue()
            return
        }

        let nextIndex: Int
        if shuffleEnabled {
            guard let peeked = peekNextShuffleIndexForPlayback() else {
                endQueue()
                return
            }
            nextIndex = peeked
        } else if failedIndex + 1 < playlist.count {
            nextIndex = failedIndex + 1
        } else if repeatEnabled {
            // Repeat-one over a file that will not open would retry the same failure forever, so a
            // failure always moves on; wrapping is the only thing repeat still means here.
            nextIndex = 0
        } else {
            endQueue()
            return
        }

        NSLog("AudioEngine: skipping unreadable track at index %d, advancing to %d", failedIndex, nextIndex)
        currentIndex = nextIndex
        advanceToLocalTrackAsync(at: nextIndex)
    }
    
    /// Stop playback completely when a track fails to load
    private func stopPlaybackOnError() {
        playerNode.stop()
        resetLocalCrossfadeStateForDirectPlayback()
        audioFile = nil
        currentTrack = nil
        _currentTime = 0
        lastReportedTime = 0
        state = .stopped
        suspendedLocalPlaybackClockForSleep = false
        stopTimeUpdates()
    }
    
    /// Notify delegate and post notification when a track fails to load
    private func notifyTrackLoadFailure(track: Track, error: Error, message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.audioEngineDidFailToLoadTrack(track, error: error)
            
            NotificationCenter.default.post(
                name: .audioTrackDidFailToLoad,
                object: self,
                userInfo: ["track": track, "error": error, "message": message]
            )
        }
    }
    
    private func loadStreamingTrack(_ track: Track) {
        NSLog("loadStreamingTrack: %@ - %@", track.artist ?? "Unknown", track.title)
        NSLog("  URL: %@", track.url.redacted)
        // Streaming does not use the local AVAudioEngine graph, so it is not gated on
        // local graph recovery. The local node calls below are safe on a graph awaiting
        // replacement: they only stop a node and remove a tap.
        
        // Stop local playback and REMOVE spectrum tap (streaming player has its own).
        // The reset also stops a finished or in-progress Sweet Fade's player and timer,
        // local or streaming, which would otherwise keep playing under the new stream.
        resetLocalCrossfadeStateForDirectPlayback()
        playerNode.stop()
        mixerNode.removeTap(onBus: 0)  // Critical: remove local spectrum tap
        audioFile = nil
        isStreamingPlayback = true
        streamingPlaybackConfirmed = false
        
        // Reset spectrum analyzer state when switching sources
        NotificationCenter.default.post(name: NSNotification.Name("ResetSpectrumState"), object: nil)
        
        // Set flag before starting new track - EOF callbacks from old track should be ignored
        isLoadingNewStreamingTrack = true
        
        // DON'T call stop() before play() - the AudioStreaming library handles this internally.
        // Calling stop() explicitly causes a race condition where the async stop callback
        // fires AFTER play(url:) is called, cancelling the newly queued track.
        
        // Create streaming player if needed
        if streamingPlayer == nil {
            streamingPlayer = StreamingAudioPlayer(
                eqConfiguration: activeEQConfiguration,
                profileNode: eqProfileController.makeStreamingNode(),
                pitchNode: tuningController.makeStreamingPitchNode(),
                wowNode: wmpWOWController.makeStreamingNode()
            )
            streamingPlayer?.rate = tuningController.rate
            streamingPlayer?.delegate = self
            routeStreamingPlayers()
            streamingPlayer?.spectrumNeeded = spectrumNeeded
            streamingPlayer?.waveformNeeded = waveformNeeded
            streamingPlayer?.stereoNeeded = stereoNeeded
            streamingPlayer?.fullStereoNeeded = fullStereoNeeded
            streamingPlayer?.magnitudesNeeded = magnitudesNeeded
            streamingPlayer?.beatsNeeded = beatsNeeded
        }
        streamingPlayer?.balance = balance

        // Sync EQ settings from main EQ to streaming player
        syncEQToStreamingPlayer()
        
        // Set volume
        streamingPlayer?.volume = volume
        
        currentTrack = track
        _currentTime = 0
        lastReportedTime = 0

        // Re-activate RadioManager if the URL belongs to a known station but radio isn't active.
        // This handles playlist replay and state-restore paths that bypass RadioManager.play(station:).
        RadioManager.shared.reactivateIfNeeded(for: track.url)

        // Increment generation
        playbackGeneration += 1

        // Start playback through the streaming player (routes through AVAudioEngine with EQ)
        streamingPlayer?.play(url: track.url)
        
        // Set state to playing immediately so play() doesn't try to reload
        state = .playing
        playbackStartDate = Date()
        suspendedLocalPlaybackClockForSleep = false
        startTimeUpdates()
        
        // Clear the loading flag after a brief delay to ensure EOF callback has passed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.isLoadingNewStreamingTrack = false
        }
        
        // Report track start to Plex
        PlexPlaybackReporter.shared.trackDidStart(track, at: 0)
        
        // Report track start to Subsonic
        if let subsonicId = track.subsonicId,
           let serverId = track.subsonicServerId,
           let trackDuration = track.duration {
            SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
        }
        
        // Report track start to Jellyfin
        if let jellyfinId = track.jellyfinId,
           let serverId = track.jellyfinServerId,
           let trackDuration = track.duration {
            JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
        }

        // Report track start to Emby
        if let embyId = track.embyId,
           let serverId = track.embyServerId,
           let trackDuration = track.duration {
            EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
        }

        // Queue the successor now, as a local load does (M103). AudioStreaming's play(url:) has
        // already replaced its queue synchronously, so the successor lands behind this track.
        scheduleNextTrackForGapless()

        NSLog("  Created StreamingAudioPlayer, starting playback with EQ")
    }
    
    /// Sync EQ settings from the main engine's EQ to a streaming player's EQ
    /// - Parameter player: The streaming player to sync, or nil to sync to the primary streaming player
    private func syncEQToStreamingPlayer(_ player: StreamingAudioPlayer? = nil) {
        let sp = player ?? streamingPlayer
        guard let targetPlayer = sp else { return }
        
        var bands: [Float] = []
        for i in 0..<activeEQConfiguration.bandCount {
            bands.append(eqNode.bands[i].gain)
        }
        
        targetPlayer.syncEQSettings(bands: bands, preamp: eqNode.globalGain, enabled: !eqNode.bypass)
    }
    
    /// Handle playback completion with generation check
    private func handlePlaybackComplete(generation: Int) {
        // Ignore if this completion handler is from a stale playback session
        // (e.g., user seeked or loaded a new track since this was scheduled)
        guard generation == playbackGeneration else { return }
        
        // Also ignore if we're not in a playing state (user manually stopped)
        guard state == .playing else { return }
        
        trackDidFinish()
    }
    
    private func trackDidFinish() {
        // Safety guard: if a crossfade is in progress, ignore stray completion callbacks
        // (the crossfade handles the transition via completeCrossfade/completeStreamingCrossfade)
        guard !isCrossfading else {
            NSLog("trackDidFinish: Ignoring during crossfade")
            return
        }
        clearCrossfadeDeclineLatch()

        // Notify observers that the current track finished naturally BEFORE advancing.
        // This lets SleepTimerManager distinguish natural completion from user skip.
        if let finishedTrack = currentTrack {
            NotificationCenter.default.post(
                name: .audioTrackDidFinishNaturally,
                object: self,
                userInfo: ["track": finishedTrack]
            )
        }

        // Report track finished to Plex (natural end)
        let finishPosition = duration
        PlexPlaybackReporter.shared.trackDidStop(at: finishPosition, finished: true)
        
        // Report track finished to Subsonic (track stopped is called since it finished)
        SubsonicPlaybackReporter.shared.trackStopped()
        
        // Report stop to Jellyfin
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report stop to Emby
        EmbyPlaybackReporter.shared.trackStopped()

        // Record to radio history (track actually finished playing)
        if let finishedTrack = currentTrack {
            switch finishedTrack.playHistorySource {
            case .plex:      PlexRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .subsonic:  SubsonicRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .jellyfin:  JellyfinRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .emby:      EmbyRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .local, .radio, .youtube:
                LocalRadioHistory.shared.recordTrackPlayed(finishedTrack)
            }
        }

        // Record play event to analytics
        if let finishedTrack = currentTrack {
            let trackId = finishedTrack.playHistoryTrackIdentifier
            let eventId = MediaLibraryStore.shared.insertPlayEvent(
                trackId: trackId,
                trackURL: finishedTrack.url.isFileURL ? finishedTrack.url.absoluteString : nil,
                title: finishedTrack.title,
                artist: finishedTrack.artist,
                album: finishedTrack.album,
                genre: finishedTrack.genre,
                playedAt: Date(),
                durationListened: finishedTrack.duration ?? 0,
                source: finishedTrack.playHistorySource.rawValue,
                skipped: false,
                outputDevice: CastManager.currentPlaybackDeviceName)
            if let eventId, finishedTrack.genre == nil || finishedTrack.genre?.isEmpty == true {
                Task.detached(priority: .utility) { [track = finishedTrack] in
                    await GenreDiscoveryService.shared.enrichPlayEvent(
                        id: eventId, title: track.title, artist: track.artist, album: track.album)
                }
            }
        }

        // Check if we have a gaplessly pre-scheduled next track (local files)
        if gaplessPlaybackEnabled, let successor = localGaplessSuccessor,
           let successorRow = playlistRow(of: successor.trackID) {
            // Gapless transition - the next file is already scheduled
            currentIndex = successorRow
            commitShufflePlaybackAdvance(to: currentIndex)
            audioFile = successor.file
            currentTrack = playlist[currentIndex]
            _currentTime = 0
            lastReportedTime = 0
            localGaplessSuccessor = nil

            // Notify delegate of track change
            delegate?.audioEngineDidChangeTrack(currentTrack)
            
            // Report new track to Plex
            PlexPlaybackReporter.shared.trackDidStart(currentTrack!, at: 0)
            
            // Report new track to Subsonic
            if let track = currentTrack,
               let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }
            
            // Report track start to Jellyfin
            if let track = currentTrack,
               let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let track = currentTrack,
               let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }

            // Apply normalization for the new track
            if volumeNormalizationEnabled {
                analyzeAndApplyNormalization(file: audioFile!)
            }
            
            // Schedule the next track for gapless
            scheduleNextTrackForGapless()
            
            NSLog("Gapless transition to: %@", currentTrack?.title ?? "Unknown")
            return
        }
        
        // Check if we have a gaplessly pre-scheduled streaming track
        // AudioStreaming library automatically plays the queued track, we just need to update metadata
        // A successor removed from the queue since is not marked: the normal advance below loads
        // the next row over it.
        if gaplessPlaybackEnabled && isStreamingPlayback && streamingPlayer?.hasQueuedTrack == true,
           let successorRow = takeStreamingGaplessSuccessorRow() {
            // Streaming gapless transition - the player already started the queued track
            currentIndex = successorRow
            commitShufflePlaybackAdvance(to: currentIndex)
            currentTrack = playlist[currentIndex]
            _currentTime = 0
            lastReportedTime = 0

            streamingPlayer?.clearQueue()  // Reset queue state (track already playing)
            
            // Notify delegate of track change
            delegate?.audioEngineDidChangeTrack(currentTrack)
            
            // Report new track to Plex
            PlexPlaybackReporter.shared.trackDidStart(currentTrack!, at: 0)
            
            // Report new track to Subsonic
            if let track = currentTrack,
               let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }
            
            // Report track start to Jellyfin
            if let track = currentTrack,
               let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let track = currentTrack,
               let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }

            // Schedule the next track for gapless
            scheduleNextTrackForGapless()
            
            NSLog("Streaming gapless transition to: %@", currentTrack?.title ?? "Unknown")
            return
        }

        advanceAfterNaturalTrackEnd()
    }

    /// A playlist video's natural end follows the same queue rules as an audio track's — never
    /// `next()`, which wraps and only resumes a `.playing` engine — without audio reporters or
    /// gapless state. A film that never played — missing, unreadable or unreachable — is a bad
    /// file, as an audio open is: reported, then skipped, or stopped on when its folder is gone. The
    /// window has already closed, which stopped the engine the film paused.
    func videoTrackDidEnd(_ end: VideoPlayerWindowController.VideoEnd) {
        guard let track = currentTrack, track.mediaType == .video else { return }
        let playNow = videoPlayNow
        videoPlayNow = nil
        switch end {
        case .finished:
            NSLog("AudioEngine: Video track finished, advancing playlist")
            // A film that played breaks a failure streak, as an audio file that opens does.
            consecutiveTrackLoadFailures = 0
            advanceAfterNaturalTrackEnd()
        case .failed:
            let token = deferredLocalTrackLoadToken
            deferredIOQueue.async { [weak self] in
                let fileIsMissing = track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path)
                let error: Error = fileIsMissing
                    ? CocoaError(.fileReadNoSuchFile, userInfo: [NSURLErrorKey: track.url])
                    : VideoOpenError()
                let folderIsPresent = Self.containingFolderIsPresent(track.url)
                DispatchQueue.main.async {
                    guard let self, self.deferredLocalTrackLoadToken == token else { return }
                    if let playNow {
                        self.continuePlayNow(playNow, pastFailedFilm: TrackLoadFailure(track: track, error: error),
                                             fileIsMissing: fileIsMissing, folderIsPresent: folderIsPresent)
                    } else {
                        self.handleLocalTrackLoadFailure(track: track, error: error, advanceToNextTrack: folderIsPresent)
                    }
                }
            }
        }
    }

    private func advanceAfterNaturalTrackEnd() {
        if repeatEnabled {
            if shuffleEnabled {
                // Repeat mode + shuffle: follow the shuffled cycle, reshuffling only after a full pass
                guard let nextIndex = peekNextShuffleIndexForPlayback() else {
                    stopAfterQueueExhausted()
                    return
                }
                currentIndex = nextIndex
                advanceToLocalTrackAsync(at: currentIndex)
            } else {
                // Repeat mode: loop current track
                advanceToLocalTrackAsync(at: currentIndex)
            }
        } else {
            // No repeat mode: check if we're at the end of playlist
            if shuffleEnabled {
                guard let nextIndex = peekNextShuffleIndexForPlayback() else {
                    stopAfterQueueExhausted()
                    return
                }
                currentIndex = nextIndex
                advanceToLocalTrackAsync(at: currentIndex)
            } else if currentIndex < playlist.count - 1 {
                // More tracks to play
                currentIndex += 1
                advanceToLocalTrackAsync(at: currentIndex)
            } else {
                // End of playlist, stop playback
                stopAfterQueueExhausted()
            }
        }
    }

    private func stopAfterQueueExhausted() {
        // Check before posting — the notification is delivered synchronously on the main
        // thread, so SleepTimerManager.fire() runs before we decide whether to stop().
        // If it's handling end-of-queue it will call pause() or stop() itself.
        let sleepTimerHandling = SleepTimerManager.shared.state?.mode == .endOfQueue
        NotificationCenter.default.post(name: .audioQueueDidExhaust, object: self)
        if !sleepTimerHandling {
            stop()
        }
    }

    /// Advance playback to the track at `index` after a natural EOF.
    /// Local audio files are opened asynchronously on deferredIOQueue to avoid
    /// blocking the main thread on NAS/network-mounted volumes.
    /// Streaming tracks and placeholders fall through to the synchronous loadTrack path.
    private func advanceToLocalTrackAsync(at index: Int) {
        guard index >= 0, index < playlist.count else { return }
        let nextTrack = playlist[index]
        if nextTrack.url.isFileURL && nextTrack.mediaType != .video {
            // Defensive guard: loadLocalTrackForImmediatePlayback bypasses loadTrack's
            // isLoadingTrack sentinel. Guard here in case a concurrent loadTrack call is
            // on the same run-loop turn (both run on main thread, so this is advisory).
            guard !isLoadingTrack else { return }
            _ = stopRadioIfLoadingNonRadioContent(incomingTrackURL: nextTrack.url,
                                                  context: "trackDidFinish")
            loadLocalTrackForImmediatePlayback(nextTrack, at: index)
        } else {
            // Streaming tracks, placeholders (about:blank URL fails isFileURL),
            // and video files use the existing synchronous path.
            commitShufflePlaybackAdvance(to: index)
            loadTrack(at: index)
            play()
        }
    }

    // MARK: - Gapless Playback
    
    /// Pre-schedule the next track for gapless playback
    private func scheduleNextTrackForGapless() {
        gaplessPreparation.reset()
        guard gaplessPlaybackEnabled else { return }
        
        // Don't queue if Sweet Fades is enabled - it handles transitions
        guard !sweetFadeEnabled else {
            NSLog("Gapless: Skipping - Sweet Fades enabled")
            return
        }
        
        // Don't queue when casting - playback is remote
        guard !isCastingActive else {
            NSLog("Gapless: Skipping - casting is active")
            return
        }
        
        guard !repeatEnabled || shuffleEnabled else {
            // For repeat single track, we'll handle it in trackDidFinish
            return
        }
        
        let nextIndex = calculateNextTrackIndex()
        guard nextIndex >= 0 && nextIndex < playlist.count else {
            // No next track to schedule
            clearGaplessSuccessor()
            streamingPlayer?.clearQueue()
            return
        }
        
        let nextTrack = playlist[nextIndex]
        guard Self.canHandOff(to: nextTrack, fromStreaming: isStreamingPlayback) else {
            NSLog("Gapless: '%@' (%@) can't follow on this pipeline, leaving it to the end-of-track advance", nextTrack.title, nextTrack.playbackRoute.rawValue)
            return
        }

        if isStreamingPlayback {
            streamingPlayer?.queue(url: nextTrack.url)
            streamingGaplessSuccessorID = nextTrack.id
            NSLog("Gapless: Queued streaming track: %@", nextTrack.title)
        } else {
            // Clear the currently prepared local file while we asynchronously prepare the next one.
            clearGaplessSuccessor()

            let expectedPlaybackGeneration = playbackGeneration
            let currentTrackID = currentTrack?.id
            let nextURL = nextTrack.url
            gaplessPreparation.start(nextTrack.id, priority: .utility) {
                try await LocalAudioFile.prepareForPlayback(nextURL)
            } publish: { [weak self] _, result in
                guard let self, self.playbackGeneration == expectedPlaybackGeneration,
                      self.currentTrack?.id == currentTrackID,
                      self.gaplessPlaybackEnabled, !self.sweetFadeEnabled,
                      !self.isCastingActive, !self.isStreamingPlayback,
                      // By ID: `refreshLocalGaplessSuccessor` keeps this pending open across an
                      // edit that only moves the successor's row.
                      case let successorIndex = self.calculateNextTrackIndex(),
                      self.playlist.indices.contains(successorIndex),
                      self.playlist[successorIndex].id == nextTrack.id else { return }
                switch result {
                case .success(let nextFile):
                    let active = self.crossfadePlayerIsActive ? self.crossfadePlayerNode : self.playerNode
                    active.scheduleFile(nextFile, at: nil, completionHandler: nil)
                    self.localGaplessSuccessor = (nextFile, nextTrack.id)
                    NSLog("Gapless: Pre-scheduled next track: %@", nextTrack.title)
                case .failure(let error):
                    NSLog("Gapless: Failed to pre-schedule next track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                }
            }
        }
    }

    /// A queue edit may change the successor without changing currentIndex. Drop both
    /// a pending open and an already scheduled old file before accepting the new boundary.
    private func refreshLocalGaplessSuccessor() {
        // A loaded track before the casting check, as in `prepareNextLocalCrossfade`.
        guard let current = currentTrack, !isStreamingPlayback, !isAnyCastingActive,
              let currentIndexInQueue = playlist.firstIndex(where: { $0.id == current.id }),
              currentIndexInQueue == currentIndex, audioFile != nil else { return }
        let nextIndex = calculateNextTrackIndex()
        let nextID = playlist.indices.contains(nextIndex) ? playlist[nextIndex].id : nil
        if let successor = localGaplessSuccessor, successor.trackID == nextID { return }
        if let pendingID = gaplessPreparation.payload, pendingID == nextID { return }
        let successorWasScheduled = localGaplessSuccessor != nil
        clearGaplessSuccessor()
        // AVAudioPlayerNode cannot unschedule one segment. Seeking to the current position
        // reschedules the current track alone, without the stale successor queued behind it.
        if successorWasScheduled { seek(to: currentTime) }
        if gaplessPlaybackEnabled && !sweetFadeEnabled { scheduleNextTrackForGapless() }
    }

    /// Calculate the index of the next track based on shuffle/repeat settings
    private func calculateNextTrackIndex() -> Int {
        guard !playlist.isEmpty else { return -1 }
        
        if shuffleEnabled {
            return peekNextShuffleIndexForPlayback() ?? -1
        } else {
            let next = currentIndex + 1
            return next < playlist.count ? next : -1
        }
    }

    /// Whether `track` can be fed straight into the pipeline now playing, as gapless and Sweet
    /// Fades do. Both bypass `loadTrack`, so anything it would route elsewhere (a video, a
    /// placeholder, the other pipeline) is left to the end-of-track advance.
    static func canHandOff(to track: Track, fromStreaming isStreamingPlayback: Bool) -> Bool {
        track.playbackRoute == (isStreamingPlayback ? .streaming : .local)
    }

    private func clearCrossfadeDeclineLatch() {
        crossfadeDeclinedForBoundary = nil
    }

    private func markCrossfadeDeclinedForCurrentBoundary() {
        crossfadeDeclinedForBoundary = (currentIndex, playlist.count)
    }
    
    // MARK: - Sweet Fades (Crossfade)
    
    /// Start crossfade to the next track
    private func startCrossfade() {
        guard !isCrossfading else { return }
        guard !isCastingActive else { return }
        if let declined = crossfadeDeclinedForBoundary,
           declined.index == currentIndex,
           declined.count == playlist.count {
            return
        }
        
        // Don't crossfade in repeat-one mode (unusual UX)
        if repeatEnabled && !shuffleEnabled {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: Skipping crossfade - repeat single mode")
            return
        }
        
        let nextIndex = calculateNextTrackIndex()
        guard nextIndex >= 0 && nextIndex < playlist.count else {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: No next track available")
            return
        }
        
        let nextTrack = playlist[nextIndex]
        guard Self.canHandOff(to: nextTrack, fromStreaming: isStreamingPlayback) else {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: Skipping crossfade - '%@' (%@) can't follow on this pipeline", nextTrack.title, nextTrack.playbackRoute.rawValue)
            return
        }
        
        // Check track duration is sufficient (must be at least 2x fade duration)
        if let nextDuration = nextTrack.duration, nextDuration < sweetFadeDuration * 2 {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: Skipping crossfade - next track too short (%.1fs < %.1fs)", nextDuration, sweetFadeDuration * 2)
            return
        }
        
        clearCrossfadeDeclineLatch()
        isCrossfading = true
        crossfadeTargetID = nextTrack.id
        NSLog("Sweet Fades: Starting crossfade to '%@'", nextTrack.title)
        
        if isStreamingPlayback {
            startStreamingCrossfade(to: nextTrack, nextIndex: nextIndex)
        } else {
            startLocalCrossfade(to: nextTrack, nextIndex: nextIndex)
        }
    }
    
    private func prepareNextLocalCrossfade() {
        guard !isCrossfading else { return }
        // The casting check reads WindowManager.shared, whose init constructs this engine and runs
        // the options didSets; a loaded track first proves init is over, so it is checked first.
        guard crossfadesTracks, let current = currentTrack, audioFile != nil, !isStreamingPlayback,
              !isAnyCastingActive, !(repeatEnabled && !shuffleEnabled) else {
            localCrossfadePreparation.reset()
            return
        }
        let nextIndex = calculateNextTrackIndex()
        guard playlist.indices.contains(nextIndex), Self.canHandOff(to: playlist[nextIndex], fromStreaming: false) else {
            localCrossfadePreparation.reset()
            return
        }
        localCrossfadePreparation.prepare(current: current.id, next: playlist[nextIndex])
    }

    private func startLocalCrossfade(to nextTrack: Track, nextIndex: Int) {
        guard let currentID = currentTrack?.id else { return }
        crossfadeIncomingStartDate = nil
        localCrossfadePreparation.openForFade(current: currentID, next: nextTrack) { [weak self] result in
            guard let self, self.isCrossfading else { return }
            guard self.currentTrack?.id == currentID, self.playlist.indices.contains(nextIndex),
                  self.playlist[nextIndex].id == nextTrack.id else {
                self.cancelCrossfade()
                return
            }
            do {
                guard let nextFile = try result.get() else {
                    self.isCrossfading = false
                    self.crossfadeTargetID = nil
                    self.markCrossfadeDeclinedForCurrentBoundary()
                    NSLog("Sweet Fades: Opus preparation not ready; keeping outgoing audio through EOF")
                    return
                }
                self.beginLocalCrossfade(nextFile: nextFile, nextIndex: nextIndex)
            } catch {
                self.isCrossfading = false
                self.crossfadeTargetID = nil
                self.crossfadeIncomingStartDate = nil
                NSLog("Sweet Fades: Cannot open next track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }
    }

    private func beginLocalCrossfade(nextFile: AVAudioFile, nextIndex: Int) {
        // Invalidate the outgoing player's completion handler from loadLocalTrack()
        // so it doesn't call trackDidFinish() when the outgoing track's audio finishes
        self.playbackGeneration += 1
        let currentGeneration = self.playbackGeneration

        // Determine which player is currently active and which will be the crossfade target
        let outgoingPlayer = self.crossfadePlayerIsActive ? self.crossfadePlayerNode : self.playerNode
        let incomingPlayer = self.crossfadePlayerIsActive ? self.playerNode : self.crossfadePlayerNode

        // Schedule on incoming player with proper completion handler
        // Uses .dataPlayedBack so trackDidFinish fires when this track ends after crossfade
        incomingPlayer.stop()
        incomingPlayer.volume = 0
        incomingPlayer.scheduleFile(nextFile, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                self?.handlePlaybackComplete(generation: currentGeneration)
            }
        }

        // Start the incoming player
        incomingPlayer.play()
        self.crossfadeIncomingStartDate = Date()

        // `audioFile` stays the outgoing track's until `completeCrossfade`, so a cancel
        // (seek, pause-resume) keeps playing the file the clock and `currentTrack` describe.
        self.crossfadeAudioFile = nextFile

        // Start volume ramp
        self.startCrossfadeVolumeRamp(
            outgoingVolume: { v in outgoingPlayer.volume = v },
            incomingVolume: { v in incomingPlayer.volume = v },
            completion: { [weak self] in
                guard let self else { return }
                // The target's row as it is now: a drag mid-fade moves it.
                guard let row = self.playlistRow(of: self.crossfadeTargetID) else {
                    self.abandonCrossfadeTarget()
                    return
                }
                self.completeCrossfade(nextFile: nextFile, nextIndex: row)
            }
        )
    }

    private func startStreamingCrossfade(to nextTrack: Track, nextIndex: Int) {
        // Invalidate any stale completion handlers (defense-in-depth for streaming path)
        playbackGeneration += 1
        
        // Rebuild the secondary streaming player for each crossfade.
        // Reusing a previously stopped AudioStreaming graph can leave AVAudioUnitEQ
        // parameter objects pointing at invalid state, which crashes during EQ sync.
        crossfadeStreamingPlayer?.delegate = nil
        crossfadeStreamingPlayer?.stop()
        crossfadeStreamingPlayer = StreamingAudioPlayer(
            eqConfiguration: activeEQConfiguration,
            profileNode: eqProfileController.makeStreamingNode(),
            pitchNode: tuningController.makeStreamingPitchNode(),
            wowNode: wmpWOWController.makeStreamingNode()
        )
        crossfadeStreamingPlayer?.rate = tuningController.rate
        crossfadeStreamingPlayer?.balance = balance
        routeStreamingPlayers()
        // Mirror the active analyzer-demand flags so the incoming track drives the meters (Cava's
        // full-rate stereo tap, plus the decimated stereo tap) during the crossfade, not just after.
        crossfadeStreamingPlayer?.stereoNeeded = stereoNeeded
        crossfadeStreamingPlayer?.fullStereoNeeded = fullStereoNeeded
        // Note: We don't set delegate - we handle state internally during crossfade
        
        // Sync EQ settings to crossfade player
        syncEQToStreamingPlayer(crossfadeStreamingPlayer)
        
        // Start next track at volume 0
        crossfadeStreamingPlayer?.volume = 0
        crossfadeStreamingPlayer?.play(url: nextTrack.url)

        // Start volume ramp - multiply crossfade values by master volume
        // (unlike local playback where mainMixerNode handles master volume,
        // streaming players need volume incorporated into the crossfade)
        let masterVolume = volume
        startCrossfadeVolumeRamp(
            outgoingVolume: { [weak self] v in
                guard let self, self.isCrossfading else { return }
                self.streamingPlayer?.volume = masterVolume * v
            },
            incomingVolume: { [weak self] v in
                guard let self, self.isCrossfading else { return }
                self.crossfadeStreamingPlayer?.volume = masterVolume * v
            },
            completion: { [weak self] in
                guard let self else { return }
                guard let row = self.playlistRow(of: self.crossfadeTargetID) else {
                    self.abandonCrossfadeTarget()
                    return
                }
                self.completeStreamingCrossfade(nextIndex: row)
            }
        )
    }

    /// The incoming track left the queue mid-fade: drop the fade and end the outgoing track as if no
    /// fade had run, so the queue advances from its row. `trackDidFinish` is safe here because
    /// `cancelCrossfade` has cleared `isCrossfading`, and the ramp completes from a main-run-loop timer.
    private func abandonCrossfadeTarget() {
        NSLog("Sweet Fades: incoming track left the queue mid-fade; advancing from the outgoing one")
        cancelCrossfade()
        trackDidFinish()
    }
    
    /// Perform volume ramping during crossfade
    private func startCrossfadeVolumeRamp(
        outgoingVolume: @escaping (Float) -> Void,
        incomingVolume: @escaping (Float) -> Void,
        completion: @escaping () -> Void
    ) {
        let startTime = Date()
        let fadeDuration = sweetFadeDuration
        let interval: TimeInterval = 0.05  // 50ms updates for smooth fading
        // Note: Crossfade ramps between 0 and 1.0 (unity) for relative mixing
        // Actual output volume is controlled by mainMixerNode.outputVolume
        
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            
            let elapsed = Date().timeIntervalSince(startTime)
            let progress = min(1.0, elapsed / fadeDuration)

            // Normalized equal-power crossfade to prevent volume peaks
            // Standard equal-power: cos(angle) + sin(angle) peaks at 1.414 at midpoint
            // We normalize so the sum is always 1.0, preventing clipping while
            // maintaining the smooth perceptual balance of equal-power curves
            let angle = progress * .pi / 2
            let rawOut = Float(cos(angle))
            let rawIn = Float(sin(angle))
            let sum = rawOut + rawIn  // Ranges from 1.0 to ~1.414 back to 1.0
            let outVol = rawOut / sum  // Normalized: sum always = 1.0
            let inVol = rawIn / sum

            outgoingVolume(outVol)
            incomingVolume(inVol)

            if progress >= 1.0 {
                timer.invalidate()
                self.crossfadeTimer = nil
                completion()
            }
        }
        
        // Use .common mode so timer fires during menu tracking
        RunLoop.main.add(timer, forMode: .common)
        crossfadeTimer = timer
    }
    
    /// Complete local file crossfade
    private func completeCrossfade(nextFile: AVAudioFile, nextIndex: Int) {
        // Stop outgoing player
        let outgoingPlayer = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
        outgoingPlayer.stop()
        outgoingPlayer.volume = 0
        
        // Swap which player is active
        crossfadePlayerIsActive.toggle()
        
        // Ensure the now-active player is at unity volume
        // (mainMixerNode.outputVolume controls actual output level)
        let activePlayer = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
        activePlayer.volume = 1.0
        
        // Record outgoing track to radio history (track finished via crossfade)
        if let outgoingTrack = currentTrack {
            switch outgoingTrack.playHistorySource {
            case .plex:      PlexRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .subsonic:  SubsonicRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .jellyfin:  JellyfinRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .emby:      EmbyRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .local, .radio, .youtube:
                LocalRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            }
        }

        // Record play event to analytics (track finished via crossfade)
        if let outgoingTrack = currentTrack {
            let trackId = outgoingTrack.playHistoryTrackIdentifier
            let eventId = MediaLibraryStore.shared.insertPlayEvent(
                trackId: trackId,
                trackURL: outgoingTrack.url.isFileURL ? outgoingTrack.url.absoluteString : nil,
                title: outgoingTrack.title,
                artist: outgoingTrack.artist,
                album: outgoingTrack.album,
                genre: outgoingTrack.genre,
                playedAt: Date(),
                durationListened: outgoingTrack.duration ?? 0,
                source: outgoingTrack.playHistorySource.rawValue,
                skipped: false,
                outputDevice: CastManager.currentPlaybackDeviceName)
            if let eventId, outgoingTrack.genre == nil || outgoingTrack.genre?.isEmpty == true {
                Task.detached(priority: .utility) { [track = outgoingTrack] in
                    await GenreDiscoveryService.shared.enrichPlayEvent(
                        id: eventId, title: track.title, artist: track.artist, album: track.album)
                }
            }
        }

        // Notify natural track completion before advancing (allows endOfTrack sleep timer to fire)
        if let outgoing = currentTrack {
            NotificationCenter.default.post(
                name: .audioTrackDidFinishNaturally,
                object: self,
                userInfo: ["track": outgoing]
            )
        }

        // Update state
        audioFile = nextFile
        currentIndex = nextIndex
        commitShufflePlaybackAdvance(to: nextIndex)
        currentTrack = playlist[nextIndex]
        _currentTime = 0
        lastReportedTime = 0
        playbackStartDate = crossfadeIncomingStartDate ?? Date()
        suspendedLocalPlaybackClockForSleep = false

        // Reset crossfade state
        isCrossfading = false
        crossfadeTargetID = nil
        crossfadeIncomingStartDate = nil
        clearCrossfadeDeclineLatch()

        // Notify delegate
        delegate?.audioEngineDidChangeTrack(currentTrack)
        
        // Report to Plex/Subsonic
        if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: 0)
            
            if let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }
            
            // Report track start to Jellyfin
            if let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }
        }

        // Apply normalization for new track
        if volumeNormalizationEnabled {
            analyzeAndApplyNormalization(file: nextFile)
        }
        
        // Schedule next track for gapless (if enabled and Sweet Fades won't take over)
        if gaplessPlaybackEnabled && !sweetFadeEnabled {
            scheduleNextTrackForGapless()
        }
        
        prepareNextLocalCrossfade()
        NSLog("Sweet Fades: Crossfade complete, now playing: %@", currentTrack?.title ?? "Unknown")
    }
    
    /// Complete streaming crossfade
    private func completeStreamingCrossfade(nextIndex: Int) {
        // Nil delegate BEFORE stopping: the player reports .stopped on a later main-queue turn
        // and reads its delegate then, so the outgoing player's report goes nowhere
        streamingPlayer?.delegate = nil
        streamingPlayer?.stop()
        
        // Swap players - crossfade player becomes primary
        let oldPrimary = streamingPlayer
        streamingPlayer = crossfadeStreamingPlayer
        crossfadeStreamingPlayer = oldPrimary
        
        // Set delegate on new primary player
        streamingPlayer?.delegate = self
        streamingPlayer?.spectrumNeeded = spectrumNeeded
        streamingPlayer?.waveformNeeded = waveformNeeded
        streamingPlayer?.stereoNeeded = stereoNeeded
        streamingPlayer?.fullStereoNeeded = fullStereoNeeded
        streamingPlayer?.magnitudesNeeded = magnitudesNeeded
        streamingPlayer?.beatsNeeded = beatsNeeded
        // crossfadeStreamingPlayer (old primary) already has nil delegate from above
        
        // Restore primary player to master volume (crossfade ended at masterVolume * 1.0)
        streamingPlayer?.volume = volume
        
        // Record outgoing track to radio history (track finished via streaming crossfade)
        if let outgoingTrack = currentTrack {
            switch outgoingTrack.playHistorySource {
            case .plex:      PlexRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .subsonic:  SubsonicRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .jellyfin:  JellyfinRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .emby:      EmbyRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .local, .radio, .youtube:
                LocalRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            }
        }

        // Record play event to analytics (track finished via streaming crossfade)
        if let outgoingTrack = currentTrack {
            let trackId = outgoingTrack.playHistoryTrackIdentifier
            let eventId = MediaLibraryStore.shared.insertPlayEvent(
                trackId: trackId,
                trackURL: outgoingTrack.url.isFileURL ? outgoingTrack.url.absoluteString : nil,
                title: outgoingTrack.title,
                artist: outgoingTrack.artist,
                album: outgoingTrack.album,
                genre: outgoingTrack.genre,
                playedAt: Date(),
                durationListened: outgoingTrack.duration ?? 0,
                source: outgoingTrack.playHistorySource.rawValue,
                skipped: false,
                outputDevice: CastManager.currentPlaybackDeviceName)
            if let eventId, outgoingTrack.genre == nil || outgoingTrack.genre?.isEmpty == true {
                Task.detached(priority: .utility) { [track = outgoingTrack] in
                    await GenreDiscoveryService.shared.enrichPlayEvent(
                        id: eventId, title: track.title, artist: track.artist, album: track.album)
                }
            }
        }

        // Notify natural track completion before advancing (allows endOfTrack sleep timer to fire)
        if let outgoing = currentTrack {
            NotificationCenter.default.post(
                name: .audioTrackDidFinishNaturally,
                object: self,
                userInfo: ["track": outgoing]
            )
        }

        // Update state
        currentIndex = nextIndex
        commitShufflePlaybackAdvance(to: nextIndex)
        currentTrack = playlist[nextIndex]
        _currentTime = 0
        lastReportedTime = 0
        playbackStartDate = Date()
        suspendedLocalPlaybackClockForSleep = false

        // Reset crossfade state
        isCrossfading = false
        crossfadeTargetID = nil
        clearCrossfadeDeclineLatch()

        // Notify delegate
        delegate?.audioEngineDidChangeTrack(currentTrack)

        // Report to Plex/Subsonic
        if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: 0)

            if let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Jellyfin
            if let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }
        }

        NSLog("Sweet Fades: Streaming crossfade complete, now playing: %@", currentTrack?.title ?? "Unknown")
    }
    
    /// Cancel an in-progress crossfade (called on seek, skip, stop)
    private func cancelCrossfade() {
        guard isCrossfading else { return }
        
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        
        // Invalidate any completion handlers from the crossfade immediately
        // (defense-in-depth: callers also increment generation, but this closes any gap)
        playbackGeneration += 1
        
        // Stop incoming track/player
        if isStreamingPlayback {
            crossfadeStreamingPlayer?.stop()
            crossfadeStreamingPlayer?.volume = 0
            // Restore primary player volume
            streamingPlayer?.volume = volume
        } else {
            // Stop the incoming player
            let incomingPlayer = crossfadePlayerIsActive ? playerNode : crossfadePlayerNode
            incomingPlayer.stop()
            incomingPlayer.volume = 0
            
            // Restore outgoing player volume to unity (mainMixerNode controls actual volume)
            let outgoingPlayer = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
            outgoingPlayer.volume = 1.0
        }
        
        isCrossfading = false
        localCrossfadePreparation.reset()  // cancel any in-flight local preparation
        crossfadeTargetID = nil
        crossfadeIncomingStartDate = nil
        crossfadeAudioFile = nil
        clearCrossfadeDeclineLatch()
        // `crossfadePlayerIsActive` is left alone: the outgoing player keeps playing and stays
        // primary. After an odd number of completed fades that is `crossfadePlayerNode`, and
        // resetting the flag here made a following seek reschedule the silenced `playerNode`.
        NSLog("Sweet Fades: Crossfade cancelled")
    }

    /// Hand local playback back to `playerNode`, which seek and the cue-neighbour reload always
    /// schedule on. After an odd number of completed fades `crossfadePlayerNode` is primary and
    /// `playerNode` was left at volume 0 by `completeCrossfade`, so the volume is restored here too.
    private func makePlayerNodePrimary() {
        guard crossfadePlayerIsActive else { return }
        crossfadePlayerNode.stop()
        crossfadePlayerNode.volume = 0
        crossfadePlayerIsActive = false
        playerNode.volume = 1.0
    }

    /// Reset all crossfade internals and restore direct local playback defaults.
    /// This is used when loading/stopping tracks to prevent stale crossfade state
    /// from leaving local playback silent after rapid source switches.
    private func resetLocalCrossfadeStateForDirectPlayback() {
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        isCrossfading = false
        localCrossfadePreparation.reset()  // cancel any in-flight local preparation
        crossfadeTargetID = nil
        crossfadeIncomingStartDate = nil
        clearCrossfadeDeclineLatch()

        crossfadeStreamingPlayer?.stop()
        crossfadeStreamingPlayer?.volume = 0
        crossfadePlayerNode.stop()
        crossfadePlayerNode.volume = 0
        crossfadeAudioFile = nil
        crossfadePlayerIsActive = false

        // Local playback is scheduled on playerNode; keep it at unity gain.
        playerNode.volume = 1.0
        // A faded pause holds the output at 0 until a resume; a stream started directly by a load
        // (the same track reloaded after it dropped while paused) never ramps it back (#699).
        outputFades.transport.set(1)
    }
    
    // MARK: - Volume Normalization
    
    /// Analyze audio file and apply normalization gain asynchronously.
    /// Uses a separate file handle so playback startup stays responsive.
    private func analyzeAndApplyNormalization(file: AVAudioFile, generation: Int? = nil) {
        guard volumeNormalizationEnabled else {
            normalizationGain = 1.0
            applyNormalizationGain()
            return
        }

        let source = LocalAudioFile.analysisSource(of: file)
        let analysisURL = source.backingURL
        let sourceURL = source.sourceURL
        let expectedGeneration = generation ?? playbackGeneration
        normalizationGain = 1.0
        applyNormalizationGain()

        normalizationAnalysisToken &+= 1
        let token = normalizationAnalysisToken

        deferredIOQueue.async { [weak self, source] in
            guard let self else { return }
            NSLog("Normalization: starting analysis for '%@'", analysisURL.lastPathComponent)
            let analysisStart = CFAbsoluteTimeGetCurrent()
            do {
                var openElapsed: CFAbsoluteTime = 0
                let (peakDB, rmsDB) = try source.withFile { analysisFile in
                    openElapsed = CFAbsoluteTimeGetCurrent() - analysisStart
                    NSLog("Normalization: opened '%@' in %.3fs", analysisURL.lastPathComponent, openElapsed)
                    return self.analyzeAudioLevels(file: analysisFile)
                }
                let totalElapsed = CFAbsoluteTimeGetCurrent() - analysisStart
                NSLog("Normalization: analysis for '%@' complete in %.3fs total (open=%.3fs)", analysisURL.lastPathComponent, totalElapsed, openElapsed)
                let gain = self.calculateNormalizationGain(peakDB: peakDB, rmsDB: rmsDB)

                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    guard self.normalizationAnalysisToken == token,
                          self.volumeNormalizationEnabled,
                          self.playbackGeneration == expectedGeneration,
                          self.currentTrack?.url == sourceURL,
                          !self.isStreamingPlayback else { return }
                    self.normalizationGain = gain
                    self.applyNormalizationGain()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    guard self.normalizationAnalysisToken == token,
                          self.currentTrack?.url == sourceURL else { return }
                    NSLog("Normalization: analysis skipped for '%@': %@", analysisURL.lastPathComponent, error.localizedDescription.redactingSensitiveURLQueryItems)
                    self.normalizationGain = 1.0
                    self.applyNormalizationGain()
                }
            }
        }
    }

    private func calculateNormalizationGain(peakDB: Float, rmsDB: Float) -> Float {
        // Calculate gain needed to reach target loudness
        // Use RMS as a rough estimate of perceived loudness
        let gainNeededDB = targetLoudnessDB - rmsDB

        // Limit the gain to prevent excessive boost or cut
        // Max boost: +12 dB, Max cut: -12 dB
        let clampedGainDB = max(-12.0, min(12.0, gainNeededDB))

        // Also ensure we don't clip - reduce gain if peaks would exceed 0 dB
        let peakAfterGain = peakDB + clampedGainDB
        let finalGainDB: Float
        if peakAfterGain > -0.5 {
            // Would clip, reduce gain to leave 0.5 dB headroom
            finalGainDB = clampedGainDB - (peakAfterGain + 0.5)
        } else {
            finalGainDB = clampedGainDB
        }

        let gain = pow(10.0, finalGainDB / 20.0)
        NSLog("Normalization: peak=%.1fdB, rms=%.1fdB, gain=%.1fdB (%.2fx)",
              peakDB, rmsDB, finalGainDB, gain)
        return gain
    }
    
    /// Analyze audio file and return (peak dB, RMS dB)
    private func analyzeAudioLevels(file: AVAudioFile) -> (Float, Float) {
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(min(file.length, Int64(format.sampleRate * 30)))  // Analyze up to 30 seconds
        
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return (0, -20)  // Default values if analysis fails
        }
        
        // Save current position
        let savedPosition = file.framePosition
        file.framePosition = 0
        
        do {
            let readStart = CFAbsoluteTimeGetCurrent()
            try file.read(into: buffer)
            let readElapsed = CFAbsoluteTimeGetCurrent() - readStart
            NSLog("Normalization: read %d frames (%.1fs audio) from '%@' in %.3fs",
                  frameCount, Double(frameCount) / format.sampleRate,
                  file.url.lastPathComponent, readElapsed)
        } catch {
            file.framePosition = savedPosition
            return (0, -20)
        }
        
        // Restore position
        file.framePosition = savedPosition
        
        guard let channelData = buffer.floatChannelData else {
            return (0, -20)
        }
        
        let frameLength = Int(buffer.frameLength)
        let channelCount = Int(format.channelCount)
        
        var peak: Float = 0
        var sumSquares: Float = 0
        var sampleCount: Int = 0
        
        for channel in 0..<channelCount {
            for frame in 0..<frameLength {
                let sample = abs(channelData[channel][frame])
                peak = max(peak, sample)
                sumSquares += sample * sample
                sampleCount += 1
            }
        }
        
        let rms = sqrt(sumSquares / Float(max(1, sampleCount)))
        
        // Convert to dB (avoid log of 0)
        let peakDB = peak > 0 ? 20 * log10(peak) : -96
        let rmsDB = rms > 0 ? 20 * log10(rms) : -96
        
        return (peakDB, rmsDB)
    }
    
    /// Apply the current normalization gain to the player
    private func applyNormalizationGain() {
        // Apply combined volume + normalization to mainMixerNode
        // This is AFTER the visualization tap, so spectrum is volume-independent
        let finalVolume = max(0, min(1, volume * normalizationGain * outputFades.gain))
        engine.mainMixerNode.outputVolume = finalVolume
        
        // Note: playerNode stays at unity (1.0) for volume-independent visualization
        // Note: For streaming, normalization is not applied (would require re-analysis)
    }
    
    // MARK: - Equalizer
    
    /// Set EQ band gain (-12 to +12 dB)
    func setEQBand(_ band: Int, gain: Float) {
        guard band >= 0 && band < activeEQConfiguration.bandCount else { return }
        let clampedGain = max(-12, min(12, gain))
        eqNode.bands[band].gain = clampedGain
        // Keep the canonical curve exact, so a later layout switch restores it without remapping.
        canonicalGains[activeEQConfiguration.name]?[band] = clampedGain
        // Sync to streaming player
        streamingPlayer?.setEQBand(band, gain: clampedGain)
    }

    /// Get EQ band gain
    func getEQBand(_ band: Int) -> Float {
        guard band >= 0 && band < activeEQConfiguration.bandCount else { return 0 }
        return eqNode.bands[band].gain
    }

    /// Replace every layout's gains with a saved session's and apply the active one. A layout the
    /// session never used is seeded from one it did, the same way `applyEQLayout` seeds it.
    func restoreEQGains(_ gainsByLayout: [String: [Float]]) {
        canonicalGains = [:]
        for layout in EQConfiguration.persistedLayouts {
            if let gains = gainsByLayout[layout.name], gains.count == layout.bandCount {
                canonicalGains[layout.name] = gains
            }
        }
        let active = activeEQConfiguration
        if let source = EQConfiguration.persistedLayouts.first(where: { canonicalGains[$0.name] != nil }) {
            seedGainsIfUnused(active, from: source)
        }
        programEQNode(for: active)
        syncEQToStreamingPlayer()
        if let crossfadeStreamingPlayer {
            syncEQToStreamingPlayer(crossfadeStreamingPlayer)
        }
    }
    
    /// Set preamp gain (-12 to +12 dB)
    func setPreamp(_ gain: Float) {
        let clampedGain = max(-12, min(12, gain))
        eqNode.globalGain = clampedGain
        // Sync to streaming player
        streamingPlayer?.setPreamp(clampedGain)
    }
    
    /// Get preamp gain
    func getPreamp() -> Float {
        return eqNode.globalGain
    }
    
    /// Enable/disable equalizer
    func setEQEnabled(_ enabled: Bool) {
        eqNode.bypass = !enabled
        // Sync to streaming player
        streamingPlayer?.setEQEnabled(enabled)
    }
    
    /// Check if equalizer is enabled
    func isEQEnabled() -> Bool {
        return !eqNode.bypass
    }
    
    // MARK: - Output Device
    
    /// Set the output device for audio playback
    /// - Parameter deviceID: The Core Audio device ID, or nil for system default
    /// - Returns: true if successful, false otherwise
    @discardableResult
    func setOutputDevice(_ deviceID: AudioDeviceID?) -> Bool {
        // Get the actual device ID to use
        let targetDeviceID: AudioDeviceID
        if let deviceID = deviceID {
            targetDeviceID = deviceID
        } else {
            // Use system default
            guard let defaultID = AudioOutputManager.shared.getDefaultOutputDeviceID() else {
                NSLog("AudioEngine: Failed to get default output device")
                return false
            }
            targetDeviceID = defaultID
        }
        
        // Get the audio unit from the output node
        guard let outputUnit = engine.outputNode.audioUnit else {
            NSLog("AudioEngine: Failed to get output audio unit")
            return false
        }
        
        // Set the output device on the audio unit
        var deviceIDCopy = targetDeviceID
        let status = AudioUnitSetProperty(
            outputUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceIDCopy,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        
        if status != noErr {
            NSLog("AudioEngine: Failed to set output device: %d", status)
            return false
        }
        
        currentOutputDeviceID = deviceID
        
        // Update the AudioOutputManager's selection
        AudioOutputManager.shared.selectDevice(deviceID)
        
        // Save device UID for restoration on next launch
        if let deviceID = deviceID,
           let device = AudioOutputManager.shared.outputDevices.first(where: { $0.id == deviceID }) {
            UserDefaults.standard.set(device.uid, forKey: "selectedOutputDeviceUID")
            NSLog("AudioEngine: Saved output device preference: %@ (%@)", device.name, device.uid)
        } else {
            // System default - clear the preference
            UserDefaults.standard.removeObject(forKey: "selectedOutputDeviceUID")
            NSLog("AudioEngine: Cleared output device preference (using system default)")
        }
        
        // The AVAudioEngineConfigurationChange notification will fire if the format changed,
        // and handleAudioConfigChange will rebuild the audio graph and resume playback
        
        return true
    }
    
    /// Get the current output device
    func getCurrentOutputDevice() -> AudioOutputDevice? {
        guard let deviceID = currentOutputDeviceID else { return nil }
        return AudioOutputManager.shared.outputDevices.first { $0.id == deviceID }
    }
    
    
    // MARK: - Playlist Management
    
    func clearPlaylist() {
        NSLog("clearPlaylist: isStreamingPlayback=%d", isStreamingPlayback)
        clearCrossfadeDeclineLatch()
        placeholderResolutionTasks.values.forEach { $0.cancel() }
        placeholderResolutionTasks.removeAll()
        staleStreamingRefreshRetriedServiceIdentity = nil
        stop()
        isStreamingPlayback = false
        playlist.removeAll()
        currentIndex = -1
        currentTrack = nil
        audioFile = nil
        
        // Stop Plex playback tracking
        PlexPlaybackReporter.shared.stopTracking()
        
        // Stop Subsonic playback tracking
        SubsonicPlaybackReporter.shared.trackStopped()
        
        // Report stop to Jellyfin
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report stop to Emby
        EmbyPlaybackReporter.shared.trackStopped()

        NSLog("clearPlaylist: done, playlist count=%d", playlist.count)
        clearShufflePlaybackState()
        playlistDidChange()
    }

    /// Helper to expand a .cue file or detect a sibling .cue next to an audio file.
    /// Returns an array of virtual tracks if expansion succeeds, or nil if no cue is found/applicable.
    /// - Parameter url: The URL to process (either a .cue file or an audio file with sibling .cue)
    /// - Returns: Expanded cue tracks if a .cue is found and parses, otherwise nil
    static func tracksForCueOrSibling(url: URL) -> [Track]? {
        let ext = url.pathExtension.lowercased()

        // If the URL is a .cue file, try to parse it directly
        if ext == "cue" {
            do {
                let cue = try CueSheet.parse(from: url)
                return CueSheet.expandToTracks(cue: cue, cueFileURL: url)
            } catch {
                NSLog("AudioEngine: Failed to parse .cue file '%@': %@", url.lastPathComponent, error.localizedDescription.redactingSensitiveURLQueryItems)
                return nil
            }
        }

        // If the URL is an audio file, check for a sibling .cue
        if let siblingCueURL = CueSheet.siblingCue(for: url) {
            do {
                let cue = try CueSheet.parse(from: siblingCueURL)
                // The opened audio file IS the backing for a sibling cue — use it directly
                // rather than the cue's FILE line, which may be stale or a leftover
                // placeholder pointing at a nonexistent file.
                return CueSheet.expandToTracks(cue: cue, cueFileURL: siblingCueURL, backingOverride: url)
            } catch {
                NSLog("AudioEngine: Failed to parse sibling .cue for '%@': %@", url.lastPathComponent, error.localizedDescription.redactingSensitiveURLQueryItems)
                return nil
            }
        }

        return nil
    }

    func removeTrack(at index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        
        playlist.remove(at: index)
        
        if index == currentIndex {
            stop()
            currentTrack = nil
            audioFile = nil
            if !playlist.isEmpty {
                currentIndex = min(index, playlist.count - 1)
                invalidateShufflePlaybackStateAfterPlaylistMutation()
                loadTrack(at: currentIndex)
            } else {
                currentIndex = -1
                clearShufflePlaybackState()
            }
        } else if index < currentIndex {
            currentIndex -= 1
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        } else {
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        }
        
        playlistDidChange()
    }
    
    /// A skin script's move of one row (`.wal` `PlEdit.moveTo`, `.wmz` `movePlaylistItem`). Unlike
    /// a drag, a destination outside the queue is refused rather than clamped.
    func moveTrack(from sourceIndex: Int, to destinationIndex: Int) {
        guard playlist.indices.contains(sourceIndex), playlist.indices.contains(destinationIndex) else { return }
        moveTracks([sourceIndex], by: destinationIndex - sourceIndex)
    }
    
    func playTrack(at index: Int) {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard index >= 0 && index < playlist.count else {
            NSLog("playTrack: invalid index %d (playlist count: %d)", index, playlist.count)
            return
        }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isAudioCastRoutingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: playTrack() blocked - local file cast in progress (sessionState=%@)",
                  String(describing: CastManager.shared.activeSession?.state))
            return
        }
        
        NSLog("playTrack: playing track at index %d — isCastingActive=%d isVideoCastingActive=%d currentCast=%@",
              index, isCastingActive ? 1 : 0, isVideoCastingActive ? 1 : 0,
              String(describing: CastManager.shared.currentCast))

        // Use isAnyCastingActive so video-cast→audio-track routes through castNewTrack
        // (isCastingActive misses the .loaded phase where state != .casting yet)
        let wasCasting = isAnyCastingActive
        if wasCasting && !isCastingActive && CastManager.shared.currentCast == .audio {
            NSLog("AudioEngine: playTrack() routing through loaded audio cast session")
        }

        if !wasCasting, AudioEngine.playbackUsesLocalAudioGraph(playlist[index]) {
            guard rebuildAudioGraphIfDeferredAfterCast() else {
                deferPlaybackIntentUntilAudioGraphReady(.playTrack(index: index))
                return
            }
        }
        
        currentIndex = index
        if shuffleEnabled {
            anchorShufflePlaybackOrder(at: index)
        } else {
            alignShufflePlaybackPositionForSelectedTrack(index)
        }
        staleStreamingRefreshRetriedServiceIdentity = nil
        let track = playlist[index]

        if track.isStreamingPlaceholder {
            loadTrack(at: index)
            resolvePlaceholderTrackAndOptionallyPlay(at: index, autoPlayOnSuccess: true)
            return
        }
        
        if wasCasting {
            // When casting, don't set up local playback - just update track metadata and cast
            let isLocalFile = !track.isRadioStream && track.url.isFileURL
            
            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }
            _currentTime = 0
            lastReportedTime = 0
            
            NSLog("playTrack: casting is active, casting track at index %d (local=%d)", index, isLocalFile ? 1 : 0)
            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("playTrack: failed to cast track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    // Fall back to local playback if casting fails
                    await MainActor.run {
                        self.loadTrack(at: index)
                        self.play()
                    }
                }
            }
        } else {
            _ = stopRadioIfLoadingNonRadioContent(
                incomingTrackURL: track.url,
                context: "playTrack"
            )

            let isDirectLocalAudio = track.url.isFileURL && track.mediaType != .video
            if isDirectLocalAudio {
                loadLocalTrackForImmediatePlayback(track, at: index, userInitiated: true)
            } else {
                loadTrack(at: index)
                play()
            }
        }
    }
    
    // MARK: - Playlist Sorting
    
    /// Sort criteria for playlist
    enum SortCriteria {
        case title
        case filename
        case path
        case duration
        case artist
        case album
    }
    
    /// Sort the playlist by the specified criteria
    func sortPlaylist(by criteria: SortCriteria, ascending: Bool = true) {
        reorderPlaylist { tracks in
            tracks.sort { track1, track2 in
                let comparison: ComparisonResult
            
                switch criteria {
                case .title:
                    comparison = track1.displayTitle.localizedCaseInsensitiveCompare(track2.displayTitle)
                case .filename:
                    comparison = track1.url.lastPathComponent.localizedCaseInsensitiveCompare(track2.url.lastPathComponent)
                case .path:
                    comparison = track1.url.path.localizedCaseInsensitiveCompare(track2.url.path)
                case .duration:
                    let d1 = track1.duration ?? 0
                    let d2 = track2.duration ?? 0
                    comparison = d1 < d2 ? .orderedAscending : (d1 > d2 ? .orderedDescending : .orderedSame)
                case .artist:
                    let a1 = track1.artist ?? ""
                    let a2 = track2.artist ?? ""
                    comparison = a1.localizedCaseInsensitiveCompare(a2)
                case .album:
                    let a1 = track1.album ?? ""
                    let a2 = track2.album ?? ""
                    comparison = a1.localizedCaseInsensitiveCompare(a2)
                }
            
                return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
            }
        }
    }
    
    /// Shuffle the playlist (randomize order)
    func shufflePlaylist() {
        reorderPlaylist { $0.shuffle() }
    }
    
    /// Reverse the playlist order
    func reversePlaylist() {
        reorderPlaylist { $0.reverse() }
    }

    /// Shift the rows at `indices` by `offset`, keeping their order and the gaps between them, as a
    /// playlist drag moves its selection (M69). The offset is clamped so no row leaves the queue.
    /// Returns the rows' new indices. The current index and the shuffle order are carried through
    /// the move rather than rebuilt, so a drag that crosses many rows leaves the upcoming shuffle
    /// order as it was.
    @discardableResult
    func moveTracks(_ indices: Set<Int>, by offset: Int) -> Set<Int> {
        let moving = indices.filter { playlist.indices.contains($0) }
        guard let first = moving.min(), let last = moving.max() else { return [] }
        let shift = min(max(offset, -first), playlist.count - 1 - last)
        guard shift != 0 else { return moving }
        let order = Self.shiftedOrder(count: playlist.count, moving: moving, by: shift)
        var newIndex = order
        for (new, old) in order.enumerated() { newIndex[old] = new }
        let remap = { (index: Int) in newIndex.indices.contains(index) ? newIndex[index] : index }

        playlist = order.map { playlist[$0] }
        currentIndex = remap(currentIndex)
        if isValidShuffleOrder(shufflePlaybackOrder, count: playlist.count) {
            shufflePlaybackOrder = shufflePlaybackOrder.map(remap)
            pendingRepeatShuffleOrder = pendingRepeatShuffleOrder.map { $0.map(remap) }
            clearCrossfadeDeclineLatch()
        } else {
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        }
        playlistDidChange()
        return Set(moving.map { $0 + shift })
    }

    /// The playlist order after the rows at `moving` move `shift` slots on: `order[new]` is the
    /// row's old index. The other rows fill the remaining slots in their own order, and there are
    /// exactly as many of them as empty slots, so the iterator never runs dry.
    static func shiftedOrder(count: Int, moving: Set<Int>, by shift: Int) -> [Int] {
        var slots = [Int?](repeating: nil, count: count)
        for index in moving { slots[index + shift] = index }
        var rest = (0..<count).filter { !moving.contains($0) }.makeIterator()
        return slots.map { $0 ?? rest.next()! }
    }

    /// Reorder the queue, keeping `currentIndex` on the entry that was playing. Matched by
    /// `Track.id`, never by URL: every track of a cue sheet shares its file's URL, so a URL match put
    /// the current index on the sheet's first row after a Reverse while the same track played on.
    private func reorderPlaylist(_ reorder: (inout [Track]) -> Void) {
        let currentID = playlist.indices.contains(currentIndex) ? playlist[currentIndex].id : nil
        reorder(&playlist)
        if let currentID {
            currentIndex = playlist.firstIndex { $0.id == currentID } ?? -1
        }
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        playlistDidChange()
    }

#if DEBUG
    func debugStartShuffleCycleForTesting(at index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        currentIndex = index
        currentTrack = playlist[index]
        rebuildShufflePlaybackOrder(anchoredAt: index)
    }

    func debugStartPreferredShuffleCycleForTesting(_ indices: [Int]) -> Int? {
        let selectedIndex = startShufflePlaybackCycle(preferredIndices: indices)
        if let selectedIndex {
            currentIndex = selectedIndex
            currentTrack = playlist[selectedIndex]
        }
        return selectedIndex
    }

    func debugSelectTrackForShuffleTesting(_ index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        currentIndex = index
        currentTrack = playlist[index]
        if shuffleEnabled {
            anchorShufflePlaybackOrder(at: index)
        } else {
            alignShufflePlaybackPositionForSelectedTrack(index)
        }
    }

    func debugPeekNextShuffleIndexForPlayback() -> Int? {
        peekNextShuffleIndexForPlayback()
    }

    func debugAdvanceShuffleIndexForPlayback() -> Int? {
        guard let nextIndex = nextShuffleIndexForPlaybackAdvance() else { return nil }
        currentIndex = nextIndex
        currentTrack = playlist[nextIndex]
        return nextIndex
    }
#endif
}

// MARK: - StreamingAudioPlayerDelegate

extension AudioEngine: StreamingAudioPlayerDelegate {
    func streamingPlayerDidChangeState(_ state: AudioPlayerState) {
        // The player reports on a later main-queue turn than the call that caused it. By then a
        // local track or a film may own playback (`isStreamingPlayback` is cleared), and a report
        // from the stream left behind is not the engine's state: switching from a stream to a
        // local file left the engine stopped while the file played.
        guard isStreamingPlayback else { return }

        // During crossfade, ignore stopped/error from the outgoing player
        // to prevent corrupting playback state mid-crossfade
        if isCrossfading {
            switch state {
            case .stopped, .error:
                NSLog("AudioEngine: Ignoring streaming state %@ during crossfade", String(describing: state))
                return
            default:
                break
            }
        }
        
        // Map AudioStreaming state to our PlaybackState
        switch state {
        case .playing:
            streamingPlaybackConfirmed = true
            self.state = .playing
            playbackStartDate = Date()
            suspendedLocalPlaybackClockForSleep = false
            isSeekingStreaming = false  // Clear seeking flag on successful playback
        case .paused:
            streamingPlaybackConfirmed = false
            self.state = .paused
        case .stopped:
            guard !isLoadingNewStreamingTrack else {
                NSLog("AudioEngine: Ignoring streaming stopped state during track switch")
                return
            }
            streamingPlaybackConfirmed = false
            self.state = .stopped
            isSeekingStreaming = false
            // Cancel any pending reset work item
            streamingSeekResetWorkItem?.cancel()
            streamingSeekResetWorkItem = nil
        case .error:
            NSLog("AudioEngine: Streaming player entered error state")
            streamingPlaybackConfirmed = false
            // Signal the error BEFORE flipping to .stopped so observers can tell
            // this apart from a natural end-of-playlist stop (the didSet on `state`
            // fires audioEngineDidChangeState(.stopped) synchronously below).
            delegate?.audioEngineDidEncounterPlaybackError()
            self.state = .stopped
            isSeekingStreaming = false
            // Cancel any pending seeks and reset work items
            streamingSeekWorkItem?.cancel()
            streamingSeekWorkItem = nil
            streamingSeekResetWorkItem?.cancel()
            streamingSeekResetWorkItem = nil
        default:
            // bufferingStart, bufferingEnd, ready, etc. - don't change our state
            break
        }
    }
    
    func streamingPlayerDidFinishPlaying() {
        // Handle track completion - advance to next track
        // Note: We call trackDidFinish() directly instead of handlePlaybackComplete()
        // because the streaming player's state change callback (.stopped) fires BEFORE
        // this callback, so self.state is already .stopped by the time we get here.
        //
        // IMPORTANT: When loading a new track, the old track's EOF callback fires
        // even though we intentionally stopped it. The isLoadingNewStreamingTrack flag
        // is set before stopping and cleared after the new track starts.
        guard !isLoadingNewStreamingTrack else {
            NSLog("AudioEngine: Ignoring EOF during track switch")
            return
        }
        
        // During crossfade, the outgoing streaming player fires EOF - ignore it
        // (the crossfade handles the transition via completeStreamingCrossfade)
        guard !isCrossfading else {
            NSLog("AudioEngine: Ignoring streaming EOF during crossfade")
            return
        }
        
        // For radio streams, don't advance - let RadioManager handle reconnection
        if RadioManager.shared.isActive {
            NSLog("AudioEngine: Radio stream ended - delegating to RadioManager for reconnect")
            RadioManager.shared.streamDidDisconnect(error: nil)
            return
        }
        
        NSLog("AudioEngine: Streaming track finished, advancing playlist")
        trackDidFinish()
    }
    
    func streamingPlayerDidUpdateSpectrum(_ levels: [Float]) {
        // Forward spectrum data from streaming player to delegate
        spectrumData = levels
        delegate?.audioEngineDidUpdateSpectrum(levels)
        NotificationCenter.default.post(
            name: .audioSpectrumDataUpdated,
            object: self,
            userInfo: ["spectrum": levels]
        )
    }
    
    func streamingPlayerDidUpdatePCM(_ samples: [Float]) {
        // Forward PCM data from streaming player for projectM visualization
        // Copy samples into pcmData, adjusting size as needed
        let copyCount = min(samples.count, pcmData.count)
        for i in 0..<copyCount {
            pcmData[i] = samples[i]
        }
        // Zero out remainder if samples is smaller
        for i in copyCount..<pcmData.count {
            pcmData[i] = 0
        }

        // Post notification for low-latency visualization
        // Use pcmData (not samples) to ensure consistency with stored property
        pcmUserInfo["pcm"] = pcmData
        pcmUserInfo["sampleRate"] = pcmSampleRate
        NotificationCenter.default.post(
            name: .audioPCMDataUpdated,
            object: self,
            userInfo: pcmUserInfo
        )
    }

    func streamingPlayerDidUpdateStereoPCM(left: [Float], right: [Float], sampleRate: Double) {
        // Forward stereo PCM data from streaming player for analysis
        NotificationCenter.default.post(
            name: .audioStereoPCMDataUpdated,
            object: self,
            userInfo: [
                "left": left,
                "right": right,
                "sampleRate": sampleRate
            ]
        )
    }

    func streamingPlayerDidUpdateFullStereoPCM(left: [Float], right: [Float], sampleRate: Double) {
        // Forward full-rate stereo PCM data from streaming player for analysis
        NotificationCenter.default.post(
            name: .audioStereoPCMFullDataUpdated,
            object: self,
            userInfo: [
                "left": left,
                "right": right,
                "sampleRate": sampleRate
            ]
        )
    }

    func streamingPlayerDidDetectFormat(sampleRate: Int, channels: Int) {
        // The first audio buffer, not `.playing`, is what proves a stream connected: AudioStreaming
        // reports `.playing` for an address that never answers. Counted there, a queue of dead
        // streams reset the failure streak on each one and a repeating queue never ended, and a
        // dead station reset `RadioManager`'s reconnect count on each attempt and never failed.
        consecutiveTrackLoadFailures = 0
        if RadioManager.shared.isActive {
            RadioManager.shared.streamDidConnect()
        }
        // Update current track with format info detected from the stream
        // This fills in sample rate for Plex tracks which don't have it in metadata
        guard let track = currentTrack else { return }
        applyFormatUpdates([track.id: Track.Format(sampleRate: sampleRate, channels: channels)])
    }
    
    func streamingPlayerDidEncounterError(_ error: AudioPlayerError) {
        // Handle streaming errors gracefully
        // The error callback fires BEFORE the state changes to .error
        // so we handle recovery here

        // AudioStreaming fires this delegate method multiple times for a single error.
        // If a refresh is already in-flight for this track, suppress duplicate callbacks.
        if let identity = currentTrack?.streamingServiceIdentity,
           staleStreamingRefreshRetriedServiceIdentity == identity {
            NSLog("AudioEngine: Ignoring duplicate streaming error - %@", String(describing: error).redactingSensitiveURLQueryItems)
            return
        }

        NSLog("AudioEngine: Streaming error - %@", String(describing: error).redactingSensitiveURLQueryItems)

        // Check if this is a radio stream - let RadioManager handle reconnection
        if RadioManager.shared.isActive {
            NSLog("AudioEngine: Radio stream error - delegating to RadioManager for reconnect")
            RadioManager.shared.streamDidDisconnect(error: error)
            return
        }

        let errorDescription = String(describing: error).redactingSensitiveURLQueryItems
        if Self.shouldAttemptStreamingURLRefreshAfterError(
            track: currentTrack,
            isRadioActive: RadioManager.shared.isActive,
            previouslyRetriedServiceIdentity: staleStreamingRefreshRetriedServiceIdentity
        ), let failingTrack = currentTrack,
           let retryIdentity = failingTrack.streamingServiceIdentity,
           currentIndex >= 0 {
            staleStreamingRefreshRetriedServiceIdentity = retryIdentity
            NSLog("AudioEngine: attempting one-time stream URL refresh for '%@'", failingTrack.title)

            Task { [weak self] in
                guard let self else { return }
                if let refreshedTrack = await StreamingTrackResolver.resolve(failingTrack),
                   refreshedTrack.url.path != failingTrack.url.path {
                    await MainActor.run {
                        if let row = self.replaceTrack(id: failingTrack.id, with: refreshedTrack), self.currentIndex == row {
                            self.loadTrack(at: row)
                        }
                    }
                } else {
                    // Resolve returned nil or the same file path — token refresh won't help
                    // (file is corrupt or permanently unavailable). Advance to next track.
                    await MainActor.run {
                        self.handleStreamingErrorFallback(error, errorDescription: errorDescription)
                    }
                }
            }
            return
        }

        handleStreamingErrorFallback(error, errorDescription: errorDescription)
    }

    /// A stream that produced no audio within `timeout` of starting. A radio station goes to
    /// `RadioManager`, whose reconnect ends in its own `.failed` state.
    func streamingPlayerDidFailToConnect(after timeout: TimeInterval) {
        guard isStreamingPlayback, let track = currentTrack else { return }
        let error = URLError(.timedOut, userInfo: [
            NSLocalizedDescriptionKey: "The stream didn\u{2019}t answer within \(Int(timeout)) seconds."
        ])
        if RadioManager.shared.isActive {
            RadioManager.shared.streamDidDisconnect(error: error)
            return
        }
        failStreamingTrack(track, error: error, reason: "no answer from the stream")
    }

    private func handleStreamingErrorFallback(_ error: AudioPlayerError, errorDescription: String) {
        let isPacketTableError = errorDescription.contains("packet table")
            || errorDescription.contains("streamParseBytesFailure")
        let isCodecError = errorDescription.contains("codecError")
        guard isPacketTableError || isCodecError else { return }
        if isPacketTableError {
            NSLog("AudioEngine: M4A parsing error - file may not be optimized for streaming")
        } else {
            NSLog("AudioEngine: Codec error - file is corrupt or unplayable, advancing")
        }
        // AudioStreaming repeats the error; the first one clears `currentTrack`, so the rest stop here.
        guard let track = currentTrack else { return }
        failStreamingTrack(track, error: error, reason: "format not supported for streaming")
    }

    /// A stream that cannot play fails as a file that will not open does: the readout says so and,
    /// half a second later so it can be read, the queue moves on, ending on the "can't be played"
    /// alert when nothing is left. A Stop or a track selection in that half second moves the token
    /// and cancels the advance.
    private func failStreamingTrack(_ track: Track, error: Error, reason: String) {
        stopPlaybackOnError()
        notifyTrackLoadFailure(track: track, error: error, message: "Cannot play: \(track.title) (\(reason))")
        let userRequest = UserPlayRequestFailure(failure: TrackLoadFailure(track: track, error: error),
                                                 fileIsMissing: false)
        let token = deferredLocalTrackLoadToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.deferredLocalTrackLoadToken == token, self.state == .stopped else { return }
            self.advancePastFailedTrack(at: self.currentIndex, userRequest: userRequest)
        }
    }
    
    func streamingPlayerDidReceiveMetadata(_ metadata: [String: String]) {
        // Forward ICY metadata to RadioManager for radio streams
        if RadioManager.shared.isActive {
            RadioManager.shared.streamDidReceiveMetadata(metadata)
        }
    }
}
