import Foundation
import QuartzCore

/// The spectrum an AIMP skin's `SpectrumDisplay` and `VisualDisplay` draw (AIMP 5.40 row 150).
///
/// **Why this exists.** `AudioEngine.spectrumData` is the Classic window's display array: each
/// region is normalised to half its recent peak, clamped, square-rooted and decayed per frame. Read
/// by an AIMP skin, that pins the bars high, flattens the middle and follows the Classic window's
/// `spectrumNormalizationMode` preference. This analyzer instead takes the full-precision stereo
/// PCM tap, runs its own FFT (`HostSpectrum`, shared and family-neutral) and maps the bins to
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
/// The calibration constants below are provisional until they are measured against AIMP 5.40 under
/// Wine (row 150); the mapping and the easing are what the tests pin.
final class AIMPSkinAnalyzer: @unchecked Sendable {  // `lock` guards the cross-thread state
    /// Bands across the frequency range, log-spaced; the painter groups them into columns.
    static let bandCount = 128
    /// The frequency range the bands cover. Below 20 Hz is inaudible; the top is the CD ceiling.
    static let lowestHz = 20.0
    static let highestHz = 20_000.0
    /// The dB window a band's level is mapped across: `floorDB` is 0, `ceilingDB` is 1. Provisional,
    /// until calibrated against AIMP 5.40 (row 150).
    static let floorDB = -72.0
    static let ceilingDB = 0.0
    /// How fast a band rises toward a louder value, in full scale per second.
    /// Provisional, until calibrated against AIMP 5.40 (row 150).
    static let attackPerSecond = 6.0
    /// How fast a band falls toward a quieter value, in full scale per second.
    /// Provisional, until calibrated against AIMP 5.40 (row 150).
    static let decayPerSecond = 1.5
    /// How long the last buffer is honoured before the bands fall to silence (a paused or stalled
    /// tap). Provisional, until calibrated against AIMP 5.40 (row 150).
    static let silenceTimeout = 0.25
    /// The FFT size `HostSpectrum` analyses: its 256 bins span 0 Hz to the Nyquist frequency.
    static let fftSize = 512
    static let fallbackSampleRate = 44_100.0

    private static let silentBands = [Double](repeating: 0, count: bandCount)
    private let consumerID = "com.nullplayer.aimpskin.analyzer.\(UUID().uuidString)"
    private let fft = HostSpectrum()
    private let queue = DispatchQueue(label: "com.nullplayer.aimpskin.analyzer", qos: .userInteractive)
    private let lock = NSLock()

    /// Posting thread and `queue`, under `lock`.
    private var running = false
    private var pending: (left: [Float], right: [Float], sampleRate: Double)?
    private var analyzing = false
    private var arrival: TimeInterval?
    private var targets = AIMPSkinAnalyzer.silentBands

    /// Main thread only.
    private var observer: NSObjectProtocol?
    private var eased = AIMPSkinAnalyzer.silentBands
    private var lastRead: TimeInterval?

    deinit { setNeeded(false) }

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
                targets = Self.silentBands
            }
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            WindowManager.shared.audioEngine.removeFullStereoConsumer(consumerID)
            eased = Self.silentBands
            lastRead = nil
        }
    }

    /// The levels to draw at `now`, each 0…1, lowest frequency first. Eased by the time since the
    /// last read, so reads at 30 or 60 a second move the bars at the same speed. Main thread only.
    func bands(at now: TimeInterval) -> [Double] {
        lock.lock()
        let arrived = arrival
        let published = targets
        lock.unlock()
        let silent = arrived.map { now - $0 >= Self.silenceTimeout } ?? true
        let elapsed = lastRead.map { max(0, now - $0) } ?? 0
        lastRead = now
        Self.advance(&eased, toward: silent ? Self.silentBands : published, by: elapsed)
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

            let bands = Self.bands(left: buffer.left, right: buffer.right, sampleRate: buffer.sampleRate, fft: fft)
            lock.lock()
            targets = bands
            lock.unlock()
        }
    }

    // MARK: - Pure mapping (testable without audio)

    /// The mono mix of the buffer's newest `fftSize` frames, analysed by `fft`, mapped to bands.
    static func bands(left: [Float], right: [Float], sampleRate: Double, fft: HostSpectrum) -> [Double] {
        let count = min(left.count, right.count)
        let mono = (0..<count).map { 0.5 * (left[$0] + right[$0]) }
        var bins: [Float] = []
        fft.compute(from: Array(mono.suffix(fftSize)), gain: 1) { bins = $0 }
        return levels(fromBins: bins, sampleRate: sampleRate)
    }

    /// The centre frequency of band `band`, log-spaced across `lowestHz`…`highestHz`.
    static func centreHz(ofBand band: Int) -> Double {
        lowestHz * pow(highestHz / lowestHz, (Double(band) + 0.5) / Double(bandCount))
    }

    /// Each band's level from `HostSpectrum`'s bins. The bins are square-rooted linear magnitudes,
    /// so squaring them recovers the linear value; each band reads the linear magnitude
    /// interpolated at its centre frequency (a 512-point FFT's bins are wider than the low bands, so
    /// grouping by bin would leave most of them empty), in dB, mapped across the fixed window.
    static func levels(fromBins bins: [Float], sampleRate: Double) -> [Double] {
        guard bins.count > 1 else { return silentBands }
        let binHz = (sampleRate > 0 ? sampleRate : fallbackSampleRate) / Double(fftSize)
        let lastBin = bins.count - 1
        return (0..<bandCount).map { band in
            let position = min(max(centreHz(ofBand: band) / binHz, 0), Double(lastBin))
            let low = Int(position)
            let high = min(low + 1, lastBin)
            let fraction = position - Double(low)
            let linear = (1 - fraction) * Double(bins[low] * bins[low]) + fraction * Double(bins[high] * bins[high])
            let db = 20 * log10(max(linear, 1e-12))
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
