import AppKit

/// Classic waveform window content view with shared waveform rendering.
class WaveformView: BaseWaveformView {
    private var pressedClose = false
    private var isDraggingWindow = false
    private var windowDragStartPoint: NSPoint = .zero
    private var isHighlighted = false
    private var hostedContext: WinampModernHostedSurfaceContext?
    /// The window drag the body keeps while the skin's frame owns the chrome (B57).
    private var hostedDrag = WinampModernHostedWindowDrag()
    private var hostedStyle: WinampModernSurfaceStyle?

    override var waveformRect: NSRect {
        if hostedContext != nil { return bounds }
        // The classic constants, unless the hosting skin lends a window frame of its own and states
        // its own content hole — see `WMPHostedFrameTemplate`.
        let chrome = SkinnedSurfaceChrome.metrics(for: bounds, fallback: .waveform)
        let titleHeight = chrome.titleHeight
        let leftBorder = chrome.leftBorder
        let rightBorder = chrome.rightBorder
        let bottomBorder = chrome.bottomBorder

        // Extra 2px left/right inset prevents visualization content from occluding window borders
        let extraInset: CGFloat = 2
        return NSRect(
            x: leftBorder + extraInset,
            y: bottomBorder,
            width: max(0, bounds.width - leftBorder - rightBorder - extraInset * 2),
            height: max(0, bounds.height - titleHeight - bottomBorder)
        )
    }

    override var waveformColors: WaveformRenderColors {
        // A `.wmz` window (or a `.wal` one without a mounted frame) never gets `applyPalette`, so
        // fall back to the hosted surface style the chrome already draws with. Nil in Classic and
        // Original, which keep the greens below.
        if let style = hostedStyle ?? WindowManager.shared.hostedSurfaceStyle {
            return WaveformRenderColors(
                background: style.background,
                backgroundMode: .opaque,
                backgroundOpacity: 1,
                contentOpacity: 1,
                waveform: style.text,
                playedWaveform: style.currentText,
                cuePoint: style.dimText,
                playhead: Self.playheadColor(for: style),
                text: style.text,
                selection: style.selectionBackground
            )
        }
        let transparent = WindowManager.shared.isWaveformTransparentBackgroundEnabled()
        return WaveformRenderColors(
            background: NSColor.black,
            backgroundMode: transparent ? .clear : .opaque,
            backgroundOpacity: transparent ? 0 : 1,
            contentOpacity: 1.0,
            waveform: NSColor(calibratedRed: 0.0, green: 1.0, blue: 0.0, alpha: 1.0),
            playedWaveform: NSColor(calibratedRed: 0.0, green: 0.55, blue: 0.0, alpha: 1.0),
            cuePoint: NSColor(calibratedRed: 0.46, green: 0.45, blue: 0.54, alpha: 1.0),
            playhead: NSColor.white,
            text: NSColor(calibratedRed: 0.0, green: 0.8, blue: 0.0, alpha: 1.0),
            selection: NSColor.white
        )
    }

