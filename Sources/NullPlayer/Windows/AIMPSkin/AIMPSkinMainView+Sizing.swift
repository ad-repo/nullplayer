import AppKit

extension AIMPSkinMainView {
    // MARK: - Sizing

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let edge = sizing.edge.map({ $0 * uiScale }) else { return }
        let bounds = sizingBounds.isEmpty ? self.bounds : sizingBounds
        // A view of fixed width sizes only down (Bento's basic view); one held to its height only
        // across (RealPlayer 10 with its playlist hidden).
        guard sizing.fixedWidth == nil else {
            if sizing.sizesHeight { addCursorRect(NSRect(x: 0, y: bounds.maxY - edge, width: bounds.width, height: edge), cursor: .resizeUpDown) }
            return
        }
        guard sizing.sizesHeight else {
            addCursorRect(NSRect(x: bounds.maxX - edge, y: 0, width: edge, height: bounds.height), cursor: .resizeLeftRight)
            return
        }
        addCursorRect(NSRect(x: bounds.maxX - edge, y: 0, width: edge, height: bounds.height - edge), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: 0, y: bounds.maxY - edge, width: bounds.width - edge, height: edge), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: bounds.maxX - edge, y: bounds.maxY - edge, width: edge, height: edge),
                      cursor: .diagonalResize(top: false, left: false))
    }

    /// Follows a sizing drag: the window grows from its top-left corner, never below the form's
    /// natural size; the redraw's measure refits it.
    func resize() {
        guard let size = sizing.dragged(to: NSEvent.mouseLocation, scale: uiScale) else { return }
        search.end()
        sizing.canvas = size
        invalidateContent()
        renderNow()
    }

    /// A sizing drag ended: the size it left is kept for the skin.
    func endResize() {
        sizing.drag = nil
        keep(sizing.kept(sizing.canvas))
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
    /// main window's keys). Measured on the AIMP queue, as frames are (`AIMPSkinSizing.measure`);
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
                // A form the user sizes has sizing cursors: a turn or a held height moves them.
                if self.sizing.edge != nil { self.window?.invalidateCursorRects(for: self) }
                self.invalidateContent()
                if redraws { self.refits.renderWaits = true }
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

    /// The size the next load of this skin's form starts at.
    private func keep(_ size: CGSize) {
        runtime?.records?.setSize(size, form: formName)
    }
}
