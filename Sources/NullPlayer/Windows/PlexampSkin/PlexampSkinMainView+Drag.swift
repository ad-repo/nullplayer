import AppKit

/// A node with `drag` held by the pointer (language.md § *Drags*), as its handlers and the `drag` input tell it.
struct PlexampNodeDrag {
    let hit: PlexampSkinMainView.Hit
    let start: NSPoint
    /// Whether it has moved: a press alone seeks and plays nothing.
    var isMoved = false
    /// Where the pointer was over the last moments, for its speed.
    var trail: [(at: CGPoint, time: TimeInterval)]
    private static let trailTime: TimeInterval = 0.1

    init(_ hit: PlexampSkinMainView.Hit, at v: NSPoint) {
        self.hit = hit
        start = v
        trail = [(hit.skin(v), ProcessInfo.processInfo.systemUptime)]
    }

    mutating func move(to v: NSPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        isMoved = true
        trail.append((hit.skin(v), now))
        trail.removeAll { now - $0.time > Self.trailTime }
    }

    /// Points a second over the last moments; 0 for a pointer that has stopped.
    var velocity: PlexampValue {
        guard let a = trail.first, let b = trail.last, b.time > a.time,
              ProcessInfo.processInfo.systemUptime - b.time < Self.trailTime else { return .point(0, 0) }
        return .point((b.at.x - a.at.x) / (b.time - a.time), (b.at.y - a.at.y) / (b.time - a.time))
    }

    /// What the program reads with the pointer at `v`.
    func record(at v: NSPoint, node: PlexampValue) -> [String: PlexampValue] {
        let p = hit.skin(v), s = hit.skin(start), l = hit.local(v), f = hit.node.frame
        return ["held": .bool(true), "ended": .bool(false), "id": .int(hit.node.dragID ?? 0), "node": node,
                "pos": .point(p.x, p.y), "start": .point(s.x, s.y),
                "uv": .point((l.x - f.minX) / max(f.width, 1), (l.y - f.minY) / max(f.height, 1)), "velocity": velocity]
    }

    /// `drag.ended` is lit for the one frame after it is let go.
    static func clearEnd(_ machine: PlexampMachine) {
        guard case .record(var r) = machine.inputs["drag"], r["ended"]?.truth == true else { return }
        r["ended"] = .bool(false)
        machine.inputs["drag"] = .record(r)
    }

    /// A drag a shape change cancels is no longer held. Its release never comes, so `onRelease` does not run for it.
    static func cancel(_ machine: PlexampMachine) {
        guard case .record(var r) = machine.inputs["drag"] else { return }
        (r["held"], r["id"], r["node"]) = (.bool(false), .int(0), .node(-1))
        machine.inputs["drag"] = .record(r)
    }
}

extension PlexampSkinMainView {
    func holdNode(_ h: Hit, at v: NSPoint) {
        let d = PlexampNodeDrag(h, at: v)
        gesture = .drag(d)
        // A drag's open look closes while it is held; a look the skin set itself (other than an open hand) stays.
        switch h.node.cursor {
        case nil, "grab"?, "grabbing"?: NSCursor.closedHand.set()
        default: break
        }
        change { $0.machine.inputs["drag"] = .record(d.record(at: v, node: $0.published(h.node))) }
    }

    func moveNode(_ held: PlexampNodeDrag, to v: NSPoint) {
        var d = held
        d.move(to: v)
        gesture = .drag(d)
        change { [d] stage in
            let r = PlexampValue.record(d.record(at: v, node: stage.published(d.hit.node)))
            stage.machine.inputs["drag"] = r
            stage.machine.runHandler("onDrag", [r])
        }
    }

