import AppKit

extension AIMPSkinMainView {
    // MARK: - Sizing

    /// The edges a press at `point` (window coordinates) sizes; nil where the press is not the skin's:
    /// a subview owns the point (the library browser over the band), so AppKit gives it the press.
    /// The cursor asks the same question as the press does, so it matches what a press would do.
    func sizingEdges(atWindowPoint point: NSPoint) -> (right: Bool, bottom: Bool)? {
        guard let superview, hitTest(superview.convert(point, from: nil)) === self else { return nil }
        return sizing.edges(at: convert(point, from: nil), visible: sizingBounds.isEmpty ? bounds : sizingBounds, scale: uiScale)
    }

    /// The resize cursor a window point gets: the one its sizing band shows, nil off the band.
    func sizingCursor(atWindowPoint point: NSPoint) -> NSCursor? {
        sizingEdges(atWindowPoint: point).flatMap { .resize(horizontal: $0.right, vertical: $0.bottom, top: false, left: false) }
    }

    /// The band moved under a pointer that did not: a refit, a window move. Sets the cursor the pointer
    /// would get now, but only when this window is the topmost one under the pointer.
    func refreshSizingCursor() {
        guard let window, press.target == nil, sizing.drag == nil else { return }
        let screen = NSEvent.mouseLocation
        guard window.frame.contains(screen),
              NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == window.windowNumber else { return }
        resizeCursor.update(sizingCursor(atWindowPoint: window.convertPoint(fromScreen: screen)))
    }

    /// Follows a sizing drag: the window grows from its top-left corner, never below the form's
    /// natural size; each step's frame is drawn in place and its measure refits the window to it.
    /// Runs on the main thread per drag event, before the event returns: a step at the size it
    /// already shows draws nothing (the pointer moved less than a skin pixel), so a drag costs one
    /// draw per size it reaches.
    func resize() {
        guard let size = sizing.dragged(to: NSEvent.mouseLocation, scale: uiScale) else { return }
        search.end()
        guard size != sizing.canvas else { return }
        sizing.resized(to: size)
        invalidateContent()
        renderNow(inPlace: true)
    }

    /// A sizing drag ended: the size it left is kept for the skin, and drawn once more, measured with
    /// what the pointer reveals (a drag's frames measure only what they draw), so the window holds
    /// still as that comes and goes. A drag's frame still on its way lands out of date: one at the
    /// final size refits as any frame at the canvas's size does, one at another is dropped.
    func endResize() {
        sizing.drag = nil
        keep(sizing.kept(sizing.canvas))
        invalidateContent()
        renderNow()
    }

    /// A sizable window fills its screen's visible area from its top-left corner, and back to the
    /// size and place it had; a place no screen shows now is brought back within reach.
    func toggleMaximized() {
        guard sizing.edge != nil, let window, let screen = window.screen?.visibleFrame else { return }
        search.end()
        let topLeft = sizing.toggleMaximized(screen: screen, scale: uiScale, from: NSPoint(x: window.frame.minX, y: window.frame.maxY))
        invalidateContent()
        renderNow()
        window.setFrameTopLeftPoint(topLeft)
        if sizing.unmaximized == nil, let rescued = WindowManager.shared.rescuedOrigin(for: window) { window.setFrameOrigin(rescued) }
        keep(sizing.kept(sizing.unmaximized ?? sizing.canvas))
    }

    /// The skin's state turned a page (`pages`) or showed or hid an item (`shown`), anywhere: a key in
    /// another window, a script, a menu. A window the user sizes takes the size of the view a page
    /// turn showed (Bento's basic and advanced views), its top-left corner kept; a fixed window grows
    /// to hold what is now shown, and back (Cassette-3D's VU meter panel, LX-tix's panels shown by its
    /// main window's keys), and keeps its size within a turned page's limits (Flo 4K's Mode 2). Measured on the AIMP queue, as frames are (`AIMPSkinSizing.measure`);
    /// until the measure lands the form draws nothing new, so no frame shows the new content at the
    /// old size. One measure is out at a time: what is asked meanwhile is measured, from the state
    /// as it then stands, once it lands. `redraws` false: a refit that changes the size draws nothing
    /// itself (a skin's first fit, whose caller draws next).
    func refit(pages: Bool, shown: Bool, redraws: Bool = true) {
        if refits.measuring {
            refits.asked = (pages || refits.asked?.pages == true, shown || refits.asked?.shown == true)
            return
        }
        guard let refit = sizing.refit(runtime?.skin, form: formName, state: skinState, pages: pages, shown: shown) else { return }
        refits.measuring = true
        let skin = generation.skin
        scheduler.measure(refit) { [weak self] measure in
            guard let self else { return }
            self.refits.measuring = false
            // A skin switched meanwhile (`skinDidChange`) is measured anew.
            if skin == self.generation.skin, self.sizing.apply(measure) {
                self.invalidateContent()
                self.refreshSizingCursor()
                if redraws { self.refits.renderWaits = true }
            }
            // A script's sizes waited for it, and are set now, clamped to what the form shows. Dropped
            // when the skin changed: they were the outgoing skin's script's, and its window is gone.
            let places = self.refits.placesWaiting
            self.refits.placesWaiting = []
            if skin == self.generation.skin, !places.isEmpty {
                // Set now, then fitted again: the fit measured the form before these sizes, and a fixed
                // form's height is its fit grown from the script's floor, so the frame waits for the measure.
                let changed = places.map { self.scriptSize($0.side, $0.value) }.contains(true)
                if changed { self.invalidateContent() }
                self.refits.renderWaits = true
                self.refit(pages: false, shown: true)
            }
            // The frame held for it, before any refit asked meanwhile is measured: under a script
            // that shows and hides every tick, frames keep coming, at most one refit behind.
            if self.refits.renderWaits {
                self.refits.renderWaits = false
                self.renderNow()
            }
            if let asked = self.refits.asked {
                self.refits.asked = nil
                self.refit(pages: asked.pages, shown: asked.shown)
            }
        }
    }

