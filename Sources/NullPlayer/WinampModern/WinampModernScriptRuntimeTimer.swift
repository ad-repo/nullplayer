import AppKit
import CoreGraphics
import Foundation

/// Timed motion: the `target*` animation a script starts on an object, the tick that
/// advances it, and the geometry each step writes back. Split out of
/// `WinampModernScriptRuntime.swift`; see
/// `skills/winamp-modern-skin-guide/reference/compatibility/maki-surface.md`.
extension WinampModernScriptRuntime {
    struct TargetAnimationState {
        var currentX: Double
        var currentY: Double
        var currentW: Double
        var currentH: Double
        var currentAlpha: Double
        var targetX: Double
        var targetY: Double
        var targetW: Double
        var targetH: Double
        var targetAlpha: Double
        var startX: Double
        var startY: Double
        var startW: Double
        var startH: Double
        var startAlpha: Double
        /// Seconds to reach the target — what Winamp's `setTargetSpeed(float insecond)` takes.
        var duration: Double
        var startTime: Double
        /// Alpha runs on its own clock: a script that re-aims only the alpha on a timer (G2's lights
        /// glow) must not restart a slide of the same layer that is still under way (B315).
        var alphaDuration: Double
        var alphaStartTime: Double
        let hasTargetX: Bool
        let hasTargetY: Bool
        let hasTargetW: Bool
        let hasTargetH: Bool
        let hasTargetA: Bool

        /// The kinds a script re-aimed since the last `gotoTarget` (B315): a kind it did not re-aim
        /// keeps its clock, if still under way, instead of crawling to the same target over the new
        /// call's duration.
        enum Kind { case geometry, alpha }
        var retargeted: Set<Kind> = []

        private var hasGeometryTarget: Bool { hasTargetX || hasTargetY || hasTargetW || hasTargetH }

        /// This state with, for each kind `prior` did not have re-aimed, the clock `prior` was running.
        func continuing(_ prior: TargetAnimationState) -> TargetAnimationState {
            var carried = self
            if !prior.retargeted.contains(.geometry), hasGeometryTarget, prior.hasGeometryTarget {
                carried.startX = prior.startX; carried.startY = prior.startY
                carried.startW = prior.startW; carried.startH = prior.startH
                carried.duration = prior.duration; carried.startTime = prior.startTime
            }
            if !prior.retargeted.contains(.alpha), hasTargetA, prior.hasTargetA {
                carried.startAlpha = prior.startAlpha
                carried.alphaDuration = prior.alphaDuration; carried.alphaStartTime = prior.alphaStartTime
            }
            return carried
        }
    }

    func setTarget(_ key: String, object: WasabiObject, value: MakiValue) -> MakiValue {
        activeTargetAnimations[object.stableID]?.retargeted.insert(key == "targeta" ? .alpha : .geometry)
        _ = object.setAttribute(key, value: String(value.integerValue))
        _ = object.setAttribute("goingtotarget", value: "1")
        return .null
    }

    /// The timer service's ids are one space shared by every owner. A MAKI `Timer` uses its own
    /// dynamic-object id; the timers the runtime runs on a GUI object's behalf set a high bit over
    /// that object's id, one bit per job, so no two owners can collide.
    enum TimerNamespace: UInt64 {
        case alternateTextExpiry = 0x2000_0000_0000_0000
        case frameEvents = 0x4000_0000_0000_0000
        case targetAnimation = 0x8000_0000_0000_0000

        func id(for objectID: WasabiObjectID) -> UInt64 { objectID.rawValue | rawValue }
    }

    private func targetAttr(_ object: WasabiObject, _ key: String, fallback: String) -> Double {
        Double(object.attributes[key] ?? object.attributes[fallback] ?? "0") ?? 0
    }

