import AppKit

/// The Plexamp player's pointer: a press on a control, its drag (a seek, the volume, a dial, a queue row
/// swiped out or held to a new place), its release, the wheel and the right click. Every change of
/// `gesture` is made here, in one place per event.
extension PlexampSkinMainView {
    override func mouseDown(with event: NSEvent) {
        takeGrip(event)
        if shape.takesDrags, event.modifierFlags.contains(.command) {
            window?.performDrag(with: event)
            return
        }
        if let sides = sides(under: event) {
            resize(by: sides, from: event)
            return
        }
        // The host's round close button (`PlexampSkinStage.hostCloseRect`) does what a skin's `close` key does.
        if let r = shown?.hostCloseRect, r.contains(viewPoint(event)) {
            perform(.close)
            return
        }
        guard !shapeGrabs(event), let h = hit(viewPoint(event)) else {
            pressShape(event)
            return
        }
        // A double click's second press on a list row that plays on press. Only a queue's rows carry an entry
        // (`PlexampScene.entries`: a list of any other `of` is empty, so NullPlayer's Related lists have none): the
        // first press played the row and the queue moved under the pointer, so this one would play another.
        let playsOnPress = h.node.entry != nil
        if event.clickCount > 1, playsOnPress { return }
        let n = h.node, p = h.local(viewPoint(event))
        pressedAt = viewPoint(event)
        pressedTime = ProcessInfo.processInfo.systemUptime
        switch n.type {
        case "seek", "seekprint":
            gesture = .seek(h)
            host.scrubPosition = share(p, in: n)
        case "volume":
            gesture = .volume(h)
            host.setVolume(share(p, in: n))
        case "dial":
            gesture = .dial(h, last: p, isTurning: false)
        default:
            gesture = .key(h)
        }
        drawFrame()
    }

    override func mouseDragged(with event: NSEvent) {
        let v = viewPoint(event)
        switch gesture {
        case .idle:
            break
        case .shape:
            dragShape(event)
        case .seek(let h):
            host.scrubPosition = share(h.local(v), in: h.node)
        case .volume(let h):
            host.setVolume(share(h.local(v), in: h.node))
        case .dial(let h, let last, let isTurning):
            // The way to being a drag isn't turned (measured in Plexamp 5.1.0-beta.6).
            guard isTurning || isDrag(to: v) else { break }
            let p = h.local(v)
            if isTurning { dragDial(h.node, from: last, to: p) } else { dialTurned = 0 }
            gesture = .dial(h, last: p, isTurning: true)
        case .key(let h) where h.dial != nil:
            guard let dial = h.dial, isDrag(to: v) else { break }
            dialTurned = 0
            gesture = .dial(Hit(node: dial, local: h.local), last: h.local(v), isTurning: true)
        case .key(let h):
            // Held a moment and then dragged, a row moves; dragged right to left, a row still to play is swiped
            // out of the queue (skins.md § *A play queue*). A party's host swipes only.
            guard let shown, let index = h.node.queueIndex, let start = pressedAt else { break }
            let s = shown.layout.scale
            let dx = (v.x - start.x) / s, dy = (v.y - start.y) / s
            if ProcessInfo.processInfo.systemUptime - pressedTime >= Self.holdToMove, abs(dy) > 4 {
                gesture = .hold(index: index, y: Double(dy))
            } else if dx < -6, abs(dx) > abs(dy) * 1.5, index > WindowManager.shared.audioEngine.currentIndex {
                gesture = .swipe(index: index, x: Double(min(0, dx)), width: Double(rowFrame(index)?.width ?? h.node.frame.width))
            }
        case .swipe(let index, _, let width):
            guard let shown, let start = pressedAt,
                  index > WindowManager.shared.audioEngine.currentIndex else { break }
            let dx = (v.x - start.x) / shown.layout.scale
            gesture = .swipe(index: index, x: Double(min(0, dx)), width: width)
        case .hold(let index, _):
            guard let shown, let start = pressedAt else { break }
            let dy = (v.y - start.y) / shown.layout.scale
            gesture = .hold(index: index, y: Double(dy))
        }
        drawFrame()
    }

