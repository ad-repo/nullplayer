import AppKit

final class PeppyMeterView: NSView {
    weak var controller: PeppyMeterWindowController?

    private var pressedButton: SkinRenderer.ProjectMButtonType?
    private var isDraggingWindow = false
    private var windowDragStartPoint: NSPoint = .zero
    private var isHighlighted = false
    private(set) var isFullscreen = false
    private var hostedContext: WinampModernHostedSurfaceContext?
    /// The window drag the body keeps while the skin's frame owns the chrome (B57).
    private var hostedDrag = WinampModernHostedWindowDrag()
    private var hostedPresenter: PeppyMeterPresenter?

    /// Where this window's chrome ends and its content begins.
    ///
    /// The classic constants, unless the hosting skin lends a window frame of its own — a `.wmz`
    /// skin that builds its panels out of an eight-piece ring states its content hole exactly, and
    /// laying our surface out inside it is what makes the borrowed frame a window rather than a
    /// picture (`WMPHostedFrameTemplate`).
    private var chromeLayout: SkinnedSurfaceChrome.Metrics {
        SkinnedSurfaceChrome.metrics(for: bounds, fallback: .spectrumFamily)
    }

    private var presenter: PeppyMeterPresenter? { controller?.presenter ?? hostedPresenter }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupView() {
        wantsLayer = true
        setAccessibilityIdentifier("peppyMeterView")
        setAccessibilityRole(.group)
        setAccessibilityLabel("NullPlayer PeppyMeter")
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(connectedWindowHighlightDidChange(_:)),
            name: .connectedWindowHighlightDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(self, selector: #selector(hostedSurfaceStyleDidChange),
                                               name: .hostedSurfaceStyleDidChange, object: nil)
    }

    private func contentAreaRect() -> NSRect {
        if isFullscreen || hostedContext != nil { return bounds }
        let titleHeight = WindowManager.shared.hideTitleBars ? 0 : chromeLayout.titleBarHeight
        let rect = NSRect(
            x: chromeLayout.leftBorder,
            y: chromeLayout.bottomBorder,
            width: max(0, bounds.width - chromeLayout.leftBorder - chromeLayout.rightBorder),
            height: max(0, bounds.height - titleHeight - chromeLayout.bottomBorder)
        )
        return rect.insetBy(dx: SkinElements.PeppyMeterWindow.contentPadding, dy: SkinElements.PeppyMeterWindow.contentPadding)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        let contentRect = contentAreaRect()
        if hostedContext != nil {
            NSColor.black.setFill()
            bounds.fill()
            if let presenter { drawMeterContent(in: bounds, presenter: presenter, context: context) }
            return
        }
        // Fast path: a content-only redraw (driven by requestMeterRedraw) repaints just the
        // meter and returns before the isHighlighted tint below. Skip it while highlighted so
        // the connected-window tint isn't wiped out of the content area on every VU tick.
        // **A borrowed WMP frame is painted over the content, so a content-only redraw erases it
        // (W209).** These animation-tick fast paths repaint the surface and return before the
        // chrome overlay, which is correct while the chrome is a border *around* the content and
        // wrong the moment any of it overlaps: the frame's inner bezel was painted black by every
        // tick, which is the notch and the ragged edge reported on 2026-09-16 and the reason no
        // change to the artwork made any difference on screen. Full redraw wherever a skin lent a
        // frame; every other case keeps the fast path exactly as it was.
        if !isFullscreen, !isHighlighted, contentRect.insetBy(dx: -1, dy: -1).contains(dirtyRect),
           WindowManager.shared.hostedSurfaceFrameArtwork(for: bounds.size) == nil {
            if let presenter {
                drawMeterContent(in: contentRect, presenter: presenter, context: context)
            }
            return
        }

        if isFullscreen {
            NSColor.black.setFill()
            bounds.fill()
            if let presenter {
                drawMeterContent(in: bounds, presenter: presenter, context: context)
            }
        } else {
            // The ground is the content hole wherever a skin lent this window a frame — see
            // `SkinnedSurfaceChrome.hostedGroundRect`.
            NSColor.black.setFill()
            SkinnedSurfaceChrome.hostedGroundRect(in: bounds).fill()

            if let presenter {
                drawMeterContent(in: contentRect, presenter: presenter, context: context)
            }

            context.saveGState()
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            if WindowManager.shared.hideTitleBars {
                context.translateBy(x: 0, y: -chromeLayout.titleBarHeight)
            }
            if let style = WindowManager.shared.hostedSurfaceStyle {
                WinampModernChrome(style: style,
                               artwork: WindowManager.shared.hostedSurfaceFrameArtwork(for: bounds.size)).drawSpectrumFamilyWindow(
                    in: context,
                    bounds: bounds,
                    metrics: .spectrumFamily,
                    isActive: window?.isKeyWindow ?? true,
                    isClosePressed: pressedButton == .close,
                    controlScale: WindowManager.shared.playlistChromeScale,
                    title: "PEPPYMETER",
                    fillBackground: false
                )
            } else {
                let skin = WindowManager.shared.currentSkin ?? SkinLoader.shared.loadDefault()
                SkinRenderer(skin: skin, smoothPixelArt: PixelArtSmoothing.isActive).drawSpectrumAnalyzerWindowChromeOverlay(
                    in: context,
                    bounds: bounds,
                    isActive: window?.isKeyWindow ?? true,
                    pressedButton: pressedButton,
                    controlScale: WindowManager.shared.playlistChromeScale,
                    title: "PEPPYMETER"
                )
            }
            context.restoreGState()
        }

        if isHighlighted {
            NSColor.white.withAlphaComponent(0.15).setFill()
            bounds.fill()
        }
    }

