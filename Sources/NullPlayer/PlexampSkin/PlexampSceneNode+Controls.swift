import Foundation

/// What a press on a laid-out node does.
extension PlexampSceneNode {
    /// What a tap on a text does: its `action`, `""` for nothing; without one, a text showing `{end}`
    /// switches it and one showing the track's words opens the menu (skins.md § `text`: `action`).
    var textAction: String {
        if let action = node.properties["action"] as? String { return action }
        let text = (node.properties["text"] as? String) ?? ""
        if text.contains("{end}") { return "endFormat" }
        if ["{title}", "{artist}", "{album}", "{albumYear}"].contains(where: text.contains) { return "menu" }
        return ""
    }

    /// Whether a press on it does anything.
    var isControl: Bool {
        if isOutOfReach { return false }
        if isLyricRow || node.scrollBarList != nil { return true }
        switch type {
        case "button", "seek", "seekprint", "volume", "dial": return true
        case "text": return !textAction.isEmpty
        case "widget": return PlexampRatingWidget.isOne(self)
        default: return node.properties["role"] as? String == "button"
        }
    }

    /// A whole entry of a list of lyrics the listener scrolls: a tap goes to it.
    var isLyricRow: Bool { lyric?.isBrowsed == true && !isOutOfReach }

    /// The node's `drag` number, 1 for `true`; nil for one a drag doesn't take hold of (language.md § *Drags*).
    var dragID: Int? {
        if isOutOfReach { return nil }
        return (node.properties["drag"] as? NSNumber).map(\.intValue).flatMap { $0 >= 1 ? $0 : nil }
    }

    /// Whether a press on it does something, as a control or a drag.
    var takesPress: Bool { isControl || dragID != nil }

    /// Its frame and `dragMargin` points round it (8 unless given): where a drag takes hold of it.
    var dragReach: CGRect {
        let margin = (node.properties["dragMargin"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 8
        return frame.insetBy(dx: -margin, dy: -margin)
    }
}
