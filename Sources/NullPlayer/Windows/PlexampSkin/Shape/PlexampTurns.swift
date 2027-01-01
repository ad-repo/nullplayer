import AppKit

/// A shape being turned, folded or taken apart, between the skin's frames: a slow skin's take longer than a tick, and the shape
/// has to follow the hand at every one. The skin goes on at its own pace, and the shape is drawn with it as last painted.
final class PlexampTurns {
    /// The skin in the frame last in.
    var planes: PlexampPlanes?
    /// Whether the shape has moved on since the frame being drawn began: that one's picture is then not shown.
    var isAhead = false
    /// Counts each change of skin or shape, a same-name reload included: a turn that was started before one is not shown after it.
    private(set) var generation = 0
    fileprivate var inFlight = false
    fileprivate let queue = DispatchQueue(label: "NullPlayer.PlexampTurns", qos: .userInteractive)
    fileprivate let state = PlexampFrameState(log: "PLEXAMP_TURN")

    /// The skin or the shape has changed: the skin's planes are gone, and so is any turn still under way.
    func changed() {
        planes = nil
        generation += 1
    }
}

extension PlexampSkinMainView {
    /// Draws the shape alone while the skin's frame is still being drawn, if it has moved. Nothing here reads the stage, which is that frame's.
    func drawTurn() {
        guard shape.takesDrags, !turns.inFlight, !inLiveResize, pictureSize == bounds.size, let motion, let planes = turns.planes, shown != nil else { return }
        let isStill = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let moment = PlexampShapeMoment(elapsed: sinceMoved(), aspect: skin?.faceAspect ?? PlexampSkin.plainAspect, isStill: isStill)
        let meshes = motion.meshes(player: playerSize, moment)
        // The cover is only painted where it shows.
        guard meshes != shown?.meshes, planes[.cover] != nil || !meshes.contains(where: { $0.plane == .cover }) else { return }
        if fittedMeshes != nil { unfitWindow() }
        let turns = turns, size = bounds.size, flat = flatSize, shape = shape, name = skin?.name, generation = turns.generation
        let pixelRatio = Self.pixelRatio(backing: Double(window?.backingScaleFactor ?? 2), resizing: false)
        turns.inFlight = true
        turns.queue.async { [weak self] in
            let started = CFAbsoluteTimeGetCurrent()
            let surface = turns.state.surface(planes, on: meshes, player: flat, window: size, pixelRatio: pixelRatio)
            turns.state.log.note(CFAbsoluteTimeGetCurrent() - started, dropped: surface == nil)
            DispatchQueue.main.async {
                turns.inFlight = false
                guard let self, let surface, turns.generation == generation, self.shape == shape, self.skin?.name == name, self.pictureSize == size, self.bounds.size == size else { return }
                self.show(surface, turnedTo: meshes)
            }
        }
    }

    private func show(_ surface: IOSurface, turnedTo meshes: [PlexampShapeMesh]) {
        turns.isAhead = true
        isShapeStill = false
        if !shape.drawsShadow { hideMovingShadow() }
        shown?.meshes = meshes
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = surface
        shownSurface = surface
        CATransaction.commit()
    }
}
