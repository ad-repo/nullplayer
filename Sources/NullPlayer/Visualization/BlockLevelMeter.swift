import Foundation
import NullPlayerCore

/// Program level per channel, measured over ~13 ms blocks played out in step with the audio. Two
/// families read it, each on its own player's scale (`Measure`):
///
/// - a `.wal` skin's VU meters (`.peak`), what `System.getLeftVUMeter()` and `getRightVUMeter()`
///   answer with — everything below is that family's measurement history;
/// - an AIMP skin's meters (`.rms`). They read the raw block through `level(at:)`, not `levels`:
///   the skin's gauges own the ballistics, so the falloff below must not apply to them. AIMP's level
///   is about 200 × a block's RMS (`AIMPSkinFrameFeedback.level(rms:)`, #1238).
///
/// For a `.wal` skin:
///
/// **Linear peak amplitude**, which is Winamp's own scale. A skin does the perceptual conversion
/// itself: Defix maps the byte through `73.813 · x^¼ − 100` and then applies its own attack/decay
/// before it turns a needle. Handing it a value that is already dB-mapped over a noise floor *and*
/// smoothed compresses the same signal twice, and the needle then sits high and barely answers the
/// music. The one smoothing kept is a release-only falloff on the read (`levels`), because half the
/// VU skins have no ballistics of their own.
///
/// Three things have to be right, and each was wrong on its own:
///
/// 1. **Peak, not RMS** (Phase 29). Winamp's VU byte comes off the same waveform a skin reads with
///    `getVisData` — an excursion, not an energy average. Music that peaks at full scale measures
///    ~0.05–0.15 RMS, so an RMS-fed needle lives in the bottom sixth of its sweep: measured against
///    Defix's own artwork, 0.1 linear is 34% of the sweep and 0.3 is 60%.
///
/// 2. **A short window, played out in step with the audio** (Phase 29.5). Peak over a *whole* tap
///    buffer is nearly a constant on dense music — the buffer is ~50–100 ms and something in it is
///    always loud — so the needle sat high and still, which reads as "it doesn't respond to peaks and
///    valleys". Winamp measures a 576-sample vis block (~13 ms at 44.1 kHz), and that is where the
///    dynamics live. Each arriving buffer is therefore split into ~13 ms blocks and **handed out one
///    at a time as real time passes**, so a skin polling every 17 ms sees successive blocks instead
///    of the same number five times over. It costs one buffer of latency, which is what a VU looks
///    like anyway.
///
/// 3. **Silence has to reach the meter** (Phase 29.5). The tap simply stops posting when playback
///    stops, pauses, ends, or moves to a cast device — there is no "zero" notification — so the last
///    value stuck and the needles hung wherever the music left them. Running off the end of the
///    played-out blocks *is* the silence signal: the last block is held briefly to ride out normal
///    jitter between buffers, and after that the meter reads 0.
///
/// `WINAMP_MODERN_VU_LOG=1` prints, once a second, the peak and RMS of the arriving buffer, the block
/// spread within it, and the 0…255 byte the skin receives — the difference between 1 and 2 above is
/// visible as `peak` (one number for the buffer) against `blocks` (the range across it).
///
/// Deliberately **not** `PeppyMeterLevelModel`: that model exists to drive PeppyMeter's own artwork,
/// which is calibrated for its 0…100 perceptual scale with its own ballistics. The two surfaces want
/// different measurements of the same tap, and sharing one made the `.wal` skins wear PeppyMeter's
/// calibration (Phase 27.5 → Phase 28).
///
/// The measurement runs on the **posting thread**; the main thread only reads the played-out block.
final class BlockLevelMeter {
    /// What a block measures: its peak absolute amplitude (Winamp's VU byte) or its RMS amplitude
    /// (AIMP's level). Both 0…1 linear.
    enum Measure {
        case peak, rms

        /// This measurement of a slice of samples, in dBFS.
        func dbfs(_ slice: [Float]) -> Float {
            switch self {
            case .peak: return AudioAnalysisDSP.peakDBFS(slice)
            case .rms: return AudioAnalysisDSP.rmsDBFS(slice)
            }
        }
    }

    private let consumerId: String
    private let measure: Measure
    private var observer: NSObjectProtocol?
    private var running = false

    /// The blocks of the most recent buffer, oldest first, and the clock they are played out against.
    /// Written on the posting thread, read on the main thread, both under `lock`.
    private var blocks: [Level] = []
    private var blockDuration: TimeInterval = 0
    private var playoutStart: TimeInterval = 0
    private var lastArrival: TimeInterval?
    private let lock = NSLock()

