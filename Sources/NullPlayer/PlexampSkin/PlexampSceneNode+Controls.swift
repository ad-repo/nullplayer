import Foundation

/// What a press on a laid-out node does.
extension PlexampSceneNode {
    /// What a tap on a text does: its `action`, `""` for nothing; without one, a text showing `{end}`
    /// switches it and one showing the track's words opens the menu (skins.md § `text`: `action`).
    var textAction: String {
        if let action = node.properties["action"] as? String { return action }
        let text = (node.properties["text"] as? String) ?? ""
        if text.contains("{end}") { return "endFormat" }
        if !links.isEmpty { return "menu" }
        if ["{title}", "{artist}", "{album}", "{albumYear}"].contains(where: text.contains) { return "menu" }
        return ""
    }

    /// Whether a press on it does anything.
    var isControl: Bool {
        if isOutOfReach { return false }
        if isLyricRow || node.scrollBarList != nil { return true }
        switch type {
        case "button", "seek", "seekprint", "volume", "dial": return true
        case "text": return !textAction.isEmpty || !links.isEmpty
        case "widget": return PlexampRatingWidget.isOne(self)
        default: return node.properties["role"] as? String == "button"
        }
    }

    /// The part of a scroll bar that shows where its list is, straight inside its track.
    var thumb: PlexampSceneNode? { children.first { $0.node.properties["thumb"] as? String == node.properties["dragScroll"] as? String } }

    /// How far into a scroll bar's thumb a press at `p` takes hold of it: where it is on it, or its middle from elsewhere on the
    /// track (measured in Plexamp 5.1.0-beta.6).
    func thumbGrip(at p: CGPoint) -> CGFloat {
        guard let f = thumb?.frame else { return 0 }
        let isAcross = frame.width > frame.height
        return f.contains(p) ? (isAcross ? p.x - f.minX : p.y - f.minY) : (isAcross ? f.width : f.height) / 2
    }

    /// The share of its list a scroll bar held at `p` by that much of its thumb stands for.
    func scrollShare(at p: CGPoint, grip: CGFloat) -> CGFloat {
        let size = thumb?.frame.size ?? .zero, isAcross = frame.width > frame.height
        let room = isAcross ? frame.width - size.width : frame.height - size.height
        return min(1, max(0, ((isAcross ? p.x - frame.minX : p.y - frame.minY) - grip) / max(room, 1)))
    }

    /// A whole entry of a list of lyrics the listener scrolls: a tap goes to it.
    var isLyricRow: Bool { lyric?.isBrowsed == true && !isOutOfReach }

    /// The node's `drag` number, 1 for `true`; nil for one a drag doesn't take hold of (language.md § *Drags*).
    var dragID: Int? {
        if isOutOfReach { return nil }
        return (node.properties["drag"] as? NSNumber).map(\.intValue).flatMap { $0 >= 1 ? $0 : nil }
    }

    /// Whether it takes only sideways drags where a list lies under it, and a trackpad's sideways swipes (`"axis": "x"`).
    var dragsAcross: Bool { dragID != nil && node.properties["axis"] as? String == "x" }

    /// The pointer's look over it (skins.md: `cursor`): its own, or else a control's or a drag's; nil to leave it to what it is in.
    var cursor: String? {
        if isOutOfReach { return nil }
        return node.properties["cursor"] as? String ?? (isControl ? "pointer" : dragID != nil ? "grab" : nil)
    }

    /// Whether a press on it does something, as a control or a drag.
    var takesPress: Bool { isControl || dragID != nil }

    /// Its frame and `dragMargin` points round it (8 unless given): where a drag takes hold of it.
    var dragReach: CGRect {
        let margin = (node.properties["dragMargin"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 8
        return frame.insetBy(dx: -margin, dy: -margin)
    }
}

extension PlexampNode {
    /// The controls whose `…Control` input has another name than the key's action (skins.md § *Transport controls*).
    private static let controls = ["toggle": "playPause", "prev": "previous", "nextAlbum": "next", "skipBack": "seek", "skipForward": "seek"]

    /// Whether the player takes what it stands for: 0 it does, 1 it is disabled, 2 hidden. An entry's `play` is only ever inert.
    func controlState(_ machine: PlexampMachine, inEntry: Bool) -> Int {
        let control: String
        switch type {
        case "seek", "seekprint": control = "seek"
        case "dial" where PlexampDial(self).targets == ["seek"]: control = "seek"
        case "button":
            guard let action = properties["action"] as? String else { return 0 }
            if inEntry, action == "play" { return machine.inputs["nextControl"].whole == 2 ? 1 : 0 }
            control = Self.controls[action] ?? action
        default: return 0
        }
        return machine.inputs[control + "Control"].whole
    }
}
