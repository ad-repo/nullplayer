import Foundation
import AVFoundation
import AudioStreaming
import Accelerate
import NullPlayerCore

/// Delegate protocol for streaming audio player events
protocol StreamingAudioPlayerDelegate: AnyObject {
    func streamingPlayerDidChangeState(_ state: AudioPlayerState)
    func streamingPlayerDidFinishPlaying()
    func streamingPlayerDidUpdateSpectrum(_ levels: [Float])
    func streamingPlayerDidUpdatePCM(_ samples: [Float])
    func streamingPlayerDidUpdateStereoPCM(left: [Float], right: [Float], sampleRate: Double)
    func streamingPlayerDidUpdateFullStereoPCM(left: [Float], right: [Float], sampleRate: Double)
    func streamingPlayerDidDetectFormat(sampleRate: Int, channels: Int)
    func streamingPlayerDidEncounterError(_ error: AudioPlayerError)
    /// No audio arrived within `timeout` of `play(url:)`; the player has been stopped.
    func streamingPlayerDidFailToConnect(after timeout: TimeInterval)
    func streamingPlayerDidReceiveMetadata(_ metadata: [String: String])
}

/// Wrapper around AudioStreaming's AudioPlayer that provides EQ and spectrum analysis
/// for HTTP streaming audio (e.g., Plex content)
class StreamingAudioPlayer {
    
    // MARK: - Properties
    
    weak var delegate: StreamingAudioPlayerDelegate?
    
    /// The underlying AudioStreaming player
    private let player: AudioPlayer

    /// The Core Audio device this stream plays on, set by `AudioEngine` (the macOS default when
    /// the Output menu says System Default). nil leaves AudioStreaming on the macOS default.
    var outputDeviceID: AudioDeviceID? {
        didSet { routeOutput() }
    }

    private func routeOutput() {
        if let outputDeviceID { StreamOutputRouting.route(player, to: outputDeviceID) }
    }
    
    /// Active EQ layout for this player's internal AVAudioUnitEQ. The node itself is a
    /// fixed 21-band node; this describes which layout's bands are currently active.
    private var eqConfiguration: EQConfiguration

    /// Equalizer attached to the player
    private let eqNode: AVAudioUnitEQ

    /// Balance/pan node attached before EQ so streaming playback follows the same
    /// left/right balance setting as local AVAudioPlayerNode playback.
    private let balanceNode = AVAudioMixerNode()

    /// Optional Reference Tuning pitch node. Retained here because AudioStreaming's
    /// custom node list is private to its AudioPlayer.
    private let pitchNode: AVAudioUnitTimePitch?
    
    /// Real-time BPM detector for tempo display
    let bpmDetector = BPMDetector()

    /// Whether spectrum FFT should run — bridged from AudioEngine.spectrumNeeded
    var spectrumNeeded: Bool = false

    /// Whether 576-sample waveform frames should be generated for consumers like vis_classic or the stream waveform window.
    var waveformNeeded: Bool = false

    /// Whether stereo PCM data should be produced — bridged from AudioEngine.stereoNeeded
    var stereoNeeded: Bool = false

    /// Whether full-rate stereo PCM data should be produced — bridged from AudioEngine.fullStereoNeeded
    var fullStereoNeeded: Bool = false

    /// Whether raw FFT magnitudes should be posted — bridged from AudioEngine.magnitudesNeeded
    var magnitudesNeeded: Bool = false

    /// Whether the BPM detector runs for `.audioBeatsUpdated` — bridged from AudioEngine.beatsNeeded
    var beatsNeeded: Bool = false

    /// FFT setup for spectrum analysis
    private var fftSetup: vDSP_DFT_Setup?
    private let fftSize: Int = 2048
    
    /// Spectrum data (75 bands for classic skin-style visualization)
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
    
    /// Whether we've reported format info for the current track
    private var hasReportedFormat: Bool = false

    /// AudioStreaming never reports a connection that does not answer: `RemoteAudioSource` retries
    /// on every URLSession timeout, forever, so a dead address sat in `bufferring` at 0:00 with no
    /// error (M87). A stream that has produced no audio this long after `play(url:)` is failed here,
    /// paused or not: a pause does not make an address answer.
    var connectTimeout: TimeInterval = 15
    private var connectWatchdog: DispatchWorkItem?
    private var playStartedAt = Date()
    
