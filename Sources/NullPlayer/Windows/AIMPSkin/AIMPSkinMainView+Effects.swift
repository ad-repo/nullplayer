import AppKit

/// NullPlayer's visual effects in a skin's visualization displays (`AIMPVisualMode.effects`,
/// ad-repo/nullplayer#1041, #1044): one `SkinEffectsSurfaceView` over each display the frame drew, on
/// `SkinEffectSelection.aimp`, as Sonique's navigator screen hosts one. Its choice is the family's
/// own, never the Visualizations window's. The painter leaves the display black beneath it, and the
/// surface takes no clicks, so the display's right click still opens its menu, where the effect is
/// chosen (`AIMPSkinMainWindowController.visualizationMenu`).
extension AIMPSkinMainView {
    /// One surface over each display in the last frame while the skin shows effects, none otherwise;
    /// each drawing only while a track plays in a window on screen.
    func layoutEffects() {
        let shows = skinState.script.visualMode == .effects && shownRect.width > 0 && shownRect.height > 0
        let rects = shows ? (drawnFrame?.visualizations ?? []).map(viewRect).filter { !$0.isEmpty } : []
        while effects.count > rects.count { effects.removeLast().removeFromSuperview() }
        for (index, rect) in rects.enumerated() {
            if index == effects.count {
                let surface = SkinEffectsSurfaceView(frame: rect, selection: .aimp)
                addSubview(surface, positioned: .below, relativeTo: effectsCover)
                effects.append(surface)
            }
            if effects[index].frame != rect { effects[index].frame = rect }
        }
        updateEffectsActivity()
    }

    /// The skin's own drawing over the displays, above every surface: only while a surface draws. Paused,
    /// the base frame already holds the display's art, and a cover would paint it a second time.
    private func layoutEffectsCover() {
        guard !effects.isEmpty, effects.contains(where: \.isActive), drawnFrame?.effectsCover != nil else {
            effectsCover?.removeFromSuperview()
            effectsCover = nil
            return
        }
        let cover = effectsCover ?? AIMPSkinEffectsCoverView(frame: bounds)
        effectsCover = cover
        // Once: this runs on every drawn frame, and a surface made later goes in below it.
        if cover.superview == nil { addSubview(cover) }
        if cover.frame != bounds { cover.frame = bounds }
        cover.needsDisplay = true
    }

    /// Whether the surfaces draw: a track playing in a window on screen. The runtime calls this on
    /// every playback and window change, not only on a drawn frame, so a window hidden mid-effect
    /// stops its surface.
    func updateEffectsActivity() {
        let active = runtime?.player.playState == .playing && window != nil && isSeen
        effects.forEach { $0.setActive(active) }
        layoutEffectsCover()
    }

    func updateEffectsSpectrum(_ levels: [Float]) { effects.forEach { $0.updateSpectrum(levels) } }

    /// The running effect's options, from the display at `point` (in this view), else the first's; nil with
    /// no surface shown.
    func effectsMenu(at point: NSPoint?) -> NSMenu? {
        let surface = point.flatMap { point in effects.first { $0.frame.contains(point) } } ?? effects.first
        return surface.map { surface in
            let menu = NSMenu()
            surface.optionItems().forEach(menu.addItem)
            return menu
        }
    }
}

/// Draws the skin's `effectsCover` over the effects surfaces, and takes no clicks: the skin's keys under it do.
final class AIMPSkinEffectsCoverView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let view = superview as? AIMPSkinMainView, let frame = view.drawnFrame, let cover = frame.effectsCover,
              let context = NSGraphicsContext.current?.cgContext else { return }
        view.paint(cover, of: frame, in: context)
    }
}
