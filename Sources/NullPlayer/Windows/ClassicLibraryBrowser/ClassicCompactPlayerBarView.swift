import AppKit

/// A stripped-down classic-skin player bar embedded at the top of the library browser in
/// Compact Mode (classic UI).
///
/// Renders transport controls, a position (seek) bar with elapsed/remaining time, a scrolling
/// track-title marquee, and a volume slider — all from authentic classic skin sprites
/// (CBUTTONS, posbar, volume) and the classic bitmap text font, via `SkinRenderer`.
/// Binds directly to `WindowManager.shared.audioEngine`.
///
/// This is the classic-UI analogue of `CompactPlayerBarView` (modern UI). It has ZERO
/// dependency on the modern skin system.
///
/// Coordinate note: like `MainWindowView`, the view lays everything out in classic *native*
/// pixel units (where transport buttons are 23×18, the text font 5×6, etc.) and applies a
/// single uniform scale transform so the bar fills its on-screen frame. Hit-testing converts
/// mouse points back into the same native unit space.
final class ClassicCompactPlayerBarView: NSView {

    // MARK: - Layout constants (classic native pixels)

    /// Main-window titlebar followed by a dedicated player-control row. Keeping these as
    /// separate vertical regions prevents the titlebar from covering transport controls.
    private let titleBarHeight: CGFloat = SkinElements.titleBarHeight
    private let controlRowHeight: CGFloat = 24
    private static let rowColor = NSColor(calibratedWhite: 0.07, alpha: 1.0)
    private var designHeight: CGFloat { titleBarHeight + controlRowHeight }
    private let controlRowTopPad: CGFloat = 3
    private var rowHeight: CGFloat { controlRowHeight - controlRowTopPad }
    /// Match the Library side rails in display points, accounting for this view's scale.
    private var pad: CGFloat {
        SkinElements.PlexBrowser.Layout.leftBorder / nativeScale + 3
    }
    private let buttonHeight: CGFloat = 18
    /// Native widths of the CBUTTONS transport sprites: prev, play/pause, stop, next.
    private let buttonWidths: [CGFloat] = [23, 23, 23, 22]
    private let volumeSize = NSSize(width: 68, height: 13)
    private let seekHeight: CGFloat = 10
    private let posThumbSize = NSSize(width: 29, height: 10)
    private let volThumbSize = NSSize(width: 14, height: 11)

    /// Suggested on-screen bar height. Match the rest of the classic UI's scaling exactly so
    /// bitmap sprites are not resampled at an arbitrary compact-bar-only scale.
    static func preferredHeight() -> CGFloat {
        (SkinElements.titleBarHeight + 24) * Skin.scaleFactor
    }

    // MARK: - State

    private var currentTime: TimeInterval = 0
    private var duration: TimeInterval = 0
    private var currentTrack: Track?

    private var isDraggingSeek = false
    private var isDraggingVolume = false
    private var seekDragPosition: CGFloat?
    private var pressedButton: ButtonType?

    private var marqueeOffset: CGFloat = 0
    private var marqueeTimer: Timer?

