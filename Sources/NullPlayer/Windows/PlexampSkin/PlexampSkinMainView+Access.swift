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

    /// An element per control as last drawn, the player's and the queue's (skins.md: a `role: "button"`
    /// node "a screen reader reads by its label"): a key or a queue row is a button read by its `label`
    /// (else a row's title and artist, else its action) and pressed as a click on it would; the seek bar and
    /// the volume are sliders, stepped by a twentieth and a sixteenth.
    override func accessibilityChildren() -> [Any]? {
        guard let stage, let scene = stage.lastScene else { return [] }
        let s = CGFloat(stage.lastMetrics?.scale ?? 1)
        let machine = stage.machine
        var children: [PlexampSkinAccessibilityElement] = []
        func add(_ root: PlexampSceneNode, origin: CGPoint, scroll: CGFloat, scrollsBox: ObjectIdentifier?, boxScroll: CGFloat) {
            func visit(_ n: PlexampSceneNode, inBox: Bool) {
                let inBox = inBox || ObjectIdentifier(n.node) == scrollsBox
                defer { n.children.forEach { visit($0, inBox: inBox) } }
                let slider = n.type == "seek" || n.type == "seekprint" || n.type == "volume" || n.type == "dial"
                guard Self.isControl(n), slider || ["button", "text"].contains(n.type) || n.node.properties["role"] != nil else { return }
                machine.externals["item"] = n.entry ?? .void
                let rowName = n.entry.map { e -> String in
                    let title = PlexampBuiltins.member(e, "title").text, artist = PlexampBuiltins.member(e, "artist").text
                    return artist.isEmpty ? title : "\(title), \(artist)"
                }?.nonEmpty
                let label = n.node.value("label", machine: machine)?.text.nonEmpty ?? rowName
                    ?? (slider ? (n.type == "volume" ? "Volume" : n.type == "dial" ? "Dial" : "Seek") : nil)
                    ?? n.node.value("action", machine: machine)?.text.nonEmpty ?? "Button"
                let y = n.frame.minY - scroll - (inBox ? boxScroll : 0)
                let view = NSRect(x: origin.x + n.frame.minX * s, y: origin.y + y * s, width: n.frame.width * s, height: n.frame.height * s)
                guard view.intersects(bounds) else { return }
                let key = PlexampRenderer.key(n)
                let element = accessibilityElements[key] ?? PlexampSkinAccessibilityElement(parent: self)
                accessibilityElements[key] = element
                element.setAccessibilityLabel(label)
                if slider {
                    element.setAccessibilityRole(.slider)
                    let volume = n.type == "volume"
                    element.setAccessibilityValue(volume ? MainActor.assumeIsolated { host.volume } : machine.inputs["progress"].number)
                    let dial = n.type == "dial"
                    element.step = { [weak self, weak n] up in
                        guard let self else { return }
                        // A dial turns a step as a click of the scroll wheel over it does.
                        if dial, let n { self.turnDial(n, by: up ? 1 : -1); self.drawFrame(); return }
                        MainActor.assumeIsolated {
                            if volume { self.host.setVolume(self.host.volume + (up ? 1 : -1) / 16) } else {
                                let engine = WindowManager.shared.audioEngine
                                let length = engine.currentTrack?.duration ?? 0
                                if length > 0 { engine.seek(to: min(length, max(0, engine.currentTime + (up ? 1 : -1) * length / 20))) }
                            }
                        }
                    }
                    element.press = nil
                } else {
                    element.setAccessibilityRole(.button)
                    element.step = nil
                    element.press = { [weak self, weak n] in
                        guard let self, let n else { return }
                        self.activate(n, at: CGPoint(x: n.frame.midX, y: n.frame.midY), viewPoint: NSPoint(x: view.midX, y: view.maxY))
                    }
                }
                if let window { element.setAccessibilityFrame(window.convertToScreen(convert(view, to: nil))) }
                children.append(element)
            }
            visit(root, inBox: false)
        }
        if let column = stage.columnRect {
            add(scene.root, origin: stage.playerRect.origin, scroll: 0, scrollsBox: nil, boxScroll: 0)
            if let below = stage.lastBelow {
                add(below.root, origin: column.origin, scroll: 0, scrollsBox: stage.scrollsBox.map { ObjectIdentifier($0.node) },
                    boxScroll: stage.columnScroll)
            }
        } else {
            add(scene.root, origin: .zero, scroll: stage.scroll, scrollsBox: nil, boxScroll: 0)
        }
        return children
    }
}

/// One of the player's keys to a screen reader.
final class PlexampSkinAccessibilityElement: NSAccessibilityElement {
    var press: (() -> Void)?
    /// A slider's step: up or down.
    var step: ((Bool) -> Void)?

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

    override func accessibilityPerformIncrement() -> Bool { step?(true); return step != nil }
    override func accessibilityPerformDecrement() -> Bool { step?(false); return step != nil }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