    /// Lets go: the player seeks where `dragSeek` has it and plays or pauses as `dragPlay` says, if it was moved.
    func releaseNode(_ d: PlexampNodeDrag, at v: NSPoint) {
        // The open hand a drag without a cursor of its own wears; any other cursor the skin gave it is back at once.
        switch d.hit.node.cursor {
        case nil, "grab"?, "grabbing"?: NSCursor.openHand.set()
        default: pointerCursor(at: v).set()
        }
        change { [host, weak self] stage in
            let seek = d.isMoved ? Self.number("dragSeek", d, stage) : nil, play = d.isMoved ? Self.number("dragPlay", d, stage) : nil
            var r = d.record(at: v, node: stage.published(d.hit.node))
            // No longer held, in the handler too (measured in Plexamp 5.1.0-beta.6).
            (r["held"], r["ended"], r["id"]) = (.bool(false), .bool(true), .int(0))
            stage.machine.inputs["drag"] = .record(r)
            stage.machine.runHandler("onRelease", [.record(r)])
            host.scrubPosition = nil
            if let seek, seek >= 0 { host.seek(toShare: min(1, seek)) }
            if let play, play >= 0 { self?.perform(play > 0 ? .play : .pause) }
        }
    }

    /// The node with `"axis": "x"` under a view point, whatever lies over or under it, as a drag would hold it (rotation and `dragMargin` too).
    func acrossDrag(at v: NSPoint) -> Hit? { dragHit(v, on: \.dragsAcross) }

    /// A sideways swipe of a trackpad drags a node with `"axis": "x"`, a point of the skin's for each it scrolls, until it has
    /// rested a moment; its first event only takes hold (measured in Plexamp 5.1.0-beta.6). False for any other scroll.
    func swipe(_ event: NSEvent, at v: NSPoint) -> Bool {
        let by = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 12
        if let swiped {
            guard case .drag(let d) = gesture else { endSwipe(); return false }
            self.swiped = (swiped.from, swiped.by + by, swiped.rest, swiped.scale)
            moveNode(d, to: NSPoint(x: swiped.from.x + (swiped.by + by) * swiped.scale, y: swiped.from.y))
        } else {
            guard case .idle = gesture, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY), let h = acrossDrag(at: v) else { return false }
            holdNode(h, at: v)
            swiped = (v, by, nil, shown?.layout.scale ?? 1)
        }
        swiped?.rest?.invalidate()
        let rest = Timer(timeInterval: 0.15, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.endSwipe() } }
        RunLoop.main.add(rest, forMode: .common)
        swiped?.rest = rest
        return true
    }

    /// Forgets a swipe without letting go of its node, for a skin worn mid-swipe: the drag is the old skin's, so no release is run on the new one.
    func dropSwipe() {
        swiped?.rest?.invalidate()
        swiped = nil
    }

    /// Lets go of the node a swipe has hold of.
    func endSwipe() {
        guard let swiped else { return }
        dropSwipe()
        guard case .drag(let d) = gesture else { return }
        gesture = .idle
        releaseNode(d, at: NSPoint(x: swiped.from.x + swiped.by * swiped.scale, y: swiped.from.y))
        drawFrame()
    }

    /// A held drag's `velocity` falls to 0 once the pointer has stopped, though no drag event comes to say so.
    func refreshHeldVelocity(_ stage: PlexampSkinStage) {
        guard case .drag(let d) = gesture, case .record(var r) = stage.machine.inputs["drag"] else { return }
        r["velocity"] = d.velocity
        stage.machine.inputs["drag"] = .record(r)
    }

    /// The place `dragSeek` names for the node held, shown as the position in the frame about to be drawn; below 0, the player's own.
    func showDragSeek(_ stage: PlexampSkinStage) {
        guard case .drag(let d) = gesture, d.isMoved, let share = Self.number("dragSeek", d, stage) else { return }
        host.scrubPosition = share < 0 ? nil : min(1, share)
    }

    private static func number(_ key: String, _ d: PlexampNodeDrag, _ stage: PlexampSkinStage) -> Double? {
        stage.renderer.bind(d.hit.node)
        return d.hit.node.node.number(key, machine: stage.machine)
    }
}
