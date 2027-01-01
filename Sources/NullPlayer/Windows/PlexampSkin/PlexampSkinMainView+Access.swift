import AppKit

/// The Plexamp player's keys, dropped files and accessibility, each as the other families' player
/// views have them (`MainWindowKeys`, `PlaylistDrop`, an element per control as Audion's faces).
extension PlexampSkinMainView {
    // MARK: - Keys

    override func keyDown(with event: NSEvent) {
        // Escape is a step back in the skin's library, and the player's own past the last.
        if event.keyCode == 53, host.library.back() { drawFrame(); return }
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
        guard let shown else { return [] }
        let s = shown.layout.scale
        var children: [PlexampSkinAccessibilityElement] = []
        func add(_ root: PlexampSceneNode, origin: CGPoint, scroll: CGFloat, scrollsBox: ObjectIdentifier?, boxScroll: CGFloat) {
            func visit(_ n: PlexampSceneNode, _ above: CGAffineTransform) {
                let placement = shown.placement(of: n, turned: false).concatenating(above), frame = n.frame.applying(placement)
                // A scrolled box's rows are drawn moved up by its scroll inside its own placement, so it is kept in that.
                defer {
                    let scrolled = ObjectIdentifier(n.node) == scrollsBox ? CGAffineTransform(translationX: 0, y: -boxScroll).concatenating(placement) : placement
                    n.children.forEach { visit($0, scrolled) }
                }
                let slider = n.type == "seek" || n.type == "seekprint" || n.type == "volume" || n.type == "dial"
                let rates = PlexampRatingWidget.isOne(n)
                guard n.isControl, slider || ["button", "text"].contains(n.type) || rates || n.node.properties["role"] != nil else { return }
                let rowName = n.lyric?.line.text ?? n.entry.map { e -> String in
                    let title = PlexampBuiltins.member(e, "title").text, artist = PlexampBuiltins.member(e, "artist").text
                    return artist.isEmpty ? title : "\(title), \(artist)"
                }?.nonEmpty
                let label = shown.text("label", of: n)?.nonEmpty ?? rowName
                    ?? (slider ? (n.type == "volume" ? "Volume" : n.type == "dial" ? "Dial" : "Seek") : nil)
                    ?? (rates ? "Rating" : nil) ?? (n.links.isEmpty ? nil : n.textWords) ?? shown.text("action", of: n)?.nonEmpty ?? "Button"
                let view = NSRect(x: origin.x + frame.minX * s, y: origin.y + (frame.minY - scroll) * s, width: frame.width * s, height: frame.height * s)
                guard view.intersects(CGRect(origin: .zero, size: flatSize)) else { return }
                // Only what the window shows: a control on a face turned away, or under the Gatefold's cover, has no frame to read from.
                let mid = CGPoint(x: view.midX, y: view.midY)
                guard shown.meshes.isEmpty || shown.meshes.shown(mid).flatMap({ shown.meshes.flat(at: $0) }).map({ hypot($0.point.x - mid.x, $0.point.y - mid.y) < 1 }) == true else { return }
                let key = PlexampRenderer.key(n)
                let element = accessibilityElements[key] ?? PlexampSkinAccessibilityElement(parent: self)
                accessibilityElements[key] = element
                element.setAccessibilityLabel(label)
                element.setAccessibilityEnabled(!n.isDisabled)
                if slider {
                    element.setAccessibilityRole(.slider)
                    let volume = n.type == "volume"
                    element.setAccessibilityValue(volume ? host.volume : shown.progress)
                    let dial = n.type == "dial"
                    element.step = { [weak self] up in
                        guard let self, !n.isDisabled else { return }
                        // A dial turns a step as a click of the scroll wheel over it does.
                        if dial {
                            self.change { [host = self.host] in host.turnDial(PlexampDial(n.node), by: up ? 1 : -1, $0.machine, previews: false) }
                            self.drawFrame()
                            return
                        }
                        if volume { self.host.setVolume(self.host.volume + (up ? 1 : -1) / 16) } else {
                            let engine = WindowManager.shared.audioEngine
                            let length = engine.currentTrack?.duration ?? 0
                            if length > 0 { engine.seek(to: min(length, max(0, engine.currentTime + (up ? 1 : -1) * length / 20))) }
                        }
                    }
                    element.press = nil
                } else {
                    element.setAccessibilityRole(.button)
                    element.step = nil
                    if rates { element.setAccessibilityValue(host.rating.map { "\(TrackRatingService.stars(fromRating: $0)) of 5 stars" } ?? "Unrated") }
                    element.press = { [weak self] in
                        guard let self else { return }
                        // A press has no star under it: one more star, as a skin's one rating key does.
                        if rates { self.perform(.stepRating(.track)); return }
                        // A text that is a link from end to end has no plain words to press.
                        // Its `onTap` first, as a click on it does; the link's action then.
                        if let link = n.links.first, link.range == 0..<n.textWords.utf16.count { self.runOnTap(n); self.perform(link.action); return }
                        self.activate(n, at: CGPoint(x: n.frame.midX, y: n.frame.midY), viewPoint: NSPoint(x: view.midX, y: view.maxY))
                    }
                }
                if let window { element.setAccessibilityFrame(window.convertToScreen(convert(shownRect(view), to: nil))) }
                children.append(element)
                // Each link of a text is a target of its own, read by its words and pressed as a click on it is. A text that is one
                // link end to end keeps its one element, which does that already.
                guard !n.links.isEmpty, !(n.links.count == 1 && n.links[0].range == 0..<n.textWords.utf16.count) else { return }
                for place in shown.linkPlaces(of: n) {
                    let r = place.rect.applying(placement)
                    let linkView = NSRect(x: origin.x + r.minX * s, y: origin.y + (r.minY - scroll) * s, width: r.width * s, height: r.height * s)
                    guard linkView.intersects(CGRect(origin: .zero, size: flatSize)) else { continue }
                    // Below every key a node has: an entry is a row's index, never negative.
                    let linkKey = PlexampRenderer.ControlKey(node: ObjectIdentifier(n.node), entry: -2 - place.link)
                    let link = accessibilityElements[linkKey] ?? PlexampSkinAccessibilityElement(parent: self)
                    accessibilityElements[linkKey] = link
                    link.setAccessibilityLabel(n.links[place.link].words)
                    link.setAccessibilityEnabled(!n.isDisabled)
                    link.setAccessibilityRole(.button)
                    link.step = nil
                    link.press = { [weak self] in
                        guard let self else { return }
                        self.runOnTap(n)
                        self.perform(place.action)
                    }
                    if let window { link.setAccessibilityFrame(window.convertToScreen(convert(shownRect(linkView), to: nil))) }
                    children.append(link)
                }
            }
            visit(root, .identity)
        }
        if let column = shown.layout.column {
            add(shown.scene.root, origin: shown.layout.player.origin, scroll: 0, scrollsBox: nil, boxScroll: 0)
            if let below = shown.below {
                add(below.root, origin: column.origin, scroll: 0, scrollsBox: shown.scrollsBox.map { ObjectIdentifier($0.node) },
                    boxScroll: shown.columnScroll)
            }
        } else {
            add(shown.scene.root, origin: .zero, scroll: shown.scroll, scrollsBox: nil, boxScroll: 0)
        }
        // Each holds its control, as the frame it was read from is long gone by the press: only those on screen are kept.
        accessibilityElements = accessibilityElements.filter { e in children.contains { $0 === e.value } }
        // The shape's own buttons and corner are subviews, which a view's custom children don't include.
        return (children as [Any]) + shapeControls.accessibleChildren() + (pieceClose.isHidden ? [] : [pieceClose])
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