    /// Pre-computed frequency weights for spectrum analyzer (light compensation)
    private static let spectrumFrequencyWeights: [Float] = {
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
    private static let spectrumBandwidthScales: [Float] = {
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
    
    // MARK: - Spectrum Update Throttling (Memory Optimization)
    
    /// Last time spectrum update was dispatched (throttle to 60Hz max)
    private var lastSpectrumUpdateTime: CFAbsoluteTime = 0
    private let spectrumUpdateInterval: CFAbsoluteTime = 1.0 / 60.0  // 60Hz max
    
    /// Flags to coalesce main queue dispatches
    private var pendingPcmUpdate = false
    private var pendingSpectrumUpdate = false
    
    // MARK: - Pre-allocated FFT Buffers (Memory Optimization)
    
    /// Pre-allocated buffers to avoid per-callback allocations
    private var fftSamples = [Float](repeating: 0, count: 2048)
    private var fftWindow = [Float](repeating: 0, count: 2048)
    private var fftRealIn = [Float](repeating: 0, count: 2048)
    private var fftImagIn = [Float](repeating: 0, count: 2048)
    private var fftRealOut = [Float](repeating: 0, count: 2048)
    private var fftImagOut = [Float](repeating: 0, count: 2048)
    private var fftMagnitudes = [Float](repeating: 0, count: 1024)
    private var fftNewSpectrum = [Float](repeating: 0, count: 75)
    private var fftPcmSamples = [Float](repeating: 0, count: 512)
    /// Pre-allocated stereo PCM buffers (512 samples each for left and right channels)
    private var stereoPcmLeft = [Float](repeating: 0, count: 512)
    private var stereoPcmRight = [Float](repeating: 0, count: 512)
    /// Flag to coalesce stereo PCM main queue dispatches
    private var pendingStereoPcmUpdate = false
    /// Pre-allocated full-rate stereo PCM buffers (2048 samples each for left and right channels)
    private var fullStereoPcmLeft = [Float](repeating: 0, count: 2048)
    private var fullStereoPcmRight = [Float](repeating: 0, count: 2048)
    /// Flag to coalesce full-rate stereo PCM main queue dispatches
    private var waveformLeftU8 = [UInt8](repeating: 128, count: 576)
    private var waveformRightU8 = [UInt8](repeating: 128, count: 576)
    private var waveformUserInfo: [String: Any] = [:]
    private var waveformLeftRing = [Float](repeating: 0, count: 8192)
    private var waveformRightRing = [Float](repeating: 0, count: 8192)
    private var waveformRingReadIndex = 0
    private var waveformRingWriteIndex = 0
    private var waveformRingCount = 0
    
    /// Current playback state
    var state: AudioPlayerState {
        player.state
    }
    
    /// Current playback time in seconds
    var currentTime: TimeInterval {
        pausedSeekTime ?? player.progress
    }

    /// A seek made while paused, applied on resume: AudioStreaming drops it once the download has
    /// reached EOF (M73; `audio-system` § "A seek while paused is held until resume").
    private var pausedSeekTime: TimeInterval?
    
    /// Total duration in seconds
    var duration: TimeInterval {
        player.duration
    }
    
    /// Volume level (0.0 - 1.0)
    var volume: Float {
        get { player.volume }
        set {
            player.volume = newValue
            _cachedVolume = newValue
        }
    }

    /// The engine's pause/resume fade (`TransportFade`), on the balance node so it stacks with
    /// `volume` instead of overwriting it.
    var fadeGain: Float {
        get { balanceNode.outputVolume }
        set { balanceNode.outputVolume = newValue }
    }

    /// Cached volume for use inside tap callbacks (avoids mainMixerNode access from realtime thread)
    private var _cachedVolume: Float = 1.0

    /// Stereo balance (-1.0 full left, 0.0 center, 1.0 full right).
    var balance: Float {
        get { balanceNode.pan }
        set { balanceNode.pan = max(-1.0, min(1.0, newValue)) }
    }
    
    /// Playback rate (1.0 = normal speed)
    var rate: Float {
        get { player.rate }
        set { player.rate = newValue }
    }
    
    // MARK: - Initialization
    
    init(
        eqConfiguration: EQConfiguration = .forModernUI(
            PlayerUIMode.stored().usesModernEQLayout
        ),
        profileNode: AVAudioUnitEffect? = nil,
        pitchNode: AVAudioUnitTimePitch? = nil,
        soundEffectNodes: [AVAudioUnitEffect] = [],
        wowNode: AVAudioUnitEffect? = nil
    ) {
        self.eqConfiguration = eqConfiguration
        self.pitchNode = pitchNode

        // Initialize cached normalization mode from UserDefaults
        if let saved = UserDefaults.standard.string(forKey: "spectrumNormalizationMode"),
           let mode = SpectrumNormalizationMode(rawValue: saved) {
            spectrumNormalizationMode = mode
        }

        // Create the player
        player = AudioPlayer()
        StreamRenderHeadroom.install(on: player)

        // Create and configure the EQ. Always build the node with the full physical band
        // count so it can host either layout without being rebuilt on a UI-mode switch.
        eqNode = AVAudioUnitEQ(numberOfBands: EQBandProgram.physicalBandCount)
        setupEQ()

        balanceNode.outputVolume = 1.0

        // AudioStreaming chains custom nodes in attach order, so this array IS the signal path:
        // balance → EQ profile → pitch → EQ → sound effects → WMP enhancements, matching the local chain
        // (`AudioEngine.localEffectChain`). AudioStreaming's own private `rateNode`
        // (AVAudioUnitTimePitch) is bypassed while player.rate == 1.0, so the Reference Tuning
        // pitch node does not stack two active time-pitch units in normal playback.
        let chain: [AVAudioNode?] = [balanceNode, profileNode, pitchNode, eqNode] + soundEffectNodes + [wowNode]
        player.attach(nodes: chain.compactMap { $0 })

        // Set up spectrum analysis
        setupSpectrumAnalyzer()
        
        // Set up player delegate
        player.delegate = self
        
        // Observe spectrum settings changes to update cached normalization mode
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSpectrumSettingsChanged),
            name: NSNotification.Name("SpectrumSettingsChanged"),
            object: nil
        )
        
        NSLog("StreamingAudioPlayer: Initialized with %@ EQ", eqConfiguration.name)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
        fftSetup = nil
        player.stop()
    }
    
