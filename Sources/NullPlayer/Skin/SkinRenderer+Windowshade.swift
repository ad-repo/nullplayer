import AppKit

/// The rolled-up Classic windows (`SkinElements.Windowshade`).
extension SkinRenderer {
    typealias Windowshade = SkinElements.Windowshade

    /// What the strips show.
    struct WindowshadeState {
        var isActive = true
        var pressed: SkinElements.Windowshade.Control?
        /// Seconds on the clock, negative while it counts down.
        var time: TimeInterval = 0
        /// 0 to 1, nil with nothing to seek in.
        var position: CGFloat?
        var levels: [Float] = []
        /// 0 to 1, the middle for a centred balance.
        var volume: CGFloat = 0
        var balance: CGFloat = 0.5
        /// The playlist's song and its length.
        var title = ""
        var length = ""
    }

    func drawWindowshade(_ window: ClassicShadeWindow, state: WindowshadeState, width: CGFloat, in context: CGContext) {
        switch window {
        case .main: drawMainWindowshade(state, in: context)
        case .equalizer: drawEqualizerWindowshade(state, in: context)
        case .playlist: drawPlaylistWindowshade(state, width: width, in: context)
        }
    }

    // MARK: - Main

    private func drawMainWindowshade(_ state: WindowshadeState, in context: CGContext) {
        typealias Main = Windowshade.Main
        let strip = NSRect(x: 0, y: 0, width: Windowshade.width, height: Windowshade.height)
        let art = drawStrip(from: skin.titlebar, state.isActive ? Main.active : Main.inactive,
                               to: strip, controls: NSRect(x: 166, y: 2, width: 56, height: 9), in: context)
        if art.hasButtons, let sheet = skin.titlebar {
            drawSprite(from: sheet, sourceRect: Main.positionTrack, to: Main.position, in: context)
        } else {
            drawGlyphs(of: .main, width: strip.width, ink: art.ink, in: context)
        }

        if let position = state.position {
            let thumb = Windowshade.thumbRect(in: Main.position, value: position)
            if art.hasButtons, let sheet = skin.titlebar {
                drawSprite(from: sheet, sourceRect: Windowshade.thumb(Main.positionThumbs, value: position), to: thumb, in: context)
            } else {
                drawPlainThumb(thumb, ink: art.ink, in: context)
            }
        }

        if state.time.isFinite {
            let seconds = Int(abs(state.time))
            // Winamp's strip has room for three characters left of the colon.
            let minutes = (state.time <= -1 ? "-" : "") + String(format: "%02d", min(999, seconds / 60))
            drawSkinText(minutes, at: NSPoint(x: Main.minutesEnd.x - CGFloat(minutes.count) * SkinElements.TextFont.charWidth,
                                              y: Main.minutesEnd.y), in: context)
            drawSkinText(String(format: "%02d", seconds % 60), at: Main.seconds, in: context)
        }

        drawWindowshadeSpectrum(state.levels, in: context)

        let pressed: NSRect? = switch state.pressed {
        case .button(.menu): SkinElements.TitleBar.Buttons.menuPressed
        case .button(.minimize): SkinElements.TitleBar.Buttons.minimizePressed
        case .button(.shade): Main.unrollPressed
        case .button(.close): SkinElements.TitleBar.Buttons.closePressed
        default: nil
        }
        drawPressed(pressed, of: skin.titlebar, control: state.pressed, window: .main, width: strip.width, in: context)
    }

    /// The main window's 19 bars, five rows high.
    private func drawWindowshadeSpectrum(_ levels: [Float], in context: CGContext) {
        let colors = skin.visColors
        let bars = SkinElements.Visualization.barCount
        guard colors.count > 1, levels.count >= bars else { return }
        let area = Windowshade.Main.visualization
        let rows = Int(area.height), perBar = levels.count / bars
        for bar in 0..<bars {
            let slice = levels[(bar * perBar)..<((bar + 1) * perBar)]
            let height = min(rows, Int((slice.reduce(0, +) / Float(perBar) * Float(rows)).rounded()))
            for row in 0..<max(0, height) {
                colors[row * (colors.count - 1) / (rows - 1)].setFill()
                context.fill(NSRect(x: area.minX + CGFloat(bar * 2), y: area.maxY - CGFloat(row + 1), width: 1, height: 1))
            }
        }
    }

    // MARK: - Equalizer

