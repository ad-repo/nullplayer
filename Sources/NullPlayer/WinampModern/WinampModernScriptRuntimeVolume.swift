import Foundation

/// The volume as the scripts were last told it, 0…255, and the level a skin's own `setVolume` has still
/// to be told of.
struct WinampModernAnnouncedVolume {
    /// −1 before the first. One per skin, and written by `setVolume` as well as by the window's poll:
    /// when only the poll kept it, a skin's own `setVolume` was announced a second time on the next tick.
    /// Alpha Media Player X5's mute takes an `onVolumeChanged` it did not expect as the user moving the
    /// volume, and un-muted.
    private(set) var level: Int32 = -1
    private var pending: Int32?

    /// Records the level and answers whether it moved.
    @discardableResult
    mutating func record(_ level: Int32) -> Bool {
        defer { self.level = level }
        return self.level != level
    }

    /// Keeps a level to announce later. A newer one replaces it.
    mutating func hold(_ level: Int32) { pending = level }

    mutating func takePending() -> Int32? {
        defer { pending = nil }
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
    func announceOwnVolumeChange(_ level: Int32) {
        // From `host.volume`, not `level`, so the poll's reading of the same volume compares equal after
        // a float round trip.
        announcedVolume.record(Self.volumeLevel(host.volume))
        guard !isDispatching(event: Self.volumeChangedEvent) else { return }
        announcedVolume.hold(level)
        if !isDispatchingEvent { announcePendingVolume() }
    }

    func announcePendingVolume() {
        guard let level = announcedVolume.takePending() else { return }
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
