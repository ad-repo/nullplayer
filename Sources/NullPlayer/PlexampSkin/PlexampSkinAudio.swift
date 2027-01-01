import Accelerate
import Foundation

/// The audio a skin reads (`language.md` § *Inputs*): each channel's level since the last frame, the
/// newest wave, MilkDrop's spectrum and its three bands, the beats and the overload. Fed the tap's
/// full-rate stereo buffers (`.audioStereoPCMFullDataUpdated`, before the volume) on the audio thread;
/// a frame takes what has gathered since the last one. The wave is read beside it (`waves(at:)`).
/// Every clock here is `ProcessInfo.systemUptime`, the one `wave`'s chunks are stamped with.
///
/// ponytail: `fft` comes from the shared 2048-point `PCMSpectrum`, its 1024 bins paired into 512
/// bins 43 Hz apart, where MilkDrop transforms 576 samples zero-padded to 1024: the bins sit where
/// the spec's do, over a 46 ms window rather than 13 ms. A 1024-point transform of its own if a
/// skin's motion looks smeared against the oracle.
final class PlexampSkinAudio {
    struct Frame {
        var levelL = 0.0, levelR = 0.0
        var fft = [Double](repeating: 0, count: 512)
        /// bass, mid, treb: 1 the band's long-run average, up to 4.
        var bands = SIMD3<Double>(repeating: 0)
        /// The bands' `attack`, eased (`easeAttack`) on every frame `take` returns.
        var attack = SIMD3<Double>(repeating: 0)
        var bandBeats = [false, false, false]
        var beat = false
        /// The loudest sample since the last frame, before the volume.
        var peak = 0.0
    }

    private let lock = NSLock()
    private let spectrum = PCMSpectrum()
    /// The wave, at the music's own pace: every 576 samples of it (`.audioWaveform576DataUpdated`), each while it sounds. The
    /// tap's buffers come ten times a second, and a wave taken from them stood still and jumped (#1386). Started and stopped by the host.
    /// ponytail: its samples are 8-bit, so a very quiet passage, scaled up to fill the range, shows their steps.
    let wave = WinampModernWaveformTap(consumerId: "plexampSkin.wave")
    private var frame = Frame()
    private var sumL = 0.0, sumR = 0.0, count = 0
    private var immediate = SIMD3<Double>(repeating: 0)
    private var average = SIMD3<Double>(repeating: 0)
    private var longAverage = SIMD3<Double>(repeating: 0)
    private var wavePeak = 0.0, fftPeak = 0.0
    private var lastBeat = -1.0, clock = 0.0
    /// The last buffer's reading, and when the tap last fed one (`systemUptime`). Its `attack` is not used:
    /// `take` sets the eased one on return.
    private var held = Frame()
    private var fedAt = -Double.infinity
    /// The smoothed bands as the last frame read them, and when it did.
    private var easedAttack = SIMD3<Double>(repeating: 0)
    private var takenAt = -Double.infinity
    /// How fast they ease to a buffer's reading: a time constant whose half-life is 1/30 s, one frame at 30 fps
    /// (MilkDrop's slower rate). The tap can deliver as seldom as every 100 ms (measured), and a line bent by
    /// `bass_att` jumped with each one (Prism 2005).
    private static let attackEase = 1 / 30 / log(2.0)
    /// How long without a buffer means the music has stopped: longer than the tap's gap between buffers
    /// (about 20–45 ms), so a frame drawn between two of them holds what the last one read.
    static let silenceAfter = 0.15
    /// MilkDrop's tilt on each of the 512 bins: 0 at the bottom, about 0.125 at the top.
    private static let tilt = (0..<512).map { -0.02 * log(1 - Double($0) / 512) }

