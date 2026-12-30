import CoreGraphics

/// `AutoHide` at the least size: which parts take no room in a window's `leastSize`, and which of
/// those the window's first measure (`leastWindow`) hides for the items bound to them.
extension AIMPSkinLayout {
    /// Whether `AutoHide` lets the window shrink past `item`: it takes no room in `leastSize`. A4's
    /// full player (`aimPlay_Full`, threshold 762) gives way to its compact one, and AIMP 5.40 opens
    /// A4 at 428 px; counting it held the deck to 788. One its threshold never hides
    /// (`decidesOwnVisibility`) still counts. This is narrower than `stripRoom`'s `!autoHide` on
    /// purpose: a strip's natural room drops every `AutoHide` strip, but a least size keeps a part
    /// whose own binding shows it, since the threshold does not hide that part.
    func yieldsWhenSmall(_ item: AIMPSkinItem) -> Bool {
        let laid = layout(of: item)
        return laid.autoHide && !(laid.autoHideThreshold != nil && decidesOwnVisibility(item))
    }

    /// Whether `item`'s own `Visibility` binding decides whether it shows, as it is laid out: a client
    /// (room `shares`) with a binding. Its `AutoHide` threshold does not hide it (`autoHides`); a bound
    /// side panel, scripted or declared, is not one.
    func decidesOwnVisibility(_ item: AIMPSkinItem) -> Bool {
        layout(of: item).room == .shares && !item.gates.isEmpty
    }


    /// Whether `AutoHide` hides `item` at the window's least size (`leastWindow`), by its threshold
    /// across the window for a side panel or client, down it for a bar, as `autoHides` judges a parent
    /// (a client along its parent's row, down a vertical one). One with no threshold is not judged here.
    func hiddenAtLeastWindow(_ item: AIMPSkinItem) -> Bool {
        let laid = layout(of: item)
        guard let window = leastWindow, yieldsWhenSmall(item), let threshold = laid.autoHideThreshold else { return false }
        let across = Self.lies(across: laid.room, row: parentRows(item))
        return Double(across ? window.width : window.height) < threshold
    }

    /// Whether an item of `room` runs across its parent: a side panel always, a client when its parent
    /// shares its clients along the row (`row`). `autoHides` and `hiddenAtLeastWindow` judge by it.
    static func lies(across room: AIMPSkinDockRoom, row: Bool) -> Bool {
        room == .across || (room == .shares && row)
    }

    /// Whether `item`'s parent shares its clients along its row (`isRow`). An item with no recorded
    /// parent is in the window's root, which is taken as a row (AIMP's default).
    private func parentRows(_ item: AIMPSkinItem) -> Bool {
        guard let name = item.name, let parent = flow.parent(of: name), case .item(let holder)? = skin.index.byName[parent] else { return true }
        return holder.layout.isRow
    }

    /// Whether `AutoHide` never lets the side panel `item` show in `parent`: it needs a wider one than
    /// the parent's `SizeMaximal` allows. Red House's 240-px panels show from 460 px in a deck capped at
    /// 400, and left that much blank under its cover, where AIMP 5.40 draws none.
    func neverShows(_ item: AIMPSkinItem, in parent: AIMPSkinItem) -> Bool {
        let laid = layout(of: item)
        guard laid.autoHide, laid.room == .across, let threshold = laid.autoHideThreshold,
              let most = AIMPSkinItem.Layout.extent(layout(of: parent).sizeMaximal, vertical: false) else { return false }
        return Double(most) < threshold
    }
}
