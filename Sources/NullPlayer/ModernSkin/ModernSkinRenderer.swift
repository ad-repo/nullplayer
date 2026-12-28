import AppKit

/// Edges of a window that are adjacent (docked) to another window.
/// Used by `drawWindowBorder` to suppress borders on shared edges.
struct AdjacentEdges: OptionSet {
    let rawValue: Int
    static let top    = AdjacentEdges(rawValue: 1 << 0)
    static let bottom = AdjacentEdges(rawValue: 1 << 1)
    static let left   = AdjacentEdges(rawValue: 1 << 2)
    static let right  = AdjacentEdges(rawValue: 1 << 3)
}

/// Renders modern skin elements using images or programmatic fallback.
/// For each element, rendering priority is: skin image > programmatic fallback using palette colors.
///
/// The modern renderer uses standard macOS bottom-left origin coordinates (no flipping needed).
class ModernSkinRenderer {
    
    /// The active skin to render with
    var skin: ModernSkin
    
    /// Optional fixed scale for tests/snapshots.
    /// When nil, renderer always uses the current global modern scale.
    private let fixedScaleFactor: CGFloat?

    /// Scale factor for rendering.
    /// Uses live `ModernSkinElements.scaleFactor` unless a fixed override was provided.
    var scaleFactor: CGFloat { fixedScaleFactor ?? ModernSkinElements.scaleFactor }
    
    /// Draws the soft "pill" shapes of the Original and Metal Compact Window: a rounder window, and capsule
    /// panels and sliders.
    var pill = false

    /// The window's corner radius: the skin's own, or at least the pill look's.
    static func windowCornerRadius(for skin: ModernSkin, pill: Bool) -> CGFloat {
        let own = skin.config.window.cornerRadius ?? 0
        return pill ? max(own, 20 * ModernSkinElements.sizeMultiplier) : own
    }

    /// Glow multiplier for element-level blur effects
    let glowMultiplier: CGFloat

    private var renderStyle: ModernRenderStyle {
        // Derive from the skin being rendered, not the engine's global currentRenderStyle,
        // so the background and its bands stay in sync even if the global lags a skin swap.
        skin.renderStyle
    }

    private var usesMetalAppearance: Bool {
        renderStyle == .metal
    }

    /// The active metal finish for the current skin. Only meaningful when `usesMetalAppearance`.
    private var material: MetalMaterial {
        skin.metalMaterial
    }

    private var metalInsetFillColor: NSColor { material.insetFill }

    /// Backlit hi-fi green used for the main window's time and track-display panels.
    private var metalDisplayFillColor: NSColor { material.displayFill }

    private var metalInsetBorderColor: NSColor { material.insetBorder }

    private var metalSliderTrackColor: NSColor { material.sliderTrack }

    private var metalSliderFillColor: NSColor { material.sliderFill }

    private var metalSliderThumbColor: NSColor { material.sliderThumb }

    private var metalTransportButtonColor: NSColor { material.transportButton }

    private var metalTransportButtonPressedColor: NSColor { material.transportButtonPressed }
    
    // MARK: - Initialization
    
    init(skin: ModernSkin, scaleFactor: CGFloat? = nil) {
        self.skin = skin
        self.fixedScaleFactor = scaleFactor
        self.glowMultiplier = skin.elementGlowMultiplier
    }

    // MARK: - Corner Path Helper

