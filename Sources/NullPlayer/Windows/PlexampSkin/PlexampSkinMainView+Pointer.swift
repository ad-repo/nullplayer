import AppKit

/// The Plexamp player's pointer: a press on a control, its drag (a seek, the volume, a dial, a queue row
/// swiped out or held to a new place), its release, the wheel and the right click. Every change of
/// `gesture` is made here, in one place per event.
extension PlexampSkinMainView {
    override func mouseDown(with event: NSEvent) {
        endSwipe()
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
        guard !shapeGrabs(event), let h = hit(viewPoint(event)) ?? queueRow(at: viewPoint(event)) else {
            pressShape(event)
            return
        }
        // A double click's second press on a list row that plays on press. Only a queue's rows do: the
        // first press played the row and the queue moved under the pointer, so this one would play another.
        let playsOnPress = h.node.queueIndex != nil
        if event.clickCount > 1, playsOnPress { return }
        let n = h.node, p = h.local(viewPoint(event))
        pressedAt = viewPoint(event)
        pressedTime = ProcessInfo.processInfo.systemUptime
        // Over a list it may yet be the list's: the way it goes says (`mouseDragged`).
        if h.isDrag, !(h.node.dragsAcross && browseList(at: pressedAt ?? .zero) != nil) {
            holdNode(h, at: pressedAt ?? .zero)
            drawFrame()
            return
        }
        if !n.isDisabled, n.type == "button" { sounds.play("sound", of: n.node) }
        switch n.type {
        // A disabled slider isn't dragged; a key is, if it sits on a dial or is a queue row's, and only its tap does nothing.
        case "seek" where n.isDisabled, "seekprint" where n.isDisabled:
            return
        case _ where n.node.scrollBarList != nil:
            let grip = n.thumbGrip(at: p)
            gesture = .scrollBar(h, grip: grip)
            pull(h, by: grip, to: viewPoint(event))
        case "seek", "seekprint":
            gesture = .seek(h)
            host.scrubPosition = share(p, in: n)
        case "volume" where n.node.properties["knob"] as? Bool == true:
            gesture = .knob(h, last: viewPoint(event), isTurning: false)
        case "volume":
            gesture = .volume(h)
            host.setVolume(share(p, in: n))
        case "dial":
            gesture = .dial(h, last: viewPoint(event), isTurning: false)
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
        case .scrollBar(let h, let grip):
            pull(h, by: grip, to: v)
        case .seek(let h):
            host.scrubPosition = share(h.local(v), in: h.node)
        case .volume(let h):
            host.setVolume(share(h.local(v), in: h.node))
        case .knob(let h, let last, let isTurning):
            guard isTurning || isDrag(to: v) else { break }
            if isTurning { host.setVolume(host.volume + Double((h.skin(last).y - h.skin(v).y) / Self.knobTravel)) }
            gesture = .knob(h, last: v, isTurning: true)
        case .dial(let h, let last, let isTurning):
            // The way to being a drag isn't turned (measured in Plexamp 5.1.0-beta.6).
            guard isTurning || isDrag(to: v) else { break }
            if isTurning { dragDial(h, from: last, to: v) }
            gesture = .dial(h, last: v, isTurning: true)
        case .key(let h) where h.dial != nil:
            // A drag from a key sitting on a dial turns the dial, as a tap on it reaches the key (skins.md: keys can sit on a ring).
            // So does one from a queue row on a dial, in place of the row's swipe.
            guard let dial = h.dial, isDrag(to: v) else { break }
            gesture = .dial(Hit(node: dial.node, skin: h.skin, local: dial.local), last: v, isTurning: true)
        case .key(let h):
            // Held a moment and then dragged, a row moves; dragged right to left, a row still to play is swiped
            // out of the queue (skins.md § *A play queue*). A party's host swipes only.
            // A list of lyrics or of the library scrolls from wherever in it the press was, a key too, by the drag's distance so far.
            if isDrag(to: v), let list = browseList(at: pressedAt ?? v) {
                if let from = pressedAt, abs(v.x - from.x) > abs(v.y - from.y), let across = acrossDrag(at: from) {
                    holdNode(across, at: from)
                    if case .drag(let d) = gesture { moveNode(d, to: v) }
                    break
                }
                browse(list, from: pressedAt ?? v, to: v)
                gesture = .browse(list, last: v)
                break
            }
            if h.node.isLyricRow { break }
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
        case .browse(let list, let last):
            browse(list, from: last, to: v)
            gesture = .browse(list, last: v)
        case .drag(let d):
            moveNode(d, to: v)
        case .hold(let index, _):
            guard let shown, let start = pressedAt else { break }
            let dy = (v.y - start.y) / shown.layout.scale
            gesture = .hold(index: index, y: Double(dy))
        }
        drawFrame()
    }

