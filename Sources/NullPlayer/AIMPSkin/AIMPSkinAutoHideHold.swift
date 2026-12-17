/// What the skin's bindings read as hidden by `AutoHide` (`AIMPSkinState.Script.autoHidden`), from what
/// each frame's layout hid, held still where the two feed each other round and round.
///
/// AIMP's window keeps the size the user gave it, and `AutoHide` hides what does not fit it.
/// NullPlayer's deck takes the size of what it shows, so an item `AutoHide` hides can change the
/// size that judges it: Soot's `AioTrigger`, hidden, hides its AIO pane through a binding, the deck
/// narrows to 410 px, and at 410 px the layout hides other items and not it; shown, it shows the
/// pane, the deck widens to 752 px, and the layout hides it again (row 141, both widths several
/// times a second). A frame that offers back the set before last, within a second, is that cycle:
/// what either set hides stays hidden (Soot settles narrow, as it opens) until a frame offers a set
/// outside the two (a resize, a panel opened or closed).
struct AIMPSkinAutoHideHold: Sendable {
    /// How soon a set must come back to count as the cycle, not the user's doing (a resize narrow,
    /// wide and narrow again, each a frame's change, takes longer).
    static let cycleWindow = 1.0

    /// The set before the one applied now, and when the one now was applied.
    private var previous: (set: Set<String>, clock: Double)?
    /// The two sets held as one, while frames keep offering one of them.
    private var cycle: (Set<String>, Set<String>)?

    /// The set to apply when a frame drawn at `clock` offers `offered` and `current` is applied;
    /// nil to leave `current`.
    mutating func settle(_ offered: Set<String>, current: Set<String>, clock: Double) -> Set<String>? {
        if let (a, b) = cycle {
            if offered == a || offered == b { return nil }
            cycle = nil
        }
        guard offered != current else { return nil }
        if let previous, offered == previous.set, clock - previous.clock < Self.cycleWindow {
            cycle = (offered, current)
            self.previous = nil
            return offered.union(current)
        }
        previous = (current, clock)
        return offered
    }
}