    /// A script's geometry write — `setXmlParam` of a geometry key, or `resize()` — and the window
    /// push that has to follow it.
    ///
    /// A window's reported origin is taken **before** the write, for `applyContainerGeometry` to
    /// recognise a round trip (B61), and only a window's: for anything else the read resolves the
    /// whole layout, the write invalidates it again, and doing that on every write was most of a
    /// skin switch's script start-up.
    ///
    /// **An `x`/`y` written here is the parent's markup, and `getLeft`/`getTop` do not answer in it**
    /// past a group that declares no size: they answer in the object's coordinate space (B365,
    /// `WinampModernOriginSpace`), so `o.resize(o.getLeft(), …)` there moves `o` by the group's
    /// offset. The corpus does not write that idiom on such an object (2026-11-06: every single-line
    /// `getLeft`/`getTop` write-back in the shipped `.m` sources of all four tiers). The one cross-object
    /// write that crosses the two spaces is bronze cPro2__HOLOlike's `volclick.m`, which places
    /// `skin.vol` at `vol.on.getLeft() - skin.vol.getWidth()` with `vol.on` past the sizeless
    /// `skin.control.nonPlay`; see `reference/rendering.md` → *A hover reaches `onMouseMove`*.
    func writeGeometry(_ attributes: [(key: String, value: String)], on object: WasabiObject,
                       borrowed: WinampModernBorrowedOrigin.Request? = nil) {
        let written = Set(attributes.compactMap { WinampModernBorrowedOrigin.Axis(key: $0.key) })
        let isRoundTrip = WinampModernBorrowedOrigin.isRoundTrip(
            written: written, read: takeOriginRead(of: object, moves: !written.isEmpty))
        let reportedBeforeWrite = isRoundTrip ? reportedOrigin(of: object, in: .parent) : nil
        for (key, value) in floatedToCanvas(attributes, of: object) { _ = object.setAttribute(key, value: value) }
        if !written.isEmpty { refusedStartupOrigins[object.stableID] = nil }
        applyContainerGeometry(object, reportedOrigin: reportedBeforeWrite, borrowed: borrowed)
        noteGeometryChange()
        notifySceneDidMutate(of: object)
    }

    /// A `newGroupAsLayout` group's x/y are screen space (Wasabi gives it a window); here it is an
    /// overlay in its owner's canvas, so the owner window's origin takes them back. Unscaled, as
    /// multipass's own "scale syncing problem" note expects. `reportedOrigin` adds the same origin
    /// on the read, so `resize(getLeft(), getTop(), …)` is a round trip. Any other object's write,
    /// and a value no `Int32` holds, passes through.
    private func floatedToCanvas(_ attributes: [(key: String, value: String)],
                                 of object: WasabiObject) -> [(key: String, value: String)] {
        guard let origin = floatedGroupOrigin(of: object) else { return attributes }
        return attributes.map { key, value in
            guard key == "x" || key == "y", let screen = Double(value) else { return (key, value) }
            let canvas = (screen - (key == "x" ? origin.x : origin.y)).rounded()
            guard canvas.isFinite, canvas.magnitude <= Double(Int32.max) else { return (key, value) }
            return (key, String(Int(canvas)))
        }
    }

    /// The owner window's origin for a `newGroupAsLayout` group, the offset between the screen space
    /// a script places it in and the canvas it is drawn in; nil for any other object or unhosted.
    func floatedGroupOrigin(of object: WasabiObject) -> CGPoint? {
        floatedGroups.contains(object.stableID) ? enclosingWindowOrigin(of: object) : nil
    }

