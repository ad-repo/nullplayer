import CoreGraphics
import CoreText
import Foundation

/// The text `AIMPSkinCanvas` draws and measures: its lines, how a line too long for its room is placed,
/// and the rules through struck-out runs.
extension AIMPSkinCanvas {
    // MARK: Text

    /// How wide `text` draws in `font` (`AIMPSkinText.width`).
    func width(_ text: String, font: AIMPSkinFont) -> CGFloat { AIMPSkinText.width(text, font: font, shelf: fonts) }

    /// `text` in lines no wider than `width` (`AIMPSkinText.lines`).
    func lines(_ text: String, font: AIMPSkinFont, width: CGFloat) -> [CTLine] {
        AIMPSkinText.lines(text, font: font, width: width, shelf: fonts)
    }

    /// Wrapped `lines` down from the top of `rect`, each placed by `alignment` (none: left), clipped to it.
    func draw(_ lines: [CTLine], font: AIMPSkinFont, in rect: CGRect, alignment: AIMPSkinTextAlign?) {
        let ascent = CTFontGetAscent(font.ctFont(on: fonts)), height = AIMPSkinText.lineHeight(font, shelf: fonts)
        context.saveGState()
        context.clip(to: rect)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (i, line) in lines.enumerated() {
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            let x = alignment == .center ? rect.midX - width / 2 : alignment == .right ? rect.maxX - width : rect.minX
            context.textPosition = CGPoint(x: x, y: rect.minY + CGFloat(i) * height + ascent)
            CTLineDraw(line, context)
            strike(line, from: x, baseline: rect.minY + CGFloat(i) * height + ascent)
        }
        context.restoreGState()
    }

    /// What a line too long for its room does: the clip cuts it, it scrolls leftward at 30 px a
    /// second with the next pass a gap behind (a running line), or it ends in "..." and fits, as
    /// AIMP 5.40 draws a display's text (Dark v1.7's track count of 15315 in 34 px: "1...").
    /// A running line scrolls whether it fits or not, its next pass a box's width behind where it
    /// does: AIMP 5.40 loops Web Player's 630-px line through its 1017-px box, 387 px apart.
    enum Overflow { case clip, scroll, ellipsize }

    /// One line, vertically centred on `at.y`; `Segoe UI` and other Windows faces fall back to the
    /// system font. Placed as `placement` says; `overflow` says what it does past its room.
    func draw(_ text: String, font: AIMPSkinFont, at point: CGPoint, centeredIn box: CGRect?, clippedTo clip: CGRect? = nil,
              overflow: Overflow = .clip, rightAligned: Bool = false, alignedIn alignBox: CGRect? = nil) {
        let ctFont = font.ctFont(on: fonts)
        var line = CTLineCreateWithAttributedString(AIMPSkinText.styled(text, font: font, shelf: fonts))
        var width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        // Right-aligned against `alignBox` where given (a button's caption, drawn unclipped), else the clip.
        let edge = rightAligned ? alignBox ?? clip : nil
        var place = Self.placement(width: width, from: point.x, centeredIn: box, rightOf: edge, clip: clip)
        if overflow == .ellipsize, let room = place.room {
            // Fitted on its ink: a trailing space (SocueLyricSkin's `%time(MS;:;) `) draws nothing.
            let ink = width - CGFloat(CTLineGetTrailingWhitespaceWidth(line))
            if ink <= room, width > room, box != nil || edge != nil {
                // Centred or right-aligned on the ink where only the trailing space overflows: placed by
                // its padded width, its first letters fell outside the clip.
                place = Self.placement(width: ink, from: point.x, centeredIn: box, rightOf: edge, clip: clip)
            }
            if ink > room, box == nil, edge == nil, let clip, ink <= clip.width {
                // Ink that fits its box but not past the text's inset moves left into the inset rather
                // than losing letters: SocueLyricSkin's elapsed time, 32 px in a 35-px box, read "00:..."
                // (AIMP 5.40 sets it about 3.5 px further left than the inset does, the 2026-12-11 pairing).
                place.x = clip.maxX - ink
            } else if ink > room {
                let token = CTLineCreateWithAttributedString(AIMPSkinText.styled("...", font: font, shelf: fonts))
                // Where not even the dots fit, the dots, cut by the clip: AIMP 5.40 draws Chroma's
                // narrowest display as ". .".
                line = CTLineCreateTruncatedLine(line, Double(max(0, room)), .end, token) ?? token
                width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                place = Self.placement(width: width, from: point.x, centeredIn: box, rightOf: edge, clip: clip)
            }
        }
        var x = place.x
        let baseline = point.y + (CTFontGetAscent(ctFont) - CTFontGetDescent(ctFont)) / 2
        context.saveGState()
        if let clip { context.clip(to: clip) }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var passes = [x]
        if overflow == .scroll, let clip, let lap = Self.lap(width: width, room: clip.width) {
            x -= CGFloat((clock * 30).truncatingRemainder(dividingBy: Double(lap)))
            passes = [x, x + lap]
        }
        for start in passes {
            context.textPosition = CGPoint(x: start, y: baseline)
            CTLineDraw(line, context)
            strike(line, from: start, baseline: baseline)
        }
        context.restoreGState()
    }

