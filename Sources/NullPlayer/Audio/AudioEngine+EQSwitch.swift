import Foundation

extension Notification.Name {
    /// Posted (object: the `AudioEngine`) when a control the user pressed switched the equalizer on or
    /// off through `AudioEngine.switchEQ(on:)`.
    static let equalizerSwitched = Notification.Name("equalizerSwitched")
    /// Posted (object: the `AudioEngine`) when an AIMP skin's EQ menu set a preset's gains, so
    /// NullPlayer's EQ window open beside it shows them.
    static let equalizerGainsChanged = Notification.Name("equalizerGainsChanged")
}

extension AudioEngine {
    /// Switches the equalizer on or off from a control the user pressed, and says so
    /// (`.equalizerSwitched`), so every window showing the switch follows: NullPlayer's EQ window's ON
    /// key and an AIMP skin's EQ key both switch through here and show the other's press. The
    /// session's saved state reads the engine (`AppStateManager`), so it follows too.
    func switchEQ(on enabled: Bool) {
        setEQEnabled(enabled)
        NotificationCenter.default.post(name: .equalizerSwitched, object: self)
    }
}