    @objc private func handleSpectrumSettingsChanged() {
        if let saved = UserDefaults.standard.string(forKey: "spectrumNormalizationMode"),
           let mode = SpectrumNormalizationMode(rawValue: saved) {
            spectrumNormalizationMode = mode
        }
    }
    
    // MARK: - Setup
    
    private func setupEQ() {
        programEQNode(for: eqConfiguration)
        // EQ is bypassed by default - user must enable it
        eqNode.bypass = true
    }

    /// Program the shared 21-band EQ node for `config`: frequency, filter type,
    /// bandwidth, and bypass for every physical band. Gains are reset flat here and
    /// re-pushed by the main engine via `syncEQSettings` after a layout switch.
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
            band.gain = 0.0
            band.bypass = setting.bypass
        }
    }

    /// Switch the active EQ layout (modern ↔ classic) on the live node without
    /// rebuilding it. Gains are re-pushed by the main engine via `syncEQSettings`
    /// immediately after this call.
    func applyEQLayout(forModernUI isModernUI: Bool) {
        let target = EQConfiguration.forModernUI(isModernUI)
        guard target != eqConfiguration else { return }
        eqConfiguration = target
        programEQNode(for: target)
    }
    
    private func setupSpectrumAnalyzer() {
        fftSetup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fftSize), .FORWARD)
        
        // Install frame filter for spectrum analysis
        player.frameFiltering.add(entry: "spectrumAnalyzer") { [weak self] buffer, _ in
            self?.processAudioBuffer(buffer)
        }
    }
    
    // MARK: - Playback Control
    
    /// Play audio from a URL (local or remote)
    func play(url: URL) {
        NSLog("StreamingAudioPlayer: Playing URL: %@", url.redacted)
        hasReportedFormat = false  // Reset for new track
        queuedURL = nil             // Clear any previous queue state
        bpmDetector.reset()         // Reset BPM for new track
        pausedSeekTime = nil
        routeOutput()
        send(url, queued: false)
        playStartedAt = Date()
        armConnectWatchdog(for: url)
    }

    private func armConnectWatchdog(for url: URL) {
        connectWatchdog?.cancel()
        let timeout = connectTimeout
        let watchdog = DispatchWorkItem { [weak self] in
            // The first buffer sets `hasReportedFormat`; a stream that delivered one has answered.
            guard let self, !self.hasReportedFormat else { return }
            NSLog("StreamingAudioPlayer: No audio %.0fs after starting %@ — failing it",
                  timeout, url.redacted)
            self.connectWatchdog = nil
            self.player.stop()
            self.delegate?.streamingPlayerDidFailToConnect(after: timeout)
        }
        connectWatchdog = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: watchdog)
    }

    private func cancelConnectWatchdog() {
        connectWatchdog?.cancel()
        connectWatchdog = nil
    }
    
    /// Pause playback
    func pause() {
        player.pause()
    }
    
    /// Resume playback
    func resume() {
        player.resume()
        if let time = pausedSeekTime {
            pausedSeekTime = nil
            NSLog("StreamingAudioPlayer: Applying seek held while paused: %.2f", time)
            player.seek(to: time)
        }
    }

    /// Stop playback
    func stop() {
        pausedSeekTime = nil
        cancelConnectWatchdog()
        player.stop()
        queuedURL = nil  // Queue is cleared on stop
        startAction = nil  // A start reported after Stop must not queue a successor
        clearSpectrum()
    }
    
    /// Seek to a specific time
    /// Note: AudioEngine is responsible for clamping to a safe range before calling this method
    func seek(to time: TimeInterval) {
        NSLog("StreamingAudioPlayer: Seeking to %.2f (duration: %.2f, state: %@)", time, duration, String(describing: state))
        
        // Guard against seeking when player is in a bad state
        guard state != .error else {
            NSLog("StreamingAudioPlayer: Cannot seek - player is in error state")
            return
        }

        if state == .paused {
            pausedSeekTime = time
            return
        }
        player.seek(to: time)
    }
    
    // MARK: - Gapless Queue
    
    /// The URL queued for gapless playback, until it starts or AudioStreaming drops it.
    private var queuedURL: URL?

    /// The action waiting for AudioStreaming to report this URL started (see `runWhenStarted`).
    private var startAction: (url: String, run: () -> Void)?

    /// Runs `action` once AudioStreaming reports `url` started. Queueing has to wait for that
    /// start: its startup clears the library's queue, so a successor queued earlier is dropped.
    func runWhenStarted(_ url: URL, _ action: @escaping () -> Void) {
        startAction = (url.absoluteString, action)
    }

    /// Whether there's a track queued for gapless playback
    var hasQueuedTrack: Bool {
        return queuedURL != nil
    }
    
    /// Queue a URL for gapless playback after current track
    /// Uses AudioStreaming's built-in queue API
    /// AudioStreaming appends every call, so a URL already queued is not queued again: the track
    /// would play twice.
    func queue(url: URL) {
        guard queuedURL != url else { return }
        NSLog("StreamingAudioPlayer: Queueing URL for gapless: %@", url.redacted)
        send(url, queued: true)
        queuedURL = url
    }
    
    /// Plays or queues `url` in AudioStreaming: a remote `.m3u8` through an `HLSAudioSource`, which
    /// AudioStreaming has no HLS of its own to replace. The entry id is the URL either way, as
    /// `runWhenStarted` and the queue bookkeeping expect.
    private func send(_ url: URL, queued: Bool) {
        guard HLSAudioSource.handles(url) else {
            queued ? player.queue(url: url) : player.play(url: url)
            return
        }
        let source = HLSAudioSource(playlistURL: url, queue: player.sourceQueue)
        if queued {
            player.queue(source: source, entryId: url.absoluteString, format: HLSAudioSource.outputFormat)
        } else {
            player.play(source: source, entryId: url.absoluteString, format: HLSAudioSource.outputFormat)
        }
    }

    /// Clear all queued tracks (e.g., when playlist changes or Sweet Fades takes over)
    func clearQueue() {
        NSLog("StreamingAudioPlayer: Clearing queue")
        // AudioStreaming clears queue on stop, but we may be playing
        // The queue is cleared when the current track finishes naturally
        queuedURL = nil
    }
    
    /// Check if player is in a recoverable state
    var isPlayable: Bool {
        state != .error && state != .disposed
    }
    
    /// Attempt to recover from error state by reloading the current URL
    func attemptRecovery(with url: URL) {
        NSLog("StreamingAudioPlayer: Attempting recovery with URL: %@", url.redacted)
        stop()
        play(url: url)
    }
    
    // MARK: - Equalizer
    
    /// Set EQ band gain (-12 to +12 dB)
    func setEQBand(_ band: Int, gain: Float) {
        guard band >= 0 && band < eqConfiguration.bandCount else { return }
        eqNode.bands[band].gain = max(-12, min(12, gain))
    }
    
    /// Get EQ band gain
    func getEQBand(_ band: Int) -> Float {
        guard band >= 0 && band < eqConfiguration.bandCount else { return 0 }
        return eqNode.bands[band].gain
    }
    
    /// Set preamp gain (-12 to +12 dB)
    func setPreamp(_ gain: Float) {
        eqNode.globalGain = max(-12, min(12, gain))
    }
    
    /// Get preamp gain
    func getPreamp() -> Float {
        eqNode.globalGain
    }
    
    /// Enable/disable equalizer
    func setEQEnabled(_ enabled: Bool) {
        eqNode.bypass = !enabled
    }
    
    /// Check if equalizer is enabled
    func isEQEnabled() -> Bool {
        !eqNode.bypass
    }
    
    /// Sync EQ settings from another source (e.g., the main AudioEngine's EQ)
    func syncEQSettings(bands: [Float], preamp: Float, enabled: Bool) {
        for (index, gain) in bands.enumerated() {
            setEQBand(index, gain: gain)
        }
        setPreamp(preamp)
        setEQEnabled(enabled)
    }
    
    // MARK: - Spectrum Analysis
    
    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard state == .playing else { return }

        // Report format info once per track. This must run regardless of whether any
        // visualization/waveform consumer is active: it fills in the sample rate (and
        // channels) for streaming tracks — e.g. Plex MP3s — whose server metadata omits
        // it, so the classic skin's kHz display works even with no visualization showing.
        // It only needs buffer.format, so report it before the consumer-demand guard below.
        if !hasReportedFormat {
            hasReportedFormat = true
            let sampleRate = Int(buffer.format.sampleRate)
            let channels = Int(buffer.format.channelCount)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                NSLog("StreamingAudioPlayer: First audio %.1fs after play", -self.playStartedAt.timeIntervalSinceNow)
                self.delegate?.streamingPlayerDidDetectFormat(sampleRate: sampleRate, channels: channels)
            }
        }

        // Skip FFT/waveform processing when no consumer needs the data to save CPU.
        // The frame filter still receives buffers but we don't need to process them.
        guard spectrumNeeded || waveformNeeded || stereoNeeded || fullStereoNeeded || magnitudesNeeded
              || beatsNeeded else { return }

        guard let channelData = buffer.floatChannelData else { return }

        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }
        
        let channelCount = Int(buffer.format.channelCount)
        let effectiveVolume = max(0.05, _cachedVolume)  // Use cached value; volume.getter acquires AVAudioEngine lock (deadlocks from tap callback)
        let volumeCompensation = min(20.0, 1.0 / effectiveVolume)  // Cap at 20x

        if waveformNeeded {
            enqueueWaveformSamplesAndPost(
                channelData: channelData,
                channelCount: channelCount,
                frameCount: frameCount,
                sampleRate: buffer.format.sampleRate,
                volumeCompensation: volumeCompensation
            )
        }

        // Publish stereo PCM data when needed (independent of spectrum)
        if stereoNeeded && frameCount >= 512 {
            let pcmSize = 512
            let stride = frameCount / pcmSize
            // Extract and downsample left and right channels
            if channelCount == 1 {
                // Mono: duplicate to both channels
                for i in 0..<pcmSize {
                    let sample = channelData[0][i * stride]
                    stereoPcmLeft[i] = sample
                    stereoPcmRight[i] = sample
                }
            } else {
                // Stereo: separate channels
                for i in 0..<pcmSize {
                    stereoPcmLeft[i] = channelData[0][i * stride]
                    stereoPcmRight[i] = channelData[1][i * stride]
                }
            }

            // Apply volume compensation (same as spectrum path)
            if volumeCompensation > 1.0 {
                var compensation = volumeCompensation
                vDSP_vsmul(stereoPcmLeft, 1, &compensation, &stereoPcmLeft, 1, vDSP_Length(pcmSize))
                vDSP_vsmul(stereoPcmRight, 1, &compensation, &stereoPcmRight, 1, vDSP_Length(pcmSize))
            }

            // Coalesce stereo PCM updates to prevent main queue buildup
            if !pendingStereoPcmUpdate {
                pendingStereoPcmUpdate = true
                let leftCopy = Array(stereoPcmLeft)
                let rightCopy = Array(stereoPcmRight)
                let sampleRateDouble = Double(buffer.format.sampleRate)
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.pendingStereoPcmUpdate = false
                    self.delegate?.streamingPlayerDidUpdateStereoPCM(left: leftCopy, right: rightCopy, sampleRate: sampleRateDouble)
                }
            }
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

            // Apply volume compensation (same as decimated stereo path)
            if volumeCompensation > 1.0 {
                var compensation = volumeCompensation
                vDSP_vsmul(fullStereoPcmLeft, 1, &compensation, &fullStereoPcmLeft, 1, vDSP_Length(pcmSize))
                vDSP_vsmul(fullStereoPcmRight, 1, &compensation, &fullStereoPcmRight, 1, vDSP_Length(pcmSize))
            }

            // **Delivered on the audio thread, matching `AudioEngine`'s local path** — which posts
            // this same notification straight from its tap callback. The main-queue hop that used to
            // be here did two things, and the coalescing flag it needed was the worse of them: the
            // flag was cleared only *inside* the dispatched block, so every buffer the audio thread
            // produced while main was stalled was **discarded rather than queued**, and exactly one
            // got through each time main came back. Measured on WMP11-BlueVU, whose beat layers stall
            // main for hundreds of ms (B117): arrivals alternating `gap=2430ms` / `gap=323ms`, median
            // 318 ms against `WinampModernLevelMeter.silenceTimeout` of 150 ms — so 58% of analyzer
            // reads returned all-zero bands on a track that was playing fine, and the spectrum
            // slammed between full scale and the floor several times a second. It also put the
            // analyzer's 2048-point FFT on the main thread, on top of whatever stalled it.
            //
            // Both consumers of `.audioStereoPCMFullDataUpdated` already expect the posting thread to
            // be the tap, because local playback has always delivered that way:
            // `WinampModernAnalyzerTap.receive` is a lock, three stores and an unlock with the FFT on
            // its own queue, and `CavaRenderModel` hops to main itself.
            let leftCopy = Array(fullStereoPcmLeft)
            let rightCopy = Array(fullStereoPcmRight)
            delegate?.streamingPlayerDidUpdateFullStereoPCM(
                left: leftCopy, right: rightCopy, sampleRate: Double(buffer.format.sampleRate))
        }

        // The FFT runs when spectrum OR raw magnitudes are demanded; the 75-band spectrum
        // work below is gated separately by `spectrumNeeded`.
        // The BPM readout and beats hear every sample, ahead of the FFT's slice and throttle;
        // the tap is after the volume, so it is compensated like the spectrum.
        if spectrumNeeded || magnitudesNeeded || beatsNeeded {
            bpmDetector.process(channels: channelData, channelCount: channelCount, frameCount: frameCount,
                                sampleRate: buffer.format.sampleRate, gain: max(1, volumeCompensation),
                                postBeats: beatsNeeded)
        }
        guard spectrumNeeded || magnitudesNeeded, frameCount >= fftSize, let fftSetup = fftSetup else { return }

        // Get audio samples (mono mix if stereo) - use pre-allocated buffer
        if channelCount == 1 {
            memcpy(&fftSamples, channelData[0], fftSize * MemoryLayout<Float>.size)
        } else {
            // Mix stereo to mono
            for i in 0..<fftSize {
                fftSamples[i] = (channelData[0][i] + channelData[1][i]) / 2.0
            }
        }

        // Compensate for volume so visualization is volume-independent
        // The frameFiltering tap captures audio after volume is applied, so we divide by volume
        // to recover the original signal level for visualization purposes
        if volumeCompensation > 1.0 {
            var compensation = volumeCompensation
            vDSP_vsmul(fftSamples, 1, &compensation, &fftSamples, 1, vDSP_Length(fftSize))
        }

        // Throttle updates to 60Hz max to prevent memory buildup
        let now = CFAbsoluteTimeGetCurrent()
        let shouldUpdate = now - lastSpectrumUpdateTime >= spectrumUpdateInterval
        guard shouldUpdate else { return }
        lastSpectrumUpdateTime = now


        // Forward PCM data for projectM visualization
        // Downsample to 512 samples for efficient visualization and lowest latency
        let pcmSize = 512
        let stride = fftSize / pcmSize
        for i in 0..<pcmSize {
            fftPcmSamples[i] = fftSamples[i * stride]
        }

        // Coalesce PCM updates to prevent main queue buildup
        if !pendingPcmUpdate {
            pendingPcmUpdate = true
            let pcmCopy = Array(fftPcmSamples)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.pendingPcmUpdate = false
                self.delegate?.streamingPlayerDidUpdatePCM(pcmCopy)
            }
        }

        // Apply Hann window - use pre-allocated buffers
        vDSP_hann_window(&fftWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        vDSP_vmul(fftSamples, 1, fftWindow, 1, &fftSamples, 1, vDSP_Length(fftSize))
        
        // Perform FFT - use pre-allocated buffers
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
                
                var totalPower: Float = 0
                let binCount = Float(endBin - startBin + 1)
                for bin in startBin...endBin {
                    totalPower += fftMagnitudes[bin] * fftMagnitudes[bin]  // Sum power (mag²)
                }
                
                // Use RMS (average power) to preserve detail in high frequencies
                // Then scale by sqrt(bandwidth) to compensate for pink noise
                let avgPower = totalPower / max(binCount, 1)
                let rmsMag = sqrt(avgPower)
                
                // Apply bandwidth compensation for pink noise flatness
                let bandwidthHz = endFreq - startFreq
                let refBandwidth: Float = 20.0   // Lower ref = more high freq boost
                let bandwidthScale = pow(bandwidthHz / refBandwidth, 0.6)  // Steeper curve for highs
                let scaledMag = rmsMag * bandwidthScale
                
                // Convert to dB (20 * log10 for magnitude)
                let dB = 20.0 * log10(max(scaledMag, 1e-10))
                
                // Map dB range to 0-1 display range
                // For 2048-pt FFT, ~12dB higher than 512-pt
                let ceiling: Float = 40.0    // dB level that maps to 100%
                let floor: Float = 0.0       // dB level that maps to 0%
                let normalized = (dB - floor) / (ceiling - floor)
                fftNewSpectrum[band] = max(0, min(1.0, Float(normalized)))
            } else {
                // Adaptive/Dynamic modes - interpolate at center frequency
                let exactBin = centerFreq / binWidth
                let lowerBin = max(0, Int(exactBin))
                let upperBin = min(lowerBin + 1, fftSize / 2 - 1)
                let fraction = exactBin - Float(lowerBin)
                let interpMag = fftMagnitudes[lowerBin] * (1.0 - fraction) + fftMagnitudes[upperBin] * fraction
                
                // Apply bandwidth scaling and frequency weighting
                let bandMagnitude = interpMag * Self.spectrumBandwidthScales[band]
                fftNewSpectrum[band] = bandMagnitude * Self.spectrumFrequencyWeights[band]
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
        
        // Update spectrum data on main thread - coalesce dispatches
        if !pendingSpectrumUpdate {
            pendingSpectrumUpdate = true
            let spectrumCopy = Array(fftNewSpectrum)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.pendingSpectrumUpdate = false
                for i in 0..<bandCount {
                    // Fast attack, smooth decay for all modes
                    if spectrumCopy[i] > self.spectrumData[i] {
                        self.spectrumData[i] = spectrumCopy[i]
                    } else {
                        self.spectrumData[i] = self.spectrumData[i] * 0.90 + spectrumCopy[i] * 0.10
                    }
                }
                self.delegate?.streamingPlayerDidUpdateSpectrum(self.spectrumData)
            }
        }
    }

    private func enqueueWaveformSamplesAndPost(
        channelData: UnsafePointer<UnsafeMutablePointer<Float>>,
        channelCount: Int,
        frameCount: Int,
        sampleRate: Double,
        volumeCompensation: Float
    ) {
        guard channelCount > 0 else { return }
        for i in 0..<frameCount {
            let left = channelData[0][i] * volumeCompensation
            let right = (channelCount > 1 ? channelData[1][i] : channelData[0][i]) * volumeCompensation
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
    
    /// Clear spectrum data
    func clearSpectrum() {
        for i in 0..<spectrumData.count {
            spectrumData[i] = 0
        }
        spectrumRegionPeaks = [0.0, 0.0, 0.0]  // Reset adaptive peaks for new track
        spectrumRegionReferenceLevels = [0.0, 0.0, 0.0]
        spectrumGlobalPeak = 0.0  // Reset global adaptive peak
        spectrumGlobalReferenceLevel = 0.0
        delegate?.streamingPlayerDidUpdateSpectrum(spectrumData)
    }
}

// MARK: - AudioPlayerDelegate

extension StreamingAudioPlayer: AudioPlayerDelegate {
    func audioPlayerDidStartPlaying(player: AudioPlayer, with entryId: AudioEntryId) {
        NSLog("StreamingAudioPlayer: Started playing entry: %@", entryId.id.redactingSensitiveURLQueryItems)
        hasReportedFormat = false  // Reset for new track (including gapless queue transitions)
        if let pending = startAction, pending.url == entryId.id {
            startAction = nil
            pending.run()
        }
        delegate?.streamingPlayerDidChangeState(.playing)
    }
    
    func audioPlayerDidFinishBuffering(player: AudioPlayer, with entryId: AudioEntryId) {
        NSLog("StreamingAudioPlayer: Finished buffering entry: %@", entryId.id.redactingSensitiveURLQueryItems)
    }
    
    func audioPlayerStateChanged(player: AudioPlayer, with newState: AudioPlayerState, previous: AudioPlayerState) {
        NSLog("StreamingAudioPlayer: State changed from %@ to %@", String(describing: previous), String(describing: newState))
        if newState == .playing { routeOutput() }
        delegate?.streamingPlayerDidChangeState(newState)
    }
    
    func audioPlayerDidFinishPlaying(player: AudioPlayer, entryId: AudioEntryId, stopReason: AudioPlayerStopReason, progress: Double, duration: Double) {
        NSLog(
            "StreamingAudioPlayer: Finished playing entry: %@, reason: %@",
            entryId.id.redactingSensitiveURLQueryItems,
            String(describing: stopReason).redactingSensitiveURLQueryItems
        )
        
        // Notify on natural completion (.eof = queue empty, .none = gapless transition)
        // Do not notify on .userAction (skip/stop) or .error
        if stopReason == .eof || stopReason == .none {
            delegate?.streamingPlayerDidFinishPlaying()
        }
        
        clearSpectrum()
    }
    
    func audioPlayerUnexpectedError(player: AudioPlayer, error: AudioPlayerError) {
        NSLog("StreamingAudioPlayer: Unexpected error: %@", String(describing: error).redactingSensitiveURLQueryItems)
        delegate?.streamingPlayerDidEncounterError(error)
    }
    
    func audioPlayerDidCancel(player: AudioPlayer, queuedItems: [AudioEntryId]) {
        NSLog("StreamingAudioPlayer: Cancelled with %d queued items", queuedItems.count)
        // The library dropped its queue (a new track's startup clears it), so nothing is queued.
        if queuedItems.contains(where: { $0.id == queuedURL?.absoluteString }) { queuedURL = nil }
    }
    
    func audioPlayerDidReadMetadata(player: AudioPlayer, metadata: [String: String]) {
        NSLog("StreamingAudioPlayer: Read metadata: %@", metadata.description.redactingSensitiveURLQueryItems)
        
        // Forward metadata to delegate (for ICY stream info like current song)
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.streamingPlayerDidReceiveMetadata(metadata)
        }
    }
}
