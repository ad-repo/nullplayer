import Foundation
import QuartzCore

/// The spectrum an AIMP skin's `SpectrumDisplay` and `VisualDisplay` draw (AIMP 5.40, A133).
///
/// **Why this exists.** `AudioEngine.spectrumData` is the Classic window's display array: each
/// region is normalised to half its recent peak, clamped, square-rooted and decayed per frame. Read
/// by an AIMP skin, that pins the bars high, flattens the middle and follows the Classic window's
/// `spectrumNormalizationMode` preference. This analyzer instead takes the full-precision stereo
/// PCM tap, runs its own FFT (`PCMSpectrum`, shared with `.wal`) and maps the bins to
/// `bandCount` log-frequency bands on a fixed dB scale, eased over time in seconds, not frames.
///
/// **Threads.** PCM notifications arrive on the posting thread (the audio tap). That thread stores
/// the newest buffer under `lock` and nothing else. The FFT and the band mapping run on `queue`,
/// which publishes the bands under `lock`. The main thread reads them in `bands(at:)` and eases the
/// levels; it never waits on audio or the FFT. Only the main thread calls `setNeeded` and `bands`.
///
/// **Consumer gating.** The tap is registered only while an AIMP window with a spectrum is seen and
/// playing (`AIMPSkinRuntime.updateClock`), so a skin that shows no spectrum pays nothing.
///
/// The calibration constants below except `silenceTimeout` are measured against AIMP 5.40 (A133);
/// the mapping and the easing are what the tests pin.
final class AIMPSkinAnalyzer: @unchecked Sendable {  // `lock` guards the cross-thread state
    /// The three band sets of one update: the mono mix and each channel alone (`Source`).
    struct Spectra: Sendable {
        var mix: [Double]
        var left: [Double]
        var right: [Double]

        static let silent = Spectra(mix: silentBands, left: silentBands, right: silentBands)
        /// No bands yet: what a frame outside a drawn window reads (`AIMPSkinFrameFeedback`).
        static let empty = Spectra(mix: [], left: [], right: [])

        subscript(source: AIMPControlClass.Spectrum.Source) -> [Double] {
            switch source {
            case .mix: return mix
            case .left: return left
            case .right: return right
            }
        }
    }

    /// Bands across the frequency range, log-spaced; the painter groups them into columns.
    static let bandCount = 128
    /// The frequency range the bands cover. Measured against AIMP 5.40 on 7themes playing
    /// `01-hackbeat.mp3` (2026-12-19, 60 fps recording).
    static let lowestHz = 60.0
    static let highestHz = 16_000.0
    /// The dB window a band's level is mapped across: `floorDB` is 0, `ceilingDB` is 1. Fitted to AIMP 5.40's
    /// bar heights on 7themes playing `01-hackbeat.mp3` (2026-12-19, 60 fps recording): median 0.30,
    /// 90th percentile 0.81, 4.7% at full height; this window gives 0.31, 0.80 and 2.7% on the track's
    /// own audio, where -72...0 gave 0.30, 0.66 and none (bars that never reached the top).
    static let floorDB = -60.0
    static let ceilingDB = -12.0
    /// How fast a band rises toward a louder value, in full scale per second: AIMP 5.40's bars jump to a
    /// louder level within a frame (7themes, `01-hackbeat.mp3`, 2026-12-19, 60 fps recording, changes
    /// over 1/6 s windows), so a full-height rise takes one 60 fps frame.
    static let attackPerSecond = 60.0
    /// How fast a band falls toward a quieter value, in full scale per second: AIMP 5.40's median fall
    /// over 1/6 s windows on the same recording is 1.33x what 2.3 gave.
    static let decayPerSecond = 3.0
    /// How long the last buffer is honoured before the bands fall to silence (a paused or stalled
    /// tap). Provisional, until calibrated against AIMP 5.40 (A133).
    static let silenceTimeout = 0.25
    static let fallbackSampleRate = 44_100.0