    /// Push a *container's* `x`/`y`/`w`/`h` out to its window.
    ///
    /// Every other object's geometry is read back out of the graph when the scene is next drawn, so
    /// writing the attribute is the whole job. A container is not drawn: its size lives in the
    /// window and its position on the desktop, and both are the host's to set. `resize()` and the
    /// `setTargetX/Y/W/H` animation are the two ways a script asks for either, and Big Bento's
    /// notifier uses both — it measures its own text with `getAutoWidth`, resizes to fit, and then
    /// animates itself into the corner of the screen. Silently dropping these is why that toast came
    /// out at its declared 540 with the text clipped into the third of it the XML reserves for the
    /// album art it had already hidden (BB27).
    ///
    /// `borrowed` overrides the position half: the caller has recognised the coordinates as
    /// another window's. `.desktop` carries them re-expressed in the desktop space this move is
    /// answered in; `.offScreen` drops the position half altogether, because they were read off a
    /// window that is not on screen (B156). See `WinampModernBorrowedOrigin`.
    ///
    /// **A pin goes out before the size** (B160). Wasabi applies the box whole and then notifies,
    /// and the size is the request that dispatches `onResize` inside the resized window — so a
    /// window still at its old position when that fires is a state Wasabi never shows a script.
    /// The host sizes a window around its top-left, the corner the pin names, so the position
    /// survives. A plain move still follows the size: it is clamped to the screen by the size the
    /// window ends up with. See `reference/scripting.md` → *The pin lands before the size*.
    func applyContainerGeometry(_ object: WasabiObject, reportedOrigin: CGPoint? = nil,
                                        borrowed: WinampModernBorrowedOrigin.Request? = nil) {
        // A **layout** is its window as much as the container is — a `noparent` popup is placed and
        // sized by writing `x`/`y`/`w`/`h` on the layout, in screen coordinates the script builds with
        // `clientToScreenX/Y`. Big Bento's playlist search does exactly that before showing its
        // results (BB31); `resize()` on a layout already routed its size here, and `setXmlParam` of
        // the same four attributes now does too, position included.
        guard let target = Self.windowTarget(of: object) else { return }
        // **A layout that is not showing is not the window.** Each Wasabi layout is a window of its
        // own, so a write to one the container is not on lands on that hidden window and waits for
        // the switch. Vortex parks its Dashboard layout at the screen edge from `onScriptLoaded` —
        // `x`/`y`/`h` on `layout#dashboard` — and taking that as the player's window squeezed the
        // 505-wide normal player into a 180×1169 strip.
        if object !== target, activeLayoutByContainer[target.stableID] != object.stableID { return }
        func applySize() {
            guard let width = Double(object.attributes["w"] ?? ""),
                  let height = Double(object.attributes["h"] ?? "") else { return }
            noteScriptSize(of: object, collapsed: width <= 0 && height <= 0)
            guard width > 0, height > 0 else { return }
            hooks.layoutResizeRequested?(target.stableID, CGSize(width: width, height: height))
        }
        switch borrowed {
        case .desktop(let pin):
            if Self.deliversResizeAsWasabiDoes {
                hooks.containerMoveRequested?(target.stableID, pin, true)
                applySize()
            } else {
                applySize()
                hooks.containerMoveRequested?(target.stableID, pin, true)
            }
        case .offScreen:
            applySize()
        case nil:
            applySize()
            guard let x = Double(object.attributes["x"] ?? ""),
                  let y = Double(object.attributes["y"] ?? "") else { return }
            // From `Layout.onStartup` a skin restores the position it stored for a closed window: Winamp
            // Modern's Album Art, 0,0 until it has one. The host places a skin's windows itself, so
            // taking it opened Album Art in the corner of the screen instead of beside the player.
            // The object still answers it, so a later size-only write must not send it either.
            // A target animation started there still moves its window: that is a move the skin shows, not
            // a position it restores.
            if isDispatchingStartup { refusedStartupOrigins[object.stableID] = CGPoint(x: x, y: y) }
            guard refusedStartupOrigins[object.stableID] != CGPoint(x: x, y: y) else { return }
            // **Writing back the position that was just read is not a move.** `resize(getLeft(),
            // getTop(), w, h)` is how a skin resizes a window while leaving it where it is, and the
            // two halves have to agree about the space they are in: with no host answering, a
            // layout's `getLeft()`/`getTop()` are its own canvas origin — 0 — and taking that 0 as a
            // desktop coordinate parked the window in the corner of the monitor. Big Bento's side
            // playlist does exactly this from `pledit.maki` every time the panel opens (B61).
            //
            // Only the *round trip* is recognised, not the value: a script that writes a position it
            // did not read — Big Bento's search-results popup places itself with a point it measured
            // (BB31) — is still a move, whatever that position happens to be.
            let unmoved = reportedOrigin.map {
                Int(x.rounded()) == Int($0.x.rounded()) && Int(y.rounded()) == Int($0.y.rounded())
            } ?? false
            if !unmoved {
                hooks.containerMoveRequested?(target.stableID, CGPoint(x: x, y: y),
                                              notifierShowsItself(target))
            }
        }
    }

    /// The container whose window a show, hide or geometry write on `object` acts on: a container is
    /// its own, a layout is its container's (BB31), and anything else is not a window.
    static func windowTarget(of object: WasabiObject) -> WasabiObject? {
        if object.tag.is(.container) { return object }
        if object.tag.is(.layout) {
            return enclosingContainer(of: object)
        }
        return nil
    }