    /// The playhead sits on the boundary between the played and the unplayed waveform, so it has to
    /// stand clear of both. The skin's selection text when it does; otherwise whichever of the skin's
    /// roles (or black / white) contrasts best with the weaker of the two. BLAKK draws played and
    /// selection text both white, which hid the line inside the played portion.
    static func playheadColor(for style: SkinnedSurfaceStyle) -> NSColor {
        let surfaces = [style.currentText, style.text]
        func worstContrast(_ color: NSColor) -> CGFloat {
            surfaces.map { SkinnedSurfaceStyle.contrastRatio(color, $0) }.min() ?? 0
        }
        if worstContrast(style.selectionText) >= 2 { return style.selectionText }
        let candidates = [style.selectionText, style.selectionBackground, style.treeSelection,
                          style.currentText, style.text, .white, .black]
        return candidates.max { worstContrast($0) < worstContrast($1) } ?? style.selectionText
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        startAppearanceObservation()
        setAccessibilityIdentifier("waveformView")
        setAccessibilityRole(.group)
        setAccessibilityLabel("NullPlayer Waveform")
        NotificationCenter.default.addObserver(self, selector: #selector(connectedWindowHighlightDidChange(_:)),
                                               name: .connectedWindowHighlightDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(hostedSurfaceStyleDidChange),
                                               name: .hostedSurfaceStyleDidChange, object: nil)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        startAppearanceObservation()
        setAccessibilityIdentifier("waveformView")
        setAccessibilityRole(.group)
        setAccessibilityLabel("NullPlayer Waveform")
        NotificationCenter.default.addObserver(self, selector: #selector(connectedWindowHighlightDidChange(_:)),
                                               name: .connectedWindowHighlightDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(hostedSurfaceStyleDidChange),
                                               name: .hostedSurfaceStyleDidChange, object: nil)
    }