    /// Points a press must move before it is a drag rather than a tap. Not from the spec: the first move taken as one.
    private static let dragPoints: CGFloat = 3

    /// The skin's points a knob is dragged up for the whole of the volume, whatever its size (measured in Plexamp 5.1.0-beta.6).
    private static let knobTravel: CGFloat = 200

    /// Whether a press has moved far enough to be a drag rather than a tap.
    private func isDrag(to v: NSPoint) -> Bool { pressedAt.map { hypot(v.x - $0.x, v.y - $0.y) >= Self.dragPoints } ?? false }

    /// A dial dragged from one view point to another: its turn moves with the pointer, and each whole step does something. A
    /// strip's steps are in the skin's points however it is scaled (measured in Plexamp 5.1.0-beta.6).
    private func dragDial(_ h: Hit, from a: NSPoint, to b: NSPoint) {
        change { [weak self] stage in
            guard let self else { return }
            let machine = stage.machine, n = h.node, dial = PlexampDial(n.node), place = dial.motion == .ring ? h.local : h.skin
            let d = dial.steps(from: place(a), to: place(b), in: n.frame, machine: machine)
            machine.inputs["dialAt"] = .float(dial.at(h.local(b), in: n.frame))
            machine.inputs["dialTurn"] = .float(machine.inputs["dialTurn"].number + d)
            dialTurned += d
            let whole = dialTurned.rounded(.towardZero)
            dialTurned -= whole
            if whole != 0 { turn(dial, by: whole, machine, previews: true) }
        }
    }

    /// Turns a dial by whole steps and sounds them: its `soundEnd` where they come to an end, or its `sound`.
    // ponytail: a step pressed on past the end sounds the end again, not heard in Plexamp.
    private func turn(_ dial: PlexampDial, by steps: Double, _ machine: PlexampMachine, previews: Bool) {
        let isAtEnd = host.turnDial(dial, by: steps, machine, previews: previews)
        sounds.play(isAtEnd && dial.node.properties["soundEnd"] != nil ? "soundEnd" : "sound", of: dial.node)
    }

