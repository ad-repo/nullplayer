import CoreGraphics

/// A queue's row under the pointer (skins.md § *A play queue*), all measured in Plexamp 5.1.0-beta.6.
extension PlexampRenderer {
    /// An item of `list`, and the swipe under way on it: one that reads `item.swipe`/`item.swipeX` draws the swipe itself. Any
    /// other slides whole with the pointer and uncovers a red pill with a trash can that fills once letting go takes the row
    /// out, or in a list with `"swiped": "none"` fades as it goes, with nothing behind it.
    func drawSwiped(_ item: PlexampSceneNode, of list: PlexampSceneNode, in dc: PlexampDrawContext) {
        let ctx = dc.cg
        // A row held and dragged rides with the pointer, over the rest.
        if let held = content.held, item.queueIndex == held.index {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(held.y))
            ctx.setShadow(offset: CGSize(width: 0, height: -4 * dc.pixelScale), blur: 12 * dc.pixelScale, color: CGColor(gray: 0, alpha: 0.35))
            draw(item, in: dc.covered)
            ctx.restoreGState()
            return
        }
        guard let swipe = content.swipe, swipe.x < 0, item.queueIndex == swipe.index,
              !item.node.readsItemSwipe else { draw(item, in: dc); return }
        let share = -swipe.x / max(swipe.width, 1), fades = list.node.properties["swiped"] as? String == "none"
        if !fades { drawTrash(behind: item.frame, pull: CGFloat(-swipe.x), isArmed: share >= PlexampSkinContent.swipeArms, ctx) }
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(swipe.x), y: 0)
        if fades { dc.transparencyLayer(opacity: max(0, 1 - 0.8 * share)) { draw(item, in: $0) } } else { draw(item, in: dc) }
        ctx.restoreGState()
    }

    /// The red a row pulled `pull` points aside uncovers.
    private func drawTrash(behind row: CGRect, pull: CGFloat, isArmed: Bool, _ ctx: CGContext) {
        // What the row has uncovered of its own place: never more than the row is wide, however far it is pulled.
        let gap: CGFloat = 4, reveal = min(pull, row.width)
        let pill = CGRect(x: row.maxX - reveal + gap, y: row.minY + gap, width: reveal - 2 * gap, height: row.height - 2 * gap)
        guard reveal > 2 * gap, pill.height > 0 else { return }
        let corner = min(12, pill.width / 2, pill.height / 2)
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.setFillColor(CGColor(srgbRed: 233 / 255, green: 91 / 255, blue: 67 / 255, alpha: 1))
        ctx.fillPath()
        // In its middle, and no further than 35 points from its right; it grows and fades in over the first 30.
        let shown = min(1, pull / 30), side = Self.trashSide * (0.6 + 0.4 * shown), x = max(pill.midX, pill.maxX - 35)
        ctx.saveGState()
        ctx.setAlpha(shown)
        drawIcon(named: isArmed ? "trash-filled" : "trash", color: 0xFFFF_FFFF, in: CGRect(x: x - side / 2, y: pill.midY - side / 2, width: side, height: side), ctx)
        ctx.restoreGState()
    }

    private static let trashSide: CGFloat = 22
}