    /// Records a script size write on a layout. No size at all is a window Winamp draws 0×0: ONYX V2
    /// gives its visualization window no size in the mini player, and kept at its declared 67×72 it
    /// floated loose as a black square. The record is read when the window is next shown
    /// (`requestWindow`): a `show()` of a collapsed layout is answered as a **hide**, so a window
    /// already open at its old size goes too, and a real size lets the next `show()` through. The size
    /// write itself neither hides nor shows anything.
    func noteScriptSize(of layout: WasabiObject, collapsed: Bool) {
        guard layout.tag.is(.layout) else { return }
        if collapsed { scriptCollapsedLayouts.insert(layout.stableID) }
        else { scriptCollapsedLayouts.remove(layout.stableID) }
    }

    /// Whether the layout a show of `object` brings up — the layout itself, or the container's
    /// current one — has been sized to nothing.
    func isCollapsed(showing object: WasabiObject, in container: WasabiObject) -> Bool {
        let layout = object === container ? activeLayoutByContainer[container.stableID] : object.stableID
        return layout.map(scriptCollapsedLayouts.contains) ?? false
    }

    /// `WINAMP_MODERN_PLAY_RESTARTS=1`: `AnimatedLayer.play()` restarts a layer that is still playing.
    static let playRestartsPlayingLayer =
        ProcessInfo.processInfo.environment["WINAMP_MODERN_PLAY_RESTARTS"] == "1"

    static let dispatchesSnapTargetSynchronously =
        ProcessInfo.processInfo.environment["WINAMP_MODERN_SYNC_SNAP_TARGET"] == "1"

    /// `onTargetReached` from a one-shot timer, after the handler that called `gotoTarget` returns.
    private func scheduleTargetReached(objectID id: WasabiObjectID, after delay: TimeInterval) {
        let timerID = TimerNamespace.targetAnimation.id(for: id)
        _ = try? timers.schedule(id: timerID, period: delay) { [weak self] in
            guard let self else { return }
            timers.cancel(id: timerID)
            guard let object = loadedSkin.runtime.graph.object(withID: id) else { return }
            _ = try? dispatch(object: object, event: "ontargetreached")
        }
    }