    /// The name a script knows the form by (`AIMPSkinHostState.places`, `maximized`): the main form's
    /// for the deck, else the form's own.
    var scriptName: String { formName ?? AIMPFormRole.mainForm }

    /// Where the form is, as its scripts read it (`AIMPSkinHostState.places`): its canvas's top-left
    /// corner on its screen's visible area (AIMP's window is its canvas), and its size, in skin
    /// pixels. Nil while it has no window (a form not shown yet).
    var scriptPlace: CGRect? {
        guard let window, let screen = screenArea else { return nil }
        let corner = Self.skinPixels(of: canvasTopLeft(forWindowTopLeft: NSPoint(x: window.frame.minX, y: window.frame.maxY)),
                                     on: screen, scale: uiScale)
        return CGRect(x: corner.x.rounded(), y: corner.y.rounded(), width: sizing.canvas.width, height: sizing.canvas.height)
    }

    /// A point on `screen` (a visible area) as a script counts it: skin pixels from the area's top-left.
    static func skinPixels(of point: NSPoint, on screen: CGRect, scale: CGFloat) -> CGPoint {
        CGPoint(x: (point.x - screen.minX) / scale, y: (screen.maxY - point.y) / scale)
    }

    /// `skinPixels(of:on:scale:)` the other way round.
    static func screenPoint(ofSkinPixels place: CGPoint, on screen: CGRect, scale: CGFloat) -> NSPoint {
        NSPoint(x: screen.minX + place.x * scale, y: screen.maxY - place.y * scale)
    }

    /// The form's screen, whole, in skin pixels (`AIMPSkinHostState.monitors`).
    var scriptMonitor: CGSize? {
        guard let screen = window?.screen ?? NSScreen.main else { return nil }
        return CGSize(width: (screen.frame.width / uiScale).rounded(), height: (screen.frame.height / uiScale).rounded())
    }

    /// The visible area of the form's screen (the main screen while it has no window).
    private var screenArea: CGRect? { (window?.screen ?? NSScreen.main)?.visibleFrame }

    /// A script moved or sized the form (`AIMPSkinCommand.place`), in skin pixels from its screen's
    /// visible area: the deck's window moved by its canvas's top-left corner and brought back within
    /// reach of a screen, as a maximize's is (a form window's move is its materializer's, which keeps
    /// it as its place from the deck); sized within the form's limits (`AIMPSkinSizing.scripted`),
    /// window or not, and kept for the skin.
    func place(_ side: AIMPSkinFormSide, _ value: Double) {
        guard let screen = screenArea else { return }
        // Left and Top only move the window, which no measure reads, so they apply at once. Width and
        // Height change what the measure reads (the sizes it clamps to), so they wait for it.
        switch side {
        case .left, .top:
            guard let window else { return }
            let corner = canvasTopLeft(forWindowTopLeft: NSPoint(x: window.frame.minX, y: window.frame.maxY))
            var moved = Self.skinPixels(of: corner, on: screen, scale: uiScale)
            if side == .left { moved.x = value } else { moved.y = value }
            window.setFrameTopLeftPoint(windowTopLeft(forCanvasTopLeft: Self.screenPoint(ofSkinPixels: moved, on: screen, scale: uiScale)))
            if let rescued = WindowManager.shared.rescuedOrigin(for: window) { window.setFrameOrigin(rescued) }
        case .width, .height:
            // A measure under way is of what the same script just showed: the size waits for it, so
            // its limits are the new content's. A4's layout keys set the layout, then the deck's
            // width and height to 1, as small as that layout goes (AIMP 5.40: 928x619 to 428x234).
            if refits.measuring {
                refits.placesWaiting.append((side, value))
                return
            }
            guard scriptSize(side, value) else { return }
            invalidateContent()
            renderNow()
        }
    }

    /// Sets a script's size on the form (`AIMPSkinSizing.scripted`) and keeps it for the skin; true
    /// when the canvas changed. Draws nothing: `place` and a replayed size each do their own.
    private func scriptSize(_ side: AIMPSkinFormSide, _ value: Double) -> Bool {
        guard let screen = screenArea else { return false }
        let room = CGSize(width: screen.width / uiScale, height: screen.height / uiScale)
        let changed = sizing.scripted(side, value, screen: room)
        keep(sizing.kept(sizing.scriptedSize ?? sizing.canvas))
        return changed
    }

    /// Centres the form's window on its screen at its canvas's size, as AIMP opens a skin's main form
    /// the first time it is shown.
    func centerOnScreen() {
        guard let window, let screen = screenArea else { return }
        let canvas = NSPoint(x: (screen.midX - sizing.canvas.width * uiScale / 2).rounded(),
                             y: (screen.midY + sizing.canvas.height * uiScale / 2).rounded())
        window.setFrameTopLeftPoint(windowTopLeft(forCanvasTopLeft: canvas))
    }

    /// The size the next load of this skin's form starts at.
    private func keep(_ size: CGSize) {
        runtime?.records?.setSize(size, form: formName)
    }
}
