import AppKit

extension WMPMainView {
    /// The main window's other keys (`MainWindowKeys`), once the skin, its focused control and a hosted
    /// film or effect have refused them. The transport goes through the host, as the skin's own buttons
    /// do, so a cast or a playing film takes it.
    func playerKeyHandled(_ event: NSEvent, isPlaying: Bool) -> Bool {
        guard let command = MainWindowKeys.command(for: event) else { return false }
        if MainWindowKeys.performWindowToggle(command) { return true }
        switch command {
        case .playPause: onAction?(isPlaying ? .pause : .play, nil)
        case .previous: onAction?(.previous, nil)
        case .play: onAction?(.play, nil)
        case .pause: onAction?(.pause, nil)
        case .stop: onAction?(.stop, nil)
        case .next: onAction?(.next, nil)
        case .shuffle: onAction?(.toggleShuffle, nil)
        case .repeat: onAction?(.toggleRepeat, nil)
        case .library, .equalizer, .playlist: break
        }
        return true
    }
}