    /// Called on the **main thread**, once, each time the audio goes quiet — see `silenceWatch`.
    var onSilence: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return silenceHandler }
        set { lock.lock(); silenceHandler = newValue; lock.unlock() }
    }
    private var silenceHandler: (() -> Void)?
    private var silenceWatch: DispatchSourceTimer?
    private var didReportSilence = false
    private static let silenceWatchInterval: TimeInterval = 0.25

    struct Level: Equatable {
        var left: Double
        var right: Double
        static let silence = Level(left: 0, right: 0)
    }

    /// Winamp's own measurement window: 576 samples at 44.1 kHz. A VU's ~300 ms integration is the
    /// *skin's* job, not the host's — Defix applies its own attack and decay to whatever it is given.
    static let blockTarget: TimeInterval = 576.0 / 44_100.0
    /// How long the last block is held after the buffers stop before the meter reads silence. Long
    /// enough to ride out the jitter between two taps, short enough that a paused track drops the
    /// needle immediately.
    static let silenceTimeout: TimeInterval = 0.15
    /// Bounds on the inferred buffer cadence, so one late notification cannot stretch a block into a
    /// visible freeze or a burst of them collapse it to nothing.
    static let minimumInterval: TimeInterval = 0.01
    static let maximumInterval: TimeInterval = 0.25
    static let maximumBlocks = 32

    init(consumerId: String, measure: Measure) {
        self.consumerId = consumerId
        self.measure = measure
    }

    /// Latest level per channel, 0…1 linear, with a VU's falloff. Read on the main thread, once per
    /// skin timer tick.
    ///
    /// A block peak rises at once and falls back with `releaseTime`. Raw, consecutive ~13 ms blocks
    /// on music swing by two-thirds of a needle's sweep (measured on wTunes, whose needle draws the
    /// byte as is), so every skin without ballistics of its own twitched. Skins that do have their
    /// own (Defix, mmd3) keep their attack and only fall a little slower.
    var levels: (left: Double, right: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        held = Self.falloff(from: held, toward: level(at: now), elapsed: now - heldAt)
        heldAt = now
        return (held.left, held.right)
    }
    private var held = Level.silence
    private var heldAt: TimeInterval = 0

    /// The time constant a needle falls back with — a VU's ~300 ms integration.
    static let releaseTime: TimeInterval = 0.3

    /// Instant attack, exponential release, per channel.
    static func falloff(from held: Level, toward raw: Level, elapsed: TimeInterval) -> Level {
        let decay = exp(-max(0, elapsed) / releaseTime)
        return Level(left: max(raw.left, held.left * decay), right: max(raw.right, held.right * decay))
    }

    /// The block that is current at `now`, or silence once the tap has stopped feeding us.
    /// Separated from the clock so the playout can be tested without waiting for real time.
    func level(at now: TimeInterval) -> Level {
        lock.lock()
        defer { lock.unlock() }
        guard !blocks.isEmpty, blockDuration > 0 else { return .silence }
        let elapsed = now - playoutStart
        guard elapsed > 0 else { return blocks[0] }
        let index = Int(elapsed / blockDuration)
        if index < blocks.count { return blocks[index] }
        // Past the end of what we were given. Between buffers this is a few milliseconds of jitter
        // and the level should hold; any longer and the audio has actually stopped.
        let overrun = elapsed - Double(blocks.count) * blockDuration
        return overrun < Self.silenceTimeout ? blocks[blocks.count - 1] : .silence
    }

    func start() {
        guard !running else { return }
        running = true
        WindowManager.shared.audioEngine.addStereoConsumer(consumerId)
        // Received on the posting thread (`queue: nil`) and measured there. Registering with
        // `queue: .main` makes NotificationCenter deliver synchronously, which blocks the real-time
        // audio tap on the main queue — see `PeppyMeterLevelModel` for the deadlock that caused.
        observer = NotificationCenter.default.addObserver(
            forName: .audioStereoPCMDataUpdated, object: nil, queue: nil
        ) { [weak self] note in
            let left = note.userInfo?["left"] as? [Float] ?? []
            let right = note.userInfo?["right"] as? [Float] ?? []
            self?.receive(left: left, right: right, at: ProcessInfo.processInfo.systemUptime)
        }
        startSilenceWatch()
    }

    /// **The one clock that notices the audio stopped.**
    ///
    /// Nothing posts a "zero" notification: the tap simply stops when playback pauses, stops, ends,
    /// or moves to a cast device. The meters cope on their own because a skin polls them from its own
    /// timer, but a `<vis>` box has no clock of its own — it repaints only when a spectrum
    /// notification arrives, which is exactly what has stopped happening. So the analyzer froze
    /// wherever the music left it, and a scope would freeze on its last waveform.
    ///
    /// It lives here, rather than in `WinampModernWaveformTap`, because this meter runs for **every**
    /// `.wal` skin while the waveform tap is gated on a skin actually asking for a scope — and the
    /// frozen analyzer is the older half of the same defect. A `DispatchSourceTimer` on a private
    /// queue, never the audio thread; one callback per transition into silence, cleared when the next
    /// buffer arrives, so a paused player costs four wakeups a second and nothing else.
    private func startSilenceWatch() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "levelMeter.silenceWatch"))
        timer.schedule(deadline: .now() + Self.silenceWatchInterval,
                       repeating: Self.silenceWatchInterval, leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let quiet = level(at: ProcessInfo.processInfo.systemUptime) == .silence
            guard quiet else { didReportSilence = false; return }
            guard !didReportSilence else { return }
            didReportSilence = true
            guard let handler = onSilence else { return }
            DispatchQueue.main.async(execute: handler)
        }
        silenceWatch = timer
        timer.resume()
    }

    func stop() {
        guard running else { return }
        running = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        WindowManager.shared.audioEngine.removeStereoConsumer(consumerId)
        silenceWatch?.setEventHandler {}
        silenceWatch?.cancel()
        silenceWatch = nil
        didReportSilence = false
        lock.lock()
        blocks = []
        lastArrival = nil
        lock.unlock()
        held = .silence
    }

    /// Split one arriving buffer into blocks and schedule them.
    ///
    /// The buffer carries no duration of its own — the tap decimates to a fixed 512 samples and the
    /// streaming path posts a different length again — so the cadence is taken from the **interval
    /// between arrivals**, which is what it means for every source. Each buffer is played out over
    /// the time until the next one is expected, and a new arrival resets the clock, so the playout
    /// cannot drift away from the audio however wrong one estimate is.
    func receive(left: [Float], right: [Float], at now: TimeInterval) {
        guard !left.isEmpty || !right.isEmpty else { return }
        lock.lock()
        let previous = lastArrival
        lastArrival = now
        lock.unlock()

        let measured = previous.map { now - $0 } ?? Self.blockTarget * 4
        let interval = min(Self.maximumInterval, max(Self.minimumInterval, measured))
        let count = min(Self.maximumBlocks, max(1, Int((interval / Self.blockTarget).rounded())))
        let leftBlocks = Self.blockLevels(left, count: count, measure: measure)
        let rightBlocks = Self.blockLevels(right, count: count, measure: measure)
        let measuredBlocks = (0..<count).map {
            Level(left: leftBlocks[$0], right: rightBlocks[$0])
        }
        if Self.logsLevels {
            Self.log(left: left, right: right, blocks: measuredBlocks, interval: interval)
        }

        lock.lock()
        blocks = measuredBlocks
        blockDuration = interval / Double(count)
        playoutStart = now
        lock.unlock()
    }

    /// The `measure` (peak or RMS amplitude) of each of `count` equal slices, 0…1. A slice with no
    /// samples in it inherits the one before rather than reading as a hole in the audio.
    static func blockLevels(_ samples: [Float], count: Int, measure: Measure) -> [Double] {
        guard count > 0 else { return [] }
        guard !samples.isEmpty else { return Array(repeating: 0, count: count) }
        var peaks = [Double](repeating: 0, count: count)
        for index in 0..<count {
            let start = index * samples.count / count
            let end = max(start + 1, (index + 1) * samples.count / count)
            guard start < samples.count else {
                peaks[index] = index > 0 ? peaks[index - 1] : 0
                continue
            }
            let slice = Array(samples[start..<min(samples.count, end)])
            peaks[index] = amplitude(dbfs: Double(measure.dbfs(slice)))
        }
        return peaks
    }

    /// dBFS back to linear amplitude, bounded to 0…1. A silent buffer measures as `-inf`.
    static func amplitude(dbfs: Double) -> Double {
        guard dbfs.isFinite else { return 0 }
        return min(1, max(0, pow(10, min(0, dbfs) / 20)))
    }

    /// `WINAMP_MODERN_VU_LOG=1` — what the meter actually receives during playback, once a second.
    ///
    /// The question "is the needle scaled wrongly, or is the level arriving late?" cannot be answered
    /// by looking at the needle, and an injected level (`WINAMP_MODERN_RENDER_VU`) only exercises the
    /// half of the path above this class.
    private static let logsLevels = ProcessInfo.processInfo.environment["WINAMP_MODERN_VU_LOG"] != nil
    private static let logInterval: TimeInterval = 1
    private static var lastLogTime: TimeInterval = 0
    private static let logLock = NSLock()

    private static func log(left: [Float], right: [Float], blocks: [Level], interval: TimeInterval) {
        let now = Date().timeIntervalSinceReferenceDate
        logLock.lock()
        guard now - lastLogTime >= logInterval else { logLock.unlock(); return }
        lastLogTime = now
        logLock.unlock()
        let peak = amplitude(dbfs: Double(AudioAnalysisDSP.peakDBFS(left)))
        let rms = amplitude(dbfs: Double(AudioAnalysisDSP.rmsDBFS(left)))
        let lows = blocks.map(\.left).min() ?? 0
        let highs = blocks.map(\.left).max() ?? 0
        print(String(format: "WM-VU n=%d dt=%.0fms blocks=%d peak=%.3f rms=%.3f "
                     + "blockRange=%.3f…%.3f byte=%d…%d",
                     left.count, interval * 1000, blocks.count, peak, rms, lows, highs,
                     Int((lows * 255).rounded()), Int((highs * 255).rounded())))
        _ = right
    }

    deinit { stop() }
}