    private func drawEqualizerWindowshade(_ state: WindowshadeState, in context: CGContext) {
        typealias EQ = Windowshade.Equalizer
        let strip = NSRect(x: 0, y: 0, width: Windowshade.width, height: Windowshade.height)
        let art = drawStrip(from: skin.eqEx, state.isActive ? EQ.active : EQ.inactive,
                               to: strip, controls: NSRect(x: 254, y: 3, width: 18, height: 8), in: context)
        if !art.hasButtons { drawGlyphs(of: .equalizer, width: strip.width, ink: art.ink, in: context) }

        // A sheet cut off above its thumbs (EQ_EX.BMP came late, and some skins fill only the strips).
        let hasThumbs = art.hasButtons && (skin.eqEx?.size.height ?? 0) >= EQ.volumeThumbs[0].maxY
        for (value, track, sprites) in [(state.volume, EQ.volume, EQ.volumeThumbs), (state.balance, EQ.balance, EQ.balanceThumbs)] {
            let thumb = Windowshade.thumbRect(in: track, value: value)
            if hasThumbs, let sheet = skin.eqEx {
                drawSprite(from: sheet, sourceRect: Windowshade.thumb(sprites, value: value), to: thumb, in: context)
            } else {
                drawPlainThumb(thumb, ink: art.ink, in: context)
            }
        }

        let pressed: NSRect? = switch state.pressed {
        case .button(.shade): EQ.unrollPressed
        case .button(.close): EQ.closePressed
        default: nil
        }
        drawPressed(pressed, of: skin.eqEx, control: state.pressed, window: .equalizer, width: strip.width, in: context)
    }

    // MARK: - Playlist

    private func drawPlaylistWindowshade(_ state: WindowshadeState, width: CGFloat, in context: CGContext) {
        typealias PL = Windowshade.Playlist
        let corner = PL.rightCornerActive.size
        let cornerRect = NSRect(x: width - corner.width, y: 0, width: corner.width, height: corner.height)
        let art = drawStrip(from: skin.pledit, state.isActive ? PL.rightCornerActive : PL.rightCornerInactive,
                               to: cornerRect, controls: NSRect(x: cornerRect.minX + 30, y: 3, width: 17, height: 8), in: context)
        if let sheet = skin.pledit {
            var x = PL.leftCorner.width
            while x < cornerRect.minX {
                let tile = min(PL.tile.width, cornerRect.minX - x)
                drawFrameSprite(from: sheet, sourceRect: NSRect(origin: PL.tile.origin, size: NSSize(width: tile, height: PL.tile.height)),
                                to: NSRect(x: x, y: 0, width: tile, height: PL.tile.height), in: context)
                x += tile
            }
            drawFrameSprite(from: sheet, sourceRect: PL.leftCorner, to: NSRect(origin: .zero, size: PL.leftCorner.size), in: context)
        } else {
            drawPlainStrip(NSRect(x: 0, y: 0, width: width, height: Windowshade.height), in: context)
        }
        if !art.hasButtons { drawGlyphs(of: .playlist, width: width, ink: art.ink, in: context) }

        let char = SkinElements.TextFont.charWidth
        let timeX = PL.timeEnd(width: width) - CGFloat(state.length.count) * char
        drawSkinText(state.length, at: NSPoint(x: timeX, y: PL.text.y), in: context)
        drawSkinText(Self.truncated(state.title, toFit: timeX - char - PL.text.x), at: PL.text, in: context)

        let pressed: NSRect? = switch state.pressed {
        case .button(.shade): PL.unrollPressed
        case .button(.close): PL.closePressed
        default: nil
        }
        drawPressed(pressed, of: skin.pledit, control: state.pressed, window: .playlist, width: width, in: context)
    }

    /// `text` in the capitals TEXT.BMP's fixed-width font draws, cut to `width` and ending in "...". Capitals
    /// first: they can be longer ("ß" is "SS").
    static func truncated(_ text: String, toFit width: CGFloat) -> String {
        let text = text.uppercased()
        let room = max(0, Int(width / SkinElements.TextFont.charWidth))
        guard text.count > room else { return text }
        return room <= 3 ? String(text.prefix(room)) : text.prefix(room - 3) + "..."
    }

    // MARK: - The full windows' title bars

