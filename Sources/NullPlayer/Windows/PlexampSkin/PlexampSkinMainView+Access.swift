import AppKit

/// The Plexamp player's keys, dropped files and accessibility, each as the other families' player
/// views have them (`MainWindowKeys`, `PlaylistDrop`, an element per control as Audion's faces).
extension PlexampSkinMainView {
    // MARK: - Keys

    override func keyDown(with event: NSEvent) {
        if !MainWindowKeys.perform(event) { super.keyDown(with: event) }
    }

    // MARK: - Dropped files

    /// Files, folders, playlists or cue sheets dropped on the player join the playlist and the first of
    /// them plays, as on NullPlayer's other players. A drop of nothing playable shows no copy cursor.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { PlaylistDrop.operation(for: sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        PlaylistDrop.gather(PlaylistDrop.urls(in: sender)) { tracks in
            let engine = WindowManager.shared.audioEngine
            let first = engine.playlist.count
            engine.appendTracks(tracks)
            if first < engine.playlist.count { engine.playTrack(at: first) }
        }
    }

    // MARK: - Accessibility

    /// A button per key of the player as last drawn, read by its `label` (else its action) and
    /// pressed as a click on it would (skins.md: a `role: "button"` node "a screen reader reads by its label").
    // ponytail: the player's keys only; the queue's rows and the sliders get elements when someone needs them.
    override func accessibilityChildren() -> [Any]? {
        guard let stage, let scene = stage.lastScene else { return [] }
        let s = CGFloat(stage.lastMetrics?.scale ?? 1)
        let origin = stage.columnRect == nil ? CGPoint.zero : stage.playerRect.origin
        let scroll = stage.columnRect == nil ? stage.scroll : 0
        let machine = stage.machine
        var children: [PlexampSkinAccessibilityElement] = []
        scene.visit { n in
            guard Self.isControl(n), ["button", "text"].contains(n.type) || n.node.properties["role"] != nil else { return }
            machine.externals["item"] = n.entry ?? .void
            let label = n.node.value("label", machine: machine)?.text.nonEmpty
                ?? n.node.value("action", machine: machine)?.text.nonEmpty ?? "Button"
            let view = NSRect(x: origin.x + n.frame.minX * s, y: origin.y + (n.frame.minY - scroll) * s,
                              width: n.frame.width * s, height: n.frame.height * s)
            guard view.intersects(bounds) else { return }
            let key = PlexampRenderer.key(n)
            let element = accessibilityElements[key] ?? PlexampSkinAccessibilityElement(parent: self)
            accessibilityElements[key] = element
            element.press = { [weak self, weak n] in
                guard let self, let n else { return }
                self.activate(n, at: CGPoint(x: n.frame.midX, y: n.frame.midY), viewPoint: NSPoint(x: view.midX, y: view.maxY))
            }
            element.setAccessibilityLabel(label)
            if let window { element.setAccessibilityFrame(window.convertToScreen(convert(view, to: nil))) }
            children.append(element)
        }
        return children
    }
}

/// One of the player's keys to a screen reader.
final class PlexampSkinAccessibilityElement: NSAccessibilityElement {
    var press: (() -> Void)?

    init(parent: NSView) {
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityElement(true)
        setAccessibilityParent(parent)
    }

    override func accessibilityPerformPress() -> Bool {
        press?()
        return press != nil
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