    // MARK: - Init

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        startMarquee()
    }

    deinit {
        marqueeTimer?.invalidate()
    }

    // MARK: - Coordinate helpers

    /// Uniform scale from native units → view points.
    private var nativeScale: CGFloat {
        guard designHeight > 0 else { return 1 }
        return bounds.height / designHeight
    }

    /// Bar width in native units.
    private var designWidth: CGFloat {
        let s = nativeScale
        return s > 0 ? bounds.width / s : bounds.width
    }

    private func currentSkin() -> Skin {
        WindowManager.shared.currentSkin ?? SkinLoader.shared.loadDefault()
    }

    // MARK: - Element rects (native units, top-left origin, y grows downward)

    /// Transport button rects keyed prev/play/stop/next.
    private var transportRects: [NSRect] {
        let y = titleBarHeight + controlRowTopPad + (rowHeight - buttonHeight) / 2
        var rects: [NSRect] = []
        var x = pad
        for w in buttonWidths {
            rects.append(NSRect(x: x, y: y, width: w, height: buttonHeight))
            x += w
        }
        return rects
    }

    private var transportEndX: CGFloat {
        (transportRects.last?.maxX ?? pad) + 4
    }

    private var midLeft: CGFloat { transportEndX }
    private var contentRight: CGFloat { designWidth - pad }

    // Bottom control row: seek bar on the left, volume to its right.
    private var volumeRect: NSRect {
        NSRect(x: contentRight - volumeSize.width,
               y: designHeight - volumeSize.height - 1,
               width: volumeSize.width, height: volumeSize.height)
    }

    private var seekRect: NSRect {
        let right = volumeRect.minX - 6
        let y = volumeRect.midY - seekHeight / 2
        return NSRect(x: midLeft, y: y, width: max(0, right - midLeft), height: seekHeight)
    }

    // Display row (top): track-title marquee on the left, time inline at the right.
    private var timeRect: NSRect {
        // "00:00 / 00:00" = 13 chars × 5px native.
        let w = 13 * SkinElements.TextFont.charWidth
        return NSRect(x: contentRight - w,
                      y: titleBarHeight + controlRowTopPad + 1,
                      width: w, height: SkinElements.TextFont.charHeight)
    }

    private var titleRect: NSRect {
        let left = midLeft
        let right = timeRect.minX - 4
        return NSRect(x: left, y: titleBarHeight + controlRowTopPad + 1,
                      width: max(0, right - left), height: SkinElements.TextFont.charHeight)
    }

    private var minimizeRect: NSRect {
        NSRect(x: designWidth - 31, y: 3, width: 9, height: 9)
    }

    private var closeRect: NSRect {
        NSRect(x: designWidth - 11, y: 3, width: 9, height: 9)
    }

    private var minimizeHitRect: NSRect {
        NSRect(x: designWidth - 33, y: 0, width: 14, height: titleBarHeight)
    }

    private var closeHitRect: NSRect {
        NSRect(x: designWidth - 15, y: 0, width: 15, height: titleBarHeight)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let skin = currentSkin()
        let renderer = SkinRenderer(skin: skin, smoothPixelArt: PixelArtSmoothing.isActive)
        let scale = nativeScale

        // Flip to top-left origin, then scale into native units.
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.scaleBy(x: scale, y: scale)

        // Player surface below the titlebar.
        context.setFillColor(Self.rowColor.cgColor)
        context.fill(NSRect(x: 0, y: titleBarHeight,
                            width: designWidth, height: controlRowHeight))
        context.setStrokeColor(NSColor(calibratedWhite: 0.0, alpha: 0.6).cgColor)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: 0, y: designHeight - 0.5))
        context.addLine(to: CGPoint(x: designWidth, y: designHeight - 0.5))
        context.strokePath()

        // Use the active classic main-window titlebar as the menu-bar-facing top border.
        // Preserve its end caps instead of stretching the 275px bitmap across the browser.
        drawResizableMainTitleBar(renderer: renderer, skin: skin, context: context,
                                  isActive: window?.isKeyWindow ?? true)
        renderer.drawButton(.minimize,
                            state: pressedButton == .minimize ? .pressed : .normal,
                            at: minimizeRect, in: context)
        renderer.drawButton(.close,
                            state: pressedButton == .close ? .pressed : .normal,
                            at: closeRect, in: context)

        // Transport buttons (prev, play/pause, stop, next).
        let rects = transportRects
        let buttons: [ButtonType] = [.previous, isPlaying ? .pause : .play, .stop, .next]
        for (button, rect) in zip(buttons, rects) {
            let state: ButtonState = (pressedButton == button) ? .pressed : .normal
            renderer.drawButton(button, state: state, at: rect, in: context)
        }

        // Seek bar (classic posbar groove + thumb).
        let seekFraction: CGFloat = {
            if let pos = seekDragPosition { return pos }
            guard duration > 0 else { return 0 }
            return CGFloat(min(max(currentTime / duration, 0), 1))
        }()
        drawPositionBar(fraction: seekFraction, renderer: renderer, skin: skin, context: context)

        // Time readout in the classic bitmap font.
        let timeText = "\(format(currentTime)) / \(format(duration))"
        renderer.drawSkinText(timeText, at: NSPoint(x: timeRect.minX, y: timeRect.minY), on: .display(Self.rowColor), in: context)

        // Scrolling title marquee, clipped to its region.
        drawTitle(renderer: renderer, context: context)

        // Volume slider (classic volume sprite + thumb).
        let volume = CGFloat(WindowManager.shared.audioEngine.volume)
        drawVolumeBar(fraction: volume, renderer: renderer, skin: skin, context: context)

        // Continue the Library Browser's decorative side rails through the player row.
        renderer.drawCompactPlayerSideBorders(
            in: context,
            bounds: NSRect(x: 0, y: 0, width: designWidth, height: designHeight),
            titleHeight: titleBarHeight,
            viewScale: scale
        )

        context.restoreGState()
    }

    private func drawResizableMainTitleBar(renderer: SkinRenderer, skin: Skin,
                                           context: CGContext, isActive: Bool) {
        guard let image = skin.titlebar else {
            // Skins missing TITLEBAR.BMP (or the empty fallback skin) would otherwise leave the
            // top strip transparent. Fill it with the same surface color as the control row.
            context.setFillColor(Self.rowColor.cgColor)
            context.fill(NSRect(x: 0, y: 0, width: designWidth, height: titleBarHeight))
            return
        }
        let source = isActive ? SkinElements.TitleBar.active : SkinElements.TitleBar.inactive
        let destination = NSRect(x: 0, y: 0, width: designWidth, height: titleBarHeight)

        guard destination.width > source.width else {
            renderer.drawSprite(from: image, sourceRect: source, to: destination, in: context)
            return
        }

        // A skin may bake its title anywhere in the bitmap (centered, left-aligned, or custom
        // artwork). Keep the entire section before the controls intact so that artwork is never
        // sliced. Extend only the neutral rail immediately before the right-side controls.
        let rightWidth: CGFloat = 37
        let intactWidth = source.width - rightWidth
        let extensionWidth = destination.width - source.width
        let railWidth: CGFloat = 8
        let railSource = NSRect(x: source.maxX - rightWidth - railWidth,
                                y: source.minY, width: railWidth, height: source.height)

        renderer.drawSprite(
            from: image,
            sourceRect: NSRect(x: source.minX, y: source.minY,
                               width: intactWidth, height: source.height),
            to: NSRect(x: destination.minX, y: destination.minY,
                       width: intactWidth, height: destination.height),
            in: context
        )

        var railX = intactWidth
        let railEnd = railX + extensionWidth
        while railX < railEnd {
            let width = min(railWidth, railEnd - railX)
            renderer.drawSprite(
                from: image,
                sourceRect: NSRect(x: railSource.minX, y: railSource.minY,
                                   width: width, height: railSource.height),
                to: NSRect(x: railX, y: destination.minY,
                           width: width, height: destination.height),
                in: context
            )
            railX += width
        }

        renderer.drawSprite(
            from: image,
            sourceRect: NSRect(x: source.maxX - rightWidth, y: source.minY,
                               width: rightWidth, height: source.height),
            to: NSRect(x: destination.maxX - rightWidth, y: destination.minY,
                       width: rightWidth, height: destination.height),
            in: context
        )
    }

    private func drawTitle(renderer: SkinRenderer, context: CGContext) {
        let region = titleRect
        guard region.width > 0 else { return }
        let title = (currentTrack?.asPlaying.displayTitle ?? "").uppercased()
        guard !title.isEmpty else { return }

        context.saveGState()
        context.clip(to: region)
        let textWidth = CGFloat(title.count) * SkinElements.TextFont.charWidth
        if textWidth <= region.width {
            renderer.drawSkinText(title, at: NSPoint(x: region.minX, y: region.minY), on: .display(Self.rowColor), in: context)
        } else {
            // Scroll: draw the title twice with a gap so it wraps continuously.
            let gap: CGFloat = 6 * SkinElements.TextFont.charWidth
            let cycle = textWidth + gap
            var x = region.minX - marqueeOffset.truncatingRemainder(dividingBy: cycle)
            while x < region.maxX {
                renderer.drawSkinText(title, at: NSPoint(x: x, y: region.minY), on: .display(Self.rowColor), in: context)
                x += cycle
            }
        }
        context.restoreGState()
    }

    private func drawPositionBar(fraction: CGFloat, renderer: SkinRenderer, skin: Skin, context: CGContext) {
        let track = seekRect
        guard track.width > 0 else { return }
        guard let posbar = skin.posbar else {
            drawFallbackTrack(track, fraction: fraction, context: context)
            return
        }
        renderer.drawSprite(from: posbar, sourceRect: SkinElements.PositionBar.background, to: track, in: context)
        let thumbX = track.minX + (track.width - posThumbSize.width) * fraction
        let thumbRect = NSRect(x: thumbX, y: track.minY + (track.height - posThumbSize.height) / 2,
                               width: posThumbSize.width, height: posThumbSize.height)
        let thumbSrc = isDraggingSeek ? SkinElements.PositionBar.thumbPressed : SkinElements.PositionBar.thumbNormal
        renderer.drawSprite(from: posbar, sourceRect: thumbSrc, to: thumbRect, in: context)
    }

    private func drawVolumeBar(fraction: CGFloat, renderer: SkinRenderer, skin: Skin, context: CGContext) {
        let slider = volumeRect
        guard let volume = skin.volume else {
            drawFallbackTrack(slider, fraction: fraction, context: context)
            return
        }
        let level = Int(fraction * 27)
        renderer.drawSprite(from: volume, sourceRect: SkinElements.Volume.background(level: level), to: slider, in: context)
        let thumbX = slider.minX + (slider.width - volThumbSize.width) * fraction
        let thumbRect = NSRect(x: thumbX, y: slider.minY + (slider.height - volThumbSize.height) / 2,
                               width: volThumbSize.width, height: volThumbSize.height)
        let thumbSrc = isDraggingVolume ? SkinElements.Volume.thumbPressed : SkinElements.Volume.thumbNormal
        renderer.drawSprite(from: volume, sourceRect: thumbSrc, to: thumbRect, in: context)
    }

    private func drawFallbackTrack(_ rect: NSRect, fraction: CGFloat, context: CGContext) {
        context.setFillColor(NSColor.darkGray.cgColor)
        context.fill(rect)
        context.setFillColor(NSColor.systemGreen.cgColor)
        context.fill(NSRect(x: rect.minX, y: rect.minY, width: rect.width * fraction, height: rect.height))
    }

    private var isPlaying: Bool {
        WindowManager.shared.audioEngine.state == .playing
    }

    private func format(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "00:00" }
        let total = Int(time)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - Mouse handling

    /// Convert a window-space event point into native-unit (top-left origin) coordinates.
    private func nativePoint(_ event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        let s = nativeScale
        guard s > 0 else { return p }
        return NSPoint(x: p.x / s, y: (bounds.height - p.y) / s)
    }

    override func mouseDown(with event: NSEvent) {
        let p = nativePoint(event)

        if closeHitRect.contains(p) {
            pressedButton = .close
            needsDisplay = true
            return
        }
        if minimizeHitRect.contains(p) {
            pressedButton = .minimize
            needsDisplay = true
            return
        }
        if p.y < titleBarHeight {
            // Compact Mode is anchored beneath the status item. Consume titlebar clicks
            // without initiating a window drag so it cannot be detached from the menu bar.
            // Compact Window is free-floating, so the same region should drag normally.
            beginFloatingCompactWindowDrag(with: event)
            return
        }

        if seekRect.insetBy(dx: 0, dy: -6).contains(p) {
            isDraggingSeek = true
            updateSeekPosition(from: p)
            needsDisplay = true
            return
        }
        if volumeRect.insetBy(dx: 0, dy: -6).contains(p) {
            isDraggingVolume = true
            updateVolumePosition(from: p)
            needsDisplay = true
            return
        }

        let rects = transportRects
        let playButton: ButtonType = isPlaying ? .pause : .play
        let buttons: [ButtonType] = [.previous, playButton, .stop, .next]
        for (button, rect) in zip(buttons, rects) where rect.contains(p) {
            pressedButton = button
            needsDisplay = true
            return
        }

        beginFloatingCompactWindowDrag(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        let p = nativePoint(event)
        if isDraggingSeek {
            updateSeekPosition(from: p)
            needsDisplay = true
        } else if isDraggingVolume {
            updateVolumePosition(from: p)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let engine = WindowManager.shared.audioEngine
        if isDraggingSeek {
            isDraggingSeek = false
            if let pos = seekDragPosition, duration > 0 {
                engine.seek(to: Double(pos) * duration)
            }
            seekDragPosition = nil
        } else if isDraggingVolume {
            isDraggingVolume = false
        } else if let button = pressedButton {
            switch button {
            case .previous: engine.previous()
            case .play: engine.play()
            case .pause: engine.pause()
            case .stop: engine.stop()
            case .next: engine.next()
            case .minimize:
                if minimizeHitRect.contains(nativePoint(event)) {
                    window?.orderOut(nil)
                    WindowManager.shared.compactSurfaceDidHide()
                    WindowManager.shared.notifyMainWindowVisibilityChanged()
                }
            case .close:
                if closeHitRect.contains(nativePoint(event)) {
                    window?.performClose(nil)
                }
            default: break
            }
        }
        pressedButton = nil
        needsDisplay = true
    }

    private func beginFloatingCompactWindowDrag(with event: NSEvent) {
        guard WindowManager.shared.compactWindowEnabled, let window else { return }
        window.performDrag(with: event)
    }

    private func updateSeekPosition(from point: NSPoint) {
        guard seekRect.width > 0 else { return }
        let fraction = (point.x - seekRect.minX) / seekRect.width
        seekDragPosition = min(max(fraction, 0), 1)
    }

    private func updateVolumePosition(from point: NSPoint) {
        guard volumeRect.width > 0 else { return }
        let fraction = (point.x - volumeRect.minX) / volumeRect.width
        WindowManager.shared.audioEngine.volume = Float(min(max(fraction, 0), 1))
    }

    // MARK: - Marquee

    private func startMarquee() {
        marqueeTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            guard let self, self.window?.isVisible == true else { return }
            let title = (self.currentTrack?.asPlaying.displayTitle ?? "").uppercased()
            guard !title.isEmpty else { return }
            let textWidth = CGFloat(title.count) * SkinElements.TextFont.charWidth
            guard self.titleRect.width > 0, textWidth > self.titleRect.width else { return }
            self.marqueeOffset += 1
            self.needsDisplay = true
        }
        RunLoop.main.add(timer, forMode: .common)
        marqueeTimer = timer
    }

    // MARK: - Public update entry points

    func updateTime(current: TimeInterval, duration: TimeInterval) {
        let oldSeconds = Int(currentTime)
        let durationChanged = abs(self.duration - duration) > 0.5
        currentTime = current
        self.duration = duration
        guard !isDraggingSeek else { return }
        if oldSeconds != Int(current) || durationChanged {
            needsDisplay = true
        }
    }

    func updateTrackInfo(_ track: Track?) {
        currentTrack = track
        marqueeOffset = 0
        needsDisplay = true
    }

    func updatePlaybackState() {
        needsDisplay = true
    }

    func skinDidChange() {
        needsDisplay = true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        ContextMenuBuilder.buildMenu(includeOutputDevices: false, includeRepeatShuffle: false)
    }
}
