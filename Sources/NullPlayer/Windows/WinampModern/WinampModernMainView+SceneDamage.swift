import AppKit

/// A scene object whose drawing follows the playback clock.
struct ClockDrawnObject {
    enum Kind { case readout, seekBar }
    let object: WasabiObject
    /// Its box in the view, grown by two points for the edges.
    let rect: NSRect
    let kind: Kind
}

/// What a clock-driven object showed at its last repaint: a readout's text, or a seek bar's device pixel.
enum ClockShown: Equatable {
    case text(String)
    case pixel(Int)
}

/// What a clock tick asks of the window.
enum ClockRepaint: Equatable {
    case none
    case rects([NSRect])
    case whole
}

/// The two repaints that follow a change rather than a timer: the scene damage a script change
/// leaves (`sceneDidMutate` → `repaintSceneDamage`), and the playback clock's repaint of what it
/// draws. Their state is stored in `WinampModernMainView.swift`.
extension WinampModernMainView {
    // MARK: - Script changes

    /// A script moved, showed or hid something, or changed how `object` draws. Surfaces follow their
    /// holders and the animation clock is re-armed as after any graph change, but only what draws
    /// differently is repainted, not the window (B488): cPro's beat meter moves two bars 100 times a
    /// second, and repainting the whole player for each tick was most of the CPU the skin cost.
    ///
    /// What moved is the scene walk's damage. What `object` draws (a text, an image) is not in the
    /// walk, so its box is added. An `object` in another container is not in this scene, so no box
    /// is added here; the walk still runs, as it always has for a scene change.
    ///
    /// The repaint itself waits for `layout()`, once per turn: cPro's beat meter writes three
    /// attributes a tick, and taking the damage after each walked the scene three times.
    func sceneDidMutate(_ object: WasabiObject) {
        guard !isTornDown else { return }
        invalidateRectCaches()
        needsLayout = true
        scheduleGraphSettle(.animationClock)
        owesSceneDamage = true
        if owns(object) { redrawnObjects[ObjectIdentifier(object)] = object }
    }

    func repaintSceneDamage() {
        guard owesSceneDamage else { return }
        owesSceneDamage = false
        var damage = renderer.takeSceneDamage()
        for object in redrawnObjects.values { damage = damage.union(renderer.paintedBounds(of: object) ?? .null) }
        redrawnObjects.removeAll()
        if damage.isInfinite {
            needsDisplay = true
        } else if !damage.isNull {
            setNeedsDisplay(viewRect(fromSkin: damage).insetBy(dx: -2, dy: -2))
        }
    }

    /// Whether `object` is inside the container this view renders. Walks the retained graph's parent
    /// chain, which is cheap and is the only thing that distinguishes "not laid out yet in my scene"
    /// (repaint me) from "belongs to another window" (do not).
    func owns(_ object: WasabiObject) -> Bool {
        var node: WasabiObject? = object
        while let current = node {
            if current === renderer.container { return true }
            node = current.parent
        }
        return false
    }

    // MARK: - Playback clock

    /// Repaint what this scene draws from the playback clock. The other windows of a skin call this
    /// alone: the script posts and the playback-state check belong to the one view that drives the
    /// shared runtime (`drivesScripts`), and running them per window would deliver every
    /// `onPostedPosition` once per window.
    ///
    /// Only what the tick actually changed: a readout whose text moved on, a bar whose position
    /// crossed a device pixel. The clock calls this about 30 times a second, and a readout changes
    /// once a second — repainting on every call was a third of cPro's frames (B488).
    func repaintTimeDependentObjects() {
        switch takeClockRepaint() {
        case .none: return
        case .whole: needsDisplay = true
        case .rects(let rects): for rect in rects { setNeedsDisplay(rect) }
        }
    }

    /// What the clock's repaint has to do, given what each object showed at its last repaint; records
    /// what each shows now.
    ///
    /// An *empty* set means this scene has nothing the renderer draws from the clock, which is a real
    /// answer and not a classification failure: `display="time"`, a `seek` slider and a seek progress
    /// bar are the only things it draws from `host.currentTime`. A readout a *script* maintains (a
    /// bitmap-font clock filled with `setText`) repaints through `.graph` when the script writes it,
    /// which is the moment it actually changes.
    func takeClockRepaint() -> ClockRepaint {
        let played = host.duration > 0 ? min(max(host.currentTime / host.duration, 0), 1) : 0
        let pixels = window?.backingScaleFactor ?? 1
        var changed: [NSRect] = []
        for entry in clockDrawnObjects() {
            let shown: ClockShown
            switch entry.kind {
            case .readout: shown = .text(WasabiTextMetrics.content(of: entry.object, host: host))
            case .seekBar: shown = .pixel(Int(played * entry.rect.width * pixels))
            }
            guard paintedClock[entry.object.stableID] != shown else { continue }
            paintedClock[entry.object.stableID] = shown
            changed.append(entry.rect)
        }
        guard !changed.isEmpty else { return .none }
        // A scene with a great many moving parts is cheaper to repaint in one pass than piece by piece.
        return changed.count <= 24 ? .rects(changed) : .whole
    }

    /// The boxes of everything whose drawing follows the playback clock: an elapsed-time readout, a
    /// seek slider's thumb, a seek progress bar. Cached with the other rect scans.
    func clockDrawnObjects() -> [ClockDrawnObject] {
        if let clockDrawnCache { return clockDrawnCache }
        let drawn = renderer.sceneNodes().compactMap { node -> ClockDrawnObject? in
            let object = node.object
            let display = object.attributes["display"]?.lowercased()
            let action = object.attributes["action"]?.lowercased()
            let isReadout = object.tag.is(anyOf: [.text, .songticker])
            let follows: Bool
            if isReadout {
                follows = display == "time"
            } else if object.tag.is(.slider) {
                follows = action == "seek"
            } else if object.tag.is(.progressGrid) {
                // A `progressgrid` with no action of its own takes its value from the slider it is
                // paired with, so it has to be treated as a possible seek bar.
                follows = action == "seek" || action == nil
            } else {
                follows = false
            }
            guard follows else { return nil }
            return ClockDrawnObject(object: object, rect: viewRect(fromSkin: node.frame).insetBy(dx: -2, dy: -2),
                                    kind: isReadout ? .readout : .seekBar)
        }
        clockDrawnCache = drawn
        return drawn
    }
}