    private func drawMeterContent(in rect: NSRect, presenter: PeppyMeterPresenter, context: CGContext) {
        context.saveGState()
        context.clip(to: rect)
        NSColor.black.setFill()
        context.fill(rect)
        PeppyMeterDrawing.draw(in: rect, presenter: presenter, context: context)
        context.restoreGState()
    }

    func requestMeterRedraw() {
        if isFullscreen {
            needsDisplay = true
        } else {
            setNeedsDisplay(contentAreaRect())
        }
    }

    func skinDidChange() {
        needsDisplay = true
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

    func setFullscreen(_ enabled: Bool) {
        isFullscreen = enabled
        pressedButton = nil
        isDraggingWindow = false
        needsDisplay = true
    }

    private func convertToSkinCoordinates(_ point: NSPoint) -> NSPoint {
        var skinPoint = NSPoint(x: point.x, y: bounds.height - point.y)
        if WindowManager.shared.hideTitleBars {
            skinPoint.y += chromeLayout.titleBarHeight
        }
        return skinPoint
    }

    /// The close box, from the one place that decides where it goes — inset by a borrowed ring's
    /// own right border so the glyph the chrome draws is the glyph a click lands on (W178).
    private var closeButtonRect: NSRect {
        SkinnedSurfaceChrome.closeButtonRect(in: bounds, captionHeight: chromeLayout.titleBarHeight)
    }

    private func hitTestTitleBar(at point: NSPoint) -> Bool {
        if WindowManager.shared.hideTitleBars {
            return point.y >= chromeLayout.titleBarHeight && point.y < chromeLayout.titleBarHeight + 6
        }
        return point.y < chromeLayout.titleBarHeight && point.x < closeButtonRect.minX
    }

    private func hitTestCloseButton(at point: NSPoint) -> Bool {
        guard !WindowManager.shared.hideTitleBars else { return false }
        return closeButtonRect.contains(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard !isFullscreen else { return }
        // Hosted, the skin's frame draws the chrome and the meter is all body — which is exactly
        // what moves the window when this view stands on its own.
        if hostedContext != nil {
            hostedDrag.prime(event, context: hostedContext)
            return
        }
        let viewPoint = convert(event.locationInWindow, from: nil)
        let point = convertToSkinCoordinates(viewPoint)
        if hitTestCloseButton(at: point) {
            pressedButton = .close
            needsDisplay = true
            return
        }

        isDraggingWindow = true
        windowDragStartPoint = event.locationInWindow
        if let window {
            WindowManager.shared.windowWillStartDragging(window, fromTitleBar: hitTestTitleBar(at: point))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isFullscreen else { return }
        if hostedContext != nil {
            hostedDrag.drag(event)
            return
        }
        guard isDraggingWindow, let window else { return }
        let currentPoint = event.locationInWindow
        var origin = window.frame.origin
        origin.x += currentPoint.x - windowDragStartPoint.x
        origin.y += currentPoint.y - windowDragStartPoint.y
        window.setFrameOrigin(WindowManager.shared.windowWillMove(window, to: origin))
    }

    override func mouseUp(with event: NSEvent) {
        guard !isFullscreen else { return }
        if hostedContext != nil {
            hostedDrag.end()
            return
        }
        let point = convertToSkinCoordinates(convert(event.locationInWindow, from: nil))
        if isDraggingWindow, let window {
            isDraggingWindow = false
            WindowManager.shared.windowDidFinishDragging(window)
        }
        if pressedButton == .close, hitTestCloseButton(at: point) {
            window?.close()
        }
        pressedButton = nil
        needsDisplay = true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        presenter?.buildMenu(
            target: self,
            selectMeter: #selector(selectMeter(_:)),
            toggleRandom: #selector(toggleRandom(_:)),
            toggleFullscreen: #selector(toggleFullscreen(_:)),
            close: #selector(closeWindow(_:)),
            isFullscreen: hostedContext != nil
                ? (hostedContext?.nativeWindow()?.styleMask.contains(.fullScreen) ?? false)
                : (controller?.isFullscreen ?? false)
        )
    }

    @objc private func selectMeter(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        presenter?.selectMeter(named: name)
    }

    @objc private func toggleRandom(_ sender: Any?) {
        presenter?.toggleRandom()
    }

    @objc private func toggleFullscreen(_ sender: Any?) {
        if let hostedContext { hostedContext.requestFullscreen() } else { controller?.toggleFullscreen() }
    }

    @objc private func closeWindow(_ sender: Any?) {
        if let hostedContext { hostedContext.requestClose() } else { window?.close() }
    }

    @objc private func connectedWindowHighlightDidChange(_ notification: Notification) {
        let highlighted = notification.userInfo?["highlightedWindows"] as? Set<NSWindow> ?? []
        let newValue = highlighted.contains { $0 === window }
        if newValue != isHighlighted {
            isHighlighted = newValue
            needsDisplay = true
        }
    }

    func configureForHostedSurface(context: WinampModernHostedSurfaceContext) {
        hostedContext = context
        let presenter = PeppyMeterPresenter()
        presenter.onNeedsDisplay = { [weak self] in self?.requestMeterRedraw() }
        hostedPresenter = presenter
        autoresizingMask = [.width, .height]
        needsDisplay = true
    }
}

extension PeppyMeterView: WinampModernHostedFullscreenSurface {
    var view: NSView { self }
    func applyPalette(_ style: WinampModernSurfaceStyle) { needsDisplay = true }
    func applySkinScale(_ scale: CGFloat) { needsDisplay = true }
    func resume() {
        hostedPresenter?.start()
        needsDisplay = true
    }
    func suspend() { hostedPresenter?.stop() }
    func unmountFromHolder() { removeFromSuperview() }
    func prepareForUITeardown() {
        suspend()
        hostedPresenter = nil
        hostedContext = nil
        removeFromSuperview()
    }
    func toggleFullscreen() { hostedContext?.requestFullscreen() }
}
