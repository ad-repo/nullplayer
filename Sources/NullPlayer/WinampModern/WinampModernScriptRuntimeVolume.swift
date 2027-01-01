import Foundation

/// The volume as the scripts know it, 0…255, and whether a skin's own `setVolume` has still to be
/// announced.
struct WinampModernAnnouncedVolume {
    /// −1 before the first. One per skin, and written by `setVolume` as well as by the window's poll:
    /// when only the poll kept it, a skin's own `setVolume` was announced a second time on the next tick.
    /// Alpha Media Player X5's mute takes an `onVolumeChanged` it did not expect as the user moving the
    /// volume, and un-muted.
    private(set) var level: Int32 = -1
    private var pending = false

    /// Records the level and answers whether it moved. A move ends the wait of an older `setVolume`:
    /// its level is no longer the volume.
    @discardableResult
    mutating func record(_ level: Int32) -> Bool {
        guard self.level != level else { return false }
        self.level = level
        pending = false
        return true
    }

    /// Leaves the volume to be announced later.
    mutating func hold() { pending = true }

    mutating func takePending() -> Bool {
        defer { pending = false }
        return pending
    }
}

/// The volume event funnel: a skin's own `setVolume`, and changes made outside it, into
/// `onVolumeChanged`.
extension WinampModernScriptRuntime {
    private static let volumeChangedEvent = "onvolumechanged"

    static func volumeLevel(_ volume: Double) -> Int32 { Int32(max(0, min(255, volume * 255))) }

    /// Announce a skin's own `setVolume`, **after** the handler that called it. Winamp 5.9.2 does, and a
    /// mute is written against it: Quinto Black CT calls `setVolume(0)` and only then sets the flag that
    /// tells its `onVolumeChanged` the change was its own. Announced from inside the call, the skin took
    /// its mute for the user moving the volume, forgot it was muted, and the next click saved 0 as the
    /// level to return to.
    ///
    /// A handler that sets the volume twice is told once, of the last level, as in Winamp 5.9.2.
    ///
    /// A `setVolume` inside `onVolumeChanged` is not announced. Winamp 5.9.2 does announce it (B501);
    /// doing so here needs a bound, or two handlers that set the volume in turn would go round forever.
    func announceOwnVolumeChange() {
        announcedVolume.record(Self.volumeLevel(host.volume))
        guard !isDispatching(event: Self.volumeChangedEvent) else { return }
        announcedVolume.hold()
    }

    func announcePendingVolume() {
        guard announcedVolume.takePending() else { return }
        // Read now: the handler may have moved a volume slider after its `setVolume`, which records nothing.
        let level = Self.volumeLevel(host.volume)
        announcedVolume.record(level)
        _ = try? dispatchSystem(event: Self.volumeChangedEvent, arguments: [.integer(level)])
    }

    /// Announce a volume change made outside the skin — the menu bar, a keyboard shortcut, another
    /// window — so a readout the skin drives from `onVolumeChanged` does not sit on a stale number.
    func announceVolumeIfChanged() {
        let level = Self.volumeLevel(host.volume)
        guard announcedVolume.record(level) else { return }
        _ = try? dispatchSystem(event: Self.volumeChangedEvent, arguments: [.integer(level)])
    }
}
