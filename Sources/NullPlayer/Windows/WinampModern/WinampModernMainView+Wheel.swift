import AppKit

extension WinampModernMainView {
    /// The wheel, in order: a list under the pointer, the skin's own scripts, and over the player
    /// window the volume.
    override func scrollWheel(with event: NSEvent) {
        // Fed every event, so a trackpad swipe's first one starts its count.
        let steps = wheelStepper.steps(for: event)
        // What another taker scrolled is no part of a volume step.
        var turnsVolume = false
        defer { if !turnsVolume { wheelStepper = ScrollWheelStepper() } }
        let point = skinPoint(convert(event.locationInWindow, from: nil))
        let delta = event.deltaY > 0 ? -1 : (event.deltaY < 0 ? 1 : 0)
        // The renderer has no scrollbar support, so the wheel is the *only* way down a colour-theme
        // list — and mmd3's has 82 rows.
        if let list = renderer.colorThemeList(at: point) {
            guard delta != 0 else { return }
            renderer.scrollColorThemeList(byRows: delta, in: list.object)
            needsDisplay = true
            return
        }
        // A script-filled `<list>` — the playlist search results. Same reason as the colour-theme
        // list above: the renderer draws no scrollbar, so the wheel is the only way down it.
        if let list = renderer.guiList(at: point) {
            guard delta != 0 else { return }
            renderer.scrollGuiList(byRows: delta, in: list)
            needsDisplay = true
            return
        }
        let holder = renderer.componentHolder(at: point)
        if let holder, holder.kind == .playlist,
           let rowCount = componentHost?.playlistSnapshot().rows.count {
            guard delta != 0 else { return }
            renderer.scrollPlaylist(byRows: delta, rowCount: rowCount, in: holder.frame,
                                    holder: holder.object)
            needsDisplay = true
            return
        }
        // Everything else the wheel can scroll belongs to the skin: Big Bento Modern's settings pages,
        // the ClassicPro engine's drawers.
        if delta != 0, scripts.dispatchWheel(up: delta < 0, at: renderer.layout) {
            needsDisplay = true
            return
        }
        // Then it is the volume, as over Classic's main window. Not over a list, the library's
        // included: it hands on a turn it has no use for.
        guard isPlayerView, holder?.kind != .playlist, holder?.kind != .library else {
            super.scrollWheel(with: event)
            return
        }
        turnsVolume = true
        if steps != 0 { stepVolume(steps) }
    }

    /// The same 5% step the arrow keys take (B299), for the wheel and a skin's `VOLUME_UP`/`VOLUME_DOWN`
    /// buttons. The engine announces no change, so the skin's slider and readout are told here.
    func stepVolume(_ steps: Int) {
        host.volume += Double(steps) * MainWindowKeys.volumeStep
        updatePlaybackState()
    }
}
