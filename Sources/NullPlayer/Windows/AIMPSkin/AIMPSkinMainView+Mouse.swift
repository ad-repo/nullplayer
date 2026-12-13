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

    override func mouseExited(with event: NSEvent) {
        hoverTip.point(at: "", screenPoint: .zero)
        runMouseHandlers(at: nil)
        pointerMoved(to: nil)
        if press.target == nil { interaction.hovered = nil }
    }

    override func mouseDown(with event: NSEvent) {
        hoverTip.point(at: "", screenPoint: .zero)
        if let edges = sizing.edges(at: convert(event.locationInWindow, from: nil), in: sizingBounds.isEmpty ? bounds : sizingBounds,
                                    scale: uiScale) {
            sizing.drag = (NSEvent.mouseLocation, sizing.canvas, edges.right, edges.bottom)
            return
        }
        guard isInside(convert(event.locationInWindow, from: nil)) else { return }
        guard let target = inputFrame?.target(at: canvasPoint(event)), !target.kind.movesWindow else { return drag.begin(event) }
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
        case .search(let list): search.begin(list, in: target.rect)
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
        func wholeRows() -> Int {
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
        case .playlistScroll(let top, _): maxTop = top
        default: maxTop = nil
        }
        if let maxTop {
            let step = wholeRows()
            guard step != 0 else { return }
            skinState.lists.playlistTop = min(max(0, min(lists.playlistTop, maxTop) + step), maxTop)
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
        guard inputFrame?.target(at: canvasPoint(event))?.control == target.control else { return }
        activate(target, at: convert(event.locationInWindow, from: nil))
    }

    /// What a click on `target` does, once the button comes up over it; a menu opens at `point`.
    /// (The probe's live run clicks through here too.)
    func activate(_ target: AIMPSkinTarget, at point: NSPoint) {
        switch target.kind {
        // Every window the page turn changes refits (`AIMPSkinRuntime.state`).
        case .page(let group, let step): runtime?.turnPage(group, by: step)
        case .handler(let handler): runtime?.runHandler(handler, sender: target.name)
        // A click is one notch of the wheel (`Value + ScrollDelta`: Denon DR-F8's MONITOR).
        case .counter(let name, let step): runtime?.stepCounter(name, by: step)
        // Every window it shows or hides an item in refits (`AIMPSkinRuntime.state`).
        case .toggle(let item): runtime?.toggle(item)
        case .setValue(let provider, let value): runtime?.perform(.set(provider, value))
        // A menu the skin builds (AIMP Modern's menu bar), else the one it names (`pmEqualizer`: the
        // presets), else the player's.
        case .menu(.custom(let name)?):
            guard let skin = runtime?.skin, let menu = skin.index.customMenus[name] else { return }
            self.menu(menu.items, for: target, at: point).popUp(positioning: nil, at: point, in: self)
        case .menu(.unavailable?): break
        case .menu(.jump?): perform(.searchQuick, at: point)
        case .menu(let popup):
            (popup.flatMap { delegate?.menu(for: $0, clickedRow: nil, in: window) } ?? contextMenu()).popUp(positioning: nil, at: point, in: self)
        case .maximize: toggleMaximized()
        case .action(let action): perform(action, at: point)
        // Held keys act as they go down and come up; drags, lists and the search box take their own events.
        case .hold, .slider, .knob, .pick, .seek, .playlist, .playlistScroll, .viewScroll, .search, .libraryArea, .face: break
        }
    }

    /// A skin's own menu: each item does what its binding would on a key (`activate`), ticked by its
    /// `State`; an action NullPlayer does not do is shown but not available.
    private func menu(_ items: [AIMPSkinCustomMenu.Item], for target: AIMPSkinTarget, at point: NSPoint) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let flow = runtime?.flow
        for item in items {
            if item.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let entry: NSMenuItem
            if let press = item.press, !item.isUnavailable {
                let chosen = AIMPSkinTarget(control: target.control, name: target.name, kind: press, rect: target.rect)
                entry = ClosureMenuItem(title: item.caption) { [weak self] in self?.activate(chosen, at: point) }
            } else {
                entry = NSMenuItem(title: item.caption, action: nil, keyEquivalent: "")
                entry.isEnabled = !item.items.isEmpty
                if item.isUnavailable { entry.toolTip = AIMPSkinLayout.unavailableNote }
            }
            if let state = item.state, let flow, flow.value(of: state) != 0 { entry.state = .on }
            if !item.items.isEmpty { entry.submenu = self.menu(item.items, for: target, at: point) }
            menu.addItem(entry)
        }
        return menu
    }

    /// One of the window's actions (`AIMPAction.performer`) a script, timer or held key asks for:
    /// done as a click does, a menu opening at the pointer.
    func perform(_ action: AIMPAction) {
        // A menu opens only over a window on screen (the probe's views have none).
        if action.performer == .windowMenu, window?.isVisible != true { return }
        perform(action, at: convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil))
    }

    /// An AIMP action a click asks for: the window's own here (`AIMPAction.performer`), any other
    /// the player's. NullPlayer's settings live in its menu, so AIMP's options open it; AIMP's skin
    /// browser is NullPlayer's AIMP skins menu; the quick search key types into the window's search
    /// box, when it has one; the playlist's actions take the skin's playlist selection.
    private func perform(_ action: AIMPAction, at point: NSPoint) {
        let commands = delegate?.playlistCommands
        switch action {
        case .options: contextMenu().popUp(positioning: nil, at: point, in: self)
        case .optionSkins: ContextMenuBuilder.buildAIMPSkinsMenu().popUp(positioning: nil, at: point, in: self)
        case .visualNext, .visualPrev: runtime?.stepVisual(by: action == .visualNext ? 1 : -1)
        // With no search box in this window, the playlist's, in whichever window draws the playlist.
        case .searchQuick, .searchAdvanced:
            if !beginSearch() { _ = runtime?.beginPlaylistSearch(except: self) }
        case .optionShutdown: ContextMenuBuilder.buildSleepTimerMenu().popUp(positioning: nil, at: point, in: self)
        case .optionPlugins: ContextMenuBuilder.buildVisualizationsMenu().popUp(positioning: nil, at: point, in: self)
        case .soundEffectsMenu: ContextMenuBuilder.buildEffectsMenu().popUp(positioning: nil, at: point, in: self)
        case .playlistShowPlayable: if !showPlayingRow() { _ = runtime?.showPlayingRow(except: self) }
        case .playlistCrop: commands?.cropSelection(nil)
        case .playlistSelectAll: commands?.selectAll(nil)
        case .playlistPlayFocused: commands?.playSelected(nil)
        case .playlistQueueSelected: commands?.queueSelected(.addToQueue)
        case .playlistInsertAfterPlaying: commands?.queueSelected(.playNext)
        case .playlistCopySelected: commands?.copySelectedPaths()
        case .playlistReloadTags: commands?.reloadSelectedTags()
        case .playlistShowSelectedFile: commands?.showSelectedInFinder()
        default: runtime?.perform(.action(action))
        }
    }

    /// Begins the quick search on this window's search box, the playlist's or a library's (`list`
    /// nil: any). False with none.
    func beginSearch(of list: AIMPSkinList? = nil) -> Bool {
        guard let box = inputFrame?.targets.lazy.compactMap({ target -> (list: AIMPSkinList, rect: CGRect)? in
            if case .search(let found) = target.kind, list == nil || found == list { (found, target.rect) } else { nil }
        }).first else { return false }
        search.begin(box.list, in: box.rect)
        return true
    }

    /// AIMP's Show Playing: the skin's playlist selects the playing track and scrolls the least that
    /// shows it, as a key moving the selection there would. False when this window draws no playlist.
    func showPlayingRow() -> Bool {
        guard let rows = shownPlaylistRows else { return false }
        delegate?.playlistCommands.refreshRows?()
        let shown = host.playlistIndices(matching: skinState.lists.playlistSearch)
        if let at = shown.firstIndex(of: host.player.playlistIndex) {
            skinState.lists.reveal(at, shown: shown, visible: rows.visible)
        }
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    /// A control whose right-click does something (`ContextMenu`: a knob back to its middle, the
    /// balance to centre) does that; elsewhere the menu.
    override func rightMouseDown(with event: NSEvent) {
        let point = canvasPoint(event)
        guard let target = inputFrame?.target(at: point) else { return super.rightMouseDown(with: event) }
        // Over the skin's playlist: NullPlayer's playlist menu, the row clicked selected first when it
        // is not already.
        if case .playlist = target.kind {
            let menu = delegate?.menu(for: .playlist, clickedRow: playlistIndex(target, at: point), in: window) ?? contextMenu()
            menu.popUp(positioning: nil, at: convert(event.locationInWindow, from: nil), in: self)
            return
        }
        guard let click = target.rightClick else { return super.rightMouseDown(with: event) }
        switch click {
        case .counter(let name, let step):
            guard let position = step.position else { return }
            runtime?.setCounter(name, to: position)
        case .setValue(let provider, let value): runtime?.perform(.set(provider, value))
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
    /// companion windows when it has any.
    func contextMenu() -> NSMenu {
        let menu = ContextMenuBuilder.buildMenu(includeOutputDevices: false, includeRepeatShuffle: false)
        let extra = delegate?.companionMenuItems() ?? []
        guard !extra.isEmpty else { return menu }
        menu.insertItem(.separator(), at: 0)
        for item in extra.reversed() { menu.insertItem(item, at: 0) }
        return menu
    }

    override func keyDown(with event: NSEvent) {
        let route = performKey(event)
        if AIMPSkinTrace.keys {
            NSLog("[aimp/key] form=%@ mac=%d chars=%@ mods=%@ -> %@", formName ?? "main", Int(event.keyCode),
                  event.charactersIgnoringModifiers ?? "", Self.traced(event.modifierFlags), route)
        }
        if route == "unhandled" { super.keyDown(with: event) }
    }

    /// A key's modifiers as `AIMP_KEY_TRACE` prints them: `cmd+opt+ctrl+shift`, or `-` for none.
    private static func traced(_ flags: NSEvent.ModifierFlags) -> String {
        let names: [(NSEvent.ModifierFlags, String)] = [(.command, "cmd"), (.option, "opt"), (.control, "ctrl"), (.shift, "shift")]
        let held = names.filter { flags.contains($0.0) }.map(\.1)
        return held.isEmpty ? "-" : held.joined(separator: "+")
    }

    /// Performs a key the skin's windows answer and names the route that took it (`AIMP_KEY_TRACE`):
    /// the skin's own playlist, then AIMP's hotkeys NullPlayer takes, then the keys every main window
    /// shares.
    private func performKey(_ event: NSEvent) -> String {
        let code = Int(event.keyCode)
        let selectionKey = !MainWindowKeys.isChord(event) && [kVK_Delete, kVK_ForwardDelete, kVK_Return].contains(code)
        if let commands = delegate?.playlistCommands, selectionKey || shownPlaylistRows != nil {
            // A change to the playlist not yet brought in would clear the selection: read it after.
            commands.refreshRows?()
            let selected = !skinState.lists.playlistSelection.isEmpty
            // Delete takes the selected rows out of the skin's own playlist; Return plays the first.
            // As its menu's Remove and Play do (`AIMPSkinPlaylistMenuTarget`): never a row the search
            // hides. From any of the skin's windows, as AIMP 5.40's do: Kenwood's deck plays and
            // removes its playlist's selection, the playlist window open or closed.
            if selected, selectionKey {
                if code == kVK_Return {
                    commands.playSelected(nil)
                    return "playlist.play"
                }
                commands.removeSelected(nil)
                return "playlist.remove"
            }
            if let rows = shownPlaylistRows,
               let move = Self.playlistMove(keyCode: code, modifiers: event.modifierFlags,
                                            selected: selected, visible: rows.visible) {
                skinState.lists.move(move, extending: event.modifierFlags.contains(.shift),
                                     shown: host.playlistIndices(matching: skinState.lists.playlistSearch),
                                     visible: rows.visible)
                return "playlist.move"
            }
        }
        if let action = Self.hotkey(keyCode: code, modifiers: event.modifierFlags) {
            perform(action, at: convert(event.locationInWindow, from: nil))
            return action.description
        }
        return MainWindowKeys.perform(event) ? "main-keys" : "unhandled"
    }

    /// AIMP 5.40's default hotkeys the skin's windows take beside NullPlayer's main-window keys
    /// (`MainWindowKeys`), which keep every key the two share or disagree on (`v` stops, the plain
    /// arrows seek and step the volume): F1 and F2 the previous and next track, F3 and ⌘F (AIMP's
    /// Ctrl+F) the quick search, ⌘↓ and ⌘↑ the visualization display's mode, as the visualization
    /// keys step a mode in Classic and `.wal` (`VisualizationKey`). Its modes have no styles, so ⌘←
    /// and ⌘→ do nothing. Decided by the maintainer, 2026-12-12 (`AIMP_TASKS.md` row 112).
    static func hotkey(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> AIMPAction? {
        let chord = modifiers.intersection([.command, .option, .control])
        switch (keyCode, chord) {
        case (kVK_F1, []): return .playerPrevTrack
        case (kVK_F2, []): return .playerNextTrack
        case (kVK_F3, []), (kVK_ANSI_F, .command): return .searchQuick
        case (kVK_DownArrow, .command): return .visualNext
        case (kVK_UpArrow, .command): return .visualPrev
        default: return nil
        }
    }

    /// Where a key moves the selection in the skin's own playlist, as in AIMP 5.40's playlist and
    /// NullPlayer's: Up and Down a row, Page Up and Page Down the `visible` whole rows, Home and End to
    /// the first and last row; Shift extends. Up and Down move it only while a row is selected, and
    /// are otherwise the volume (`MainWindowKeys`); with Command, Option or Control none of them is a
    /// playlist key (⌘-arrows are the visualization keys).
    static func playlistMove(keyCode: Int, modifiers: NSEvent.ModifierFlags, selected: Bool,
                             visible: Int) -> AIMPSkinState.Lists.Move? {
        guard modifiers.intersection([.command, .option, .control]).isEmpty else { return nil }
        let page = max(1, visible)
        switch keyCode {
        case kVK_UpArrow where selected: return .by(-1)
        case kVK_DownArrow where selected: return .by(1)
        case kVK_PageUp: return .by(-page)
        case kVK_PageDown: return .by(page)
        case kVK_Home: return .first
        case kVK_End: return .last
        default: return nil
        }
    }

    /// The rows of the skin's own playlist this view drew, when it draws one.
    private var shownPlaylistRows: AIMPSkinLayout.Rows? {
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
