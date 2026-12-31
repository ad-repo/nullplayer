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
        switch type {
        case "button", "seek", "seekprint", "volume", "dial": return true
        case "text": return !textAction.isEmpty
        case "widget": return PlexampRatingWidget.isOne(self)
        default: return node.properties["role"] as? String == "button"
        }
    }
}
