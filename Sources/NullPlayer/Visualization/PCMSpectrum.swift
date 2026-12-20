import Accelerate
import Foundation

/// The family-neutral FFT behind the PCM analyzers: a Hann-windowed, 2048-point real FFT over the
/// newest frames of a mono or stereo buffer, returned as linear magnitudes per bin. A full-scale
/// sine on a bin centre reads 1.0, which is 0 dBFS. `.wal` (`WinampModernAnalyzerTap`) and AIMP
/// (`AIMPSkinAnalyzer`) both map these bins to their own bands and their own dB scales.
///
/// **Threading.** Not thread-safe. The scratch buffers and the vDSP setup belong to one owner, which
/// is a serial queue in both callers; `magnitudes(left:right:)` must not run on two threads at once.
///
/// **Allocation.** The vDSP setup is created on the first analysis and the scratch buffers are fixed
/// at init, so an analysis allocates only the array it returns.
final class PCMSpectrum {
    static let fftSize = 2048
    private static let log2n = vDSP_Length(11)

    /// vDSP's setup and scratch. Owned by the one queue that calls `magnitudes`.
    private var fftSetup: FFTSetup?
    private var windowed = [Float](repeating: 0, count: PCMSpectrum.fftSize)
    private var hann = [Float](repeating: 0, count: PCMSpectrum.fftSize)
    private var realp = [Float](repeating: 0, count: PCMSpectrum.fftSize / 2)
    private var imagp = [Float](repeating: 0, count: PCMSpectrum.fftSize / 2)
    private var scratchMagnitudes = [Float](repeating: 0, count: PCMSpectrum.fftSize / 2)

    init() {
        vDSP_hann_window(&hann, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_DENORM))
    }

    deinit {
        if let fftSetup { vDSP_destroy_fftsetup(fftSetup) }
    }

    /// Hz between adjacent bins. Bin `i` is centred on `i * binWidth`. Bin 0 is never a magnitude at a
    /// frequency: `vDSP_fft_zrip` packs DC and Nyquist together there.
    static func binWidth(sampleRate: Double) -> Float {
        Float(sampleRate > 0 ? sampleRate : 44_100) / Float(fftSize)
    }

    /// One real FFT over the mono sum of a buffer, as `fftSize / 2` linear magnitudes. Pass an empty
    /// `right` for mono. Returns nil when the buffer holds no frames.
    func magnitudes(left: [Float], right: [Float]) -> [Float]? {
        guard let setup = fftSetup ?? {
            fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
            return fftSetup
        }() else { return nil }
        let available = max(left.count, right.count)
        guard available > 0 else { return nil }

        // **The newest `fftSize` frames of the buffer, not the oldest.** The tap does not hand over
        // 2048 frames — it hands over 4410 every 100 ms (`WINAMP_MODERN_VIS_GAPS=1`) — so the window
        // taken from it is a choice, and taking it from the front meant every spectrum described
        // audio that was already up to 54 ms old before it was drawn. That is half the interval
        // between two spectra, spent for nothing. It does not change how *often* the bars are fed
        // (see the open item in `rendering/vis.md`), only how late.
        //
        // Mono sum, zero-padded when a source hands over a buffer shorter than the window (the
        // streaming player forwards whatever its decoder produced). Padding is why the window is
        // applied afterwards: it must taper the *analysis frame*, not the audio inside it.
        let offset = max(0, available - Self.fftSize)
        let n = min(available, Self.fftSize)
        for index in 0..<n {
            let source = offset + index
            let l = source < left.count ? left[source] : 0
            let r = source < right.count ? right[source] : l
            windowed[index] = (l + r) * 0.5
        }
        if n < Self.fftSize {
            for index in n..<Self.fftSize { windowed[index] = 0 }
        }
        vDSP_vmul(windowed, 1, hann, 1, &windowed, 1, vDSP_Length(Self.fftSize))

        let half = Self.fftSize / 2
        // The scratch buffers are fixed-size and non-empty by construction, so none of the base
        // addresses below can be `nil` today — but a force-unwrap here traps in a release build
        // with no diagnostic if that ever stops holding. A dropped spectrum is the better failure:
        // the caller already treats `nil` as "no frame this time".
        let transformed = realp.withUnsafeMutableBufferPointer { realPointer -> Bool in
            imagp.withUnsafeMutableBufferPointer { imagPointer -> Bool in
                guard let realBase = realPointer.baseAddress, realPointer.count >= half,
                      let imagBase = imagPointer.baseAddress, imagPointer.count >= half else {
                    return false
                }
                var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                let interleaved = windowed.withUnsafeBufferPointer { input -> Bool in
                    guard let base = input.baseAddress, input.count >= Self.fftSize else {
                        return false
                    }
                    base.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                    return true
                }
                guard interleaved else { return false }
                vDSP_fft_zrip(setup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &scratchMagnitudes, 1, vDSP_Length(half))
                return true
            }
        }
        guard transformed else { return nil }
        // `vDSP_fft_zrip` leaves every term scaled by 2, and a Hann window has a coherent gain of
        // 0.5, so the two together are `2 / fftSize` — a full-scale sine comes out at 1.0, which is
        // what makes 0 dB mean 0 dBFS in the callers' mappings.
        var scale = Float(2) / Float(Self.fftSize)
        vDSP_vsmul(scratchMagnitudes, 1, &scale, &scratchMagnitudes, 1, vDSP_Length(half))
        return scratchMagnitudes
    }
}
