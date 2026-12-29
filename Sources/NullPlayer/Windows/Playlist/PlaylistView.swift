import AppKit
import QuartzCore

// =============================================================================
// PLAYLIST VIEW - Playlist editor window with skin sprite support
// =============================================================================
// Follows the same pattern as EQView for:
// - Coordinate transformation (skin top-down system)
// - Button hit testing and visual feedback
// - Popup menus for button actions
// =============================================================================

/// Playlist editor view with full skin support
class PlaylistView: NSView {

    // MARK: - Properties

    weak var controller: PlaylistWindowController?

    /// Selected track indices
    var selectedIndices: Set<Int> = []

    /// The anchor index for shift-selection (where shift-click range starts from)
    var selectionAnchor: Int? { didSet { selectionFocus = selectionAnchor } }
    /// The end a shift-extension last reached: the end Shift+arrow moves. The anchor is the other end.
    private var selectionFocus: Int?

    /// A press on a row, which dragging turns into moving the selection.
    private var rowDrag: PlaylistRowDrag?

    /// Scroll offset (in pixels)
    var scrollOffset: CGFloat = 0

    /// Item height
    let itemHeight: CGFloat = 13
    static let rowFontSize: CGFloat = 9
    private let playlistFontSize = PlaylistView.rowFontSize

    /// Region manager
    private let regionManager = RegionManager.shared
    let tooltips = ClassicTooltips()

    /// Button being pressed (for visual feedback)
    private var pressedButton: SkinRenderer.PlaylistButtonType?
    private var isRollUpPressed = false

    /// When true this playlist is embedded inside the classic compact library window rather
    /// than being its own standalone window. It draws normally (title bar at the top), and the
    /// host tucks that title bar up behind the compact player bar by extending the view's frame
    /// (see `embeddedTopInset`) — the same gap-free mechanism the browser uses. Window
    /// drag/close is disabled so body clicks route to track selection.
    var isEmbedded = false

    /// How far (in view points) the host must extend this view's frame up behind the compact
    /// player bar so the drawn title bar is hidden. Equals the title-bar height at this view's
    /// current scale.
    var embeddedTopInset: CGFloat {
        isEmbedded ? Layout.titleBarHeight * scaleFactor : 0
    }

    /// Window dragging state
    private var isDraggingWindow = false
    private var windowDragStartPoint: NSPoint = .zero
    private var isHighlighted = false

    /// Scrollbar dragging state
    private var isDraggingScrollbar = false
    private var scrollbarDragStartY: CGFloat = 0
    private var scrollbarDragStartOffset: CGFloat = 0

    /// Display update timer for playback time
    private var displayTimer: Timer?

    /// Marquee offset for scrolling current track title (in pixels)
    private var marqueeOffset: CGFloat = 0

    /// Width of current track title text (for marquee wrapping)
    private var currentTrackTextWidth: CGFloat = 0

    /// Separator width for marquee (5 spaces)
    private let marqueeSeparatorWidth: CGFloat = 5 * SkinElements.TextFont.charWidth

    /// Last known current track index (for detecting track changes)
    private var lastCurrentIndex: Int = -1

    /// Cached CGImage of TEXT.BMP to avoid calling cgImage() during draw cycle
    /// This prevents cross-window interference from NSImage.cgImage() affecting graphics state
    private var cachedTextBitmapCGImage: CGImage?

    /// Layer-backed marquee for the current track title in normal playlist mode.
    private var playlistMarqueeLayer: MarqueeLayer?
    private var lastMarqueeText: String?
    private var lastMarqueeColor: NSColor?
    private var lastMarqueeFontSize: CGFloat?
    private var lastMarqueeBounds: CGRect?
    private var lastMarqueePosition: CGPoint?
    private var lastMarqueeScale: CGFloat?

    // MARK: - Layout Constants

    struct PlaylistChrome {
        let titleBarHeight: CGFloat
        let bottomBarHeight: CGFloat
        let leftBorder: CGFloat
        let rightBorder: CGFloat
        /// The close button's hit width at the title bar's right end, in our own chrome.
        var closeWidth: CGFloat = 20
        /// A draggable scrollbar groove (`SkinElements.Playlist.Editor.scrollbarRect`).
        var hasScrollbar = false
        /// The bottom bar shows live times, so it repaints with the list.
        var repaintsBottomBar = false

        static let classic = PlaylistChrome(titleBarHeight: 20,
                                            bottomBarHeight: SkinElements.Playlist.bottomHeight,
                                            leftBorder: 12, rightBorder: 12)
        /// The Winamp Classic style (`PlaylistView+WinampStyle.swift`).
        static let winamp = PlaylistChrome(titleBarHeight: 20,
                                           bottomBarHeight: SkinElements.Playlist.Editor.barHeight,
                                           leftBorder: 12, rightBorder: SkinElements.Playlist.Editor.rightBorder,
                                           closeWidth: SkinElements.Playlist.Editor.closeWidth,
                                           hasScrollbar: true, repaintsBottomBar: true)
    }

    /// How rows draw: NullPlayer's (system font, white selected text, a marquee on the playing
    /// title) or the Winamp style's (`winampRowStyle`).
    struct RowStyle {
        let font: NSFont
        let selectionFill: NSColor?
        /// Nil: a selected row keeps its own text colour.
        let selectedText: NSColor?
        let playingText: NSColor
        let normalText: NSColor
        let scrollsTitle: Bool

        func textColor(selected: Bool, playing: Bool) -> NSColor {
            if selected, let selectedText { return selectedText }
            return playing ? playingText : normalText
        }

        /// The selection while the window is not key (M54).
        func unfocused() -> RowStyle {
            RowStyle(font: font, selectionFill: selectionFill.map(UnfocusedSelection.fill),
                     selectedText: selectedText.map { UnfocusedSelection.text($0, toward: normalText) },
                     playingText: playingText, normalText: normalText, scrollsTitle: scrollsTitle)
        }
    }

    /// Read once per draw or measure.
    private var rowStyle: RowStyle {
        let host = UnfocusedSelection.hostedStyle(in: window, mounted: isEmbedded)
        let colors = host?.playlistColors ?? WindowManager.shared.currentSkin?.playlistColors ?? .default
        // Selected rows are white, the classic idiom, with no selection fill under them; beside a
        // hosted skin or face whose ground is light, white is corrected against that ground, and a
        // family may pick its own against its row colour, for the playing row too
        // (`SkinnedSurfaceStyle.playlistSelectedText`, `playlistPlayingText`).
        let rows = isWinampStyle ? Self.winampRowStyle(colors, fontSize: playlistFontSize)
            : RowStyle(font: Self.systemRowFont, selectionFill: nil,
                       selectedText: host?.playlistSelectedText ?? .white,
                       playingText: host?.playlistPlayingText ?? colors.currentText,
                       normalText: colors.normalText, scrollsTitle: true)
        return UnfocusedSelection.dims(in: window) ? rows.unfocused() : rows
    }

    /// The window frame the hosting skin lends this playlist, when it lends one — a `.wmz` skin that
    /// builds its own panels out of an eight-piece ring (`WMPHostedFrameTemplate`). Asked for at the
    /// *effective* size, which is what the whole view is laid out and drawn at.
    private var hostedFrame: SkinnedSurfaceFrameArtwork? {
        WindowManager.shared.hostedSurfaceFrameArtwork(for: effectiveWindowSize)
    }

    /// Where the chrome ends and the track list begins. The borrowed frame's own client hole
    /// wherever there is one, so the list, its hit testing and its scrolling all move together.
    var Layout: PlaylistChrome {
        if isWinampStyle { return .winamp }
        guard let metrics = hostedFrame?.metrics else {
            // A `.wmz` or `.wal` session draws the unskinned playlist without its title bar: the top edge is
            // a border as thin as the bottom one (`SkinnedSurfaceChrome.hidesPaletteTitleBar`).
            guard SkinnedSurfaceChrome.hidesPaletteTitleBar, !isEmbedded else { return .classic }
            let rim = SkinnedSurfaceChrome.glossBorder
            return PlaylistChrome(titleBarHeight: rim, bottomBarHeight: rim, leftBorder: rim, rightBorder: rim)
        }
        return PlaylistChrome(titleBarHeight: metrics.titleHeight,
                              bottomBarHeight: metrics.bottomBorder,
                              leftBorder: metrics.leftBorder,
                              rightBorder: metrics.rightBorder)
    }