    /// Whether a press has moved far enough to be a drag rather than a tap.
    private func isDrag(to v: NSPoint) -> Bool { pressedAt.map { hypot(v.x - $0.x, v.y - $0.y) >= 3 } ?? false }

    /// A dial dragged from one of its points to another: its turn moves with the pointer, and each whole step does something.
    private func dragDial(_ n: PlexampSceneNode, from a: CGPoint, to b: CGPoint) {
        change { [weak self] stage in
            guard let self else { return }
            let machine = stage.machine
            let d = PlexampDial(n.node).steps(from: a, to: b, in: n.frame, machine: machine)
            machine.inputs["dialAt"] = .float(PlexampDial(n.node).at(b, in: n.frame))
            machine.inputs["dialTurn"] = .float(machine.inputs["dialTurn"].number + d)
            dialTurned += d
            let whole = dialTurned.rounded(.towardZero)
            dialTurned -= whole
            if whole != 0 { step(PlexampDial(n.node), by: whole, machine, previews: true) }
        }
    }

    /// A dial turned a whole step by the wheel or VoiceOver.
    func turnDial(_ n: PlexampSceneNode, by steps: Double) {
        change { [weak self] stage in
            let machine = stage.machine
            machine.inputs["dialTurn"] = .float(machine.inputs["dialTurn"].number + steps)
            self?.step(PlexampDial(n.node), by: steps, machine, previews: false)
        }
    }

    /// Whole steps of a dial: the volume a 32nd each, the position 2 s, the rating a star, a variable one. `previews`: the
    /// position only shows, and is sought as the dial is let go.
    private func step(_ dial: PlexampDial, by steps: Double, _ machine: PlexampMachine, previews: Bool) {
        machine.inputs["dialTick"] = .float(1)
        machine.inputs["dialDir"] = .float(steps > 0 ? 1 : -1)
        let target = dial.target(machine)
        switch target {
        case "volume": host.setVolume(host.volume + steps / 32)
        case "rate": host.stepRating(by: Int(steps))
        case "seek":
            let duration = machine.inputs["duration"].number
            guard duration > 0 else { return }
            let share = min(1, max(0, (host.scrubPosition ?? machine.inputs["position"].number / duration) + steps * 2 / duration))
            if previews { host.scrubPosition = share } else { host.seek(toShare: share) }
        default:
            guard target.hasPrefix("var:") else { return }
            let name = String(target.dropFirst(4)), low = dial.node.number("min", machine: machine), high = dial.node.number("max", machine: machine)
            machine[name] = .float(min(high ?? .infinity, max(low ?? -.infinity, machine[name].number + steps)))
        }
    }

    override func mouseUp(with event: NSEvent) {
        let v = viewPoint(event)
        defer {
            gesture = .idle
            drawFrame()
        }
        switch gesture {
        case .shape:
            releaseShape(event)
        case .hold(let index, let y):
            // Its new place: as many rows on as the drag went, by the row's own height.
            let rowHeight = rowFrame(index)?.height ?? 1
            let target = index + Int((y / Double(max(rowHeight, 1))).rounded())
            let engine = WindowManager.shared.audioEngine
            let to = min(max(0, target), engine.playlist.count - 1)
            if to != index { engine.moveTrack(from: index, to: to) }
        case .swipe(let index, let x, let width):
            if x / max(width, 1) <= -PlexampSkinContent.swipeArms {
                PlaylistMenuBuilder.removeTracks(at: [index])
            }
        case .seek(let h):
            host.seek(toShare: share(h.local(v), in: h.node))
            host.scrubPosition = nil
        case .dial:
            // After the steps still waiting on a frame.
            change { [host] _ in
                if let share = host.scrubPosition { host.seek(toShare: share) }
                host.scrubPosition = nil
            }
        case .key(let h) where h.node.frame.contains(h.local(v)):
            activate(h.node, at: h.local(v), viewPoint: v)
        default:
            break
        }
    }

