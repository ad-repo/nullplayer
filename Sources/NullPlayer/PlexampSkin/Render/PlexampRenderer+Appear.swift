import Foundation

/// Nodes that wait for their pictures before they show (skins.md § `waitFor`, `appear`).
extension PlexampRenderer {
    struct Appearing {
        /// When it was first drawn, and its place among the nodes first drawn then.
        var seen: Double
        var turn: Int
        /// How far its entry is from the playing one: that one first, then the next, the one before and outwards.
        var order: Int
        /// Whether it is an entry of a repeat: only those wait for each other, so the rest never hold them.
        var isEntry = false
        var ready: Double?
        /// Its pictures never came.
        var isLate = false
        var isShown = false
        /// When it was last drawn.
        var drawn = -Double.infinity
    }

    /// Past `maxRetained` states, those not drawn for `forgetAfter` seconds are forgotten when a new node first draws.
    static let maxRetained = 512, forgetAfter = 5.0

    /// How far a node that waits for its pictures has appeared, 0 to 1: nothing until they come or `wait` seconds pass, then a
    /// `fade` along its `ease`; `"appear": false` shows it at once. A repeat's entries placed together wait for each other's
    /// for `together` seconds at most, and then start `stagger` seconds apart, in turn across all the skin's repeats; those
    /// whose pictures never came start at once (measured in Plexamp 5.1.0-beta.6).
    func appearShare(_ n: PlexampSceneNode, waitFor: [String]) -> Double {
        let ready = waitFor.allSatisfy {
            switch $0 {
            case "item": return content.cover(of: n.source) != nil
            case "itemArtist": return content.artistPicture(of: n.source) != nil
            case "art": return content.cover != nil && machine.inputs["artCurrent"].truth
            case "artist": return content.artistPicture != nil && machine.inputs["artistArtCurrent"].truth
            default: return true
            }
        }
        let spec = n.node.properties["appear"]
        if spec as? Bool == false { return ready ? 1 : 0 }
        let d = spec as? [String: Any] ?? [:]
        func seconds(_ key: String, _ plain: Double) -> Double { (d[key] as? NSNumber)?.doubleValue ?? plain }
        let now = machine.inputs["realTime"].number, key = Self.key(n)
        // Every call refreshes `drawn` for its node, which holds for all of `appearing`: only nodes with `waitFor` call this (`PlexampRenderer`).
        appearing[key]?.drawn = now
        // Only what is no longer drawn is forgotten: what shows would fade in again.
        if appearing.count > Self.maxRetained, appearing[key] == nil { appearing = appearing.filter { abs(now - $0.value.drawn) < Self.forgetAfter } }
        func begun() -> Appearing {
            // A queue's or library list's entry ranks by its `rel`, its distance from the playing one; any other by its key.
            let rel: Int
            switch n.source {
            case .queue?, .album?: rel = n.entry.map { PlexampBuiltins.member($0, "rel").whole } ?? 0
            default: rel = n.entryKey ?? 0
            }
            return Appearing(seen: now, turn: appearing.values.filter { $0.isEntry && $0.seen == now }.count,
                             order: rel > 0 ? 2 * rel - 1 : -2 * rel, isEntry: n.entryKey != nil, drawn: now)
        }
        var state = appearing[key] ?? begun()
        // Outside a repeat it waits again for each new track's.
        if n.entryKey == nil, now - machine.inputs["changed"].number > state.seen + 0.05 { state = begun() }
        if state.isShown { return 1 }
        if state.ready == nil {
            if ready { state.ready = now } else if now - state.seen >= seconds("wait", 6) { (state.ready, state.isLate) = (now, true) }
        }
        appearing[key] = state
        guard var start = state.ready else { return 0 }
        if n.entryKey != nil, !state.isLate {
            // One pass over the entries first drawn with this one: the last to come, and how many start before it.
            var last = -Double.infinity, before = 0
            for other in appearing.values where other.isEntry && other.seen == state.seen {
                last = max(last, other.ready ?? .infinity)
                if (other.order, other.turn) < (state.order, state.turn) { before += 1 }
            }
            start = max(start, min(last, state.seen + seconds("together", 1.5)))
            start += seconds("stagger", 0) * Double(before)
        }
        let x = min(1, max(0, (now - start) / max(0.01, seconds("fade", 0.3))))
        appearing[key]?.isShown = x == 1
        return PlexampCurve.parse(d["ease"], fallback: .inOut).at(x)
    }
}