    /// One tap buffer (audio thread).
    func process(left: [Float], right: [Float], sampleRate: Double) {
        let n = min(left.count, right.count)
        guard n > 0 else { return }
        let rate = sampleRate > 0 ? sampleRate : 44_100
        let dt = Double(n) / rate
        var squaresL: Float = 0, squaresR: Float = 0, maxL: Float = 0, maxR: Float = 0
        vDSP_svesq(left, 1, &squaresL, vDSP_Length(n))
        vDSP_svesq(right, 1, &squaresR, vDSP_Length(n))
        vDSP_maxmgv(left, 1, &maxL, vDSP_Length(n))
        vDSP_maxmgv(right, 1, &maxR, vDSP_Length(n))
        let mags = spectrum.magnitudes(left: left, right: right) ?? []

        lock.lock(); defer { lock.unlock() }
        fedAt = ProcessInfo.processInfo.systemUptime
        clock += dt
        sumL += Double(squaresL); sumR += Double(squaresR); count += n
        frame.peak = max(frame.peak, Double(max(maxL, maxR)))

        wavePeak = max(Double(max(maxL, maxR)), wavePeak * exp(-dt / 1.5))
        guard mags.count >= 1024 else { return }

        var top = 0.0
        for i in 0..<512 {
            let v = Double(mags[2 * i] + mags[2 * i + 1]) * 0.5 * Self.tilt[i]
            frame.fft[i] = v
            top = max(top, v)
        }
        fftPeak = max(top, fftPeak * exp(-dt / 1.5))
        let fftScale = 1 / max(fftPeak, 1e-6)
        for i in 0..<512 { frame.fft[i] = min(1, frame.fft[i] * fftScale) }

        // bass 0–250 Hz, mid to 4 kHz, treble to 20 kHz, as MilkDrop's analyzer splits them.
        let width = Double(PCMSpectrum.binWidth(sampleRate: rate))
        func band(_ lo: Double, _ hi: Double) -> Double {
            let a = max(1, Int(lo / width)), b = min(mags.count, max(a + 1, Int(hi / width)))
            return (a..<b).reduce(0) { $0 + Double(mags[$1]) }
        }
        immediate = SIMD3(band(0, 250), band(250, 4_000), band(4_000, 20_000))
        // MilkDrop's rates at 30 fps, held to the buffer's length: the short average rises at 0.2 a
        // frame and falls at 0.5; the long-run one keeps 0.992 a frame.
        let frames = dt * 30
        for k in 0..<3 {
            let r = pow(immediate[k] > average[k] ? 0.2 : 0.5, frames)
            let previous = average[k]
            average[k] = average[k] * r + immediate[k] * (1 - r)
            longAverage[k] = longAverage[k] == 0 ? immediate[k] : longAverage[k] * pow(0.992, frames) + immediate[k] * (1 - pow(0.992, frames))
            let floor = max(longAverage[k], 1e-6)
            frame.bands[k] = min(4, immediate[k] / floor)
            frame.attack[k] = min(4, average[k] / floor)
            // A band jumping over its short-term average lights for the frame that takes it.
            if immediate[k] > previous * 1.3, frame.bands[k] > 1 { frame.bandBeats[k] = true }
        }
        // A kick: the bass well over its long run and its short-term average, at most four a second.
        if frame.bands.x > 1.4, immediate.x > average.x * 1.1, clock - lastBeat > 0.25 {
            frame.beat = true
            lastBeat = clock
        }
    }

    /// What has gathered since the last frame (main thread): the levels and beats since then, the
    /// wave sounding now, the latest spectrum and bands. A frame drawn before the next buffer holds the last reading
    /// without its beats; with no buffer for `silenceAfter` (paused), everything reads 0.
    func take(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Frame {
        lock.lock(); defer { lock.unlock() }
        var out: Frame
        if count > 0 {
            out = frame
            out.levelL = (sumL / Double(count)).squareRoot()
            out.levelR = (sumR / Double(count)).squareRoot()
            sumL = 0; sumR = 0; count = 0
            frame.bandBeats = [false, false, false]
            frame.beat = false
            frame.peak = 0
            held = out
        } else {
            guard now - fedAt < Self.silenceAfter else {
                easedAttack = .zero
                takenAt = now
                return Frame()
            }
            out = held
            out.bandBeats = [false, false, false]
            out.beat = false
            out.peak = 0
        }
        out.attack = easeAttack(now)
        return out
    }

    /// The wave sounding at `now` (main thread, with `take`), scaled to the recent peak so it fills its range at any loudness.
    func waves(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> (left: [Double], right: [Double]) {
        lock.lock(); defer { lock.unlock() }
        let heard = wave.playout.samples(at: now), scale = 1 / (127 * max(wavePeak, 0.01))
        func scaled(_ samples: [UInt8]) -> [Double] { samples.map { ((Double($0) - 128) * scale).clamped(-1, 1) } }
        return (scaled(heard.left), scaled(heard.right))
    }

    /// The smoothed bands moved towards `frame.attack`, the newest buffer's raw reading, for the time since the last frame.
    private func easeAttack(_ now: TimeInterval) -> SIMD3<Double> {
        easedAttack += (frame.attack - easedAttack) * (1 - exp(-max(0, now - takenAt) / Self.attackEase))
        takenAt = now
        return easedAttack
    }
}