    /// A key let go over itself: its action, or its `onTap` for a node with a role.
    func activate(_ n: PlexampSceneNode, at p: CGPoint, viewPoint: NSPoint) {
        if PlexampRatingWidget.isOne(n) {
            if let star = PlexampRatingWidget.star(at: p, in: n.frame) { perform(.setRating(star * 2)) }
            return
        }
        if n.node.properties["role"] as? String == "button" {
            change { stage in
                stage.machine.externals["item"] = n.entry ?? .void
                let node = (n.node.properties["as"] as? String).flatMap { stage.publishedNodes()[$0] } ?? .node(-1)
                stage.machine.runHandler("onTap", [.record(["node": node, "pos": .vector(SIMD4(Double(p.x), Double(p.y), 0, 0), 2)])])
            }
        }
        let written = n.type == "text" ? n.textAction : shown?.text("action", of: n) ?? ""
        guard let action = PlexampAction(key: written, queueIndex: n.queueIndex) else { return }
        switch action {
        case .flip, .set, .cycle: change { _ = $0.machine.change(action) }
        default: perform(action, menuAt: viewPoint)
        }
    }

    /// Does one of the player's actions, a menu it opens at `point`.
    func perform(_ action: PlexampAction, menuAt point: NSPoint = .zero) {
        host.perform(action, menuAt: { menu in
            if let menu { menu.popUp(positioning: nil, at: shownPoint(point), in: self) } else { onMenu?(shownPoint(point)) }
        }, queue: toggleQueue)
    }

    /// A right-click on a queue row opens NullPlayer's playlist menu for it; anywhere else the skin's menu.
    override func rightMouseDown(with event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil)
        if let row = hit(viewPoint(event))?.node.queueIndex, WindowManager.shared.audioEngine.playlist.indices.contains(row) {
            queueMenu.menu(row: row).popUp(positioning: nil, at: at, in: self)
            return
        }
        onMenu?(at)
    }

    override func scrollWheel(with event: NSEvent) {
        let v = viewPoint(event)
        guard let shown else { return }
        // Up is louder whether or not natural scrolling is on, as in `ScrollWheelStepper`.
        let up = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
        let step: Double = up > 0 ? 1 : up < 0 ? -1 : 0
        switch hit(v).map({ ($0.node, $0.node.type) }) {
        case (let dial, "dial")?:
            if step != 0 { turnDial(dial, by: step) }
        case (_, "volume")?:
            if step != 0 { host.setVolume(host.volume + step / 32) }
        default:
            let delta = (event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12) / shown.layout.scale
            scroll(by: delta, at: v, pulls: event.hasPreciseScrollingDeltas,
                   volumeSteps: event.hasPreciseScrollingDeltas ? 0 : Int(step))
        }
        drawFrame()
    }

    /// Scrolls what is under `v`: the queue's column, or the page into the queue below. A trackpad (`pulls`) going past
    /// either end rubber-bands the player. A mouse wheel where nothing scrolls is the volume, 5% a step.
    private func scroll(by delta: CGFloat, at v: NSPoint, pulls: Bool, volumeSteps: Int) {
        change { [weak self] stage in
            // Pulled down past the player's top (skins.md § `bleed`), or pushed up past the end of its queue below.
            let overPlayer = stage.layout?.column.map { !$0.contains(v) } ?? true
            let down = overPlayer && stage.scroll <= 0 && (delta > 0 || stage.pull > 0)
            let up = stage.layout?.column == nil && stage.atPageEnd && (delta < 0 || stage.pull < 0)
            if pulls, down || up {
                let pull = stage.pull + delta * 0.5
                stage.pull = down ? min(160, max(0, pull)) : max(-160, min(0, pull))
                self?.pulledAt = ProcessInfo.processInfo.systemUptime
            } else if let column = stage.layout?.column {
                // Beside the player only the column's rows scroll.
                guard column.contains(v) else { return MainWindowKeys.stepVolume(volumeSteps) }
                stage.columnScroll -= delta
                stage.columnScrolledAt = Date()
            } else if stage.hasBelow {
                stage.scroll -= delta
            } else {
                MainWindowKeys.stepVolume(volumeSteps)
            }
        }
    }
}