    deinit {
        stopAppearanceObservation()
        stopLoadingForHide()
        NotificationCenter.default.removeObserver(self)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func cursorUpdate(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if closeButtonRect().contains(point) {
            NSCursor.pointingHand.set()
        } else if waveformRect.contains(point), snapshot.isInteractive {
            NSCursor.pointingHand.set()
        } else if titleBarRect().contains(point) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        if hostedContext != nil {
            drawWaveform(in: context)
            return
        }

        let isActive = window?.isKeyWindow ?? true

        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        if let style = WindowManager.shared.hostedSurfaceStyle {
            WinampModernChrome(style: style,
                               artwork: WindowManager.shared.hostedSurfaceFrameArtwork(for: bounds.size)).drawSpectrumFamilyWindow(
                in: context,
                bounds: bounds,
                metrics: .waveform,
                isActive: isActive,
                isClosePressed: pressedClose,
                controlScale: WindowManager.shared.playlistChromeScale,
                title: "WAVEFORM",
                fillBackground: true
            )
        } else {
            let skin = WindowManager.shared.currentSkin ?? SkinLoader.shared.loadDefault()
            SkinRenderer(skin: skin, smoothPixelArt: PixelArtSmoothing.isActive).drawSpectrumAnalyzerWindow(
                in: context,
                bounds: bounds,
                isActive: isActive,
                pressedButton: pressedClose ? .close : nil,
                controlScale: WindowManager.shared.playlistChromeScale,
                title: "WAVEFORM"
            )
        }
        context.restoreGState()

        drawWaveform(in: context)

        if isHighlighted {
            NSColor.white.withAlphaComponent(0.15).setFill()
            bounds.fill()
        }
    }

    @objc private func connectedWindowHighlightDidChange(_ notification: Notification) {
        let highlighted = notification.userInfo?["highlightedWindows"] as? Set<NSWindow> ?? []
        let newValue = highlighted.contains { $0 === window }
        if isHighlighted != newValue {
            isHighlighted = newValue
            needsDisplay = true
        }
    }

    @objc private func hostedSurfaceStyleDidChange() {
        // **A borrowed frame moves the content hole, and a hole that moved is a layout, not a
        // repaint (W220).** This notification is the only edit some of these windows ever get: the
        // ring is derived asynchronously for the window's own size, so it lands *after* the view
        // has laid out against the classic fallback metrics. `needsDisplay` alone redraws the
        // chrome around subviews still framed for the old hole — on `Visualizations` that is the
        // whole GL view, which keeps the full window and buries every borrowed piece under the
        // visualization. Marking the layout dirty costs nothing where a view has no subviews.
        needsLayout = true
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if hostedContext != nil {
            if waveformRect.contains(point) { beginWaveformDrag(at: point) }
            else { hostedDrag.prime(event, context: hostedContext) }
            return
        }
        if closeButtonRect().contains(point) {
            pressedClose = true
            needsDisplay = true
            return
        }
        if waveformRect.contains(point) {
            beginWaveformDrag(at: point)
            return
        }
        if titleBarRect().contains(point) {
            isDraggingWindow = true
            windowDragStartPoint = event.locationInWindow
            if let window {
                WindowManager.shared.windowWillStartDragging(window, fromTitleBar: true)
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if hostedContext != nil, hostedDrag.drag(event) { return }
        if isDraggingWindow, let window {
            let currentPoint = event.locationInWindow
            let deltaX = currentPoint.x - windowDragStartPoint.x
            let deltaY = currentPoint.y - windowDragStartPoint.y

            var newOrigin = window.frame.origin
            newOrigin.x += deltaX
            newOrigin.y += deltaY

            newOrigin = WindowManager.shared.windowWillMove(window, to: newOrigin)
            window.setFrameOrigin(newOrigin)
            return
        }
        continueWaveformDrag(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        if hostedContext != nil, hostedDrag.end() { return }
        let point = convert(event.locationInWindow, from: nil)
        if isDraggingWindow {
            isDraggingWindow = false
            if let window {
                WindowManager.shared.windowDidFinishDragging(window)
            }
        }
        if pressedClose {
            pressedClose = false
            needsDisplay = true
            if closeButtonRect().contains(point) {
                window?.close()
            }
            return
        }
        endWaveformDrag(at: point)
    }

    private func titleBarRect() -> NSRect {
        // A titleless WMP window drags by its thin top border, as the Original family's does.
        let titleHeight = SkinnedSurfaceChrome.hidesPaletteTitleBar
            ? SkinnedSurfaceChrome.metrics(for: bounds, fallback: .waveform).titleHeight
            : SkinElements.Playlist.titleHeight
        return NSRect(x: 0, y: bounds.height - titleHeight, width: bounds.width, height: titleHeight)
    }

    /// The close target: our own 9x9 box in the classic title bar, and the shared corner hit area
    /// when a `.wmz` skin has lent this window its ring — nothing of ours is drawn over a ring, so
    /// the thing the user clicks is the skin's own painted ×, and the target has to cover it
    /// (`SkinnedSurfaceChrome.closeButtonRect`). The rect comes back in top-left chrome
    /// coordinates; this view works bottom-left.
    private func closeButtonRect() -> NSRect {
        let titleHeight = SkinElements.Playlist.titleHeight
        let artwork = WindowManager.shared.hostedSurfaceFrameArtwork(for: bounds.size)
        if artwork != nil || SkinnedSurfaceChrome.hidesPaletteTitleBar {
            let corner = SkinnedSurfaceChrome.closeButtonRect(
                in: bounds, captionHeight: artwork?.scaled(to: bounds.size).captionHeight ?? 0,
                artwork: artwork)
            return NSRect(x: corner.minX, y: bounds.height - corner.maxY,
                          width: corner.width, height: corner.height)
        }
        return NSRect(
            x: bounds.width - SkinElements.SpectrumWindow.TitleBarButtons.closeOffset,
            y: bounds.height - titleHeight + 3,
            width: 9,
            height: 9
        )
    }

    func configureForHostedSurface(context: WinampModernHostedSurfaceContext) {
        hostedContext = context
        autoresizingMask = [.width, .height]
        needsDisplay = true
    }
}

extension WaveformView: WinampModernHostedWaveformSurface {
    var view: NSView { self }
    func applyPalette(_ style: WinampModernSurfaceStyle) {
        hostedStyle = style
        needsDisplay = true
    }
    func applySkinScale(_ scale: CGFloat) { needsDisplay = true }
    func resume() {
        if currentTrack != nil { reloadWaveform(force: false) }
    }
    func suspend() { stopLoadingForHide() }
    func unmountFromHolder() { removeFromSuperview() }
    func prepareForUITeardown() {
        stopLoadingForHide()
        stopAppearanceObservation()
        hostedContext = nil
        removeFromSuperview()
    }
}
