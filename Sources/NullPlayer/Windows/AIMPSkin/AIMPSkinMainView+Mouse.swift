import AppKit
import Carbon.HIToolbox

extension AIMPSkinMainView {
    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Only our own: AppKit's tooltip regions are tracking areas too, and removing them all
        // left the skin without tooltips.
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard press.target == nil else { return }
        resizeCursor.update(sizingCursor(atWindowPoint: event.locationInWindow))
        let point = canvasPoint(event)
        interaction.hovered = inputFrame?.target(at: point)?.control
        pointerMoved(to: point)
        runMouseHandlers(at: point)
        // A control's hint, else the playing track: AIMP shows both on hover, and skins like
        // Cassette-3D have no title display of their own. Over a key, only the key's: the track
        // over a key with none of its own read as what the key does. Drawn by the view, not
        // AppKit's tooltips, which only show while the app is active.
        let onKey = inputFrame?.target(at: point).map { !$0.kind.movesWindow } ?? false
        let track = onKey ? "" : [host.player.artist, host.player.title].filter { !$0.isEmpty }.joined(separator: " – ")
        let tip = isInside(convert(event.locationInWindow, from: nil)) ? inputFrame?.hint(at: point) ?? track : ""
        hoverTip.point(at: tip, screenPoint: window.map { $0.convertPoint(toScreen: event.locationInWindow) } ?? .zero)
    }

    override func mouseEntered(with event: NSEvent) {
        delegate?.skinView(self, pointerIsInside: true)
    }

    override func mouseExited(with event: NSEvent) {
        delegate?.skinView(self, pointerIsInside: false)
        if sizing.drag == nil { resizeCursor.exit() }
        hoverTip.point(at: "", screenPoint: .zero)
        runMouseHandlers(at: nil)
        pointerMoved(to: nil)
        if press.target == nil { interaction.hovered = nil }
    }

    override func mouseDown(with event: NSEvent) {
        hoverTip.point(at: "", screenPoint: .zero)
        if let edges = sizingEdges(atWindowPoint: event.locationInWindow) {
            sizing.drag = (NSEvent.mouseLocation, sizing.canvas, edges.right, edges.bottom)
            return
        }
        guard isInside(convert(event.locationInWindow, from: nil)) else { return }
        let pressed = inputFrame?.target(at: canvasPoint(event))
        // A double click alone, not the third press of a triple one: opening replaces the queue.
        if case .playlistTab(let id?, let scroll)? = pressed?.kind, event.clickCount == 2 {
            runtime?.openPlaylist(id, from: scroll)
            return
        }
        guard let target = pressed, !target.kind.movesWindow else { return drag.begin(event) }
        // Before the press begins, so nothing drags what it reset: the first click moved the slider there.
        // Returning without a press also makes `mouseUp` ignore the release (`press.end()` is nil): keep it so.
        if event.clickCount == 2, resetEffect(target) { return }
        let under = target.kind.passesDragsThrough ? draggable(at: canvasPoint(event)) : nil
        press.begin(target, under: under.map { ($0, event.locationInWindow) })
        interaction.pressed = target.control
        if let long = target.longClick {
            press.hold(repeats: false) { [weak self] in self?.runtime?.setCounter(long.counter, to: long.value) }
        } else if let hold = target.holdAction {
            press.hold(repeats: true) { [weak self] in self?.runtime?.perform(.action(hold)) }
        }
        pressDown(target, with: event)
        // A held key's handler runs as the button goes down, its `up` as it comes up (Soot's
        // `SbtnOnDown` and `SbtnOnUp`). A press the down handler does nothing with (the Onkyos'
        // remote-control panels, whose window NullPlayer lacks) moves the window, as a press on bare
        // skin does. The handler runs off the main thread, so the press is the key's until it
        // answers. Not a key that acts as it comes up: its release must run however the two answers land.
        if case .hold(let down, let up) = target.kind {
            let point = canvasPoint(event)
            let arguments = ["X": Double(point.x - target.rect.minX), "Y": Double(point.y - target.rect.minY)]
            let serial = press.serial
            let unpaired = up == nil && target.releaseHandler == nil
            runtime?.runHandler(down, sender: target.name, arguments: arguments) { [weak self] didSomething in
                guard unpaired, let self, !didSomething, self.press.serial == serial,
                      self.press.target?.control == target.control else { return }
                _ = self.press.end()
                self.interaction.pressed = nil
                self.drag.begin(event)
            }
        }
    }

    /// A double click on the slider or knob of an effect, speed or pitch puts it back to its default, whatever
    /// the skin (#1299): where the skin's own right click sets it, if it does, else `AIMPSkinProvider.effectDefault`.
    /// False for any other target: volume, balance, the position and the equalizer keep what the clicks set.
    private func resetEffect(_ target: AIMPSkinTarget) -> Bool {
        switch target.kind {
        case .slider(let provider?, _), .knob(let provider?):
            guard let value = provider.effectDefault else { return false }
            if !resetAsRightClick(target) { move(target, to: value) }
            return true
        default: return false
        }
    }

    /// Sets what the skin has a right click on `target` set, a value or a counter's position; false when it sets none.
    private func resetAsRightClick(_ target: AIMPSkinTarget) -> Bool {
        switch target.rightClick {
        case .counter(let name, let step)?:
            guard let position = step.position else { return false }
            runtime?.setCounter(name, to: position)
        case .setValue(let provider, let value)?: runtime?.perform(.set(provider, value))
        default: return false
        }
        return true
    }

    /// What a target does as the button goes down: a drag starts, a list row is chosen, the search
    /// box opens. A key acts when the button comes up over it (`activate`).
    private func pressDown(_ target: AIMPSkinTarget, with event: NSEvent) {
        switch target.kind {
        case .slider, .seek: slide(target, to: fraction(target, at: event))
        case .knob(let provider): press.knobStart = (event.locationInWindow, knobValue(provider))
        case .pick: pick(target, at: canvasPoint(event))
        case .playlist:
            // A click selects a row, Shift a range from the anchor, Command one more or one less; a
            // second click plays it.
            guard let index = playlistIndex(target, at: canvasPoint(event)) else { break }
            skinState.lists.select(index, extending: event.modifierFlags.contains(.shift),
                                   toggling: event.modifierFlags.contains(.command),
                                   shown: host.playlistIndices(matching: skinState.lists.playlistSearch))
            if event.clickCount >= 2 { runtime?.perform(.playRow(index)) }
        case .playlistScroll: scrollPlaylist(target, to: canvasPoint(event))
        case .viewScroll: scrollView(target, to: canvasPoint(event))
        case .search(let list, let indent): search.begin(list, in: target.rect, indent: indent)
        default: break
        }
    }

    /// The track under `point` in the skin's playlist, through the quick search.
    func playlistIndex(_ target: AIMPSkinTarget, at point: CGPoint) -> Int? {
        // Only against the rows the user saw: a playlist or search that changed since they were drawn
        // would put another track under the same row (a double click on A playing B). A change made
        // but not yet brought in (a reverse, refreshed a turn later) is brought in first, so the
        // frame drawn before it reads as stale.
        delegate?.playlistCommands.refreshRows?()
        guard case .playlist(let rows) = target.kind, rows.generation == host.player.playlist.generation,
              rows.search == skinState.lists.playlistSearch, let row = rows.row(at: point.y - target.rect.minY) else { return nil }
        let shown = host.playlistIndices(matching: skinState.lists.playlistSearch)
        return shown.indices.contains(row) ? shown[row] : nil
    }

    /// The playlist's thumb to the pointer: its middle there, the rows following.
    func scrollPlaylist(_ target: AIMPSkinTarget, to point: CGPoint) {
        guard case .playlistScroll(let maxTop, let thumb) = target.kind, maxTop > 0 else { return }
        skinState.lists.playlistTop = Int((Self.thumbShare(target.rect, thumb: thumb, at: point) * CGFloat(maxTop)).rounded())
    }

    /// The playlist `rows` further down (up where negative), its top row no further than `maxTop`.
    func scrollPlaylist(by rows: Int, maxTop: Int) {
        skinState.lists.playlistTop = min(max(0, min(skinState.lists.playlistTop, maxTop) + rows), maxTop)
    }

    /// A scroll view's thumb to the pointer: its middle there, the view following.
    func scrollView(_ target: AIMPSkinTarget, to point: CGPoint) {
        guard case .viewScroll(let view, let maxTop, let thumb) = target.kind, thumb > 0, maxTop > 0 else { return }
        skinState.script[view].scrollTop = Double((Self.thumbShare(target.rect, thumb: thumb, at: point) * maxTop).rounded())
    }

    /// How far along a bar's `rect` a thumb `thumb` long sits with its middle at `point`: 0 at the
    /// top, 1 at the foot.
    private static func thumbShare(_ rect: CGRect, thumb: CGFloat, at point: CGPoint) -> CGFloat {
        min(1, max(0, (point.y - rect.minY - thumb / 2) / max(1, rect.height - thumb)))
    }

    /// The wheel scrolls the skin's own playlist under the pointer, three rows a notch.
    override func scrollWheel(with event: NSEvent) {
        let target = inputFrame?.targets.last(where: { $0.isInSight(at: canvasPoint(event)) })
        let lists = skinState.lists
        let rows = event.hasPreciseScrollingDeltas ? -event.scrollingDeltaY / 12 : -event.scrollingDeltaY * 3
        /// The whole rows the wheel moves: a trackpad's fractions of a row add up across its events
        /// (each of a slow swipe is less than one); a notched wheel's three rows a notch as they come.
        func wholeRows(_ rows: CGFloat) -> Int {
            guard event.hasPreciseScrollingDeltas else { return Int(rows.rounded()) }
            if event.phase == .began { playlistWheelRemainder = 0 }
            playlistWheelRemainder += rows
            let whole = Int(playlistWheelRemainder)
            playlistWheelRemainder -= CGFloat(whole)
            return whole
        }
        // Over the skin's playlist or its scroll bar: its rows, no further than the last row at the
        // foot of the list, as the renderer stops there.
        let maxTop: Int?
        switch target?.kind {
        case .playlist(let rows): maxTop = max(0, host.playlistIndices(matching: lists.playlistSearch).count - rows.visible)
        case .playlistScroll(let top, _), .playlistStep(_, let top): maxTop = top
        default: maxTop = nil
        }
        if let maxTop {
            let step = wholeRows(rows)
            guard step != 0 else { return }
            scrollPlaylist(by: step, maxTop: maxTop)
            return
        }
        // Over the playlist tabs or the bare row beside them, where some are out of view: a tab a notch,
        // more where the wheel is spun fast, or one for 30 points of a trackpad's swipe, along the row or
        // up and down. AIMP's wheel turns to the next playlist there, which here would replace the queue.
        if case .playlistTab(_, let scroll)? = target?.kind, scroll.maxTop > 0 {
            let x = event.scrollingDeltaX, y = event.scrollingDeltaY, delta = abs(x) > abs(y) ? -x : -y
            let tabs = event.hasPreciseScrollingDeltas ? wholeRows(delta / 30) : Int(delta.rounded(.awayFromZero))
            if tabs != 0 { runtime?.scrollPlaylistTabs(scroll, by: tabs) }
            return
        }
        // Over a scroll view, even over a key in it, the wheel scrolls the view: 40 px a notch, or
        // the trackpad's own distance.
        let point = canvasPoint(event)
        if let view = inputFrame?.targets.last(where: { target in
            if case .viewScroll = target.kind { return target.isInSight(at: point) } else { return false }
        }), case .viewScroll(let name, let maxTop, _) = view.kind {
            let distance = event.hasPreciseScrollingDeltas ? -event.scrollingDeltaY : -event.scrollingDeltaY * 40
            // Kept fractional, so a slow trackpad swipe's sub-pixel moves add up; the layout
            // places the view at the whole pixel (`AIMPSkinLayout`).
            let top = CGFloat(skinState.script[name].scrollTop ?? 0)
            skinState.script[name].scrollTop = Double(min(max(0, top + distance), maxTop))
            return
        }
        let steps = wheelStepper.steps(for: event)
        if steps != 0 { wheel(over: target, steps: steps) }
    }

    /// The wheel `steps` notches up (positive) or down over `target`: a control turns; anywhere else
    /// on the main form steps the volume, as in AIMP and NullPlayer's classic skins; a companion's
    /// bare face does nothing. (`AIMPRenderDumpTests`' `AIMP_RENDER_WHEEL` calls this.)
    func wheel(over target: AIMPSkinTarget?, steps: Int) {
        if let target, turn(target, by: steps) { return }
        guard formName == nil else { return }
        runtime?.perform(.set(.volume, min(1, max(0, host.player.volume + Double(steps) * 0.05))))
    }

    /// The wheel over a control, `steps` notches up (positive) or down; false when it takes none.
    /// Steps match NullPlayer's classic skins: volume 5%, balance 10% of its swing, an equalizer
    /// band 1 dB, the seek bar 5 seconds; a skin counter moves a position a notch, by the skin's
    /// own `ScrollDelta` expression where it has one (Denon DR-F8's MONITOR).
    func turn(_ target: AIMPSkinTarget, by steps: Int) -> Bool {
        switch target.wheel ?? target.kind {
        case .slider(let provider, _), .knob(let provider):
            if let counter = counter(of: provider) {
                runtime?.moveCounter(counter.name, by: steps)
                return true
            }
            // A notch is a dB on the equalizer's 24-dB scale, else a twentieth.
            let step: Double
            switch provider {
            case .preamp?, .equalizerBand?: step = 1.0 / 24
            default: step = 0.05
            }
            move(target, to: min(1, max(0, host.player.value(for: provider) + Double(steps) * step)))
            return true
        case .seek:
            guard host.player.durationSeconds > 0 else { return true }
            move(target, to: min(1, max(0, host.player.position + Double(steps * 5) / Double(host.player.durationSeconds))))
            return true
        case .counter(let name, let step):
            guard let flow = runtime?.flow else { return false }
            switch step.wheel {
            case .scrollDelta: runtime?.stepCounter(name, by: step, notches: steps)
            case .next:
                // A click-stepped selector (Akai CS-F33's TAPE SELECTOR) stops at its ends.
                guard flow.skin.index.counterModule(name) != nil else { return false }
                runtime?.moveCounter(name, by: steps)
            case .none: return false
            }
            return true
        case .page(let group, let step):
            // A selector over a tabbed group (Pioneer's TAPE switch) steps a page a notch, to its ends.
            guard step.wheel == .next, let runtime else { return false }
            return runtime.stepPage(group, by: steps)
        default:
            return false
        }
    }

    /// A control's pointer handlers, as one event: `OnMouseEnter` as the pointer comes over it,
    /// `OnMouseMove` with its place in the control as `X` and `Y`, `OnMouseLeave` as it goes, or as
    /// it is no longer drawn (a page turned away under the pointer). Nil: the pointer left the window.
    func runMouseHandlers(at point: CGPoint?) {
        guard let runtime else { return }
        runtime.asOneEvent {
            let drawn = inputFrame?.mouseHandlers ?? []
            let names = Set(drawn.map(\.name))
            for (name, leave) in pointerOverHandlers where !names.contains(name) {
                pointerOverHandlers[name] = nil
                if let leave { runtime.runHandler(leave, sender: name, byUser: false) }
            }
            for handlers in drawn {
                let inside = point.map(handlers.contains) ?? false, was = pointerOverHandlers.keys.contains(handlers.name)
                if inside { pointerOverHandlers[handlers.name] = .some(handlers.leave) }
                if inside, !was {
                    if let enter = handlers.enter { runtime.runHandler(enter, sender: handlers.name, byUser: false) }
                }
                if inside, let move = handlers.move, let point {
                    runtime.runHandler(move, sender: handlers.name,
                                       arguments: ["X": Double(point.x - handlers.rect.minX), "Y": Double(point.y - handlers.rect.minY)],
                                       byUser: false)
                }
                if !inside, was {
                    pointerOverHandlers[handlers.name] = nil
                    if let leave = handlers.leave { runtime.runHandler(leave, sender: handlers.name, byUser: false) }
                }
            }
        }
    }

    /// A frame drawn under a resting pointer: a control the pointer was over that the frame no longer
    /// draws there (a page turned away) has its pointer left, as AppKit sends no move when what is
    /// under a still pointer changes. Entering and moving wait for the pointer to move.
    func leaveMouseHandlersNoLongerUnderPointer() {
        guard !pointerOverHandlers.isEmpty, let runtime else { return }
        var point: CGPoint?
        if case .at(let at) = pointer { point = at }
        let drawn = inputFrame?.mouseHandlers ?? []
        let gone = pointerOverHandlers.filter { name, _ in
            !drawn.contains { $0.name == name && point.map($0.contains) == true }
        }
        guard !gone.isEmpty else { return }
        runtime.asOneEvent {
            for (name, leave) in gone {
                pointerOverHandlers[name] = nil
                if let leave { runtime.runHandler(leave, sender: name, byUser: false) }
            }
        }
    }

    /// The crop moved from `crop` (at view bounds `old`) under a resting pointer: AppKit sends no move,
    /// so the pointer's skin pixel is taken again from where it is in the window (windowless, the
    /// probe's: where it was in the view), through the new crop.
    func repointAfterCropMove(from crop: CGRect, bounds old: CGRect) {
        guard case .at(let at) = pointer else { return }
        let viewPoint: NSPoint
        if let window {
            viewPoint = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        } else {
            guard crop.width > 0, crop.height > 0 else { return }
            viewPoint = NSPoint(x: (at.x - crop.minX) * old.width / crop.width, y: (at.y - crop.minY) * old.height / crop.height)
        }
        pointerMoved(to: canvasPoint(viewPoint))
    }

    /// Redraws when the pointer enters or leaves a named item or control a skin may show or hide by;
    /// nil: it left the window.
    func pointerMoved(to point: CGPoint?) {
        pointer = point.map { .at($0) } ?? .outside
        let over = point.map { point in Set(hoverRects.filter { $0.value.contains(point) }.keys) } ?? []
        guard over != hoverNames else { return }
        hoverNames = over
        requestRender()
    }

    /// A slider bound to a skin counter (Sony TC-MR2's volume drives `Volume_Counter`, whose script
    /// sets the volume) moves the counter across its `Module`; any other moves the player.
    func slide(_ target: AIMPSkinTarget, to fraction: Double) {
        // A drag past either end stops there: a counter takes only its own positions.
        let fraction = min(1, max(0, fraction))
        switch target.kind {
        case .slider(let provider, _), .knob(let provider):
            if let counter = counter(of: provider) {
                runtime?.setCounter(counter.name, to: Int((fraction * Double(counter.module - 1)).rounded()))
                return
            }
        default: break
        }
        move(target, to: fraction)
    }

    /// A masked selector set to the position its mask's grey reads at `point` (skin pixels): of
    /// `positions`, round(grey / 255 × (positions − 1)), white the last, as AIMP 5.40 sets Sharp
    /// GF-777's and Pioneer CT-F1000's levers to the grey's nearest position (#944). A point on
    /// clear mask (a drag past the lever's track) leaves it, as does the position it has as the
    /// press goes down or was last set to in this press. A counter's change lands later, so once
    /// set in this press, each new position is sent: dragged to 1 and back to 0 before 1 lands,
    /// it ends at 0.
    func pick(_ target: AIMPSkinTarget, at point: CGPoint) {
        guard case .pick(let selection, let positions) = target.kind, positions > 1, let grey = target.maskGrey(at: point),
              let runtime else { return }
        let position = Int((grey / 255 * Double(positions - 1)).rounded())
        guard position != press.picked else { return }
        let first = press.picked == nil
        press.picked = position
        switch selection {
        case .page(let group):
            if runtime.flow.activePage(group) != position { runtime.showPage(group, position) }
        case .counter(let name):
            if !first || AIMPSkinFormat.integer(runtime.flow.value(name, "Position")) != position { runtime.setCounter(name, to: position) }
        }
    }

    /// A slider, knob or seek bar moved to `value`, 0–1, asked of the player.
    func move(_ target: AIMPSkinTarget, to value: Double) {
        switch target.kind {
        case .seek: runtime?.perform(.set(.position, value))
        case .slider(let provider?, _), .knob(let provider?): runtime?.perform(.set(provider, value))
        default: break
        }
    }

    /// Where a knob stands, 0–1: its skin counter's position over the counter's range, else the
    /// player's value.
    func knobValue(_ provider: AIMPSkinProvider?) -> Double {
        if let counter = counter(of: provider) { return Double(counter.position) / Double(counter.module - 1) }
        return host.player.value(for: provider)
    }

    /// The skin counter a slider or knob turns (Sony TC-MR2's `Volume_Counter`): its name, positions
    /// and where it stands; nil for one that moves the player.
    func counter(of provider: AIMPSkinProvider?) -> (name: String, module: Int, position: Int)? {
        guard case .named(let name)? = provider, let flow = runtime?.flow, let module = flow.skin.index.counterModule(name) else { return nil }
        let position = AIMPSkinFormat.integer(flow.value(name, "Position"))
        return (name, module, position)
    }

    /// The topmost knob, slider, selector or seek bar under a point; a masked selector only on its
    /// mask's drawn pixels, so a key in its clear part keeps its click.
    func draggable(at point: CGPoint) -> AIMPSkinTarget? {
        inputFrame?.targets.last { target in
            guard target.kind.isDraggable else { return false }
            if case .pick = target.kind { return target.hit(point) }
            return target.isInSight(at: point)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if sizing.drag != nil { return resize() }
        guard var target = press.target else { return drag.move(event) }
        if let under = press.handOver(at: event.locationInWindow) {
            target = under.target
            interaction.pressed = target.control
            if case .knob(let provider) = target.kind { press.knobStart = (under.start, knobValue(provider)) }
        }
        switch target.kind {
        case .slider, .seek: slide(target, to: fraction(target, at: event))
        case .knob:
            // Up or right turns clockwise; 150 points spans the knob.
            guard let knobStart = press.knobStart else { return }
            let dx = event.locationInWindow.x - knobStart.point.x, dy = event.locationInWindow.y - knobStart.point.y
            slide(target, to: min(1, max(0, knobStart.value + Double(dx + dy) / 150)))
        case .pick: pick(target, at: canvasPoint(event))
        case .playlistScroll: scrollPlaylist(target, to: canvasPoint(event))
        case .viewScroll: scrollView(target, to: canvasPoint(event))
        // A key shows pressed while the pointer is over it.
        default: interaction.pressed = inputFrame?.target(at: canvasPoint(event))?.control == target.control ? target.control : nil
        }
    }

    override func mouseUp(with event: NSEvent) {
        if sizing.drag != nil { return endResize() }
        drag.end(event)
        guard let (target, holdFired, handedOver) = press.end() else { return }
        interaction.pressed = nil
        // A key a drag took over still lets go: its release handler, and a held key's `up`.
        if let key = handedOver {
            if let release = key.releaseHandler { runtime?.runHandler(release, sender: key.name) }
            if case .hold(_, let up?) = key.kind { runtime?.runHandler(up, sender: key.name) }
        }
        if let release = target.releaseHandler { runtime?.runHandler(release, sender: target.name) }
        if holdFired { return }
        if case .hold(_, let up) = target.kind {
            if let up { runtime?.runHandler(up, sender: target.name) }
            return
        }
        guard let hit = inputFrame?.target(at: canvasPoint(event)), hit.control == target.control else { return }
        // A scroll bar's arrow keys share its control: a step is cancelled released over another key or the track.
        if case .playlistStep = target.kind, hit.name != target.name { return }
        activate(target, at: convert(event.locationInWindow, from: nil))
    }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    /// A control whose right-click does something (`ContextMenu`: a knob back to its middle, the
    /// balance to centre) does that; elsewhere the menu.
    override func rightMouseDown(with event: NSEvent) {
        let point = canvasPoint(event)
        guard let target = inputFrame?.rightTarget(at: point) else { return super.rightMouseDown(with: event) }
        // Over the skin's playlist: NullPlayer's playlist menu, the row clicked selected first when it
        // is not already.
        if case .playlist = target.kind {
            let menu = delegate?.menu(for: .playlist, clickedRow: playlistIndex(target, at: point), at: nil, from: self) ?? contextMenu()
            menu.popUp(positioning: nil, at: convert(event.locationInWindow, from: nil), in: self)
            return
        }
        guard let click = target.rightClick else { return super.rightMouseDown(with: event) }
        switch click {
        case .counter, .setValue: _ = resetAsRightClick(target)
        // Through the view's own dispatch, as a click's: `acOptionSkins` opens the skins menu.
        case .action(let action): perform(action, at: convert(event.locationInWindow, from: nil))
        // A `PopupMenu` the right button opens (`Input.rightClick`): as a left click on a key opens
        // its own. One NullPlayer has nothing like (a seek bar's `pmJump`) leaves the player menu.
        case .menu(let popup) where popup != .unavailable:
            activate(AIMPSkinTarget(control: target.control, name: target.name, kind: click, rect: target.rect),
                     at: convert(event.locationInWindow, from: nil))
        default: super.rightMouseDown(with: event)
        }
    }

    /// NullPlayer's menu (with the Record key's settings, `ContextMenuBuilder`), under the skin's
    /// own items when it has any (its companion windows, its credits).
    func contextMenu() -> NSMenu {
        let menu = ContextMenuBuilder.buildMenu(includeOutputDevices: false, includeRepeatShuffle: false)
        let extra = delegate?.skinMenuItems() ?? []
        guard !extra.isEmpty else { return menu }
        menu.insertItem(.separator(), at: 0)
        for item in extra.reversed() { menu.insertItem(item, at: 0) }
        return menu
    }

    /// The rows of the skin's own playlist this view drew, when it draws one.
    var shownPlaylistRows: AIMPSkinLayout.Rows? {
        inputFrame?.targets.lazy.compactMap { if case .playlist(let rows) = $0.kind { rows } else { nil } }.first
    }

    /// Edit > Select All (⌘A, AIMP's Ctrl+A) selects every row the skin's playlist shows, as its menu's
    /// Select All does; a view without that playlist passes it on.
    @objc override func selectAll(_ sender: Any?) {
        guard let commands = delegate?.playlistCommands, shownPlaylistRows != nil else {
            nextResponder?.tryToPerform(#selector(selectAll(_:)), with: sender)
            return
        }
        commands.selectAll(sender)
    }
}
