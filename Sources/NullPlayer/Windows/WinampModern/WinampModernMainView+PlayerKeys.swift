import AppKit

extension WinampModernMainView {
    /// The main window's other keys (`MainWindowKeys`), in any of the skin's windows. Asked last, so the
    /// skin's accelerators, a parked film and a visualization's R, F, P and C keep theirs. The transport
    /// goes through the host, as the skin's own buttons do, so a playing film takes it.
    ///
    /// Return after a click in the playlist is not Stop: every other family's playlist plays the
    /// selected row with it.
    func playerKeyHandled(_ event: NSEvent, playlistHasFocus: Bool) -> Bool {
        guard let command = MainWindowKeys.command(for: event),
              !(playlistHasFocus && event.keyCode == 36) else { return false }
        if MainWindowKeys.performWindowToggle(command) { return true }
        switch command {
        case .playPause: host.playbackState == .playing ? host.pause() : host.play()
        case .previous: host.previous()
        case .play: host.play()
        case .pause: host.pause()
        case .stop: host.stop()
        case .next: host.next()
        case .shuffle: host.shuffleEnabled.toggle()
        case .repeat: host.repeatEnabled.toggle()
        case .library, .equalizer, .playlist: break
        }
        updatePlaybackState()
        return true
    }
}
