import AppKit

/// The text field a skin's quick search box types into: laid over the box in its font while it
/// types, editing that list's search in the skin's state; the skin draws the search the rest of the
/// time. One per view, made on the first search.
@MainActor
final class AIMPSkinSearchField: NSObject, NSTextFieldDelegate {
    private unowned let view: AIMPSkinMainView
    private var made: NSTextField?
    /// The list it types into.
    private var list = AIMPSkinList.playlist

    init(view: AIMPSkinMainView) {
        self.view = view
    }

    private var field: NSTextField {
        if let made { return made }
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isHidden = true
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        view.addSubview(field)
        made = field
        return field
    }

    /// Whether it is typing and `point` (view points) is on it: it takes its own clicks there.
    func isTyping(at point: NSPoint) -> Bool {
        guard let made, !made.isHidden else { return false }
        return made.frame.contains(point)
    }

    /// Types into `list`'s search over the box at `rect`, in skin pixels.
    func begin(_ list: AIMPSkinList, in rect: CGRect) {
        self.list = list
        let bounds = view.bounds, content = view.shownRect
        let scaleX = bounds.width / max(1, content.width), scaleY = bounds.height / max(1, content.height)
        // Where the box's text starts, the field's own 2-px inset under the default indent.
        let style = view.drawnFrame?.searchStyle
        let extra = ((style?.indent ?? AIMPSkinSearchStyle.minIndent) - AIMPSkinSearchStyle.minIndent) * scaleX
        let box = NSRect(x: (rect.minX - content.minX) * scaleX + 2 + extra, y: (rect.minY - content.minY) * scaleY,
                         width: max(0, rect.width * scaleX - 4 - extra), height: rect.height * scaleY)
        let font = style?.font ?? .standard
        // The face the skin's text is drawn in (a font it ships included), at the view's scale.
        let face = font.ctFont(on: view.runtime?.skin.fontShelf)
        field.font = CTFontCreateCopyWithAttributes(face, CTFontGetSize(face) * view.uiScale, nil, nil) as NSFont
        field.textColor = NSColor(cgColor: AIMPSkinText.color(0xFF00_0000 | font.color))
        let height = min(box.height, field.intrinsicContentSize.height)
        field.frame = NSRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height)
        field.stringValue = view.skinState.lists.search(list)
        field.isHidden = false
        view.skinState.lists.searchEditing = list
        view.window?.makeKey()
        view.window?.makeFirstResponder(field)
    }

    func end() {
        guard let made, !made.isHidden else { return }
        made.isHidden = true
        view.skinState.lists.searchEditing = nil
        view.window?.makeFirstResponder(view)
    }

    // MARK: - NSTextFieldDelegate

    /// Each keystroke narrows the list to what holds every word, from the top.
    func controlTextDidChange(_ notification: Notification) {
        view.skinState.lists.setSearch(list, field.stringValue, shown: view.host.playlistIndices(matching: field.stringValue))
    }

    /// Return plays the playlist's first match and ends typing; Escape clears the search and keeps
    /// typing, the empty box still focused (AIMP 5.40).
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            let search = view.skinState.lists.search(list)
            let host = view.host
            // A search of spaces alone filters nothing (`playlistIndices`), so plays nothing either.
            if !search.split(separator: " ").isEmpty, list == .playlist, let first = host.playlistIndices(matching: search).first {
                view.runtime?.perform(.playRow(first))
            }
            end()
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            view.skinState.lists.setSearch(list, "", shown: view.host.playlistIndices(matching: ""))
            field.stringValue = ""
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ notification: Notification) { end() }
}