    /// A spinner where a line of text would stand in `box`, turning by the clock, sized by the `tab` it is
    /// in, as a skin's insets may leave a line no height (Bliss Dark), and cut at its edges. Eight spokes,
    /// each fainter than the next, as the library browser's (`LibraryBrowserListPainter.drawSpinner`,
    /// which draws on the main thread only).
    func drawSpinner(in box: CGRect, of tab: CGRect, alignment: AIMPSkinTextAlign, argb: UInt32) {
        let spokes = 8, radius = min(6, tab.height * 0.3, tab.width / 2)
        let x = switch alignment {
        case .left: box.minX + radius
        case .right: box.maxX - radius
        default: box.midX
        }
        let turned = Int((clock * 10).truncatingRemainder(dividingBy: Double(spokes)))
        context.saveGState()
        context.clip(to: tab)
        context.setLineWidth(1.5)
        context.setLineCap(.round)
        for spoke in 0..<spokes {
            let angle = CGFloat(spoke + turned) * 2 * .pi / CGFloat(spokes) - .pi / 2
            let color = AIMPSkinText.color(argb)
            context.setStrokeColor(color.copy(alpha: color.alpha * CGFloat(spoke + 1) / CGFloat(spokes)) ?? color)
            context.move(to: CGPoint(x: x + cos(angle) * radius * 0.45, y: box.midY + sin(angle) * radius * 0.45))
            context.addLine(to: CGPoint(x: x + cos(angle) * radius, y: box.midY + sin(angle) * radius))
            context.strokePath()
        }
        context.restoreGState()
    }

    /// A rule through each struck-out run of `line` (`AIMPSkinText.strikeout`), drawn from `x` on
    /// `baseline`: half the x-height up, the underline's thickness, in the run's colour (AIMP 5.40
    /// strikes a flat font's style bit 8 through, a test skin's `Tahoma,…,17,8`).
    func strike(_ line: CTLine, from x: CGFloat, baseline: CGFloat) {
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as? [NSAttributedString.Key: Any] ?? [:]
            guard attributes[AIMPSkinText.strikeout] != nil,
                  let fontValue = attributes[NSAttributedString.Key(kCTFontAttributeName as String)],
                  CFGetTypeID(fontValue as CFTypeRef) == CTFontGetTypeID() else { continue }
            let font = fontValue as! CTFont
            var origin = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &origin)
            let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(), nil, nil, nil))
            let thickness = max(1, CTFontGetUnderlineThickness(font).rounded())
            let y = (baseline - CTFontGetXHeight(font) / 2 - thickness / 2).rounded()
            let colourValue = attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)]
            let colour = colourValue.flatMap { CFGetTypeID($0 as CFTypeRef) == CGColor.typeID ? ($0 as! CGColor) : nil } ?? CGColor(gray: 0, alpha: 1)
            context.setFillColor(colour)
            context.fill(CGRect(x: x + origin.x, y: y, width: width, height: thickness))
        }
    }

    /// How far a running line's passes are apart: its width and a gap where it does not fit its
    /// room, else the room; nil where there is nothing to scroll.
    static func lap(width: CGFloat, room: CGFloat) -> CGFloat? {
        guard width > 0, room > 0 else { return nil }
        return width > room ? width + 40 : room
    }

    /// Where a line `width` wide starts and the room it has before it runs out of its box:
    /// right-aligned 4 px inside `edge`, no further left than its left edge (AIMP Modern v3.63's
    /// "Search :", 40 px in a 40-px label, kept its S); else centred in `box`; else at `x`, with the
    /// room to the clip's edge, none when nothing bounds it.
    static func placement(width: CGFloat, from x: CGFloat, centeredIn box: CGRect?, rightOf edge: CGRect?,
                          clip: CGRect?) -> (x: CGFloat, room: CGFloat?) {
        if let edge { return (max(edge.minX, edge.maxX - 4 - width), edge.width - 4) }
        if let box { return (box.midX - width / 2, box.width) }
        return (x, clip.map { $0.maxX - x })
    }
}