    /// `false` only when the timer budget refused the animation's tick: the caller then owns the
    /// transition, since nothing will ever run it.
    @discardableResult
    func startTargetAnimation(object: WasabiObject) -> Bool {
        let id = object.stableID
        let prior = activeTargetAnimations[id]
        cancelTargetAnimation(objectID: id)

        let hasX = object.attributes["targetx"] != nil
        let hasY = object.attributes["targety"] != nil
        let hasW = object.attributes["targetw"] != nil
        let hasH = object.attributes["targeth"] != nil
        let hasA = object.attributes["targeta"] != nil

        let rawSpeed = Double(object.attributes["targetspeed"] ?? "0.5") ?? 0.5
        // A move shorter than one animation tick has no in-between frame to show, so it lands now,
        // with the rest of the handler's changes. Tweened, it landed a tick later: Steamed up's
        // ticker rotates its string with `setText` and moves it back one glyph with a 0.01 s
        // `gotoTarget` in the same handler, and the frame between drew the rotated string at the old
        // x, a jump of one glyph and back once per character.
        if rawSpeed < Self.targetAnimationTick {
            if hasX { _ = object.moveForTarget("x", to: object.attributes["targetx"]!) }
            if hasY { _ = object.moveForTarget("y", to: object.attributes["targety"]!) }
            if hasW { _ = object.moveForTarget("w", to: object.attributes["targetw"]!) }
            if hasH { _ = object.moveForTarget("h", to: object.attributes["targeth"]!) }
            if hasA { _ = object.setAttribute("alpha", value: object.attributes["targeta"]!) }
            _ = object.setAttribute("goingtotarget", value: "0")
            applyContainerGeometry(object)
            notifyGraphDidMutate()
            // The snap is immediate, the event is not: Ryoko Asakura's notifier `gotoTarget`s at speed
            // 0 in `onScriptLoaded` *before* creating the timers its `onTargetReached` starts, so
            // answered synchronously the handler started two null timers and the notifier never
            // typed its text or faded (B293). `WINAMP_MODERN_SYNC_SNAP_TARGET=1` is the A/B switch.
            if Self.dispatchesSnapTargetSynchronously {
                _ = try? dispatch(object: object, event: "ontargetreached")
            } else {
                scheduleTargetReached(objectID: id, after: 0)
            }
            return true
        }
        // `setTargetSpeed` is a **duration**: "the number of seconds in which to reach the target"
        // (`std.mi`). It was read as a per-tick ease fraction capped at 1, so every value of 1 or
        // more snapped in a few ticks: Anunaki's notifier fades out over its 5 s setting and was
        // gone in a fraction of a second.
        let cx = Double(object.attributes["x"] ?? "0") ?? 0
        let cy = Double(object.attributes["y"] ?? "0") ?? 0
        let cw = Double(object.attributes["w"] ?? "0") ?? 0
        let ch = Double(object.attributes["h"] ?? "0") ?? 0
        let ca = Double(object.attributes["alpha"] ?? "255") ?? 255
        let now = ProcessInfo.processInfo.systemUptime
        var state = TargetAnimationState(
            currentX: cx, currentY: cy, currentW: cw, currentH: ch, currentAlpha: ca,
            targetX: hasX ? (Double(object.attributes["targetx"]!) ?? cx) : cx,
            targetY: hasY ? (Double(object.attributes["targety"]!) ?? cy) : cy,
            targetW: hasW ? (Double(object.attributes["targetw"]!) ?? cw) : cw,
            targetH: hasH ? (Double(object.attributes["targeth"]!) ?? ch) : ch,
            targetAlpha: hasA ? (Double(object.attributes["targeta"]!) ?? ca) : ca,
            startX: cx, startY: cy, startW: cw, startH: ch, startAlpha: ca,
            duration: rawSpeed, startTime: now, alphaDuration: rawSpeed, alphaStartTime: now,
            hasTargetX: hasX, hasTargetY: hasY, hasTargetW: hasW, hasTargetH: hasH, hasTargetA: hasA
        )
        if let prior { state = state.continuing(prior) }

        // A move to where the object already is still takes its duration before `onTargetReached`.
        // Answered synchronously, it landed inside the very `onTargetReached` that asked, and the
        // re-entrancy guard dropped it: Ryoko Asakura's volume readout re-arms an at-target fade from
        // there as a 0.1 s poll, and froze at the launch volume after one tick (B281).
        if animationReached(state) {
            _ = object.setAttribute("goingtotarget", value: "0")
            notifyGraphDidMutate()
            scheduleTargetReached(objectID: id, after: rawSpeed)
            return true
        }

        // Armed before the state is stored: a timer the budget refuses would leave the object
        // `goingtotarget` forever, with no tick to clear it.
        let timerID = TimerNamespace.targetAnimation.id(for: id)
        do {
            try timers.schedule(id: timerID, period: Self.targetAnimationTick) { [weak self] in
                self?.tickTargetAnimation(objectID: id)
            }
        } catch let failure as WalFailure {
            recordScriptFailure(failure)
            return false
        } catch {
            return false
        }
        _ = object.setAttribute("goingtotarget", value: "1")
        activeTargetAnimations[id] = state
        return true
    }

    private static let targetAnimationTick = 1.0 / 60.0

