import Foundation

/// One window's gauges, eased toward their values at the skin's reaction speeds, per thirtieth of a
/// second gone by; while not playing they show their values as they are.
struct AIMPSkinGauges {
    /// A gauge's value in a frame and how it eases toward it (`AIMPSkinFrame.gauges`). `up` and `down`
    /// are in its units per thirtieth of a second, and `up` of `.infinity` rises at once (a peak line,
    /// which must keep the louder level a frame has shown); `holdSeconds` is how long it stays where its value
    /// last reached it before it falls (a peak line), 0 for a needle that eases at once.
    struct Gauge {
        var value: Double
        var up: Double
        var down: Double
        var holdSeconds: Double = 0
    }

    /// A gauge's eased level, and the clock it last stood at its value.
    private struct Eased {
        var level: Double
        var reachedAt: Double
    }

    private var state: [AIMPSkinControl.ID: Eased] = [:]
    /// The clock they were last eased at.
    private var clock: Double?

    var levels: [AIMPSkinControl.ID: Double] { state.mapValues(\.level) }

    mutating func ease(_ gauges: [AIMPSkinControl.ID: Gauge], playing: Bool, clock: Double) {
        defer { self.clock = clock }
        guard playing, !gauges.isEmpty else { return state = [:] }
        let steps = min(10, max(0, (clock - (self.clock ?? clock)) * 30))
        var next: [AIMPSkinControl.ID: Eased] = [:]
        for (id, gauge) in gauges {
            var (level, reachedAt) = state[id].map { ($0.level, $0.reachedAt) } ?? (gauge.value, clock)
            if gauge.value >= level { reachedAt = clock }
            let holding = gauge.value < level && clock - reachedAt < gauge.holdSeconds
            if !holding {
                // `.infinity * 0` is NaN, so an instant rise is taken as the whole step, not as a rate.
                let rise = gauge.up.isInfinite ? Double.infinity : gauge.up * steps
                level += min(rise, max(-gauge.down * steps, gauge.value - level))
            }
            next[id] = Eased(level: level, reachedAt: reachedAt)
        }
        state = next
    }
}
