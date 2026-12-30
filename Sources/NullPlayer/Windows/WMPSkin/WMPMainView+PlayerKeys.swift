import AppKit

extension WMPMainView {
    /// The main window's other keys (`MainWindowKeys`), once the skin, a control Tab reached and a hosted
    /// film or effect have refused them. The transport goes through the host, as the skin's own buttons
    /// do: a cast takes it, and a playing film takes play, pause and stop. Next and previous move the
    /// queue behind a film that is not cast, as the skin's buttons do (W328).
    func playerKeyHandled(_ event: NSEvent) -> Bool {
        MainWindowKeys.performCommand(event) { key in
            let action: WMPTransportAction = switch key {
            case .playPause: currentSnapshot.state == .playing ? .pause : .play
            case .previous: .previous
            case .play: .play
            case .pause: .pause
            case .stop, .stopPlaying: .stop
            case .next: .next
            case .shuffle: .toggleShuffle
            case .repeat: .toggleRepeat
            }
            onAction?(action, nil)
        }
    }
}