    private static let silentBands = [Double](repeating: 0, count: bandCount)
    private let consumerID = "com.nullplayer.aimpskin.analyzer.\(UUID().uuidString)"
    private let fft = PCMSpectrum()
    /// Whether a control reads one channel alone (`Source`); the channel FFTs run only then.
    private let channels: Bool
    private let queue = DispatchQueue(label: "com.nullplayer.aimpskin.analyzer", qos: .userInteractive)
    private let lock = NSLock()

    /// Posting thread and `queue`, under `lock`.
    private var running = false
    private var pending: (left: [Float], right: [Float], sampleRate: Double)?
    private var analyzing = false
    private var arrival: TimeInterval?
    private var targets = Spectra.silent

    /// Main thread only.
    private var observer: NSObjectProtocol?
    private var eased = Spectra.silent
    private var lastRead: TimeInterval?

    /// `channels`: some control draws one channel alone (`AIMPSkinRuntime`'s skin index).
    init(channels: Bool) {
        self.channels = channels
    }

    // MARK: - Main thread

    /// Registers the stereo consumer and observer, or releases both. Main thread only.
    func setNeeded(_ needed: Bool) {
        guard needed != (observer != nil) else { return }
        if needed {
            WindowManager.shared.audioEngine.addFullStereoConsumer(consumerID)
            lock.withLock { running = true }
            observer = NotificationCenter.default.addObserver(
                forName: .audioStereoPCMFullDataUpdated, object: nil, queue: nil
            ) { [weak self] note in
                guard let self, let left = note.userInfo?["left"] as? [Float],
                      let right = note.userInfo?["right"] as? [Float] else { return }
                self.receive(left: left, right: right, sampleRate: note.userInfo?["sampleRate"] as? Double,
                             at: CACurrentMediaTime())
            }
        } else {
            lock.withLock {
                running = false
                pending = nil
                arrival = nil
                targets = Spectra.silent
            }
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            WindowManager.shared.audioEngine.removeFullStereoConsumer(consumerID)
            eased = Spectra.silent
            lastRead = nil
        }
    }

    /// The levels to draw at `now`, each 0…1, lowest frequency first, for the mix and each channel.
    /// Eased by the time since the last read, so reads at 30 or 60 a second move the bars at the same
    /// speed. Main thread only.
    func bands(at now: TimeInterval) -> Spectra {
        lock.lock()
        let arrived = arrival
        let published = targets
        lock.unlock()
        let silent = arrived.map { now - $0 >= Self.silenceTimeout } ?? true
        let elapsed = lastRead.map { max(0, now - $0) } ?? 0
        lastRead = now
        let target = silent ? Spectra.silent : published
        Self.advance(&eased.mix, toward: target.mix, by: elapsed)
        Self.advance(&eased.left, toward: target.left, by: elapsed)
        Self.advance(&eased.right, toward: target.right, by: elapsed)
        return eased
    }

    // MARK: - Posting thread and queue

    /// Stores the newest buffer and wakes the queue if it is idle. Posting thread: a lock, a few
    /// stores and an unlock; never the FFT.
    private func receive(left: [Float], right: [Float], sampleRate: Double?, at now: TimeInterval) {
        lock.lock()
        pending = (left, right, sampleRate.flatMap { $0 > 0 ? $0 : nil } ?? Self.fallbackSampleRate)
        arrival = now
        let idle = running && !analyzing
        if idle { analyzing = true }
        lock.unlock()
        if idle { queue.async { [weak self] in self?.drainPending() } }
    }

    /// Analyses buffers until none is waiting; a buffer arriving meanwhile replaces the one waiting.
    private func drainPending() {
        while true {
            lock.lock()
            guard running, let buffer = pending else {
                analyzing = false
                lock.unlock()
                return
            }
            pending = nil
            lock.unlock()

            let bands = Self.bands(left: buffer.left, right: buffer.right, sampleRate: buffer.sampleRate, fft: fft,
                                   channels: channels)
            lock.lock()
            // `setNeeded(false)` may have run while this FFT did: its bands are not published then.
            if running { targets = bands }
            lock.unlock()
        }
    }