    /// Returns a CGPath for `rect` rounded only at corners NOT in `sharpCorners`.
    private func makeRoundedCornerPath(rect: CGRect, radius: CGFloat, sharpCorners: CACornerMask) -> CGPath {
        guard radius > 0 else { return CGPath(rect: rect, transform: nil) }
        let rBL: CGFloat = sharpCorners.contains(.layerMinXMinYCorner) ? 0 : radius
        let rBR: CGFloat = sharpCorners.contains(.layerMaxXMinYCorner) ? 0 : radius
        let rTR: CGFloat = sharpCorners.contains(.layerMaxXMaxYCorner) ? 0 : radius
        let rTL: CGFloat = sharpCorners.contains(.layerMinXMaxYCorner) ? 0 : radius
        if rBL == 0 && rBR == 0 && rTR == 0 && rTL == 0 { return CGPath(rect: rect, transform: nil) }

        let path = CGMutablePath()
        // Clockwise from bottom-left (Core Graphics Y-up coordinate space)
        path.move(to: CGPoint(x: rect.minX + rBL, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - rBR, y: rect.minY))
        if rBR > 0 { path.addArc(center: CGPoint(x: rect.maxX - rBR, y: rect.minY + rBR), radius: rBR, startAngle: -.pi/2, endAngle: 0, clockwise: false) }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - rTR))
        if rTR > 0 { path.addArc(center: CGPoint(x: rect.maxX - rTR, y: rect.maxY - rTR), radius: rTR, startAngle: 0, endAngle: .pi/2, clockwise: false) }
        path.addLine(to: CGPoint(x: rect.minX + rTL, y: rect.maxY))
        if rTL > 0 { path.addArc(center: CGPoint(x: rect.minX + rTL, y: rect.maxY - rTL), radius: rTL, startAngle: .pi/2, endAngle: .pi, clockwise: false) }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rBL))
        if rBL > 0 { path.addArc(center: CGPoint(x: rect.minX + rBL, y: rect.minY + rBL), radius: rBL, startAngle: .pi, endAngle: 3 * .pi / 2, clockwise: false) }
        path.closeSubpath()
        return path
    }
    
    // MARK: - Generic Element Drawing
    
    /// Draw an element by ID and state into the given rect.
    /// Uses skin image if available, otherwise falls back to programmatic rendering.
    func drawElement(_ id: String, state: String = "normal", in rect: NSRect, contentOpacity: CGFloat = 1.0, context: CGContext) {
        // Scale the rect
        let scaledRect = scaledRect(rect)
        let resolvedOpacity = min(1.0, max(0.0, contentOpacity))
        
        // Try image first
        if let image = skin.image(for: id, state: state) {
            drawImage(image, in: scaledRect, context: context, fraction: resolvedOpacity)
            return
        }
        
        // Programmatic fallback
        drawFallback(id, state: state, in: scaledRect, contentOpacity: resolvedOpacity, context: context)
    }
    
    // MARK: - Specialized Drawing
    
    /// Draw the window background
    func drawWindowBackground(
        in bounds: NSRect,
        context: CGContext,
        adjacentEdges: AdjacentEdges = [],
        sharpCorners: CACornerMask = [],
        backgroundOpacity: CGFloat? = nil,
        drawMetalAccentStrip: Bool = true
    ) {
        let cornerRadius = Self.windowCornerRadius(for: skin, pill: pill)
        let resolvedBackgroundOpacity = min(1.0, max(0.0, backgroundOpacity ?? skin.config.window.opacity))
        if cornerRadius > 0 {
            let clipPath = makeRoundedCornerPath(rect: bounds, radius: cornerRadius, sharpCorners: sharpCorners)
            context.saveGState()
            context.addPath(clipPath)
            context.clip()
        }
        if usesMetalAppearance {
            drawMetalWindowBackground(in: bounds, context: context, opacity: resolvedBackgroundOpacity, drawAccentStrip: drawMetalAccentStrip)
            if cornerRadius > 0 {
                context.restoreGState()
            }
            return
        }
        context.saveGState()
        // Use copy for the base fill so repeated partial redraws do not accumulate alpha.
        // This keeps translucent modern backgrounds visually stable during timer-driven updates.
        context.setBlendMode(.copy)
        context.setAlpha(resolvedBackgroundOpacity)
        context.setFillColor(skin.backgroundColor.cgColor)
        context.fill(bounds)
        context.setBlendMode(.normal)
        if let bgImage = skin.backgroundImage {
            drawImage(bgImage, in: bounds, context: context)
        }
        context.restoreGState()
        if cornerRadius > 0 {
            context.restoreGState()
        }
    }

    private func drawMetalWindowBackground(in bounds: NSRect, context: CGContext, opacity: CGFloat, drawAccentStrip: Bool = true) {
        context.saveGState()
        context.setBlendMode(.copy)
        context.setFillColor(material.backgroundBase.withAlphaComponent(opacity).cgColor)
        context.fill(bounds)
        context.setBlendMode(.normal)
        context.setAlpha(opacity)

        let colors = material.backgroundStops.map { $0.color.cgColor } as CFArray
        let locations = material.backgroundStops.map { $0.location }
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: bounds.midX, y: bounds.maxY),
                end: CGPoint(x: bounds.midX, y: bounds.minY),
                options: []
            )
        }

        let brushedLineWidth = max(0.5, 0.5 * scaleFactor)
        var y = bounds.minY
        var stripeIndex = 0
        while y <= bounds.maxY {
            let alpha: CGFloat = stripeIndex.isMultiple(of: 2) ? material.brushHighlightStrong : material.brushHighlightFaint
            context.setStrokeColor(NSColor.white.withAlphaComponent(alpha).cgColor)
            context.setLineWidth(brushedLineWidth)
            context.move(to: CGPoint(x: bounds.minX, y: y))
            context.addLine(to: CGPoint(x: bounds.maxX, y: y))
            context.strokePath()
            y += max(1.0, 2.0 * scaleFactor)
            stripeIndex += 1
        }

        if drawAccentStrip {
            context.setAlpha(1.0)
            let accent = material.accentStrip.withAlphaComponent(material.accentStrip.alphaComponent * opacity)
            context.setFillColor(accent.cgColor)
            let accentHeight = max(2.0 * scaleFactor, min(bounds.height * 0.18, 14.0 * scaleFactor))
            let accentRect = NSRect(
                x: bounds.minX + 1.0 * scaleFactor,
                y: bounds.maxY - accentHeight - 1.0 * scaleFactor,
                width: max(0, bounds.width - 2.0 * scaleFactor),
                height: accentHeight
            )
            context.fill(accentRect)
        }

        context.restoreGState()
    }
    
    private func normalizedSegments(_ segments: [ClosedRange<CGFloat>], limit: CGFloat) -> [ClosedRange<CGFloat>] {
        guard limit > 0 else { return [] }
        return segments.compactMap { interval in
            let lower = max(0, min(limit, interval.lowerBound))
            let upper = max(0, min(limit, interval.upperBound))
            guard upper > lower else { return nil }
            return lower...upper
        }
    }

    private func mergedSegments(_ segments: [ClosedRange<CGFloat>], gapTolerance: CGFloat = 1.0) -> [ClosedRange<CGFloat>] {
        guard !segments.isEmpty else { return [] }
        let sorted = segments.sorted {
            if $0.lowerBound == $1.lowerBound { return $0.upperBound < $1.upperBound }
            return $0.lowerBound < $1.lowerBound
        }
        var merged: [ClosedRange<CGFloat>] = [sorted[0]]
        for interval in sorted.dropFirst() {
            guard let last = merged.last else { continue }
            if interval.lowerBound <= last.upperBound + gapTolerance {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, interval.upperBound)
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    private func normalizeNearFullEdgeCoverage(
        _ segments: [ClosedRange<CGFloat>],
        limit: CGFloat,
        tolerance: CGFloat = 3.0
    ) -> [ClosedRange<CGFloat>] {
        let normalized = mergedSegments(normalizedSegments(segments, limit: limit))
        guard !normalized.isEmpty, limit > 0 else { return normalized }
        let covered = normalized.reduce(CGFloat(0)) { partial, interval in
            partial + (interval.upperBound - interval.lowerBound)
        }
        if covered >= limit - tolerance {
            return [0...limit]
        }
        return normalized
    }

    private func normalizeNearFullOcclusionSegments(for bounds: NSRect, segments: EdgeOcclusionSegments) -> EdgeOcclusionSegments {
        EdgeOcclusionSegments(
            top: normalizeNearFullEdgeCoverage(segments.top, limit: bounds.width),
            bottom: normalizeNearFullEdgeCoverage(segments.bottom, limit: bounds.width),
            left: normalizeNearFullEdgeCoverage(segments.left, limit: bounds.height),
            right: normalizeNearFullEdgeCoverage(segments.right, limit: bounds.height)
        )
    }

    private func fallbackOcclusionSegments(for bounds: NSRect, adjacentEdges: AdjacentEdges) -> EdgeOcclusionSegments {
        guard !adjacentEdges.isEmpty else { return .empty }
        let fullX: ClosedRange<CGFloat> = 0...bounds.width
        let fullY: ClosedRange<CGFloat> = 0...bounds.height
        return EdgeOcclusionSegments(
            top: adjacentEdges.contains(.top) ? [fullX] : [],
            bottom: adjacentEdges.contains(.bottom) ? [fullX] : [],
            left: adjacentEdges.contains(.left) ? [fullY] : [],
            right: adjacentEdges.contains(.right) ? [fullY] : []
        )
    }

    private func edgeStripRects(
        for bounds: NSRect,
        segments: EdgeOcclusionSegments,
        thickness: CGFloat,
        endpointPadding: CGFloat = 0
    ) -> [CGRect] {
        guard thickness > 0 else { return [] }
        var strips: [CGRect] = []

        for interval in normalizedSegments(segments.top, limit: bounds.width) {
            let lower = max(0, interval.lowerBound - endpointPadding)
            let upper = min(bounds.width, interval.upperBound + endpointPadding)
            let width = upper - lower
            guard width > 0 else { continue }
            strips.append(CGRect(x: bounds.minX + lower,
                                 y: bounds.maxY - thickness,
                                 width: width,
                                 height: thickness))
        }
        for interval in normalizedSegments(segments.bottom, limit: bounds.width) {
            let lower = max(0, interval.lowerBound - endpointPadding)
            let upper = min(bounds.width, interval.upperBound + endpointPadding)
            let width = upper - lower
            guard width > 0 else { continue }
            strips.append(CGRect(x: bounds.minX + lower,
                                 y: bounds.minY,
                                 width: width,
                                 height: thickness))
        }
        for interval in normalizedSegments(segments.left, limit: bounds.height) {
            let lower = max(0, interval.lowerBound - endpointPadding)
            let upper = min(bounds.height, interval.upperBound + endpointPadding)
            let height = upper - lower
            guard height > 0 else { continue }
            strips.append(CGRect(x: bounds.minX,
                                 y: bounds.minY + lower,
                                 width: thickness,
                                 height: height))
        }
        for interval in normalizedSegments(segments.right, limit: bounds.height) {
            let lower = max(0, interval.lowerBound - endpointPadding)
            let upper = min(bounds.height, interval.upperBound + endpointPadding)
            let height = upper - lower
            guard height > 0 else { continue }
            strips.append(CGRect(x: bounds.maxX - thickness,
                                 y: bounds.minY + lower,
                                 width: thickness,
                                 height: height))
        }
        return strips
    }

    /// The inside edge of `drawWindowBorder`'s stroke: what a window's content is clipped to, so a
    /// square content fill never covers the border's rounded corners.
    func windowContentClipPath(in bounds: NSRect, sharpCorners: CACornerMask = []) -> CGPath {
        let borderWidth = skin.config.window.borderWidth ?? 1.0
        let cornerRadius = Self.windowCornerRadius(for: skin, pill: pill)
        return makeRoundedCornerPath(rect: bounds.insetBy(dx: borderWidth, dy: borderWidth),
                                     radius: max(0, cornerRadius - borderWidth / 2), sharpCorners: sharpCorners)
    }

    /// Draw the window border with optional glow.
    /// When occlusion segments are present and `seamlessDocking` > 0,
    /// border suppression is applied only on the joined edge intervals.
    func drawWindowBorder(
        in bounds: NSRect,
        context: CGContext,
        adjacentEdges: AdjacentEdges = [],
        sharpCorners: CACornerMask = [],
        occlusionSegments: EdgeOcclusionSegments = .empty,
        borderOpacity: CGFloat? = nil
    ) {
        let borderWidth = skin.config.window.borderWidth ?? 1.0
        let cornerRadius = Self.windowCornerRadius(for: skin, pill: pill)
        let resolvedBorderOpacity = min(1.0, max(0.0, borderOpacity ?? skin.config.window.opacity))
        let borderColor = skin.borderColor.withAlphaComponent(resolvedBorderOpacity)
        let seamless = min(1.0, max(0.0, skin.config.window.seamlessDocking ?? 0))
        let glowRadius = (skin.config.glow.radius ?? 8.0)

        var effectiveSegments = occlusionSegments.isEmpty
            ? fallbackOcclusionSegments(for: bounds, adjacentEdges: adjacentEdges)
            : occlusionSegments

        // Fractional window geometry (common with scaled modern skins) can leave
        // tiny unsuppressed slivers on edges that are visually fully joined.
        // Snap near-full coverage intervals to full-edge suppression to avoid
        // dark interior seam lines between docked windows.
        effectiveSegments = normalizeNearFullOcclusionSegments(for: bounds, segments: effectiveSegments)

        let borderRect = bounds.insetBy(dx: borderWidth / 2, dy: borderWidth / 2)
        let path = makeRoundedCornerPath(rect: borderRect, radius: cornerRadius, sharpCorners: sharpCorners)

        if usesMetalAppearance {
            drawMetalWindowBorder(
                in: bounds,
                path: path,
                borderWidth: borderWidth,
                seamless: seamless,
                segments: effectiveSegments,
                context: context
            )
            return
        }

        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)

        if skin.config.glow.enabled {
            context.saveGState()
            context.setShadow(offset: .zero, blur: glowRadius, color: borderColor.withAlphaComponent(0.5 * resolvedBorderOpacity).cgColor)
            context.setStrokeColor(borderColor.cgColor)
            context.setLineWidth(borderWidth)
            context.addPath(path)
            context.strokePath()
            context.restoreGState()
        }

        context.setStrokeColor(borderColor.cgColor)
        context.setLineWidth(borderWidth)
        context.addPath(path)
        context.strokePath()

        // Suppress only joined edge segments by subtracting from the border-only
        // transparency layer. This keeps interior seams nearly invisible without
        // repainting/darkening the content beneath.
        if seamless > 0 && !effectiveSegments.isEmpty {
            let stripThickness = borderWidth + (skin.config.glow.enabled
                ? max(0.85, min(1.8, glowRadius * 0.2))
                : 0.85)
            let strips = edgeStripRects(
                for: bounds,
                segments: effectiveSegments,
                thickness: stripThickness,
                endpointPadding: max(0.75, borderWidth * 0.9)
            )
            if !strips.isEmpty {
                context.saveGState()
                context.setBlendMode(.destinationOut)
                context.setFillColor(NSColor.black.withAlphaComponent(seamless).cgColor)
                for strip in strips {
                    context.fill(strip)
                }
                context.restoreGState()
            }
        }

        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func drawMetalWindowBorder(
        in bounds: NSRect,
        path: CGPath,
        borderWidth: CGFloat,
        seamless: CGFloat,
        segments: EdgeOcclusionSegments,
        context: CGContext
    ) {
        let outerWidth = max(1.0, borderWidth)
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)

        context.setStrokeColor(material.borderDark.cgColor)
        context.setLineWidth(outerWidth)
        context.addPath(path)
        context.strokePath()

        context.setStrokeColor(material.borderLight.cgColor)
        context.setLineWidth(max(0.5, outerWidth * 0.55))
        context.addPath(path)
        context.strokePath()

        if seamless > 0 && !segments.isEmpty {
            let strips = edgeStripRects(
                for: bounds,
                segments: segments,
                thickness: outerWidth + 0.85,
                endpointPadding: max(0.75, outerWidth * 0.9)
            )
            if !strips.isEmpty {
                context.saveGState()
                context.setBlendMode(.destinationOut)
                context.setFillColor(NSColor.black.withAlphaComponent(seamless).cgColor)
                for strip in strips {
                    context.fill(strip)
                }
                context.restoreGState()
            }
        }

        context.endTransparencyLayer()
        context.restoreGState()
    }
    
    /// Draw the title bar with per-window prefix support and three-tier text fallback.
    ///
    /// Title bar background image lookup: `{prefix}titlebar` -> `titlebar` -> no image (transparent).
    /// Title text rendering (when `titleText.mode == .image`):
    ///   1. Full pre-rendered title image: `{prefix}titlebar_text` -> `titlebar_text`
    ///   2. Character sprite compositing (variable-width, with tinting support)
    ///   3. System font fallback (current NSFont behavior)
    ///
    /// When `titleText.mode` is nil or `.font`, skips straight to system font (step 3).
    ///
    /// - Parameters:
    ///   - rect: Title bar rect in base (unscaled) coordinates
    ///   - title: Title text string (e.g. "NULLPLAYER", "NULLPLAYER PLAYLIST")
    ///   - prefix: Per-window prefix for image lookups (e.g. "playlist_", "eq_"). Empty for main window.
    ///   - context: Core Graphics context to draw into
    func drawTitleBar(in rect: NSRect, title: String, prefix: String = "", context: CGContext) {
        let scaledR = scaledRect(rect)
        
        // --- Title bar background image ---
        // Try per-window image first, then fall back to shared titlebar image
        if usesMetalAppearance {
            drawMetalTitleBarBackground(in: scaledR, context: context)
        } else if let img = skin.image(for: "\(prefix)titlebar") ?? (prefix.isEmpty ? nil : skin.image(for: "titlebar")) {
            drawImage(img, in: scaledR, context: context)
        }
        // No fallback fill -- title bar is transparent, showing the window background through
        
        // --- Separator line at bottom of title bar ---
        let separatorY = scaledR.minY
        context.saveGState()
        if skin.config.glow.enabled {
            context.setShadow(offset: .zero, blur: 4 * scaleFactor * glowMultiplier,
                              color: skin.borderColor.withAlphaComponent(0.5).cgColor)
        }
        let separatorColor = usesMetalAppearance
            ? material.separator
            : skin.borderColor.withAlphaComponent(0.4)
        context.setStrokeColor(separatorColor.cgColor)
        context.setLineWidth(0.5 * scaleFactor)
        context.move(to: CGPoint(x: scaledR.minX + 1, y: separatorY))
        context.addLine(to: CGPoint(x: scaledR.maxX - 1, y: separatorY))
        context.strokePath()
        context.restoreGState()
        
        // --- Title text rendering (three-tier fallback) ---
        let titleTextConfig = skin.config.titleText
        let isImageMode = titleTextConfig?.mode == .image
        if isImageMode {
            // Tier 1: Full pre-rendered title image
            let titleTextId = "\(prefix)titlebar_text"
            if let img = skin.image(for: titleTextId) ?? (prefix.isEmpty ? nil : skin.image(for: "titlebar_text")) {
                // Resolve per-window tint color: element config -> global tintColor -> nil
                let tintColor = resolveTitleTintColor(prefix: prefix)
                let finalImg = skin.tintedImage(img, key: titleTextId, color: tintColor)
                // Center the image + decorations in the title bar rect
                let imgAspect = finalImg.size.width / max(finalImg.size.height, 1)
                let drawH = scaledR.height * 0.8
                let drawW = drawH * imgAspect
                let deco = resolveDecorations(height: drawH, tintColor: tintColor)
                let totalContentW = drawW + deco.totalExtraWidth
                var drawX = scaledR.midX - totalContentW / 2
                let drawY = scaledR.midY - drawH / 2
                
                if let leftImg = deco.leftImage {
                    drawPixelArtImage(leftImg, in: NSRect(x: drawX, y: drawY, width: deco.leftWidth, height: drawH), context: context)
                    drawX += deco.leftWidth + deco.spacing
                }
                drawPixelArtImage(finalImg, in: NSRect(x: drawX, y: drawY, width: drawW, height: drawH), context: context)
                drawX += drawW
                if let rightImg = deco.rightImage {
                    drawX += deco.spacing
                    drawPixelArtImage(rightImg, in: NSRect(x: drawX, y: drawY, width: deco.rightWidth, height: drawH), context: context)
                }
                return
            }
            
            // Tier 2: Character sprite compositing
            if drawTitleTextFromSprites(title, in: scaledR, prefix: prefix, context: context) {
                return
            }
        }
        
        // Tier 3: System font fallback (default behavior)
        drawTitleTextWithFont(title, in: scaledR, prefix: prefix, context: context)
    }

    private func drawMetalTitleBarBackground(in rect: NSRect, context: CGContext) {
        guard rect.width > 0, rect.height > 0 else { return }

        context.saveGState()
        let colors = material.titleBarStops.map { $0.color.cgColor } as CFArray
        let locations = material.titleBarStops.map { $0.location }
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.midX, y: rect.maxY),
                end: CGPoint(x: rect.midX, y: rect.minY),
                options: []
            )
        }
        context.setStrokeColor(material.titleBarHighlight.cgColor)
        context.setLineWidth(max(0.5, 0.5 * scaleFactor))
        context.move(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 1))
        context.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.maxY - 1))
        context.strokePath()
        context.restoreGState()
    }
    
    /// Composite a title string from individual character sprite images.
    ///
    /// Uses variable-width layout: each glyph image's actual pixel width is measured.
    /// Applies `charSpacing`, `alignment`, `padLeft`, `padRight`, `verticalOffset`, and `tintColor`
    /// from `TitleTextConfig`. Per-window color override via `elements["{prefix}titlebar_text"]["color"]`.
    ///
    /// If a character has no sprite, that character alone falls back to font rendering (mixed mode).
    ///
    /// - Returns: `true` if at least one character sprite was found and rendered, `false` if no sprites exist at all.
    func drawTitleTextFromSprites(_ text: String, in rect: NSRect, prefix: String = "", context: CGContext) -> Bool {
        guard skin.hasTitleCharSprites else { return false }
        
        let titleTextConfig = skin.config.titleText
        let charSpacing = (titleTextConfig?.charSpacing ?? 1) * scaleFactor
        let charHeight = (titleTextConfig?.charHeight ?? 10) * scaleFactor
        let padLeft = (titleTextConfig?.padLeft ?? 0) * scaleFactor
        let padRight = (titleTextConfig?.padRight ?? 0) * scaleFactor
        let verticalOffset = (titleTextConfig?.verticalOffset ?? 0) * scaleFactor
        let alignment = titleTextConfig?.alignment ?? .center
        let tintColor = resolveTitleTintColor(prefix: prefix)
        
        // First pass: measure total width and collect glyph data
        struct GlyphInfo {
            let char: Character
            let image: NSImage?     // nil = font fallback for this character
            let width: CGFloat
        }
        
        var glyphs: [GlyphInfo] = []
        var totalWidth: CGFloat = 0
        let fallbackFont = skin.titleBarFont()
        
        for char in text {
            if let img = skin.titleCharImage(for: char) {
                let tinted = skin.tintedImage(img, key: "title_char_\(char)", color: tintColor)
                // Variable width: measure actual image aspect ratio
                let aspect = tinted.size.width / max(tinted.size.height, 1)
                let glyphWidth = charHeight * aspect
                glyphs.append(GlyphInfo(char: char, image: tinted, width: glyphWidth))
                totalWidth += glyphWidth
            } else {
                // Font fallback for this character
                let charStr = NSAttributedString(string: String(char), attributes: [.font: fallbackFont])
                let charWidth = charStr.size().width
                glyphs.append(GlyphInfo(char: char, image: nil, width: charWidth))
                totalWidth += charWidth
            }
        }
        
        // Add spacing between characters
        if glyphs.count > 1 {
            totalWidth += charSpacing * CGFloat(glyphs.count - 1)
        }
        
        // If no image glyphs were found at all, return false to fall back entirely
        guard glyphs.contains(where: { $0.image != nil }) else { return false }
        
        // Resolve decorations (drawn at charHeight, same tint as title text)
        let deco = resolveDecorations(height: charHeight, tintColor: tintColor)
        let totalContentWidth = totalWidth + deco.totalExtraWidth
        
        // Calculate starting X based on alignment (using total content width including decorations)
        let availableWidth = rect.width - padLeft - padRight
        let contentStartX: CGFloat
        switch alignment {
        case .left:
            contentStartX = rect.minX + padLeft
        case .right:
            contentStartX = rect.maxX - padRight - totalContentWidth
        case .center:
            contentStartX = rect.minX + padLeft + (availableWidth - totalContentWidth) / 2
        }
        
        // Calculate Y: center vertically in rect, then apply offset
        let baseY = rect.midY - charHeight / 2 + verticalOffset
        
        // Second pass: draw left decoration, glyphs, right decoration
        var x = contentStartX
        
        // Left decoration
        if let leftImg = deco.leftImage {
            drawPixelArtImage(leftImg, in: NSRect(x: x, y: baseY, width: deco.leftWidth, height: charHeight), context: context)
            x += deco.leftWidth + deco.spacing
        }
        
        // Draw each glyph
        for glyph in glyphs {
            if let img = glyph.image {
                let glyphRect = NSRect(x: x, y: baseY, width: glyph.width, height: charHeight)
                drawPixelArtImage(img, in: glyphRect, context: context)
            } else {
                // Font fallback for this single character
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: fallbackFont,
                    .foregroundColor: skin.applyTextOpacity(to: tintColor ?? skin.textColor)
                ]
                let charStr = NSAttributedString(string: String(glyph.char), attributes: attrs)
                let charSize = charStr.size()
                let charY = rect.midY - charSize.height / 2 + verticalOffset
                drawTextUnattenuated(in: context) {
                    charStr.draw(at: NSPoint(x: x, y: charY))
                }
            }
            x += glyph.width + charSpacing
        }
        
        // Right decoration
        if let rightImg = deco.rightImage {
            // x already has the last charSpacing added; subtract it and add decoration spacing instead
            x = x - charSpacing + deco.spacing
            drawPixelArtImage(rightImg, in: NSRect(x: x, y: baseY, width: deco.rightWidth, height: charHeight), context: context)
        }
        
        return true
    }
    
    /// Draw title text using the system font (tier 3 fallback).
    private func drawTitleTextWithFont(_ title: String, in scaledR: NSRect, prefix: String = "", context: CGContext) {
        let titleFont = skin.titleBarFont()
        let titleColor = skin.applyTextOpacity(to: skin.textColor)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: titleColor
        ]
        let titleStr = NSAttributedString(string: title, attributes: attrs)
        let titleSize = titleStr.size()
        
        // Resolve decorations at font text height
        let tintColor = resolveTitleTintColor(prefix: prefix)
        let deco = resolveDecorations(height: titleSize.height, tintColor: tintColor)
        let totalContentW = titleSize.width + deco.totalExtraWidth
        var drawX = scaledR.midX - totalContentW / 2
        let textY = scaledR.midY - titleSize.height / 2
        
        // Left decoration
        if let leftImg = deco.leftImage {
            drawPixelArtImage(leftImg, in: NSRect(x: drawX, y: textY, width: deco.leftWidth, height: titleSize.height), context: context)
            drawX += deco.leftWidth + deco.spacing
        }
        
        // Draw title text
        let titleOrigin = NSPoint(x: drawX, y: textY)
        if skin.config.glow.enabled {
            drawTextWithGlow(titleStr, at: titleOrigin, glowColor: titleColor, context: context)
        } else {
            drawTextUnattenuated(in: context) {
                titleStr.draw(at: titleOrigin)
            }
        }
        drawX += titleSize.width
        
        // Right decoration
        if let rightImg = deco.rightImage {
            drawX += deco.spacing
            drawPixelArtImage(rightImg, in: NSRect(x: drawX, y: textY, width: deco.rightWidth, height: titleSize.height), context: context)
        }
    }
    
    /// Resolve the tint color for title text, checking per-window element override first,
    /// then global titleText.tintColor, then nil (no tinting).
    private func resolveTitleTintColor(prefix: String) -> NSColor? {
        // Per-window override: elements["{prefix}titlebar_text"]["color"]
        let elementId = "\(prefix)titlebar_text"
        if let colorHex = skin.elementConfig(for: elementId)?.color {
            return NSColor.from(hex: colorHex)
        }
        // Also check unprefixed for main window
        if !prefix.isEmpty, let colorHex = skin.elementConfig(for: "titlebar_text")?.color {
            return NSColor.from(hex: colorHex)
        }
        // Global tint from titleText config
        if let tintHex = skin.config.titleText?.tintColor {
            return NSColor.from(hex: tintHex)
        }
        return nil
    }
    
    /// Resolved decoration images and their scaled dimensions for drawing alongside title text.
    private struct DecorationInfo {
        let leftImage: NSImage?
        let leftWidth: CGFloat
        let rightImage: NSImage?
        let rightWidth: CGFloat
        let spacing: CGFloat
        
        /// Total extra width consumed by decorations (including spacing on each side).
        var totalExtraWidth: CGFloat {
            var w: CGFloat = 0
            if leftImage != nil { w += leftWidth + spacing }
            if rightImage != nil { w += rightWidth + spacing }
            return w
        }
        
        static let empty = DecorationInfo(leftImage: nil, leftWidth: 0, rightImage: nil, rightWidth: 0, spacing: 0)
    }
    
    /// Resolve title decoration images and calculate their scaled dimensions.
    /// Decorations are rendered at the given height, preserving the source image aspect ratio.
    /// Supports the same tinting mechanism as character sprites.
    private func resolveDecorations(height: CGFloat, tintColor: NSColor?) -> DecorationInfo {
        let titleTextConfig = skin.config.titleText
        let spacing = (titleTextConfig?.decorationSpacing ?? 3) * scaleFactor
        
        var leftImg: NSImage? = nil
        var leftW: CGFloat = 0
        if let leftKey = titleTextConfig?.decorationLeft, let img = skin.image(for: leftKey) {
            let tinted = skin.tintedImage(img, key: leftKey, color: tintColor)
            let aspect = tinted.size.width / max(tinted.size.height, 1)
            leftW = height * aspect
            leftImg = tinted
        }
        
        var rightImg: NSImage? = nil
        var rightW: CGFloat = 0
        if let rightKey = titleTextConfig?.decorationRight, let img = skin.image(for: rightKey) {
            let tinted = skin.tintedImage(img, key: rightKey, color: tintColor)
            let aspect = tinted.size.width / max(tinted.size.height, 1)
            rightW = height * aspect
            rightImg = tinted
        }
        
        return DecorationInfo(leftImage: leftImg, leftWidth: leftW, rightImage: rightImg, rightWidth: rightW, spacing: spacing)
    }
    
    /// Draw a time digit (0-9, minus, colon) as 7-segment LED display
    func drawTimeDigit(_ character: String, in rect: NSRect, context: CGContext) {
        let scaledR = scaledRect(rect)

        // Time digits are text-like content: keep them independent from parent window/content alpha.
        context.saveGState()
        context.setAlpha(skin.textOpacityMultiplier)

        if let imageName = timeDigitImageName(for: character),
           let img = skin.image(for: imageName) {
            // Use pixel art rendering for crisp scaling of small digit sprites
            drawPixelArtImage(img, in: scaledR, context: context)
        } else if uses7SegmentFallback(for: character) {
            draw7SegmentChar(character, in: scaledR, context: context)
        } else {
            drawTimeTextCharacter(character, in: scaledR, context: context)
        }
        context.restoreGState()
    }

    private func timeDigitImageName(for character: String) -> String? {
        switch character {
        case "0"..."9":
            return "time_digit_\(character)"
        case "-":
            return "time_minus"
        case ":":
            return "time_colon"
        default:
            return nil
        }
    }

    private func uses7SegmentFallback(for character: String) -> Bool {
        switch character {
        case "0"..."9", "-", ":":
            return true
        default:
            return false
        }
    }

    private func drawTimeTextCharacter(_ character: String, in rect: NSRect, context: CGContext) {
        let font = skin.timeDisplayFont()
        let color = skin.applyTextOpacity(to: skin.timeColor)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        let attributed = NSAttributedString(string: character, attributes: attributes)
        let size = attributed.size()

        let origin = NSPoint(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2
        )

        if skin.config.glow.enabled {
            drawTextWithGlow(attributed, at: origin, glowColor: color, context: context)
        } else {
            drawTextUnattenuated(in: context) {
                attributed.draw(at: origin)
            }
        }
    }
    
    /// Draw a character as a 7-segment LED display
    ///
    /// Segment layout:
    /// ```
    ///  _a_
    /// |   |
    /// f   b
    /// |_g_|
    /// |   |
    /// e   c
    /// |_d_|
    /// ```
    private func draw7SegmentChar(_ char: String, in rect: NSRect, context: CGContext) {
        // Time digit color from skin palette (defaults to warm glowing yellow)
        let color = skin.timeColor
        
        // Segment thickness relative to digit size
        let segT = rect.width * 0.15       // segment thickness
        let gap = segT * 0.3              // tiny gap between segments
        
        context.saveGState()
        
        // Colon: two small rounded squares (active only, no ghost)
        if char == ":" {
            if skin.config.glow.enabled {
                context.setShadow(offset: .zero, blur: 8 * scaleFactor * glowMultiplier,
                                  color: color.withAlphaComponent(0.5).cgColor)
            }
            context.setFillColor(color.cgColor)
            let dotSize = rect.width * 0.35
            let dotX = rect.midX - dotSize / 2
            let radius = dotSize * 0.2
            fillRoundedSegment(NSRect(x: dotX, y: rect.minY + rect.height * 0.27 - dotSize / 2,
                                       width: dotSize, height: dotSize), radius: radius, context: context)
            fillRoundedSegment(NSRect(x: dotX, y: rect.minY + rect.height * 0.73 - dotSize / 2,
                                       width: dotSize, height: dotSize), radius: radius, context: context)
            context.restoreGState()
            return
        }
        
        // Minus: just the middle segment (active only, no ghost)
        if char == "-" {
            if skin.config.glow.enabled {
                context.setShadow(offset: .zero, blur: 8 * scaleFactor * glowMultiplier,
                                  color: color.withAlphaComponent(0.5).cgColor)
            }
            context.setFillColor(color.cgColor)
            fillRoundedSegment(NSRect(x: rect.minX + gap,
                                       y: rect.midY - segT / 2,
                                       width: rect.width - gap * 2,
                                       height: segT), context: context)
            context.restoreGState()
            return
        }
        
        // 7-segment patterns: which segments are on for each digit
        // Segments: a(top), b(top-right), c(bottom-right), d(bottom), e(bottom-left), f(top-left), g(middle)
        let segments: [Character: [Bool]] = [
            "0": [true,  true,  true,  true,  true,  true,  false],
            "1": [false, true,  true,  false, false, false, false],
            "2": [true,  true,  false, true,  true,  false, true],
            "3": [true,  true,  true,  true,  false, false, true],
            "4": [false, true,  true,  false, false, true,  true],
            "5": [true,  false, true,  true,  false, true,  true],
            "6": [true,  false, true,  true,  true,  true,  true],
            "7": [true,  true,  true,  false, false, false, false],
            "8": [true,  true,  true,  true,  true,  true,  true],
            "9": [true,  true,  true,  true,  false, true,  true],
        ]
        
        guard let digit = char.first, let segs = segments[digit] else {
            context.restoreGState()
            return
        }
        
        let x = rect.minX
        let y = rect.minY
        let w = rect.width
        let h = rect.height
        
        // The middle line is at exact center
        let midY = y + h / 2
        // Top and bottom halves are equal: from segT to midY-gap, and midY+gap to h-segT
        let topVStart = midY + gap
        let topVEnd = y + h - segT
        let botVStart = y + segT
        let botVEnd = midY - gap
        let hInset = segT * 0.5  // horizontal segments inset from vertical edges
        
        // Draw active segments with glow
        if skin.config.glow.enabled {
            context.setShadow(offset: .zero, blur: 8 * scaleFactor * glowMultiplier,
                              color: color.withAlphaComponent(0.5).cgColor)
        }
        context.setFillColor(color.cgColor)
        
        if segs[0] { fillRoundedSegment(NSRect(x: x + hInset, y: topVEnd, width: w - hInset * 2, height: segT), context: context) }
        if segs[1] { fillRoundedSegment(NSRect(x: x + w - segT, y: topVStart, width: segT, height: topVEnd - topVStart), context: context) }
        if segs[2] { fillRoundedSegment(NSRect(x: x + w - segT, y: botVStart, width: segT, height: botVEnd - botVStart), context: context) }
        if segs[3] { fillRoundedSegment(NSRect(x: x + hInset, y: y, width: w - hInset * 2, height: segT), context: context) }
        if segs[4] { fillRoundedSegment(NSRect(x: x, y: botVStart, width: segT, height: botVEnd - botVStart), context: context) }
        if segs[5] { fillRoundedSegment(NSRect(x: x, y: topVStart, width: segT, height: topVEnd - topVStart), context: context) }
        if segs[6] { fillRoundedSegment(NSRect(x: x + hInset, y: midY - segT / 2, width: w - hInset * 2, height: segT), context: context) }
        
        context.restoreGState()
    }
    
    /// Fill a rounded segment rectangle
    private func fillRoundedSegment(_ rect: NSRect, radius: CGFloat? = nil, context: CGContext) {
        let r = radius ?? min(rect.width, rect.height) * 0.2
        let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        context.addPath(path)
        context.fillPath()
    }
    
    /// Draw a transport button
    func drawTransportButton(_ id: String, state: String, in rect: NSRect, context: CGContext) {
        let scaledR = scaledRect(rect)
        
        if let img = skin.image(for: id, state: state) {
            drawImage(img, in: scaledR, context: context)
            return
        }
        
        // Programmatic fallback: thin outlined icon (finer lines like reference)
        let isPressed = state == "pressed"
        let baseColor = usesMetalAppearance
            ? (isPressed ? metalTransportButtonPressedColor : metalTransportButtonColor)
            : skin.elementColor(for: id, fallback: skin.elementColor(for: "play_controls", fallback: skin.primaryColor))
        let color = isPressed ? baseColor.withAlphaComponent(0.7) : baseColor
        
        context.saveGState()
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineWidth(1.0 * scaleFactor)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let inset = scaledR.insetBy(dx: 5 * scaleFactor, dy: 4 * scaleFactor)
        
        switch id {
        case "btn_prev":
            drawPrevIcon(in: inset, context: context)
        case "btn_play":
            drawPlayIcon(in: inset, context: context)
        case "btn_pause":
            drawPauseIcon(in: inset, context: context)
        case "btn_stop":
            drawStopIcon(in: inset, context: context)
        case "btn_next":
            drawNextIcon(in: inset, context: context)
        case "btn_eject":
            drawEjectIcon(in: inset, context: context)
        default:
            break
        }
        
        context.restoreGState()
    }
    
    /// The shape of a slider's track or fill: a capsule in the pill look, else a plain bar.
    private func sliderBarPath(_ rect: NSRect) -> CGPath {
        let radius = pill ? min(rect.width, rect.height) / 2 : 0
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// Draw a slider (seek or volume)
    func drawSlider(trackId: String, fillId: String, thumbId: String,
                    trackRect: NSRect, fillFraction: CGFloat, thumbState: String,
                    context: CGContext, gradient: (NSColor, NSColor)? = nil) {
        let scaledTrack = scaledRect(trackRect)
        
        // Track background
        if let img = skin.image(for: trackId) {
            drawImage(img, in: scaledTrack, context: context)
        } else {
            context.setFillColor((usesMetalAppearance ? metalSliderTrackColor : skin.surfaceColor).cgColor)
            context.addPath(sliderBarPath(scaledTrack))
            context.fillPath()
            if usesMetalAppearance {
                context.setStrokeColor(metalInsetBorderColor.withAlphaComponent(0.65).cgColor)
                context.setLineWidth(max(0.5, 0.5 * scaleFactor))
                let edge = scaledTrack.insetBy(dx: 0.25 * scaleFactor, dy: 0.25 * scaleFactor)
                context.addPath(sliderBarPath(edge))
                context.strokePath()
            }
        }
        
        // Fill
        let fillWidth = scaledTrack.width * min(max(fillFraction, 0), 1)
        let fillRect = NSRect(x: scaledTrack.minX, y: scaledTrack.minY,
                              width: fillWidth, height: scaledTrack.height)
        
        if let img = skin.image(for: fillId) {
            drawImage(img, in: fillRect, context: context)
        } else if let (startColor, endColor) = gradient {
            // Gradient fill
            context.saveGState()
            context.clip(to: fillRect)
            let colors = [startColor.cgColor, endColor.cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
                context.drawLinearGradient(grad,
                                          start: CGPoint(x: fillRect.minX, y: fillRect.midY),
                                          end: CGPoint(x: scaledTrack.maxX, y: fillRect.midY),
                                          options: [])
            }
            context.restoreGState()
        } else {
            // Solid fill with glow
            context.saveGState()
            if skin.config.glow.enabled && !usesMetalAppearance {
                context.setShadow(offset: .zero, blur: 4 * scaleFactor * glowMultiplier,
                                  color: skin.primaryColor.withAlphaComponent(0.6).cgColor)
            }
            context.setFillColor((usesMetalAppearance ? metalSliderFillColor : skin.primaryColor).cgColor)
            context.addPath(sliderBarPath(fillRect))
            context.fillPath()
            context.restoreGState()
        }
        
        // Thumb -- small dot at the current position, uses gradient end color if provided
        let thumbColor = usesMetalAppearance ? metalSliderThumbColor : (gradient?.1 ?? skin.primaryColor)
        // The pill look's thumb is taller than the bar, so it covers the fill's round end.
        let thumbDiameter = pill ? scaledTrack.height * 1.6 : 5 * scaleFactor
        let thumbX = scaledTrack.minX + (scaledTrack.width - thumbDiameter) * min(max(fillFraction, 0), 1)
        let thumbY = scaledTrack.midY - thumbDiameter / 2
        let thumbRect = NSRect(x: thumbX, y: thumbY, width: thumbDiameter, height: thumbDiameter)
        
        if let img = skin.image(for: thumbId, state: thumbState) {
            drawImage(img, in: thumbRect, context: context)
        } else {
            // Fallback: tiny glowing circle
            context.saveGState()
            if skin.config.glow.enabled && !usesMetalAppearance {
                context.setShadow(offset: .zero, blur: 3 * scaleFactor * glowMultiplier,
                                  color: thumbColor.withAlphaComponent(0.8).cgColor)
            }
            context.setFillColor(thumbColor.cgColor)
            context.fillEllipse(in: thumbRect)
            context.restoreGState()
        }
    }
    
    /// Draw one of the main window's window toggles (EQ, PL, AR, …): the skin's image, else a boxed label.
    func drawToggleButton(_ id: String, isOn: Bool, isPressed: Bool, label: String?,
                          in rect: NSRect, context: CGContext) {
        let scaledR = scaledRect(rect)
        
        // Determine state string
        let state: String
        if isPressed {
            state = isOn ? "on_pressed" : "off_pressed"
        } else {
            state = isOn ? "on" : "off"
        }
        
        if let img = skin.image(for: id, state: state) {
            drawImage(img, in: scaledR, context: context)
            return
        }
        
        // Fallback: text label with minicontrol_buttons color for ON state, dim for OFF
        let onColor = skin.elementColor(for: "minicontrol_buttons", fallback: skin.accentColor)
        let offColor = skin.textDimColor
        let textColor = isOn ? onColor : offColor
        let font = skin.smallLabelFont()
        let labelText = label ?? id.replacingOccurrences(of: "btn_", with: "").uppercased()
        
        // An outlined box around the label.
        let boxColor = isOn ? onColor : offColor
        context.saveGState()
        context.setStrokeColor(boxColor.withAlphaComponent(isOn ? 0.8 : 0.4).cgColor)
        context.setLineWidth(0.8 * scaleFactor)
        let boxPath = CGPath(roundedRect: scaledR.insetBy(dx: 1, dy: 1),
                             cornerWidth: 2 * scaleFactor, cornerHeight: 2 * scaleFactor, transform: nil)
        context.addPath(boxPath)
        context.strokePath()
        context.restoreGState()
        
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: skin.applyTextOpacity(to: textColor)
        ]
        let str = NSAttributedString(string: labelText, attributes: attrs)
        let size = str.size()
        let origin = NSPoint(
            x: scaledR.midX - size.width / 2,
            y: scaledR.midY - size.height / 2
        )
        
        if isOn && skin.config.glow.enabled {
            drawTextWithGlow(str, at: origin, glowColor: skin.applyTextOpacity(to: onColor), context: context)
        } else {
            drawTextUnattenuated(in: context) {
                str.draw(at: origin)
            }
        }
    }
    
    /// Draw a text label
    func drawLabel(_ text: String, in rect: NSRect, font: NSFont? = nil,
                   color: NSColor? = nil, alignment: NSTextAlignment = .left,
                   context: CGContext) {
        let scaledR = scaledRect(rect)
        let drawFont = font ?? skin.smallLabelFont()
        let drawColor = color ?? skin.textDimColor
        
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        
        let attrs: [NSAttributedString.Key: Any] = [
            .font: drawFont,
            .foregroundColor: skin.applyTextOpacity(to: drawColor),
            .paragraphStyle: style
        ]
        
        let str = NSAttributedString(string: text, attributes: attrs)
        drawTextUnattenuated(in: context) {
            str.draw(in: scaledR)
        }
    }
    
    /// Draw a text label with glow effect
    func drawLabelWithGlow(_ text: String, in rect: NSRect, font: NSFont? = nil,
                           color: NSColor? = nil, alignment: NSTextAlignment = .left,
                           context: CGContext) {
        let scaledR = scaledRect(rect)
        let drawFont = font ?? skin.smallLabelFont()
        let drawColor = color ?? skin.textColor
        let resolvedTextColor = skin.applyTextOpacity(to: drawColor)
        
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        
        let attrs: [NSAttributedString.Key: Any] = [
            .font: drawFont,
            .foregroundColor: resolvedTextColor,
            .paragraphStyle: style
        ]
        
        let str = NSAttributedString(string: text, attributes: attrs)
        
        // Draw with glow
        context.saveGState()
        context.setShadow(offset: .zero, blur: 3 * scaleFactor * glowMultiplier,
                          color: resolvedTextColor.withAlphaComponent(0.7).cgColor)
        drawTextUnattenuated(in: context) {
            str.draw(in: scaledR)
        }
        context.restoreGState()
        drawTextUnattenuated(in: context) {
            str.draw(in: scaledR)
        }
    }
    
    /// Draw a window control button (close, minimize)
    func drawWindowControlButton(_ id: String, state: String, in rect: NSRect, context: CGContext) {
        let scaledR = scaledRect(rect)
        
        if let img = skin.image(for: id, state: state) {
            drawImage(img, in: scaledR, context: context)
            return
        }
        
        // Fallback: small outlined icons
        let isPressed = state == "pressed"
        let color = isPressed ? skin.textColor : skin.textDimColor
        
        context.saveGState()
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(1.0 * scaleFactor)
        
        let inset = scaledR.insetBy(dx: 2 * scaleFactor, dy: 2 * scaleFactor)
        
        switch id {
        case "btn_close", "spectrum_btn_close", "playlist_btn_close", "eq_btn_close", "library_btn_close", "projectm_btn_close":
            // X shape
            context.move(to: CGPoint(x: inset.minX, y: inset.minY))
            context.addLine(to: CGPoint(x: inset.maxX, y: inset.maxY))
            context.move(to: CGPoint(x: inset.maxX, y: inset.minY))
            context.addLine(to: CGPoint(x: inset.minX, y: inset.maxY))
            context.strokePath()
            
        case "btn_minimize":
            // Dash
            context.move(to: CGPoint(x: inset.minX, y: inset.midY))
            context.addLine(to: CGPoint(x: inset.maxX, y: inset.midY))
            context.strokePath()
            
        default:
            break
        }
        
        context.restoreGState()
    }
    
    /// Draw the mini spectrum bars.
    /// Opacity channels are provided by callers from `window.areaOpacity.spectrumArea`
    /// and optional main-spectrum-only multipliers.
    func drawMiniSpectrum(
        _ levels: [Float],
        in rect: NSRect,
        panelBackgroundOpacity: CGFloat = 1.0,
        panelBorderOpacity: CGFloat = 1.0,
        contentOpacity: CGFloat = 1.0,
        context: CGContext
    ) {
        let scaledR = scaledRect(rect)
        let barCount = min(levels.count, 8)
        guard barCount > 0 else { return }
        
        // Recessed panel background behind the bars
        drawInsetPanelScaled(
            scaledR,
            context: context,
            backgroundOpacity: panelBackgroundOpacity,
            borderOpacity: panelBorderOpacity
        )
        
        let barWidth = scaledR.width / CGFloat(barCount) - 1 * scaleFactor
        let gap = 1 * scaleFactor
        
        context.saveGState()
        context.setAlpha(min(1.0, max(0.0, contentOpacity)))
        
        for i in 0..<barCount {
            let level = CGFloat(min(max(levels[i], 0), 1))
            let barHeight = scaledR.height * level
            let x = scaledR.minX + CGFloat(i) * (barWidth + gap)
            let barRect = NSRect(x: x, y: scaledR.minY, width: barWidth, height: barHeight)
            
            // Gradient bottom -> top. Metal finishes use the material's analyzer ramp;
            // the chrome accent would render near-black bars.
            context.saveGState()
            context.clip(to: barRect)
            let bottomColor = usesMetalAppearance ? material.spectrumLow : skin.accentColor
            let topColor = usesMetalAppearance ? material.spectrumHigh : skin.primaryColor
            let colors = [bottomColor.cgColor, topColor.cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
                context.drawLinearGradient(grad,
                                          start: CGPoint(x: barRect.midX, y: barRect.minY),
                                          end: CGPoint(x: barRect.midX, y: scaledR.maxY),
                                          options: [])
            }
            context.restoreGState()
        }
        
        context.restoreGState()
    }
    
    /// Draw a status indicator (play/pause/stop triangle/icon)
    func drawStatusIndicator(_ state: PlaybackState, in rect: NSRect, context: CGContext) {
        let scaledR = scaledRect(rect)
        
        let imageId: String
        switch state {
        case .playing: imageId = "status_play"
        case .paused: imageId = "status_pause"
        case .stopped: imageId = "status_stop"
        }
        
        if let img = skin.image(for: imageId) {
            drawImage(img, in: scaledR, context: context)
            return
        }
        
        // Fallback: small icon
        context.saveGState()
        context.setFillColor(skin.primaryColor.cgColor)
        
        if skin.config.glow.enabled {
            context.setShadow(offset: .zero, blur: 3 * scaleFactor * glowMultiplier,
                              color: skin.primaryColor.withAlphaComponent(0.6).cgColor)
        }
        
        let inset = scaledR.insetBy(dx: 2 * scaleFactor, dy: 2 * scaleFactor)
        
        switch state {
        case .playing:
            // Triangle pointing right
            context.move(to: CGPoint(x: inset.minX, y: inset.minY))
            context.addLine(to: CGPoint(x: inset.maxX, y: inset.midY))
            context.addLine(to: CGPoint(x: inset.minX, y: inset.maxY))
            context.closePath()
            context.fillPath()
            
        case .paused:
            // Two vertical bars
            let barW = inset.width * 0.3
            context.fill(NSRect(x: inset.minX, y: inset.minY, width: barW, height: inset.height))
            context.fill(NSRect(x: inset.maxX - barW, y: inset.minY, width: barW, height: inset.height))
            
        case .stopped:
            // Square
            context.fill(inset)
        }
        
        context.restoreGState()
    }
    
    // MARK: - Private Helpers
    
    /// Scale a rect by the scale factor
    func scaledRect(_ rect: NSRect) -> NSRect {
        NSRect(x: rect.origin.x * scaleFactor,
               y: rect.origin.y * scaleFactor,
               width: rect.size.width * scaleFactor,
               height: rect.size.height * scaleFactor)
    }
    
    /// Draw an NSImage into a CGContext
    private func drawImage(_ image: NSImage, in rect: NSRect, context: CGContext, fraction: CGFloat = 1.0) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction)
        NSGraphicsContext.restoreGraphicsState()
    }
    
    /// Draw a pixel-art NSImage with nearest-neighbor interpolation (no smoothing).
    /// Used for character sprites and other small pixel-art assets that should stay crisp when scaled.
    private func drawPixelArtImage(_ image: NSImage, in rect: NSRect, context: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .none
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()
    }
    
    /// Draw text with a glow/shadow effect
    private func drawTextWithGlow(_ attributedString: NSAttributedString, at point: NSPoint,
                                   glowColor: NSColor, context: CGContext) {
        // Draw glow layer
        context.saveGState()
        context.setShadow(offset: .zero, blur: 4 * scaleFactor * glowMultiplier,
                          color: glowColor.withAlphaComponent(0.6).cgColor)
        drawTextUnattenuated(in: context) {
            attributedString.draw(at: point)
        }
        context.restoreGState()
        
        // Draw crisp text on top
        drawTextUnattenuated(in: context) {
            attributedString.draw(at: point)
        }
    }

    /// Draw string text at full context alpha so text-opacity is controlled only
    /// by text color alpha channels (including `window.textOpacity`).
    private func drawTextUnattenuated(in context: CGContext, draw: () -> Void) {
        context.saveGState()
        context.setAlpha(1.0)
        draw()
        context.restoreGState()
    }
    
    // MARK: - Shared Panel Drawing
    
    /// Draw a subtle recessed inset panel — dark fill with faint border.
    /// Callers map these opacity channels from area-specific `window.areaOpacity.*` settings.
    /// Accepts base (unscaled) coordinates. Used for the time display and spectrum area.
    func drawInsetPanel(
        in rect: NSRect,
        backgroundOpacity: CGFloat = 1.0,
        borderOpacity: CGFloat = 1.0,
        displayFill: Bool = false,
        context: CGContext
    ) {
        drawInsetPanelScaled(
            scaledRect(rect),
            context: context,
            backgroundOpacity: backgroundOpacity,
            borderOpacity: borderOpacity,
            displayFill: displayFill
        )
    }

    /// Same as drawInsetPanel but accepts an already-scaled rect (used from drawFallback).
    /// When `displayFill` is set, the metal appearance fills with the hi-fi green
    /// display color instead of the neutral steel inset color.
    private func drawInsetPanelScaled(
        _ scaledR: NSRect,
        context: CGContext,
        backgroundOpacity: CGFloat = 1.0,
        borderOpacity: CGFloat = 1.0,
        displayFill: Bool = false
    ) {
        context.saveGState()
        let resolvedBackgroundOpacity = min(1.0, max(0.0, backgroundOpacity))
        let resolvedBorderOpacity = min(1.0, max(0.0, borderOpacity))
        let corner = pill ? min(scaledR.width, scaledR.height) / 2 : 4 * scaleFactor
        let path = CGPath(roundedRect: scaledR, cornerWidth: corner, cornerHeight: corner, transform: nil)
        if usesMetalAppearance {
            context.addPath(path)
            context.clip()
            let baseFill = displayFill ? metalDisplayFillColor : metalInsetFillColor
            context.setFillColor(baseFill.withAlphaComponent(resolvedBackgroundOpacity).cgColor)
            context.fill(scaledR)
            let colors = [
                NSColor.white.withAlphaComponent(0.18 * resolvedBackgroundOpacity).cgColor,
                metalInsetBorderColor.withAlphaComponent(0.16 * resolvedBackgroundOpacity).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: scaledR.midX, y: scaledR.maxY),
                    end: CGPoint(x: scaledR.midX, y: scaledR.minY),
                    options: []
                )
            }
        } else {
            context.setFillColor(skin.surfaceColor.withAlphaComponent(resolvedBackgroundOpacity).cgColor)
            context.addPath(path)
            context.fillPath()
        }
        context.setStrokeColor((usesMetalAppearance ? metalInsetBorderColor : skin.borderColor).withAlphaComponent(resolvedBorderOpacity).cgColor)
        context.setLineWidth(0.5 * scaleFactor)
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }
    
    // MARK: - Programmatic Fallback Drawing
    
    private func drawFallback(_ id: String, state: String, in rect: NSRect, contentOpacity: CGFloat, context: CGContext) {
        // Default fallback: filled rect with surface color and optional border
        switch id {
        case "marquee_bg":
            drawInsetPanelScaled(rect, context: context, backgroundOpacity: contentOpacity, borderOpacity: contentOpacity)
            
        case _ where id.hasPrefix("btn_"):
            // Already handled by specific draw methods
            break
            
        default:
            // Generic element fallback
            break
        }
    }
    
    // MARK: - Transport Icon Drawing (Fallback)
    
    private func drawPrevIcon(in rect: NSRect, context: CGContext) {
        // |<< icon
        let barX = rect.minX
        let barW: CGFloat = 1.2 * scaleFactor
        context.fill(NSRect(x: barX, y: rect.minY, width: barW, height: rect.height))
        
        let triW = (rect.width - barW) / 2
        let triStart = rect.minX + barW + 1
        context.move(to: CGPoint(x: triStart + triW, y: rect.minY))
        context.addLine(to: CGPoint(x: triStart, y: rect.midY))
        context.addLine(to: CGPoint(x: triStart + triW, y: rect.maxY))
        context.strokePath()
        
        context.move(to: CGPoint(x: triStart + triW * 2, y: rect.minY))
        context.addLine(to: CGPoint(x: triStart + triW, y: rect.midY))
        context.addLine(to: CGPoint(x: triStart + triW * 2, y: rect.maxY))
        context.strokePath()
    }
    
    private func drawPlayIcon(in rect: NSRect, context: CGContext) {
        context.move(to: CGPoint(x: rect.minX, y: rect.minY))
        context.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        context.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        context.closePath()
        context.strokePath()
    }
    
    private func drawPauseIcon(in rect: NSRect, context: CGContext) {
        let barW = rect.width * 0.3
        let gap = rect.width * 0.15
        let leftX = rect.midX - gap - barW
        let rightX = rect.midX + gap
        context.stroke(NSRect(x: leftX, y: rect.minY, width: barW, height: rect.height))
        context.stroke(NSRect(x: rightX, y: rect.minY, width: barW, height: rect.height))
    }
    
    private func drawStopIcon(in rect: NSRect, context: CGContext) {
        let inset = rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1)
        context.stroke(inset)
    }
    
    private func drawNextIcon(in rect: NSRect, context: CGContext) {
        // >>| icon
        let barX = rect.maxX - 1.2 * scaleFactor
        let barW: CGFloat = 1.2 * scaleFactor
        context.fill(NSRect(x: barX, y: rect.minY, width: barW, height: rect.height))
        
        let triW = (rect.width - barW - 1) / 2
        context.move(to: CGPoint(x: rect.minX, y: rect.minY))
        context.addLine(to: CGPoint(x: rect.minX + triW, y: rect.midY))
        context.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        context.strokePath()
        
        context.move(to: CGPoint(x: rect.minX + triW, y: rect.minY))
        context.addLine(to: CGPoint(x: rect.minX + triW * 2, y: rect.midY))
        context.addLine(to: CGPoint(x: rect.minX + triW, y: rect.maxY))
        context.strokePath()
    }
    
    private func drawEjectIcon(in rect: NSRect, context: CGContext) {
        // Triangle above a line
        let lineY = rect.minY
        let lineH: CGFloat = 1.2 * scaleFactor
        context.fill(NSRect(x: rect.minX, y: lineY, width: rect.width, height: lineH))
        
        let triBottom = lineY + lineH + 2 * scaleFactor
        context.move(to: CGPoint(x: rect.minX, y: triBottom))
        context.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        context.addLine(to: CGPoint(x: rect.maxX, y: triBottom))
        context.closePath()
        context.strokePath()
    }
}
