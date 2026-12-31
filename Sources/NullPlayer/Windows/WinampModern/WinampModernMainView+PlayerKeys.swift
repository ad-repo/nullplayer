import AppKit

extension WinampModernMainView {
    /// The main window's other keys (`MainWindowKeys`), in any of the skin's windows. Asked last, so the
    /// skin's accelerators, a parked film's keys and a visualization's R, F, P and C keep theirs. The
    /// transport goes through the host, as the skin's own buttons do, so a playing film takes it.
    func playerKeyHandled(_ event: NSEvent) -> Bool {
        if event.keyCode == 36, returnIsThePlaylists { return false }
        return MainWindowKeys.performCommand(event) { key in
            switch key {
            case .playPause: host.playbackState == .playing ? host.pause() : host.play()
            case .previous: host.previous()
            case .play: host.play()
            case .pause: host.pause()
            case .stop, .stopPlaying: host.stop()
            case .next: host.next()
            case .shuffle: host.shuffleEnabled.toggle()
            case .repeat: host.repeatEnabled.toggle()
            }
            updatePlaybackState()
        }
    }

    /// Return is not Stop in the skin's playlist window, nor after a click on a playlist row in any
    /// window: every other family's playlist plays the selected row with it.
    private var returnIsThePlaylists: Bool {
        playlistHasFocus || (!isPlayerView && renderer.componentHolders().contains { $0.kind == .playlist })
    }
}