    // MARK: - Pure mapping (testable without audio)

    /// The band sets for one buffer: the mono mix, and the left channel alone and the right alone when
    /// `channels` (else silence), each `fft` over the buffer's newest frames. Silence where a set has no frames.
    static func bands(left: [Float], right: [Float], sampleRate: Double, fft: PCMSpectrum, channels: Bool) -> Spectra {
        func bandsOf(_ magnitudes: [Float]?) -> [Double] {
            magnitudes.map { levels(fromMagnitudes: $0, sampleRate: sampleRate) } ?? silentBands
        }
        let mix = bandsOf(fft.magnitudes(left: left, right: right))
        guard channels else { return Spectra(mix: mix, left: silentBands, right: silentBands) }
        return Spectra(mix: mix,
                       left: bandsOf(fft.magnitudes(left: left, right: [])),
                       right: bandsOf(fft.magnitudes(left: right, right: [])))
    }

    /// The centre frequency of band `band`, log-spaced across `lowestHz`…`highestHz`.
    static func centreHz(ofBand band: Int) -> Double {
        lowestHz * pow(highestHz / lowestHz, (Double(band) + 0.5) / Double(bandCount))
    }

    /// The frequency of band edge `edge`; band `b` spans edges `b` and `b + 1`.
    static func edgeHz(_ edge: Int) -> Double {
        lowestHz * pow(highestHz / lowestHz, Double(edge) / Double(bandCount))
    }

    /// Each band's level in dB, mapped across the fixed window, from `PCMSpectrum`'s linear
    /// magnitudes, where 1.0 is 0 dBFS (a full-scale sine on a bin centre).
    ///
    /// **Max over the bins a band covers**, the same peak-hold `.wal` uses, so nothing is clamped or
    /// square-rooted before the window and a loud passage keeps its dynamic range. A band that holds
    /// no bin centre is narrower than one bin and reads the spectrum interpolated at its centre. Those
    /// are the low bands: below about 400 Hz at 21.5 Hz bins.
    static func levels(fromMagnitudes magnitudes: [Float], sampleRate: Double) -> [Double] {
        guard magnitudes.count > 1 else { return silentBands }
        let binWidth = Double(PCMSpectrum.binWidth(sampleRate: sampleRate))
        let lastBin = magnitudes.count - 1
        func interpolated(_ hz: Double) -> Float {
            let position = min(max(hz / binWidth, 1), Double(lastBin))
            let low = Int(position)
            let high = min(low + 1, lastBin)
            let fraction = Float(position - Double(low))
            return magnitudes[low] + (magnitudes[high] - magnitudes[low]) * fraction
        }
        return (0..<bandCount).map { band in
            let first = max(1, Int(ceil(edgeHz(band) / binWidth)))
            let last = min(lastBin, Int(floor(edgeHz(band + 1) / binWidth)))
            let peak = first <= last
                ? magnitudes[first...last].reduce(0, max)
                : interpolated(centreHz(ofBand: band))
            let db = 20 * log10(max(Double(peak), 1e-12))
            return min(1, max(0, (db - floorDB) / (ceilingDB - floorDB)))
        }
    }

    /// Moves each level toward its target: up at `attackPerSecond`, down at `decayPerSecond`, by
    /// `elapsed` seconds. Linear in time, so the steps can be any size and still land the same.
    static func advance(_ levels: inout [Double], toward targets: [Double], by elapsed: TimeInterval) {
        for index in levels.indices {
            let target = targets[index]
            if target > levels[index] {
                levels[index] = min(target, levels[index] + attackPerSecond * elapsed)
            } else {
                levels[index] = max(target, levels[index] - decayPerSecond * elapsed)
            }
        }
    }
}