    private func tickTargetAnimation(objectID: WasabiObjectID) {
        guard var state = activeTargetAnimations[objectID] else { return }
        guard let object = loadedSkin.runtime.graph.object(withID: objectID) else {
            cancelTargetAnimation(objectID: objectID)
            return
        }

        // Linear from where the move started, over the stated duration, as Wasabi steps it.
        let clock = ProcessInfo.processInfo.systemUptime
        let progress = min(1, (clock - state.startTime) / state.duration)
        let alphaProgress = min(1, (clock - state.alphaStartTime) / state.alphaDuration)

        func lerp(_ start: Double, _ target: Double) -> Double {
            start + (target - start) * progress
        }

        state.currentX = lerp(state.startX, state.targetX)
        state.currentY = lerp(state.startY, state.targetY)
        state.currentW = lerp(state.startW, state.targetW)
        state.currentH = lerp(state.startH, state.targetH)
        state.currentAlpha = state.startAlpha + (state.targetAlpha - state.startAlpha) * alphaProgress

        // What this tick actually *changed*, kept apart by kind. A 60 Hz step writes an integer
        // attribute, so most ticks of a slow fade write the value the object already has —
        // `setAttribute` answers false and there is nothing on screen to repaint. And a tick that
        // moves only `alpha` moves no geometry: it needs the object's own rect repainted, not a
        // full-window relayout. Before B52 every tick took the heavy path unconditionally, which on
        // Big Bento Modern is a whole-tree re-solve plus a whole-window repaint, sixty times a
        // second, for a text row fading in.
        var movedGeometry = false
        var movedAlpha = false
        if state.hasTargetX { movedGeometry = object.moveForTarget("x", to: String(Int(state.currentX.rounded()))) || movedGeometry }
        if state.hasTargetY { movedGeometry = object.moveForTarget("y", to: String(Int(state.currentY.rounded()))) || movedGeometry }
        if state.hasTargetW { movedGeometry = object.moveForTarget("w", to: String(Int(state.currentW.rounded()))) || movedGeometry }
        if state.hasTargetH { movedGeometry = object.moveForTarget("h", to: String(Int(state.currentH.rounded()))) || movedGeometry }
        if state.hasTargetA { movedAlpha = object.setAttribute("alpha", value: String(Int(state.currentAlpha.rounded()))) }

        if animationReached(state) {
            // A slide to the right comes to rest a pixel short of its target. Authors wrote around it:
            // MBOS's `LRdoor.m` says "Remember to add 1 to StartX for R, and not to for L", and
            // Just_Buttons' and MalteseXp's thinger close to `StartX+1` — landed exactly, that drawer
            // stops a pixel right of where it opened and bares the magenta base beside it.
            let restingX = state.targetX > state.startX ? state.targetX - 1 : state.targetX
            if state.hasTargetX { _ = object.moveForTarget("x", to: String(Int(restingX))) }
            // The slide is done: a later `gotoTarget` that only fades must not see the pixel as a gap
            // and slide (or snap) it the rest of the way. A new `setTargetX` sets it again.
            if state.hasTargetX, restingX != state.targetX { _ = object.setAttribute("targetx", value: nil) }
            if state.hasTargetY { _ = object.moveForTarget("y", to: String(Int(state.targetY))) }
            if state.hasTargetW { _ = object.moveForTarget("w", to: String(Int(state.targetW))) }
            if state.hasTargetH { _ = object.moveForTarget("h", to: String(Int(state.targetH))) }
            if state.hasTargetA { _ = object.setAttribute("alpha", value: String(Int(state.targetAlpha))) }
            activeTargetAnimations.removeValue(forKey: objectID)
            timers.cancel(id: TimerNamespace.targetAnimation.id(for: objectID))
            _ = object.setAttribute("goingtotarget", value: "0")
            applyContainerGeometry(object)
            notifyGraphDidMutate()
            _ = try? dispatch(object: object, event: "ontargetreached")
        } else {
            activeTargetAnimations[objectID] = state
            if movedGeometry {
                applyContainerGeometry(object)
                notifyGraphDidMutate()
            } else if movedAlpha {
                requestRepaint(for: object)
            }
        }
    }

    private func animationReached(_ state: TargetAnimationState) -> Bool {
        abs(state.currentX - state.targetX) < 0.5 &&
        abs(state.currentY - state.targetY) < 0.5 &&
        abs(state.currentW - state.targetW) < 0.5 &&
        abs(state.currentH - state.targetH) < 0.5 &&
        abs(state.currentAlpha - state.targetAlpha) < 0.5
    }

