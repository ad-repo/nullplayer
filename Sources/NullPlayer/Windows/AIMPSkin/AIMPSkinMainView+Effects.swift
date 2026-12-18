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
        let active = runtime?.player.playState == .playing && window?.isVisible == true
        for (index, rect) in rects.enumerated() {
            if index == effects.count {
                let surface = SkinEffectsSurfaceView(frame: rect, selection: .aimp)
                addSubview(surface)
                effects.append(surface)
            }
            if effects[index].frame != rect { effects[index].frame = rect }
            effects[index].setActive(active)
        }
    }

    func updateEffectsSpectrum(_ levels: [Float]) { effects.forEach { $0.updateSpectrum(levels) } }

    /// The effects' own menu (Effect ▸, then the running one's options); nil with no surface shown.
    var effectsMenu: NSMenu? { effects.first?.buildMenu() }
}