    override func mouseUp(with event: NSEvent) {
        let v = viewPoint(event)
        defer {
            gesture = .idle
            // In turn, as the steps are: some may still wait on a frame.
            change { [weak self] _ in self?.dialTurned = 0 }
            drawFrame()
        }
        if case .key(let h) = gesture, !h.node.isDisabled { sounds.play("soundUp", of: h.node.node) }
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
            // After the steps still waiting on a frame, which may be the first to preview.
            change { [host] _ in
                if let share = host.scrubPosition { host.seek(toShare: share) }
                host.scrubPosition = nil
            }
        case .drag(let d):
            releaseNode(d, at: v)
        case .key(let h) where h.node.frame.contains(h.local(v)):
            activate(h.node, at: h.local(v), viewPoint: v)
        default:
            break
        }
    }

    /// The list the pointer holds still, a scroll bar's or a shelf dragged by hand: it settles once let go, not while held.
    /// Nothing once no button is down, so a lost mouse-up can't keep a list loose.
    var heldList: String? {
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return nil }
        switch gesture {
        case .scrollBar(let h, _): return h.node.node.scrollBarList
        case .browse(let list, _): return list.node.shelf ?? list.node.libraryList
        default: return nil
        }
    }

    /// Lets go of a press whose control's screen has left, whatever took it away, so that the release does nothing. Only a
    /// screen's: a program may hide the very node it has dragged, and that drag goes on.
    func letGoPressOfScreenGone() {
        guard let node = gesture.pressedNode else { return }
        let key = PlexampRenderer.key(node)
        var isGone = false
        shown?.visitPlaced { n, _ in if n.outOfScreen, PlexampRenderer.key(n) == key { isGone = true } }
        guard isGone else { return }
        if case .drag = gesture { change { PlexampNodeDrag.cancel($0.machine) } }
        gesture = .idle
        host.scrubPosition = nil
    }

    /// A key let go over itself: its action, or its `onTap` for a node with a role.
    func activate(_ n: PlexampSceneNode, at p: CGPoint, viewPoint: NSPoint) {
        guard !n.isDisabled else { return }
        if PlexampRatingWidget.isOne(n) {
            if let star = PlexampRatingWidget.star(at: p, in: n.frame, scale: shown?.layout.scale ?? 1) { perform(.setRating(star * 2, .track)) }
            return
        }
        runOnTap(n)
        if let action = shown?.action(at: p, in: n) { return perform(action) }
        let written = n.type == "text" ? n.textAction : shown?.text("action", of: n) ?? ""
        // A tap on a line goes to it, and the list back to the music; so does a `play` key in one that isn't scrolled.
        if let lyric = n.lyric, written == "play" || written.isEmpty && n.isLyricRow {
            // A press that outlives its track goes nowhere: the line is another track's.
            if let at = lyric.seekTime(playing: host.currentTrackID) { host.seek(toSeconds: at) }
            change { $0.browsing = nil }
            return
        }
        if case .album(let list, let index, let id)? = n.source, host.related.perform(written, on: list, index, id: id) || host.library.perform(written, on: list, index, id: id) { return }
        guard let action = PlexampAction(key: written, queueIndex: n.queueIndex) else { return }
        switch action {
        case .flip, .set, .cycle: change { _ = $0.machine.change(action) }
        default: perform(action, menuAt: viewPoint)
        }
    }

    /// A key with `role: "button"` runs its `onTap`, with the key's middle wherever it was pressed (measured in Plexamp 5.1.0-beta.6).
    func runOnTap(_ n: PlexampSceneNode) {
        guard n.node.properties["role"] as? String == "button" else { return }
        change { stage in
            stage.machine.externals["item"] = n.entry ?? .void
            stage.machine.runHandler("onTap", [.record(["node": stage.published(n), "pos": .point(n.frame.midX, n.frame.midY)])])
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
        // Over a key on a dial too.
        let under = hit(v), dial = under?.node.type == "dial" ? under?.node : under?.dial?.node
        // A list of lyrics or of the library takes the wheel unless a volume key or a dial is under the pointer; looked up only then.
        let isLevel = under?.node.type == "volume" || dial != nil
        if !isLevel, swipe(event, at: v) { return drawFrame() }
        let list = isLevel ? nil : browseList(at: v)
        switch under?.node.type {
        case "volume":
            if step != 0 { host.setVolume(host.volume + step / 32) }
        case _ where dial != nil:
            // A sideways scroll steps as the dial's `reverse` says, an up and down one doesn't (measured in Plexamp 5.1.0-beta.6).
            let across = event.scrollingDeltaX, isAcross = abs(across) > abs(event.scrollingDeltaY)
            let turned = isAcross ? (across > 0 ? 1 : -1) * (dial?.node.properties["reverse"] as? Bool == true ? -1 : 1) : step
            if turned != 0, let dial { change { [weak self] in self?.turn(PlexampDial(dial.node), by: turned, $0.machine, previews: false) } }
        case _ where list != nil:
            // One that goes across takes no up and down (measured in Plexamp 5.1.0-beta.6).
            if let list {
                let delta = list.node.browsesAcross ? event.scrollingDeltaX : event.scrollingDeltaY
                browse(list, by: (event.hasPreciseScrollingDeltas ? delta : delta * 12) / shown.layout.scale)
            }
        default:
            let delta = (event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12) / shown.layout.scale
            scroll(by: delta, at: v, pulls: event.hasPreciseScrollingDeltas,
                   volumeSteps: event.hasPreciseScrollingDeltas ? 0 : Int(step))
        }
        drawFrame()
    }

    private func browse(_ list: PlexampSceneNode, by delta: CGFloat) { change { $0.browse(list, by: delta) } }

    /// Drags a list, along the way it goes, from one view point to another.
    private func browse(_ list: PlexampSceneNode, from a: NSPoint, to b: NSPoint) {
        browse(list, by: (list.node.browsesAcross ? b.x - a.x : b.y - a.y) / (shown?.layout.scale ?? 1))
    }

    /// Puts a scroll bar's list where its thumb is held.
    private func pull(_ h: Hit, by grip: CGFloat, to v: NSPoint) {
        let share = h.node.scrollShare(at: h.local(v), grip: grip)
        change { $0.browse(track: h.node, toShare: share) }
    }

    /// Two fingers on a node with `pinch` (language.md § *Two fingers*): `onPinch` as they move, `onPinchEnd` when let go.
    override func magnify(with event: NSEvent) {
        let now = event.timestamp
        if event.phase == .began {
            pinch = hit(viewPoint(event), on: { !$0.isOutOfReach && $0.node.properties["pinch"] as? Bool == true }).map { ($0, 1, now) }
        }
        guard let (h, before, at) = pinch else { return }
        let step = max(0.01, 1 + Double(event.magnification)), scale = before * step, p = h.skin(viewPoint(event))
        let isOver = event.phase == .ended || event.phase == .cancelled
        pinch = isOver ? nil : (h, scale, now)
        change { stage in
            stage.machine.runHandler(isOver ? "onPinchEnd" : "onPinch", [.record([
                "scale": .float(scale), "step": .float(step), "velocity": .float(now > at ? (scale - before) / (now - at) : 0),
                "pos": .point(p.x, p.y), "node": stage.published(h.node)])])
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