    /// `AnimatedLayer.onFrame(frame)` for every frame a script-started play head moves to, and
    /// `onStop()` once a range play reaches its end frame. The play head is a function of the clock
    /// (`WasabiAnimation`), so nothing stepped it and neither event was ever raised. mmd3's knobs
    /// set the EQ from `onFrame` alone, so its bass knob turned without touching the EQ (B194).
    func startFrameEvents(for object: WasabiObject) {
        guard hasBinding(for: object, event: "onframe") || hasBinding(for: object, event: "onstop") else { return }
        let id = object.stableID
        var last = animationFrame(of: object)
        var lastClock = WasabiAnimation.now()
        _ = try? timers.schedule(id: TimerNamespace.frameEvents.id(for: id), period: 1.0 / 60.0) { [weak self] in
            guard let self, let object = loadedSkin.runtime.graph.object(withID: id) else { return }
            // A markup-started layer has no clock until it is first drawn; read before that, it is
            // already at its last frame and would end its own intro unseen.
            guard WasabiAnimation.hasClock(object) else { return }
            // A late tick can pass several frames, so the play head is read once per frame period
            // since the last tick and each frame raises its own `onFrame`. The catch-up is capped at
            // one pass of the sheet: a range ends within it, and a loop does not replay every lap it
            // missed during a stall.
            let count = animationFrameCount(of: object)
            let now = WasabiAnimation.now()
            let period = WasabiAnimation.period(of: object)
            let missed = stride(from: lastClock + period, to: now, by: period).prefix(count)
            lastClock = now
            for clock in Array(missed) + [now] {
                let state = WasabiAnimation.state(of: object, frameCount: count, clock: clock)
                if state.frame != last {
                    last = state.frame
                    _ = try? dispatch(object: object, event: "onframe", arguments: [.integer(Int32(state.frame))])
                }
                if !state.isPlaying { return stopFrameEvents(for: object) }
            }
        }
    }

    /// A once-only intro the markup starts itself (`autoplay="1" autoreplay="0"`) raises its frame
    /// events too. Project_DU_Television hides its 190x150 intro layer from `onFrame` at the end
    /// frame; with nothing raising it the finished layer stayed, clear but topmost, over the TV's
    /// face and took every click meant for the visualizer under it (B388). Loops are left alone:
    /// they have no end for a script to wait on.
    func startMarkupFrameEvents() {
        for object in loadedSkin.runtime.graph.allObjectsUnordered
        where object.tag.is(.animatedLayer) && object.attributes["autoplay"] == "1"
            && object.attributes["autoreplay"] == "0" && object.attributes["playing"] == nil {
            startFrameEvents(for: object)
        }
    }

    /// Ends `startFrameEvents` with the layer's `onStop()`, if it was running.
    func stopFrameEvents(for object: WasabiObject) {
        let timerID = TimerNamespace.frameEvents.id(for: object.stableID)
        guard timers.contains(id: timerID) else { return }
        timers.cancel(id: timerID)
        _ = try? dispatch(object: object, event: "onstop")
    }

    /// A script's `setAlternateText` clears itself: Moon Groove puts "Volume: 20%" and "Shuffle: On"
    /// on its ticker and never clears them, so the song title never came back (B258). Each write
    /// restarts the clock, so a held volume drag keeps its readout up.
    func expireAlternateText(of object: WasabiObject) {
        let id = object.stableID
        let timerID = TimerNamespace.alternateTextExpiry.id(for: id)
        guard object.attributes[WasabiTextMetrics.scriptAlternateTextKey]?.isEmpty == false
        else { return timers.cancel(id: timerID) }
        // ponytail: 2 s is a guess (MMD3 clears its own after 1 s); measure Winamp if a skin disagrees.
        _ = try? timers.schedule(id: timerID, period: 2) { [weak self] in
            guard let self else { return }
            timers.cancel(id: timerID)
            guard let object = loadedSkin.runtime.graph.object(withID: id),
                  object.setAttribute(WasabiTextMetrics.scriptAlternateTextKey, value: "") else { return }
            notifyObjectDidMutate(object)
        }
    }

    func cancelTargetAnimation(objectID: WasabiObjectID) {
        activeTargetAnimations.removeValue(forKey: objectID)
        timers.cancel(id: TimerNamespace.targetAnimation.id(for: objectID))
    }

    func reverseTargetAnimation(object: WasabiObject) {
        let id = object.stableID
        if var state = activeTargetAnimations[id] {
            state.targetX = state.startX
            state.targetY = state.startY
            state.targetW = state.startW
            state.targetH = state.startH
            state.targetAlpha = state.startAlpha
            activeTargetAnimations[id] = state
        } else {
            startTargetAnimation(object: object)
        }
    }
}
