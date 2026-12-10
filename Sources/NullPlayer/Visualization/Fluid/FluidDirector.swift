import simd

/// Turns the music into an acrylic pour (the `fluid-vis` skill), pure Swift so it is testable
/// without GL.
///
/// - **Pours.** A beat (aubio's, or a kick: the raw bass jumping half again over its average)
///   starts a pour: a stream of paint landing on a small, wandering disc for a second or so,
///   stepping to the palette's next colour every `ringSeconds`, so the puddle grows in rings. The
///   bass sets how long and how hard it pours. In silence a pour still comes every few seconds.
/// - **Tilt.** The canvas tilts toward a slowly turning direction, harder with the mids. Thick
///   paint flows downhill and stretches the rings into ribbons.
/// - **Cells.** The treble opens more cells in the paint being poured.
struct FluidDirector {
    static let ringSeconds = 0.14
    /// A pour comes this often, music or not: the calm of the idle pour is the look.
    static let idlePourSeconds = 4.0
    /// A beat or kick may bring the next pour this much early, so pours land on the music
    /// without coming any more often. It outlasts any pour, so pours never overlap and the
    /// shaders' four pour slots are ample.
    static let beatPourSeconds = 3.0

    private struct Pour {
        var center: SIMD2<Float>
        var start: Double
        var life: Double
        var firstLayer: Int
        var strength: Float
        var cells: Float
        var seed: Float
    }

    private(set) var time = 0.0
    /// Bass, mid and treble, each normalised to its own recent peak and smoothed.
    private(set) var bands = SIMD3<Float>(repeating: 0)
    /// The canvas's slope this frame: sim texels per second² per unit of paint thickness.
    private(set) var tilt = SIMD2<Float>(repeating: 0)
    private var pours: [Pour] = []
    private var nextLayer = 1
    private var lastPour = -Double.infinity
    private var tiltAngle = Float(0)
    /// Where the slope is heading: a new random direction with each pour.
    private var tiltTarget = Float(0)
    private var peaks = SIMD8<Float>(repeating: 0.05)
    /// Each raw band averaged over about half a second: what a kick jumps over. Raw, because a
    /// peak-normalised band reads 1 on any steady level, which hides onsets.
    private var averages = SIMD8<Float>(repeating: 0)
    private var rng: SplitMix64

    init(seed: UInt64) { rng = SplitMix64(seed: seed) }

    var activePours: Int { pours.count }

    /// One frame's pour splats, one per active pour.
    mutating func advance(dt: Double, beat: Bool, spectrum raw: SIMD8<Float>,
                          intensity: FluidIntensity) -> [FluidPourSplat] {
        let dt = min(max(dt, 0), 0.1)
        let fdt = Float(dt)
        time += dt
        func mean(_ v: SIMD8<Float>, _ r: Range<Int>) -> Float { r.reduce(0) { $0 + v[$1] } / Float(r.count) }

        peaks = simd_max(raw, peaks * Float(exp(-dt * 0.5)))
        let normalized = simd_clamp(raw / simd_max(peaks, SIMD8(repeating: max(0.05, peaks.max() * 0.3))), .zero, .one)
        let levels = SIMD3(mean(normalized, 0..<3), mean(normalized, 3..<6), mean(normalized, 6..<8))
        var rate = SIMD3(repeating: fdt * 3)
        rate.replace(with: fdt * 10, where: levels .> bands)
        bands += (levels - bands) * simd_min(rate, .one)
        let rawBass = mean(raw, 0..<3)
        let isKick = rawBass > 0.05 && rawBass > mean(averages, 0..<3) * 1.5
        averages += (raw - averages) * min(1, fdt * 2)

        let scale = intensity.look.scale
        // The slope eases toward a random direction, either way round; the mids only hurry it a little.
        let turn = atan2(sin(tiltTarget - tiltAngle), cos(tiltTarget - tiltAngle))
        tiltAngle += turn * min(1, fdt * (0.25 + 0.1 * bands.y))
        tilt = SIMD2(cos(tiltAngle), sin(tiltAngle)) * (40 + 20 * bands.y) * scale

        pours.removeAll { time - $0.start > $0.life }
        let gap = time - lastPour
        if ((beat || isKick) && gap > Self.beatPourSeconds) || gap > Self.idlePourSeconds {
            startPour(bass: bands.x, treble: bands.z)
        }

        return pours.map { pour in
            let age = time - pour.start
            // The stream wanders a little as it pours, so the rings are not perfect circles.
            let wobble = SIMD2(cos(Float(age) * 2.3 + pour.seed), sin(Float(age) * 1.7 + pour.seed)) * 0.02
            // It starts and stops softly.
            let envelope = Float(max(0, min(1, age / 0.15, (pour.life - age) / 0.25)))
            return FluidPourSplat(position: pour.center + wobble, radius: 0.025,
                                  layer: pour.firstLayer + Int(age / Self.ringSeconds),
                                  source: 40 * pour.strength * scale * envelope,
                                  cells: pour.cells, seed: pour.seed)
        }
    }

    private mutating func startPour(bass: Float, treble: Float) {
        let life = 0.6 + 0.3 * Double(bass)
        pours.append(Pour(center: SIMD2(Float(0.2 + 0.6 * rng.unit()), Float(0.2 + 0.6 * rng.unit())),
                          start: time, life: life, firstLayer: nextLayer,
                          strength: 0.6 + 0.2 * bass, cells: 0.3 + 0.2 * treble,
                          seed: Float(rng.unit() * 1000)))
        // The next pour picks up the colours where this one leaves off.
        nextLayer += Int(life / Self.ringSeconds) + 1
        lastPour = time
        tiltTarget = Float(rng.unit() * 2 * .pi)
    }
}