    // MARK: - Initialization

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        wantsLayer = true

        // Only redraw when explicitly requested via setNeedsDisplay
        // This allows macOS to cache the layer contents between updates
        layerContentsRedrawPolicy = .onSetNeedsDisplay

        // Register for drag and drop
        registerForDraggedTypes([.fileURL])

        // Start display timer for marquee scrolling and playback time updates
        startDisplayTimer()

        // Set up accessibility identifiers for UI testing
        setupAccessibility()

        // Observe window visibility changes to pause/resume timer and marquee
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidMiniaturize),
                                               name: NSWindow.didMiniaturizeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidDeminiaturize),
                                               name: NSWindow.didDeminiaturizeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidChangeOcclusionState),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidChangeBackingProperties(_:)),
                                               name: NSWindow.didChangeBackingPropertiesNotification, object: nil)

        // A `.wal` colour-theme switch recolours this window when it is a Winamp Modern fallback
        // (Phase 16); the style is re-derived on each draw, so a repaint is the whole job.
        NotificationCenter.default.addObserver(self, selector: #selector(hostedSurfaceStyleDidChange),
                                               name: .hostedSurfaceStyleDidChange, object: nil)

        // Observe playback state changes to restart timer when needed
        NotificationCenter.default.addObserver(self, selector: #selector(playbackStateDidChange),
                                               name: .audioPlaybackStateChanged, object: nil)

        // Observe track changes to update selection highlight
        NotificationCenter.default.addObserver(self, selector: #selector(handleTrackDidChange),
                                               name: .audioTrackDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(connectedWindowHighlightDidChange(_:)),
                                               name: .connectedWindowHighlightDidChange, object: nil)
    }

    /// `WindowManager.redrawPlaylistViews` marks the view for layout when the row text changes
    /// (an EQ marker, Show Artist / Show Album) without the queue changing.
    override func layout() {
        super.layout()
        fitScrollOffsetToStyle()
        updateCurrentTrackTextWidth()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && playlistMarqueeLayer == nil {
            setupPlaylistMarqueeLayer()
        }
        // Pre-cache TEXT.BMP CGImage when view is added to window
        cacheTextBitmapCGImage()
        updateCurrentTrackTextWidth()
        playlistMarqueeLayer?.updateContentsScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0)

        // Auto-select the currently playing track when playlist opens
        let engine = WindowManager.shared.audioEngine
        if selectedIndices.isEmpty && engine.currentIndex >= 0 {
            selectedIndices = [engine.currentIndex]
            selectionAnchor = engine.currentIndex
        }
    }

    /// Restart timer when playback starts or track changes
    @objc private func playbackStateDidChange(_ notification: Notification) {
        if WindowManager.shared.audioEngine.state == .playing {
            refreshTextBitmapCacheIfNeeded()
            startDisplayTimer()
            marqueeOffset = 0
            updateCurrentTrackTextWidth()
            needsDisplay = true
        }
    }

    /// Update selection to follow the currently playing track
    @objc private func connectedWindowHighlightDidChange(_ notification: Notification) {
        let highlighted = notification.userInfo?["highlightedWindows"] as? Set<NSWindow> ?? []
        let newValue = highlighted.contains { $0 === window }
        if isHighlighted != newValue {
            isHighlighted = newValue
            needsDisplay = true
        }
    }

    @objc private func handleTrackDidChange(_ notification: Notification) {
        guard followPlayingRow() else { return }
        refreshTextBitmapCacheIfNeeded()
        needsDisplay = true
    }

    /// Select the playing row and scroll to it — edge or centred, `PlayingRowPlacement`'s rule.
    /// False when nothing is playing.
    @discardableResult
    private func followPlayingRow() -> Bool {
        let engine = WindowManager.shared.audioEngine
        guard engine.playlist.indices.contains(engine.currentIndex) else { return false }
        selectedIndices = [engine.currentIndex]
        selectionAnchor = engine.currentIndex
        scrollToSelection(PlayingRowPlacement(shuffle: engine.shuffleEnabled))
        return true
    }

    // MARK: - Display Timer Management

    /// Start the display timer for marquee scrolling (8Hz - reduced for CPU efficiency)
    private func startDisplayTimer() {
        guard displayTimer == nil else { return }
        // Reduced to 8Hz (0.125s) for CPU efficiency
        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.125, repeats: true) { [weak self] _ in
            self?.handleDisplayTimerTick()
        }
    }

    /// Stop the display timer to save CPU when window is not visible
    private func stopDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    /// Handle display timer tick - only update when needed
    private func handleDisplayTimerTick() {
        // Skip updates if window is not visible or occluded
        guard let window = window,
              window.isVisible,
              window.occlusionState.contains(.visible) else {
            return
        }

        let engine = WindowManager.shared.audioEngine
        let currentIndex = engine.currentIndex

        // Check if current track changed - reset marquee if so
        if currentIndex != lastCurrentIndex {
            lastCurrentIndex = currentIndex
            marqueeOffset = 0
            updateCurrentTrackTextWidth()
        }

        // Advance marquee offset if text needs scrolling.
        // The layer-backed path ignores this, but draw(_:) uses it as fallback
        // when a current-track row is partially clipped.
        let cycleWidth = currentTrackTextWidth + marqueeSeparatorWidth
        if currentTrackTextWidth > 0 && cycleWidth > 0 {
            marqueeOffset += 3
            if marqueeOffset >= cycleWidth {
                marqueeOffset = 0
            }
            if playlistMarqueeLayer == nil {
                setNeedsDisplayForListArea()
            }
        }

        // Redraw for time updates if playing, otherwise stop timer to save CPU
        if engine.state == .playing || WindowManager.shared.isVideoActivePlayback {
            setNeedsDisplayForListArea()
        } else if currentIndex < 0 || currentIndex >= engine.playlist.count {
            // No current track and not playing - stop the timer to save CPU
            NSLog("PlaylistView: stopping display timer - no current track and no active playback")
            stopDisplayTimer()
        }
    }

    /// Stop display timer when window is minimized to save CPU
    @objc private func windowDidMiniaturize(_ notification: Notification) {
        guard notification.object as? NSWindow == window else { return }
        stopDisplayTimer()
        playlistMarqueeLayer?.pauseAnimation()
    }

    /// Restart display timer when window is restored from minimized state
    @objc private func windowDidDeminiaturize(_ notification: Notification) {
        guard notification.object as? NSWindow == window else { return }
        refreshTextBitmapCacheIfNeeded()
        startDisplayTimer()
        playlistMarqueeLayer?.resumeAnimation()
    }

    /// Handle window occlusion state changes to pause/resume display timer
    @objc private func windowDidChangeOcclusionState(_ notification: Notification) {
        guard notification.object as? NSWindow == window else { return }
        if window?.occlusionState.contains(.visible) == true {
            refreshTextBitmapCacheIfNeeded()
            startDisplayTimer()
            playlistMarqueeLayer?.resumeAnimation()
        } else {
            stopDisplayTimer()
            playlistMarqueeLayer?.pauseAnimation()
        }
    }

    // MARK: - Marquee Layer Management

    /// Calculate current track text width for marquee scrolling, in the row font; zero when the
    /// row style never scrolls a title, so the marquee stands still.
    private func updateCurrentTrackTextWidth() {
        let engine = WindowManager.shared.audioEngine
        let currentIndex = engine.currentIndex

        guard currentIndex >= 0 && currentIndex < engine.playlist.count else {
            currentTrackTextWidth = 0
            return
        }

        let rows = rowStyle
        guard rows.scrollsTitle else {
            currentTrackTextWidth = 0
            return
        }
        let track = engine.playlist[currentIndex]
        let titleText = "\(currentIndex + 1). \(EQProfileResolver.shared.queueTitle(for: track))"

        currentTrackTextWidth = rowTextWidth(titleText, font: rows.font)
    }

    private func setupPlaylistMarqueeLayer() {
        guard playlistMarqueeLayer == nil else { return }
        wantsLayer = true
        guard let hostLayer = layer else { return }

        let marqueeLayer = MarqueeLayer()
        marqueeLayer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        marqueeLayer.anchorPoint = CGPoint(x: 0, y: 0)
        marqueeLayer.separator = String(repeating: " ", count: 5)
        marqueeLayer.scrollSpeed = 24
        marqueeLayer.isHidden = true
        hostLayer.addSublayer(marqueeLayer)
        playlistMarqueeLayer = marqueeLayer
    }

    @objc private func windowDidChangeBackingProperties(_ notification: Notification) {
        guard notification.object as? NSWindow == window else { return }
        playlistMarqueeLayer?.updateContentsScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0)
        // The frame is laid out on this display's pixels.
        needsDisplay = true
    }

    private func configurePlaylistMarqueeLayer(text: String, titleX: CGFloat, titleMaxWidth: CGFloat, rowRect: NSRect, color: NSColor) -> Bool {
        guard let marqueeLayer = playlistMarqueeLayer,
              titleMaxWidth > 0 else { return false }
        let listTop = Layout.titleBarHeight
        let listBottom = effectiveWindowSize.height - Layout.bottomBarHeight
        guard rowRect.minY >= listTop && rowRect.maxY <= listBottom else { return false }

        let scale = scaleFactor
        let hiddenTitleOffset = WindowManager.shared.hideTitleBars ? Layout.titleBarHeight : 0
        let adjustedRowY = rowRect.minY - hiddenTitleOffset
        let layerY = bounds.height - ((adjustedRowY + rowRect.height) * scale)
        let targetBounds = CGRect(x: 0, y: 0, width: titleMaxWidth, height: rowRect.height)
        let targetPosition = CGPoint(x: titleX * scale, y: layerY)
        let colorMatches = lastMarqueeColor?.isEqual(color) == true

        if marqueeLayer.isHidden == false,
           lastMarqueeText == text,
           colorMatches,
           lastMarqueeFontSize == playlistFontSize,
           lastMarqueeBounds == targetBounds,
           lastMarqueePosition == targetPosition,
           lastMarqueeScale == scale {
            return true
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        marqueeLayer.isHidden = false
        if lastMarqueeBounds != targetBounds {
            marqueeLayer.bounds = targetBounds
        }
        marqueeLayer.anchorPoint = CGPoint(x: 0, y: 0)
        if lastMarqueePosition != targetPosition {
            marqueeLayer.position = targetPosition
        }
        if lastMarqueeScale != scale {
            marqueeLayer.transform = CATransform3DMakeScale(scale, scale, 1)
        }
        if marqueeLayer.useSystemFont != true {
            marqueeLayer.useSystemFont = true
        }
        if lastMarqueeFontSize != playlistFontSize {
            marqueeLayer.systemFontSize = playlistFontSize
        }
        if !colorMatches {
            marqueeLayer.systemFontColor = color
        }
        if lastMarqueeText != text {
            marqueeLayer.text = text
        }
        CATransaction.commit()

        lastMarqueeText = text
        lastMarqueeColor = color
        lastMarqueeFontSize = playlistFontSize
        lastMarqueeBounds = targetBounds
        lastMarqueePosition = targetPosition
        lastMarqueeScale = scale

        return true
    }

    private func setNeedsDisplayForListArea() {
        let scale = scaleFactor
        let effectiveSize = effectiveWindowSize
        let hiddenTitleOffset = WindowManager.shared.hideTitleBars ? Layout.titleBarHeight : 0
        let listTop = max(0, Layout.titleBarHeight - hiddenTitleOffset)
        let listHeight = effectiveSize.height - Layout.titleBarHeight
            - (Layout.repaintsBottomBar ? 0 : Layout.bottomBarHeight)
        let listRect = NSRect(
            x: 0,
            y: bounds.height - ((listTop + listHeight) * scale),
            width: bounds.width,
            height: listHeight * scale
        ).insetBy(dx: 0, dy: -2)

        setNeedsDisplay(listRect)
    }
    // MARK: - Accessibility

    /// Set up accessibility identifiers for UI testing
    private func setupAccessibility() {
        setAccessibilityIdentifier("playlistView")
        setAccessibilityRole(.group)
        setAccessibilityLabel("Playlist")
    }

    deinit {
        displayTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Scaling Support

    /// Derive render scale from the main window width so point rounding does not
    /// introduce fractional skin-space tile boundaries in playlist chrome.
    /// The same number `playlistChromeScale` answers — the window's chrome and its rows have to be
    /// drawn at one scale — which is where the `.wmz` exception to deriving it from the main window
    /// lives.
    private var scaleFactor: CGFloat {
        WindowManager.shared.playlistChromeScale
    }

    /// Get the original window size (unscaled base size)
    private var originalWindowSize: NSSize {
        return SkinElements.Playlist.minSize
    }

    /// Get the effective window size in unscaled skin coordinates.
    /// Width/height can expand to fill stretched window dimensions.
    var effectiveWindowSize: NSSize {
        let scale = scaleFactor
        let originalSize = originalWindowSize
        let effectiveWidth = bounds.width / scale
        let effectiveHeight = bounds.height / scale
        return NSSize(width: effectiveWidth, height: max(originalSize.height, effectiveHeight))
    }

    /// Convert a point from view coordinates to original (unscaled) skin coordinates
    func convertToSkinCoordinates(_ point: NSPoint) -> NSPoint {
        let scale = scaleFactor
        let effectiveSize = effectiveWindowSize

        // No centering needed: draw bounds already track the stretched window dimensions.
        // Transform point back to original coordinates
        let x = point.x / scale
        // Convert from macOS coords (origin bottom-left) to skin coords (origin top-left)
        var y = effectiveSize.height - (point.y / scale)

        // When title bars are hidden, the drawing is shifted up by titleBarHeight,
        // so we need to offset the skin coordinate to match
        if WindowManager.shared.hideTitleBars {
            y += Layout.titleBarHeight
        }

        return NSPoint(x: x, y: y)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        placeTooltips()

        let scale = scaleFactor
        let effectiveSize = effectiveWindowSize

        let skin = WindowManager.shared.currentSkin
        let renderer = SkinRenderer(skin: skin ?? SkinLoader.shared.loadDefault(), smoothPixelArt: PixelArtSmoothing.isActive)
        let isActive = window?.isKeyWindow ?? true

        // Flip coordinate system to match skin's top-down coordinates
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)

        // When hiding title bars, shift content up to clip the title bar off the top
        let hidingTitleBar = WindowManager.shared.hideTitleBars

        // Apply width-based scaling (allows vertical expansion for more tracks)
        if scale != 1.0 {
            context.scaleBy(x: scale, y: scale)
        }

        if hidingTitleBar {
            context.translateBy(x: 0, y: -Layout.titleBarHeight)
        }

        // Use effective bounds for drawing (height can be taller than original for more tracks)
        let drawBounds = NSRect(origin: .zero, size: effectiveSize)

        // Calculate scroll position for scrollbar (0-1)
        let scrollPosition = calculateScrollPosition()

        // Draw window frame using skin sprites (SkinRenderer tiles to fill the space) — or, for a
        // `.wal` skin's fallback playlist, the flat palette chrome (Phase 16).
        let style = isEmbedded ? WindowManager.shared.mountedSurfaceStyle : WindowManager.shared.hostedSurfaceStyle
        if let style, let artwork = hostedFrame {
            drawSkinLentChrome(style: style, artwork: artwork, context: context,
                               bounds: drawBounds, isActive: isActive)
        } else if let style {
            drawWinampModernChrome(style: style, context: context, bounds: drawBounds, isActive: isActive)
        } else if isWinampStyle {
            renderer.drawWinampPlaylistWindow(in: context, bounds: drawBounds, isActive: isActive,
                                              closePressed: pressedButton == .close,
                                              scrollPosition: scrollPosition,
                                              runningTime: WinampPlaylistBar.runningTime(selectedRows: selectedIndices),
                                              trackSeconds: WinampPlaylistBar.trackSeconds())
            if isRollUpPressed { renderer.drawRollUpPressed(.playlist, width: drawBounds.width, in: context) }
        } else {
            renderer.drawPlaylistWindow(in: context, bounds: drawBounds, isActive: isActive,
                                        pressedButton: pressedButton, scrollPosition: scrollPosition)
        }

        // Draw track list in the content area
        drawTrackList(in: context, rows: rowStyle, drawBounds: drawBounds)

        // Bottom bar removed - no track info or playback time rendering needed

        context.restoreGState()

        if isHighlighted {
            NSColor.white.withAlphaComponent(0.15).setFill()
            bounds.fill()
        }
    }

    // MARK: - Winamp Modern chrome (Phase 16)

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

    /// The playlist frame for a `.wal` skin that declares no playlist of its own.
    ///
    /// Flat and palette-coloured, drawn at **exactly** the classic metrics so nothing about hit
    /// testing moves: the title bar is `Layout.titleBarHeight` and the borders are 12px.
    private func drawWinampModernChrome(style: WinampModernSurfaceStyle, context: CGContext,
                                        bounds: NSRect, isActive: Bool) {
        // Titleless in WMP: the gloss frame, and the close is the corner hit area alone.
        if SkinnedSurfaceChrome.hidesPaletteTitleBar, !isEmbedded {
            SkinnedSurfaceChrome.drawGlossFrame(in: context, bounds: bounds, style: style,
                                                isActive: isActive, fillGround: true)
            return
        }

        let titleHeight = Layout.titleBarHeight
        let bottomHeight = Layout.bottomBarHeight
        let leftBorder = Layout.leftBorder
        let rightBorder = Layout.rightBorder

        context.setFillColor(style.background.cgColor)
        context.fill(bounds)
        context.setFillColor(style.barBackground.cgColor)
        context.fill(NSRect(x: 0, y: 0, width: bounds.width, height: titleHeight))
        context.fill(NSRect(x: 0, y: bounds.height - bottomHeight, width: bounds.width, height: bottomHeight))
        context.fill(NSRect(x: 0, y: titleHeight, width: leftBorder,
                            height: bounds.height - titleHeight - bottomHeight))
        context.fill(NSRect(x: bounds.width - rightBorder, y: titleHeight, width: rightBorder,
                            height: bounds.height - titleHeight - bottomHeight))

        context.setStrokeColor(style.border.cgColor)
        context.setLineWidth(1)
        context.stroke(bounds.insetBy(dx: 0.5, dy: 0.5))
        context.setStrokeColor(style.divider.cgColor)
        context.stroke(NSRect(x: leftBorder - 0.5, y: titleHeight - 0.5,
                              width: bounds.width - leftBorder - rightBorder + 1,
                              height: bounds.height - titleHeight - bottomHeight + 1))

        // Guarded against the bar it lands on (B48).
        let titleColor = isActive ? style.legibleText(style.currentText, on: style.barBackground)
                                  : style.legibleDimText(on: style.barBackground)
        let titleScale: CGFloat = 1.6
        let title = "PLAYLIST"
        let titleWidth = WinampModernSurfaceStyle.measuredWidth(title, scale: titleScale)
        WinampModernSurfaceStyle.drawText(
            title,
            at: NSPoint(x: (bounds.width - titleWidth) / 2,
                        y: (titleHeight - WinampModernSurfaceStyle.classicCharHeight * titleScale) / 2),
            scale: titleScale, color: titleColor, in: context)

        if !WindowManager.shared.hideTitleBars {
            drawWinampModernCloseGlyph(style: style, context: context,
                                       rect: NSRect(x: bounds.width - 20, y: 0, width: 20, height: 14),
                                       color: titleColor)
        }
        // No bottom-bar buttons on purpose. `Layout.bottomBarHeight` is 7px: the classic playlist's
        // ADD/REM/SEL row and mini transport are gone, and their commands live in the context
        // menu's Add ▸ and Playlist ▸. The bar is a border strip in both looks.
    }

    /// The playlist wearing the hosting skin's own window ring.
    ///
    /// Same title and close control as the flat chrome above, in the band over the ring's client
    /// hole; the difference is that the frame is a picture the skin drew rather than four bands
    /// blended from its palette. The client hole is filled first and the ring drawn over it, so the
    /// rounded and keyed-out corners this artwork is full of still show what is behind them.
    private func drawSkinLentChrome(style: WinampModernSurfaceStyle,
                                    artwork: SkinnedSurfaceFrameArtwork,
                                    context: CGContext, bounds: NSRect, isActive: Bool) {
        let content = artwork.scaled(to: bounds.size).contentRect
        style.fillGround(content, in: context)

        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = artwork.wasScaledToFit ? .high : .none
        context.draw(artwork.image, in: CGRect(origin: .zero, size: bounds.size))
        context.restoreGState()

        let caption = max(0, content.minY)
        guard caption >= WinampModernSurfaceStyle.classicCharHeight else { return }
        let titleColor = isActive ? style.legibleText(style.currentText, on: style.background)
                                  : style.legibleDimText(on: style.background)
        let titleScale: CGFloat = 1.6
        let title = "PLAYLIST"
        let titleWidth = WinampModernSurfaceStyle.measuredWidth(title, scale: titleScale)
        WinampModernSurfaceStyle.drawText(
            title,
            at: NSPoint(x: (bounds.width - titleWidth) / 2,
                        y: (caption - WinampModernSurfaceStyle.classicCharHeight * titleScale) / 2),
            scale: titleScale, color: titleColor, in: context)
        if !WindowManager.shared.hideTitleBars {
            drawWinampModernCloseGlyph(style: style, context: context,
                                       // The window's own close box, where `hitTestCloseButton`
                                       // reads it — the ring changes what is behind it, not where
                                       // it is.
                                       rect: NSRect(x: bounds.width - 20, y: 0, width: 20, height: 14),
                                       color: titleColor)
        }
    }

    private func drawWinampModernCloseGlyph(style: WinampModernSurfaceStyle, context: CGContext,
                                            rect: NSRect, color: NSColor) {
        if pressedButton == .close {
            context.setFillColor(style.pressedFill.cgColor)
            context.fill(rect)
        }
        let glyph = rect.insetBy(dx: 7, dy: 4)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(1)
        context.beginPath()
        context.move(to: CGPoint(x: glyph.minX, y: glyph.minY))
        context.addLine(to: CGPoint(x: glyph.maxX, y: glyph.maxY))
        context.move(to: CGPoint(x: glyph.maxX, y: glyph.minY))
        context.addLine(to: CGPoint(x: glyph.minX, y: glyph.maxY))
        context.strokePath()
    }

    /// Calculate scroll position as 0-1 value
    private func calculateScrollPosition() -> CGFloat {
        let tracks = WindowManager.shared.audioEngine.playlist
        let effectiveSize = effectiveWindowSize
        let listHeight = effectiveSize.height - Layout.titleBarHeight - Layout.bottomBarHeight
        let totalContentHeight = CGFloat(tracks.count) * itemHeight

        guard totalContentHeight > listHeight else { return 0 }

        let scrollRange = totalContentHeight - listHeight
        return min(1, max(0, scrollOffset / scrollRange))
    }

    /// Draw the track list
    private func drawTrackList(in context: CGContext, rows: RowStyle, drawBounds: NSRect) {
        let titleHeight = Layout.titleBarHeight
        let bottomHeight = Layout.bottomBarHeight

        // List area - leave room for scrollbar on right (using drawBounds for scaled coordinates)
        let listRect = NSRect(
            x: Layout.leftBorder,
            y: titleHeight,
            width: drawBounds.width - Layout.leftBorder - Layout.rightBorder,
            height: drawBounds.height - titleHeight - bottomHeight
        )

        // Clip to list area. The Winamp style fills its selected rows, so there the list ends on the pixels
        // its frame does.
        context.saveGState()
        context.clip(to: isWinampStyle ? SkinRenderer.pixelAligned(listRect, in: context) : listRect)

        let tracks = WindowManager.shared.audioEngine.playlist
        let currentIndex = WindowManager.shared.audioEngine.currentIndex
        playlistMarqueeLayer?.isHidden = true

        // Round scroll offset to integer pixels to prevent text shimmering on non-Retina displays
        let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
        let roundedScrollOffset = backingScale < 1.5 ? round(scrollOffset) : scrollOffset

        // Calculate visible range
        let visibleStart = Int(scrollOffset / itemHeight)
        let visibleEnd = min(tracks.count, visibleStart + Int(listRect.height / itemHeight) + 2)

        for index in visibleStart..<visibleEnd {
            // In skin coordinates, items go from top to bottom (y increases downward)
            let y = titleHeight + CGFloat(index) * itemHeight - roundedScrollOffset

            // Skip if outside visible area
            if y + itemHeight < titleHeight || y > drawBounds.height - bottomHeight {
                continue
            }

            let itemRect = NSRect(x: listRect.minX, y: y, width: listRect.width, height: itemHeight)

            // Draw track info
            let track = tracks[index]
            let isCurrentTrack = index == currentIndex
            let isSelected = selectedIndices.contains(index)
            if isSelected, let fill = rows.selectionFill {
                context.setFillColor(fill.cgColor)
                context.fill(SkinRenderer.pixelAligned(itemRect, in: context))
            }

            // Draw track text with clipping and marquee for current track
            drawTrackText(in: context, track: track, index: index, rect: itemRect,
                          color: rows.textColor(selected: isSelected, playing: isCurrentTrack),
                          font: rows.font, isCurrentTrack: isCurrentTrack && rows.scrollsTitle)
        }

        context.restoreGState()
    }

    /// Draw track text using bitmap font (TEXT.BMP) - same font as main window
    /// Current track uses marquee scrolling for long titles
    /// Falls back to system font for non-Latin characters (Japanese, Chinese, Cyrillic, etc.)
    private func drawTrackText(in context: CGContext, track: Track, index: Int, rect: NSRect, color: NSColor, font: NSFont, isCurrentTrack: Bool = false) {
        let durationStr = Self.clock(Int(track.duration ?? 0), hours: false)
        let titleX = rect.minX + 2

        let titleText = "\(index + 1). \(EQProfileResolver.shared.queueTitle(for: track))"

        let durationWidth = rowTextWidth(durationStr, font: font)
        let durationX = rect.maxX - durationWidth - 4
        let titleMaxWidth = durationX - titleX - 6

        // Vertical centering using system font size
        let textY = rect.minY + (rect.height - playlistFontSize) / 2

        drawRowText(durationStr, at: NSPoint(x: durationX, y: textY), in: context, color: color, font: font)

        // Draw title (clipped to available width)
        context.saveGState()
        context.clip(to: NSRect(x: titleX, y: rect.minY, width: titleMaxWidth, height: rect.height))

        let titleWidth = rowTextWidth(titleText, font: font)

        if isCurrentTrack && titleWidth > titleMaxWidth && configurePlaylistMarqueeLayer(text: titleText, titleX: titleX, titleMaxWidth: titleMaxWidth, rowRect: rect, color: color) {
            // The layer-backed marquee draws this title smoothly; duration stays in CGContext.
        } else if isCurrentTrack && titleWidth > titleMaxWidth {
            // Current track with long title - draw with marquee scrolling
            let cycleWidth = titleWidth + marqueeSeparatorWidth

            let xOffset1 = titleX - marqueeOffset
            drawRowText(titleText, at: NSPoint(x: xOffset1, y: textY), in: context, color: color, font: font)

            let xOffset2 = xOffset1 + cycleWidth
            if xOffset2 < titleX + titleMaxWidth {
                drawRowText(titleText, at: NSPoint(x: xOffset2, y: textY), in: context, color: color, font: font)
            }
        } else {
            drawRowText(titleText, at: NSPoint(x: titleX, y: textY), in: context, color: color, font: font)
        }

        context.restoreGState()
    }

    /// Draw text using bitmap font from skin's TEXT.BMP
    /// Context is already flipped to skin coordinates (Y=0 at top)
    /// Pre-cache the CGImage for TEXT.BMP when skin changes
    /// MUST be called outside of draw cycle to avoid graphics state interference
    private func cacheTextBitmapCGImage() {
        guard let skin = WindowManager.shared.currentSkin,
              let textImage = skin.text else {
            cachedTextBitmapCGImage = nil
            return
        }

        if let resolved = resolveTextBitmapCGImage(from: textImage) {
            cachedTextBitmapCGImage = resolved
        } else {
            // Keep existing cache if resolution fails to avoid transient blank text states.
            NSLog("PlaylistView: Failed to resolve TEXT.BMP CGImage; keeping existing cache")
        }
    }

    /// Resolve a stable CGImage outside draw() with TIFF fallback for resilience.
    private func resolveTextBitmapCGImage(from image: NSImage) -> CGImage? {
        if let direct = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return direct
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.cgImage
    }

    /// Opportunistically rebuild bitmap-font cache when it is missing.
    private func refreshTextBitmapCacheIfNeeded() {
        guard cachedTextBitmapCGImage == nil else { return }
        cacheTextBitmapCGImage()
    }

    private func drawBitmapText(_ text: String, at position: NSPoint, in context: CGContext, skin: Skin?, isSelected: Bool = false) {
        // Use pre-cached CGImage - NEVER call cgImage() during draw cycle
        guard let cgImage = cachedTextBitmapCGImage else { return }

        let charWidth = Int(SkinElements.TextFont.charWidth)
        let charHeight = Int(SkinElements.TextFont.charHeight)
        var xPos = position.x

        for char in text.uppercased() {
            // Get source rect - SkinElements returns skin coords (Y=0 at top)
            // CGImage also uses Y=0 at top, so no flip needed for cropping
            let charRect = SkinElements.TextFont.character(char)
            let cropRect = CGRect(x: charRect.origin.x, y: charRect.origin.y,
                                  width: charRect.width, height: charRect.height)

            if let cropped = cgImage.cropping(to: cropRect) {
                // For selected tracks, convert green to white using pixel manipulation
                let imageToDraw: CGImage
                if isSelected {
                    imageToDraw = convertToWhite(cropped, charWidth: charWidth, charHeight: charHeight) ?? cropped
                } else {
                    imageToDraw = cropped
                }

                // Draw with flip - context is in skin coords, need to flip sprite
                context.saveGState()
                context.translateBy(x: xPos, y: position.y + CGFloat(charHeight))
                context.scaleBy(x: 1, y: -1)
                context.interpolationQuality = .none
                context.draw(imageToDraw, in: CGRect(x: 0, y: 0, width: charWidth, height: charHeight))
                context.restoreGState()
            }

            xPos += CGFloat(charWidth)
        }
    }

    /// Convert green text to white using pixel manipulation
    private func convertToWhite(_ charImage: CGImage, charWidth: Int, charHeight: Int) -> CGImage? {
        // Create offscreen buffer and draw character
        guard let offscreenContext = CGContext(
            data: nil,
            width: charWidth,
            height: charHeight,
            bitsPerComponent: 8,
            bytesPerRow: charWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        offscreenContext.draw(charImage, in: CGRect(x: 0, y: 0, width: charWidth, height: charHeight))

        // Direct pixel conversion: green (0, G, 0) -> white (G, G, G)
        guard let data = offscreenContext.data else { return nil }

        let pixels = data.bindMemory(to: UInt8.self, capacity: charWidth * charHeight * 4)
        for i in 0..<(charWidth * charHeight) {
            let offset = i * 4
            let r = pixels[offset]
            let g = pixels[offset + 1]
            let b = pixels[offset + 2]
            let a = pixels[offset + 3]

            // Skip fully transparent pixels
            if a == 0 { continue }

            // Check if it's magenta background (skip those)
            let isMagenta = r > 200 && g < 50 && b > 200
            if isMagenta {
                // Make magenta transparent
                pixels[offset + 3] = 0
            } else {
                // Convert green to white: use green value for all channels
                let brightness = g
                pixels[offset] = brightness     // R
                pixels[offset + 1] = brightness // G
                pixels[offset + 2] = brightness // B
            }
        }

        return offscreenContext.makeImage()
    }

    /// NullPlayer's row font (`RowStyle.font`).
    private static let systemRowFont = NSFont.systemFont(ofSize: rowFontSize, weight: .regular)

    /// `M:SS`, or with `hours` `H:MM:SS` past an hour: row durations count minutes past 60.
    static func clock(_ seconds: Int, hours: Bool) -> String {
        let s = max(0, seconds)
        return hours && s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                                  : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Draw row text. Context is already flipped to skin coordinates (Y=0 at top), so we need to
    /// unflip temporarily for NSAttributedString.draw() to render correctly.
    private func drawRowText(_ text: String, at position: NSPoint, in context: CGContext, color: NSColor,
                             font: NSFont = PlaylistView.systemRowFont) {
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: color,
            .font: font
        ]

        // Context is flipped for skin rendering - need to unflip for NSAttributedString
        context.saveGState()

        // Unflip: the context was flipped with translateBy(0, height) + scaleBy(1, -1)
        // We need to reverse this for the text area
        let centerY = position.y + playlistFontSize / 2
        context.translateBy(x: 0, y: centerY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -centerY)

        text.draw(at: NSPoint(x: position.x, y: position.y), withAttributes: attrs)
        context.restoreGState()
    }

    private func rowTextWidth(_ text: String, font: NSFont = PlaylistView.systemRowFont) -> CGFloat {
        text.size(withAttributes: [.font: font]).width
    }

    /// Draw time/info display at the bottom of the track list area (just above the bottom bar)
    /// Uses bitmap font to avoid cross-window font interference
    private func drawTimeDisplay(in context: CGContext, drawBounds: NSRect) {
        let engine = WindowManager.shared.audioEngine
        let tracks = engine.playlist
        let currentTime = engine.currentTime
        let duration = engine.duration
        let skin = WindowManager.shared.currentSkin

        let charWidth = SkinElements.TextFont.charWidth

        // Position just above the bottom bar, in the track list area
        let infoY = drawBounds.height - Layout.bottomBarHeight - 14

        // Calculate total playlist duration
        var totalSeconds = 0
        for track in tracks {
            totalSeconds += Int(track.duration ?? 0)
        }
        let totalMinutes = totalSeconds / 60
        let totalHours = totalMinutes / 60

        // Format total time
        let totalTimeStr: String
        if totalHours > 0 {
            totalTimeStr = String(format: "%d:%02d:%02d", totalHours, totalMinutes % 60, totalSeconds % 60)
        } else {
            totalTimeStr = String(format: "%d:%02d", totalMinutes, totalSeconds % 60)
        }

        // Show track count and total time on the right side using bitmap font
        let infoStr = "\(tracks.count) TRACKS / \(totalTimeStr)"
        let infoWidth = CGFloat(infoStr.count) * charWidth
        let infoX = drawBounds.width - Layout.rightBorder - infoWidth - 4
        drawBitmapText(infoStr, at: NSPoint(x: infoX, y: infoY), in: context, skin: skin)

        // Show current playback time on the left side if playing
        if engine.state == .playing || currentTime > 0 {
            let playTimeStr = String(format: "%d:%02d / %d:%02d",
                                    Int(currentTime) / 60, Int(currentTime) % 60,
                                    Int(duration) / 60, Int(duration) % 60)
            drawBitmapText(playTimeStr, at: NSPoint(x: Layout.leftBorder + 4, y: infoY), in: context, skin: skin)
        }
    }

    // MARK: - Public Methods

    func reloadData() {
        selectedIndices.removeAll()
        selectionAnchor = nil
        scrollOffset = 0
        lastCurrentIndex = -1
        marqueeOffset = 0
        playlistMarqueeLayer?.isHidden = true
        // Re-center on the currently-playing track so a skin change (which recreates
        // this window) keeps the now-playing row selected and visible instead of
        // snapping back to slot 0 while audio continues from currentIndex.
        followPlayingRow()
        updateCurrentTrackTextWidth()
        needsDisplay = true
    }

    func skinDidChange() {
        // Pre-cache the TEXT.BMP CGImage for the new skin
        // This MUST happen outside of the draw cycle
        cacheTextBitmapCGImage()
        fitScrollOffsetToStyle()
        updateCurrentTrackTextWidth()
        playlistMarqueeLayer?.skinTextImage = WindowManager.shared.currentSkin?.text
        needsDisplay = true
    }

    // MARK: - Hit Testing

    /// Check if point hits title bar (for dragging)
    private func hitTestTitleBar(at skinPoint: NSPoint) -> Bool {
        if isEmbedded { return false }  // embedded: not draggable, no title bar
        if WindowManager.shared.hideTitleBars {
            // Use view-space drag zone: skinPoint.y near the top = small y value
            // With the offset applied, skin y = titleBarHeight corresponds to the top of the visible window
            return skinPoint.y >= Layout.titleBarHeight && skinPoint.y < Layout.titleBarHeight + 6
        }
        let effectiveSize = effectiveWindowSize
        return skinPoint.y < Layout.titleBarHeight &&
               skinPoint.x < effectiveSize.width - 30  // Leave room for window buttons
    }

    /// Only Classic's own playlist window rolls up. The Winamp style's title bar has a button for it;
    /// both styles roll up on a double-click there.
    private var rollsUp: Bool { !isEmbedded && WindowManager.shared.runningControllerFamily == .classic }

    private func hitTestRollUpButton(at skinPoint: NSPoint) -> Bool {
        rollsUp && isWinampStyle && SkinElements.Windowshade.playlistRollUpButton(width: effectiveWindowSize.width).contains(skinPoint)
    }

    /// Check if point hits close button (enlarged hit area extends to right edge and top)
    private func hitTestCloseButton(at skinPoint: NSPoint) -> Bool {
        if isEmbedded || WindowManager.shared.hideTitleBars { return false }  // embedded/docked-hidden: no close button
        let effectiveSize = effectiveWindowSize
        // 20x14 in our own chrome; under a borrowed ring the column spans the skin's caption band
        // and sits inside its right border, which is where the shared painter draws it (W178).
        let bounds = NSRect(origin: .zero, size: effectiveSize)
        let closeWidth = Layout.closeWidth
        let closeRect = WindowManager.shared.hostedSurfaceFrameArtwork(for: effectiveSize) == nil
            && !SkinnedSurfaceChrome.hidesPaletteTitleBar
            ? NSRect(x: effectiveSize.width - closeWidth, y: 0, width: closeWidth, height: 14)
            : SkinnedSurfaceChrome.closeButtonRect(in: bounds, captionHeight: Layout.titleBarHeight,
                                                   width: 20)
        return closeRect.contains(skinPoint)
    }

    /// The Winamp style's scrollbar groove; NullPlayer's playlist has no scrollbar.
    private func hitTestScrollbar(at skinPoint: NSPoint) -> Bool {
        Layout.hasScrollbar && SkinElements.Playlist.Editor.scrollbarRect(size: effectiveWindowSize).contains(skinPoint)
    }

    /// Check if point hits the track list
    private func hitTestTrackList(at skinPoint: NSPoint) -> Int? {
        let effectiveSize = effectiveWindowSize
        let titleHeight = Layout.titleBarHeight
        let bottomHeight = Layout.bottomBarHeight

        let listRect = NSRect(
            x: Layout.leftBorder,
            y: titleHeight,
            width: effectiveSize.width - Layout.leftBorder - Layout.rightBorder,
            height: effectiveSize.height - titleHeight - bottomHeight
        )

        guard listRect.contains(skinPoint) else { return nil }

        let relativeY = skinPoint.y - titleHeight + scrollOffset
        let clickedIndex = Int(relativeY / itemHeight)

        let tracks = WindowManager.shared.audioEngine.playlist
        if clickedIndex >= 0 && clickedIndex < tracks.count {
            return clickedIndex
        }

        return nil
    }

    // MARK: - Mouse Events

    /// Allow clicking even when window is not active
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let skinPoint = convertToSkinCoordinates(point)

        // Check window control buttons
        if hitTestCloseButton(at: skinPoint) {
            pressedButton = .close
            needsDisplay = true
            return
        }

        if hitTestRollUpButton(at: skinPoint) {
            isRollUpPressed = true
            needsDisplay = true
            return
        }

        if pressWinampBar(at: skinPoint, viewPoint: point) { return }

        // Check scrollbar
        if hitTestScrollbar(at: skinPoint) {
            isDraggingScrollbar = true
            scrollbarDragStartY = skinPoint.y
            scrollbarDragStartOffset = scrollOffset
            return
        }

        // Check track list
        if let trackIndex = hitTestTrackList(at: skinPoint) {
            handleTrackClick(index: trackIndex, event: event)
            return
        }

        // Title bar - start window drag (can undock)
        if hitTestTitleBar(at: skinPoint) {
            if rollsUp, event.clickCount == 2 {
                WindowManager.shared.setRolledUp(true, .playlist)
                return
            }
            isDraggingWindow = true
            windowDragStartPoint = event.locationInWindow
            if let window = window {
                WindowManager.shared.windowWillStartDragging(window, fromTitleBar: true)
            }
        }
    }

    /// Handle track click (selection)
    private func handleTrackClick(index: Int, event: NSEvent) {
        if event.modifierFlags.contains(.shift) {
            // Extend selection from anchor
            let anchor = selectionAnchor ?? selectedIndices.min() ?? index
            let start = min(anchor, index)
            let end = max(anchor, index)
            selectedIndices = Set(start...end)
            // Don't update anchor - shift-click extends from existing anchor; the clicked row is the far end
            selectionFocus = index
        } else if event.modifierFlags.contains(.command) {
            // Toggle selection
            if selectedIndices.contains(index) {
                selectedIndices.remove(index)
            } else {
                selectedIndices.insert(index)
            }
            // Set anchor to clicked item for future shift-clicks
            selectionAnchor = index
        } else {
            // Single selection - set new anchor. A press inside a multi-row selection keeps it
            // for a drag, and the release collapses it if nothing moved.
            let drag = PlaylistRowDrag(pressing: index, in: selectedIndices)
            selectedIndices = drag.selection
            selectionAnchor = index
            rowDrag = drag
        }

        // Double-click plays track
        if event.clickCount == 2 {
            WindowManager.shared.audioEngine.playTrack(at: index)
        }

        needsDisplay = true
    }

    /// The row the pointer is level with, past either end of the list too: `moveTracks` clamps.
    private func trackRow(levelWith skinPoint: NSPoint) -> Int {
        Int(((skinPoint.y - Layout.titleBarHeight + scrollOffset) / itemHeight).rounded(.down))
    }

    override func mouseDragged(with event: NSEvent) {
        if var drag = rowDrag {
            let point = convertToSkinCoordinates(convert(event.locationInWindow, from: nil))
            drag.drag(to: trackRow(levelWith: point), move: WindowManager.shared.audioEngine.moveTracks)
            selectedIndices = drag.selection
            selectionAnchor = drag.row
            rowDrag = drag
            needsDisplay = true
            return
        }

        // Handle scrollbar dragging
        if isDraggingScrollbar {
            let point = convert(event.locationInWindow, from: nil)
            let skinPoint = convertToSkinCoordinates(point)

            let deltaY = skinPoint.y - scrollbarDragStartY
            let tracks = WindowManager.shared.audioEngine.playlist
            let effectiveSize = effectiveWindowSize
            let listHeight = effectiveSize.height - Layout.titleBarHeight - Layout.bottomBarHeight
            let totalContentHeight = CGFloat(tracks.count) * itemHeight

            if totalContentHeight > listHeight {
                let scrollRange = totalContentHeight - listHeight
                let trackRange = listHeight - 18  // Thumb height
                let scrollDelta = (deltaY / trackRange) * scrollRange
                scrollOffset = max(0, min(scrollRange, scrollbarDragStartOffset + scrollDelta))
                needsDisplay = true
            }
            return
        }

        // Handle window dragging (moves docked windows too)
        if isDraggingWindow, let window = window {
            let currentPoint = event.locationInWindow
            let deltaX = currentPoint.x - windowDragStartPoint.x
            let deltaY = currentPoint.y - windowDragStartPoint.y

            var newOrigin = window.frame.origin
            newOrigin.x += deltaX
            newOrigin.y += deltaY

            // Use WindowManager for snapping and moving docked windows
            newOrigin = WindowManager.shared.windowWillMove(window, to: newOrigin)
            window.setFrameOrigin(newOrigin)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let skinPoint = convertToSkinCoordinates(point)

        if let drag = rowDrag {
            selectedIndices = drag.releasedSelection
            rowDrag = nil
            needsDisplay = true
        }

        // End window dragging
        if isDraggingWindow {
            isDraggingWindow = false
            if let window = window {
                WindowManager.shared.windowDidFinishDragging(window)
            }
        }

        // End scrollbar dragging
        isDraggingScrollbar = false

        // Handle button releases
        if pressedButton == .close {
            if hitTestCloseButton(at: skinPoint) {
                window?.close()
            }
            pressedButton = nil
            needsDisplay = true
        }

        if isRollUpPressed {
            isRollUpPressed = false
            needsDisplay = true
            if hitTestRollUpButton(at: skinPoint) { WindowManager.shared.setRolledUp(true, .playlist) }
        }
    }

    override func scrollWheel(with event: NSEvent) {
        scroll(by: -verticalScrollDelta(from: event))
    }

    /// Scroll the list `delta` skin pixels down (negative: up), clamped to the rows.
    func scroll(by delta: CGFloat) {
        let maxOffset = maxScrollOffset
        guard maxOffset > 0 else { return }
        scrollOffset = max(0, min(maxOffset, scrollOffset + delta))
        setNeedsDisplayForListArea()
    }

    /// The largest offset that keeps the list filled at the current chrome; zero when every row fits.
    var maxScrollOffset: CGFloat {
        let listHeight = effectiveWindowSize.height - Layout.titleBarHeight - Layout.bottomBarHeight
        return max(0, CGFloat(WindowManager.shared.audioEngine.playlist.count) * itemHeight - listHeight)
    }

    private func verticalScrollDelta(from event: NSEvent) -> CGFloat {
        if event.hasPreciseScrollingDeltas, event.scrollingDeltaY != 0 {
            return event.scrollingDeltaY
        }
        return event.deltaY * 3
    }

    // MARK: - Menu Actions

    @objc func addURL(_ sender: Any?) {
        if PlaylistMenuBuilder.promptAddURL() { needsDisplay = true }
    }

    @objc func addDirectory(_ sender: Any?) {
        PlaylistMenuBuilder.promptAddDirectory { [weak self] in self?.needsDisplay = true }
    }

    @objc func addFiles(_ sender: Any?) {
        if PlaylistMenuBuilder.promptAddFiles() { needsDisplay = true }
    }

    @objc func removeAll(_ sender: Any?) {
        WindowManager.shared.audioEngine.clearPlaylist()
        selectedIndices.removeAll()
        selectionAnchor = nil
        scrollOffset = 0
        needsDisplay = true
    }

    @objc func cropSelection(_ sender: Any?) {
        // Keep only selected tracks
        let engine = WindowManager.shared.audioEngine
        let tracks = engine.playlist
        let indicesToRemove = Set(0..<tracks.count).subtracting(selectedIndices)

        // Remove in reverse order to maintain indices
        for index in indicesToRemove.sorted(by: >) {
            engine.removeTrack(at: index)
        }

        // Update selection indices
        selectedIndices = Set(0..<engine.playlist.count)
        selectionAnchor = 0
        needsDisplay = true
    }

    @objc func removeSelected(_ sender: Any?) {
        let engine = WindowManager.shared.audioEngine

        // Remove in reverse order to maintain indices
        for index in selectedIndices.sorted(by: >) {
            engine.removeTrack(at: index)
        }

        selectedIndices.removeAll()
        selectionAnchor = nil
        needsDisplay = true
    }

    @objc func removeDeadFiles(_ sender: Any?) {
        PlaylistMenuBuilder.removeDeadFiles()
        selectedIndices.removeAll()
        selectionAnchor = nil
        needsDisplay = true
    }

    @objc func invertSelection(_ sender: Any?) {
        let tracks = WindowManager.shared.audioEngine.playlist
        let allIndices = Set(0..<tracks.count)
        selectedIndices = allIndices.subtracting(selectedIndices)
        selectionAnchor = selectedIndices.min()
        needsDisplay = true
    }

    @objc func selectNone(_ sender: Any?) {
        selectedIndices.removeAll()
        selectionAnchor = nil
        needsDisplay = true
    }

    @objc override func selectAll(_ sender: Any?) {
        let tracks = WindowManager.shared.audioEngine.playlist
        selectedIndices = Set(0..<tracks.count)
        selectionAnchor = 0
        needsDisplay = true
    }

    @objc func sortByTitle(_ sender: Any?) {
        WindowManager.shared.audioEngine.sortPlaylist(by: .title)
        needsDisplay = true
    }

    @objc func sortByFilename(_ sender: Any?) {
        WindowManager.shared.audioEngine.sortPlaylist(by: .filename)
        needsDisplay = true
    }

    @objc func sortByPath(_ sender: Any?) {
        WindowManager.shared.audioEngine.sortPlaylist(by: .path)
        needsDisplay = true
    }

    @objc func randomize(_ sender: Any?) {
        WindowManager.shared.audioEngine.shufflePlaylist()
        needsDisplay = true
    }

    @objc func reverse(_ sender: Any?) {
        WindowManager.shared.audioEngine.reversePlaylist()
        needsDisplay = true
    }

    @objc func showFileInfo(_ sender: Any?) {
        // Show info for selected track
        guard let index = selectedIndices.min() else { return }
        PlaylistMenuBuilder.showFileInfo(forTrackAt: index)
    }

    @objc func savePlaylist(_ sender: Any?) {
        PlaylistMenuBuilder.promptSaveQueue()
    }

    @objc func loadPlaylist(_ sender: Any?) {
        if PlaylistMenuBuilder.promptLoadPlaylist() { needsDisplay = true }
    }

    // MARK: - Keyboard Events

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        let engine = WindowManager.shared.audioEngine
        let tracks = engine.playlist
        let hasShift = event.modifierFlags.contains(.shift)

        if performWinampHotkey(event) { return }

        switch event.keyCode {
        case 51: // Delete - remove selected
            removeSelected(nil)

        case 36: // Enter - play selected
            if let index = selectedIndices.min() {
                engine.playTrack(at: index)
            }

        case 126: // Up arrow - move selection up
            guard !tracks.isEmpty else { return }
            navigateSelection(direction: -1, extend: hasShift)

        case 125: // Down arrow - move selection down
            guard !tracks.isEmpty else { return }
            navigateSelection(direction: 1, extend: hasShift)

        case 115: // Home - go to first track
            guard !tracks.isEmpty else { return }
            if hasShift {
                extendSelectionTo(0)
            } else {
                selectedIndices = [0]
                selectionAnchor = 0
            }
            scrollToSelection()
            needsDisplay = true

        case 119: // End - go to last track
            guard !tracks.isEmpty else { return }
            let lastIndex = tracks.count - 1
            if hasShift {
                extendSelectionTo(lastIndex)
            } else {
                selectedIndices = [lastIndex]
                selectionAnchor = lastIndex
            }
            scrollToSelection()
            needsDisplay = true

        case 116: // Page Up - move selection up by visible page
            page(by: -1, extend: hasShift)

        case 121: // Page Down - move selection down by visible page
            page(by: 1, extend: hasShift)

        default:
            super.keyDown(with: event)
        }
    }

    /// The selection `pages` visible pages down (negative: up), as Page Up and Page Down move it.
    func page(by pages: Int, extend: Bool = false) {
        navigateSelection(direction: pages * visibleTrackCount, extend: extend)
    }

    /// Number of tracks visible in the current view
    private var visibleTrackCount: Int {
        let effectiveSize = effectiveWindowSize
        let listHeight = effectiveSize.height - Layout.titleBarHeight - Layout.bottomBarHeight
        return max(1, Int(listHeight / itemHeight))
    }

    /// Navigate selection by a direction amount (-1 = up, 1 = down, or larger for page jumps)
    private func navigateSelection(direction: Int, extend: Bool) {
        let tracks = WindowManager.shared.audioEngine.playlist
        guard !tracks.isEmpty else { return }

        // Determine the current focus index (where we navigate from)
        let currentFocus: Int
        if let anchor = selectionAnchor, selectedIndices.contains(anchor) {
            let focus = selectionFocus.flatMap { selectedIndices.contains($0) ? $0 : nil }
            currentFocus = extend ? focus ?? anchor : anchor
        } else if direction < 0 {
            // Moving up: start from the topmost selected item
            currentFocus = selectedIndices.min() ?? 0
        } else {
            // Moving down: start from the bottommost selected item
            currentFocus = selectedIndices.max() ?? 0
        }

        // Calculate new index, clamped to valid range
        let newIndex = max(0, min(tracks.count - 1, currentFocus + direction))

        if extend {
            extendSelectionTo(newIndex)
        } else {
            selectedIndices = [newIndex]
            selectionAnchor = newIndex
        }

        scrollToSelection()
        needsDisplay = true
    }

    /// Extend selection from anchor to the given index
    private func extendSelectionTo(_ targetIndex: Int) {
        let anchor = selectionAnchor ?? selectedIndices.min() ?? 0
        let start = min(anchor, targetIndex)
        let end = max(anchor, targetIndex)
        selectedIndices = Set(start...end)
        // Keep anchor unchanged so user can continue extending; the focus moves to the new end
        selectionFocus = targetIndex
    }

    /// Scroll the current selection on screen.
    func scrollToSelection(_ placement: PlayingRowPlacement = .edge) {
        // The moving end of a Shift-extension, else the anchor (focus resets to the anchor when it changes).
        guard let focusIndex = selectionFocus.flatMap({ selectedIndices.contains($0) ? $0 : nil }) ?? selectionAnchor ?? selectedIndices.min() else { return }
        let listHeight = effectiveWindowSize.height - Layout.titleBarHeight - Layout.bottomBarHeight
        let rowCount = WindowManager.shared.audioEngine.playlist.count
        scrollOffset = placement.offset(itemTop: CGFloat(focusIndex) * itemHeight, itemHeight: itemHeight,
                                       viewport: listHeight, current: scrollOffset,
                                       contentHeight: CGFloat(rowCount) * itemHeight)
    }

    // MARK: - Drag and Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let items = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]
        guard let items else { return false }
        return PlaylistDrop.gather(items) { [weak self] tracks in
            let audioEngine = WindowManager.shared.audioEngine
            let firstNewIndex = audioEngine.playlist.count
            audioEngine.appendTracks(tracks)
            audioEngine.playTrack(at: firstNewIndex)
            self?.needsDisplay = true
        }
    }

    // MARK: - Context Menu

    override func menu(for event: NSEvent) -> NSMenu? {
        menu(clickedRow: hitTestTrackList(at: convertToSkinCoordinates(convert(event.locationInWindow, from: nil))))
    }

    func menu(clickedRow: Int?) -> NSMenu {
        PlaylistMenuBuilder.menu(
            target: self,
            clickedRow: clickedRow,
            state: .init(selectedRows: selectedIndices,
                         hasTracks: !WindowManager.shared.audioEngine.playlist.isEmpty,
                         playlistStyle: canChooseStyle ? ClassicPlaylistStyle.current : nil))
    }

    @objc func selectForMenu(_ row: Int) {
        selectedIndices = [row]
        selectionAnchor = row
        needsDisplay = true
    }

    @objc func playSelected(_ sender: Any?) {
        guard let index = selectedIndices.min() else { return }
        WindowManager.shared.audioEngine.playTrack(at: index)
    }

    @objc func sortByArtist(_ sender: Any?) {
        WindowManager.shared.audioEngine.sortPlaylist(by: .artist)
        needsDisplay = true
    }

    @objc func sortByAlbum(_ sender: Any?) {
        WindowManager.shared.audioEngine.sortPlaylist(by: .album)
        needsDisplay = true
    }
}

extension PlaylistView: PlaylistFileCommands {}
