import Foundation

extension WasabiObjectGraph {
    /// What `action_target="<id>"` on a button names.
    ///
    /// Wasabi's own lookup semantics, the **wide** ones `findObject` uses: the button's own container
    /// subtree first, then the whole graph. The wide half is load-bearing — multipass's theme list
    /// lives in `player.normal.group.drawer.colorthemes.list`, a separate `nodock="1"` groupdef that
    /// is not in the switch button's container at all — and the nearest match still wins, so a skin
    /// with the same id in two windows keeps getting its own.
    func actionTarget(of object: WasabiObject) -> WasabiObject? {
        guard let wanted = object.attributes["action_target"]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !wanted.isEmpty else { return nil }
        var ancestor: WasabiObject? = object
        while let current = ancestor,
              !current.tag.is(.container) {
            ancestor = current.parent
        }
        if let container = ancestor, let near = Self.actionTargetDescendant(of: container, xmlID: wanted) {
            return near
        }
        return objects(xmlID: wanted).first
    }

    private static func actionTargetDescendant(of object: WasabiObject, xmlID: String) -> WasabiObject? {
        for child in object.children {
            if child.xmlID?.caseInsensitiveCompare(xmlID) == .orderedSame { return child }
        }
        for child in object.children {
            if let found = actionTargetDescendant(of: child, xmlID: xmlID) { return found }
        }
        return nil
    }
}