    /// The equalizer's name and buttons, which the title bar lent by the built-in skin does not carry.
    func drawBorrowedEqualizerTitle(width: CGFloat, in context: CGContext) {
        let ink = NSColor(calibratedWhite: 0.15, alpha: 1), title = "EQUALIZER"
        let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: ink, .font: NSFont.boldSystemFont(ofSize: 8)]
        let size = title.size(withAttributes: attributes)
        drawFallbackText(title, at: NSPoint(x: ((width - size.width) / 2).rounded(), y: (SkinElements.titleBarHeight - size.height) / 2),
                         withAttributes: attributes, in: context)
        drawButtonGlyphs(of: .equalizer, width: width, ink: ink, in: context)
    }

    /// The full title bar's roll-up button held down; its art carries the button as it rests.
    func drawRollUpPressed(_ window: ClassicShadeWindow, width: CGFloat, in context: CGContext) {
        let (sheet, source): (NSImage?, NSRect) = switch window {
        case .main: (skin.titlebar, Windowshade.Main.rollUpPressed)
        case .equalizer: (skin.eqEx, Windowshade.Equalizer.rollUpPressed)
        case .playlist: (skin.pledit, Windowshade.Playlist.rollUpPressed)
        }
        drawPressed(source, of: sheet, control: .button(.shade), window: window, width: width, in: context)
    }

    // MARK: - Pieces

    /// Draws a strip's art and answers whether it has its buttons painted on, and the colour to draw plain ones in
    /// where it has not. A sheet can be missing or cut short, and some skins (the bundled Silver) leave the strips
    /// blank: `controls`, where the buttons are, is then one flat or evenly shaded field.
    private func drawStrip(from sheet: NSImage?, _ source: NSRect, to dest: NSRect, controls: NSRect,
                           in context: CGContext) -> (hasButtons: Bool, ink: NSColor) {
        guard let sheet, sheet.size.width >= source.maxX, sheet.size.height >= source.maxY else {
            drawPlainStrip(dest, in: context)
            return (false, skin.playlistColors.normalText)
        }
        drawFrameSprite(from: sheet, sourceRect: source, to: dest, in: context)
        let field = Self.stripField(of: sheet, strip: source,
                                    controls: controls.offsetBy(dx: source.minX - dest.minX, dy: source.minY - dest.minY))
        return (field.hasDetail, NSColor(calibratedWhite: field.brightness > 0.5 ? 0.15 : 0.85, alpha: 1))
    }

    typealias Field = (hasDetail: Bool, brightness: CGFloat)

    /// The fields found in one sheet, by the top of the strip each is of: a window's active strip and its inactive one.
    private final class StripFields { var byTop: [CGFloat: Field] = [:] }
    private static var stripFieldsKey: UInt8 = 0

    /// `field(of:in:)` for `strip`'s buttons, looked at once. Kept with the sheet, as `UnboxedTextSheets` is:
    /// a strip makes a renderer per draw.
    static func stripField(of sheet: NSImage, strip: NSRect, controls: NSRect) -> Field {
        let known = objc_getAssociatedObject(sheet, &stripFieldsKey) as? StripFields ?? StripFields()
        if let field = known.byTop[strip.minY] { return field }
        let field = Self.field(of: sheet, in: controls)
        known.byTop[strip.minY] = field
        objc_setAssociatedObject(sheet, &stripFieldsKey, known, .OBJC_ASSOCIATION_RETAIN)
        return field
    }

    /// Whether any row of `rect` changes along its length, and how bright it is, 0 to 1.
    static func field(of sheet: NSImage, in rect: NSRect) -> Field {
        guard let image = sheet.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = image.cropping(to: rect),
              let context = CGContext(data: nil, width: cropped.width, height: cropped.height, bitsPerComponent: 8,
                                      bytesPerRow: cropped.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (false, 0) }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return (false, 0) }
        var hasDetail = false, sum = 0
        for y in 0..<cropped.height {
            let row = pixels + y * cropped.width * 4
            for x in 0..<cropped.width {
                for channel in 0..<3 {
                    let value = Int(row[x * 4 + channel])
                    sum += value
                    if abs(value - Int(row[channel])) > 24 { hasDetail = true }
                }
            }
        }
        return (hasDetail, CGFloat(sum) / CGFloat(cropped.width * cropped.height * 3 * 255))
    }

    private func drawPlainStrip(_ rect: NSRect, in context: CGContext) {
        skin.playlistColors.normalBackground.setFill()
        context.fill(rect)
        skin.playlistColors.normalText.withAlphaComponent(0.4).setFill()
        context.fill([NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1),
                      NSRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1)])
    }

    private func drawPlainThumb(_ rect: NSRect, ink: NSColor, in context: CGContext) {
        ink.setFill()
        context.fill(rect)
    }

    private func drawPressed(_ source: NSRect?, of sheet: NSImage?, control: Windowshade.Control?,
                             window: ClassicShadeWindow, width: CGFloat, in context: CGContext) {
        guard let source, let control else { return }
        let dest = Self.glyphRect(of: control, window: window, width: width)
        if let sheet, sheet.size.width >= source.maxX, sheet.size.height >= source.maxY {
            drawSprite(from: sheet, sourceRect: source, to: dest, in: context)
        } else {
            NSColor(calibratedWhite: 0.3, alpha: 0.5).setFill()
            context.fill(dest)
        }
    }

    /// The 9x9 a button's art covers.
    private static func glyphRect(of control: Windowshade.Control, window: ClassicShadeWindow, width: CGFloat) -> NSRect {
        let right: CGFloat = window == .playlist ? width - Windowshade.width : 0
        switch control {
        case .button(.menu): return SkinElements.TitleBar.Positions.menuButton
        case .button(.minimize): return SkinElements.TitleBar.Positions.minimizeButton
        case .button(.shade): return NSRect(x: 254 + right, y: 3, width: 9, height: 9)
        case .button(.close): return SkinElements.TitleBar.Positions.closeButton.offsetBy(dx: right, dy: 0)
        default:
            let hit = Windowshade.controls(of: window, width: width).first { $0.control == control }?.rect ?? .zero
            return NSRect(x: hit.midX - 4.5, y: 3, width: 9, height: 9)
        }
    }

    /// Plain buttons, and the grooves and colon, for a strip whose art has none.
    private func drawGlyphs(of window: ClassicShadeWindow, width: CGFloat, ink: NSColor, in context: CGContext) {
        drawButtonGlyphs(of: window, width: width, ink: ink, in: context)
        ink.setFill()
        for track in Windowshade.controls(of: window, width: width).compactMap({ Windowshade.track(of: $0.control) }) {
            context.fill(NSRect(x: track.minX, y: track.midY - 0.5, width: track.width, height: 1))
        }
        if window == .main {
            context.fill([4, 8].map { NSRect(x: 144, y: 1 + $0, width: 2, height: 1) })
        }
    }

    /// The plain buttons alone, which a full title bar has too.
    private func drawButtonGlyphs(of window: ClassicShadeWindow, width: CGFloat, ink: NSColor, in context: CGContext) {
        ink.setFill()
        for (control, _) in Windowshade.controls(of: window, width: width) {
            let r = Self.glyphRect(of: control, window: window, width: width).insetBy(dx: 1, dy: 1)
            func bar(_ x: CGFloat, _ width: CGFloat) { context.fill(NSRect(x: r.minX + x, y: r.minY, width: width, height: 7)) }
            func triangle(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ c: (CGFloat, CGFloat)) {
                context.beginPath()
                context.addLines(between: [a, b, c].map { CGPoint(x: r.minX + $0.0, y: r.minY + $0.1) })
                context.fillPath()
            }
            switch control {
            case .button(.menu): context.fill([0, 3, 6].map { NSRect(x: r.minX, y: r.minY + $0, width: 7, height: 1) })
            case .button(.previous): bar(0, 1); triangle((7, 0), (7, 7), (1, 3.5))
            case .button(.play): triangle((1, 0), (1, 7), (7, 3.5))
            case .button(.pause): bar(1, 2); bar(5, 2)
            case .button(.stop): context.fill(NSRect(x: r.minX + 1, y: r.minY + 1, width: 5, height: 5))
            case .button(.next): triangle((0, 0), (0, 7), (6, 3.5)); bar(6, 1)
            case .button(.eject): triangle((0, 4), (7, 4), (3.5, 0)); context.fill(NSRect(x: r.minX, y: r.minY + 5, width: 7, height: 1))
            case .button(.minimize): context.fill(NSRect(x: r.minX, y: r.minY + 5, width: 6, height: 2))
            case .button(.shade): triangle((0, 1), (7, 1), (3.5, 6))
            case .button(.close):
                for i in 0..<7 {
                    context.fill([NSRect(x: r.minX + CGFloat(i), y: r.minY + CGFloat(i), width: 1, height: 1),
                                  NSRect(x: r.minX + CGFloat(6 - i), y: r.minY + CGFloat(i), width: 1, height: 1)])
                }
            default: break
            }
        }
    }
}
