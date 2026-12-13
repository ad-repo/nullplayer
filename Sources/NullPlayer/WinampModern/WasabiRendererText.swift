import AppKit
import CoreGraphics
import CoreText
import Foundation

/// Text drawing: `<text>` layout and `forcefixed`, the attribute cache, ticker motion,
/// bitmap fonts, and the text NullPlayer draws on its own surfaces inside a skin. Split
/// out of `WasabiRenderer.swift`; see
/// `skills/winamp-modern-skin-guide/reference/rendering/text.md`.
extension WasabiSceneRenderer {
    func drawText(_ object: WasabiObject, frame: CGRect, context: WasabiDrawList) {
        // Content resolution (`display=`, a songticker's implicit track title, `setAlternateText`)
        // is shared with the measurement a script's `getAutoWidth()` gets — see `WasabiTextMetrics`.
        drawText(WasabiTextMetrics.content(of: object, host: host),
                 object: object, frame: frame, context: context)
    }

    /// `undeclaredColor` is what a text object that names no `color=` draws in. White for everything
    /// the skin lays out itself — Wasabi's own default, and what the corpus is drawn against — but an
    /// `<edit>` is different: Winamp fills it with a native child window whose text is
    /// `wasabi.list.text`, the same colour the lists take (Big Bento says so in its own markup:
    /// *"lists/trees item foreground (also edit text)"*). Left as white, a search box typed into a
    /// Light skin wrote white on white.
    func drawText(_ text: String, object: WasabiObject, frame rawFrame: CGRect,
                          context: WasabiDrawList, undeclaredColor: NSColor = .white) {
        // `leftpadding`/`rightpadding` inset the text inside its own rect. They are part of the width
        // a script measures with `getAutoWidth()`, so honouring them here is what makes a box sized
        // from that measurement fit the string it was sized for (ClassicPro's menu bar and SUI tabs).
        let (left, right) = WasabiTextMetrics.padding(of: object)
        let frame = CGRect(x: rawFrame.minX + left, y: rawFrame.minY,
                           width: max(0, rawFrame.width - left - right), height: rawFrame.height)
        if let definition = resources.metrics.bitmapFont(of: object) {
            drawBitmapText(text, definition: definition, object: object, frame: frame, context: context)
            return
        }
        // Optional for the same reason as `drawTrueTypeText`'s font: nothing that ends up in a
        // CoreText attribute dictionary may be a null pointer, and only an `Optional` binding can see one.
        let resolved: NSColor? = object.attributes["color"].flatMap(resolvedColor)
        // `shadowx`/`shadowy`: the same string again, in `shadowcolor` (black when undeclared),
        // beneath it at that offset (B363).
        if let shadow = WasabiTextMetrics.shadowOffset(of: object) {
            let shadowColor: NSColor? = object.attributes["shadowcolor"].flatMap(resolvedColor)
            drawTrueTypeText(text, object: object,
                             frame: frame.offsetBy(dx: shadow.width, dy: shadow.height),
                             color: shadowColor ?? .black, context: context)
        }
        drawTrueTypeText(text, object: object, frame: frame, color: resolved ?? undeclaredColor,
                         context: context)
    }

    private func drawTrueTypeText(_ text: String, object: WasabiObject, frame: CGRect,
                                  color: NSColor, context: WasabiDrawList) {
        // A skin (or one of its scripts) can name any point size at all, including 0, a negative, or
        // something that does not parse. CoreText builds its own attribute dictionary from whatever
        // it is handed, and an unusable size or font there aborts the process from inside a draw.
        let size = WasabiTextMetrics.pointSize(of: object)
        let font = clockFittedFont(text, object: object, frame: frame, context: context, requested: size,
                                   font: resources.font(identifier: object.attributes["font"], size: size,
                                                        traits: WasabiTextMetrics.traits(of: object))
                                       ?? NSFont.systemFont(ofSize: size))
        let alignment = WasabiTextMetrics.horizontalAlignment(of: object)
        // A wrapping object is laid out as a paragraph rather than as a line: broken at word
        // boundaries inside its own width, stacked downward, and never scrolled. See
        // `WasabiTextMetrics.wraps`.
        let wraps = WasabiTextMetrics.wraps(of: object)
        var attributes = textAttributes(font: font, color: color, alignment: alignment,
                                        lineBreakMode: wraps ? .byWordWrapping : .byClipping)
        // `forcefixed` reserves a width (see `fixedPitch`); it does not take the text out of the
        // ticker. Circlo_T_roniC's song title is `forcefixed="1" ticker="1"` in a 93px box, and kept
        // off the ticker it sat still, cut off at both ends.
        let pitch = WasabiTextMetrics.fixedPitch(of: object, font: font)
        // A clock is laid out in fields with their own cells, which is a third layout again — and it
        // is sized to fit for the same reason a fixed run is, so it never scrolls either.
        let clock = WasabiTextMetrics.clockRun(of: object, text: text, font: font)
        // The same memo the layout path fills (B106), which is keyed on the *font alone*. Safe
        // here even though the draw dictionary also carries a colour and a paragraph style:
        // `NSString.size(withAttributes:)` has no bounding width to align or break inside, so
        // neither attribute has anything to act on — established over the whole cross product by
        // `WinampModernTextDrawingTests.testParagraphStyleDoesNotChangeSingleLineWidth` rather than
        // assumed, because a `measured` that stops agreeing with what the skin measured is B87's
        // defect arriving silently.
        let measured = clock?.width ?? pitch?.width(of: text)
            ?? resources.textWidth(of: text, font: font)
        // A paragraph absorbs its overflow into extra lines, so there is nothing left for a ticker
        // to carry — and a marquee running a wrapped block sideways is never what a skin asked for.
        let overflow = clock == nil && !wraps ? measured - frame.width : 0
        let scroll = overflow > 0 ? tickerMotion(for: object, overflow: overflow, textWidth: measured) : nil
        tickerScrolls[object.stableID] = scroll != nil
        if scroll != nil {
            // While scrolling, the string is drawn into an oversized rect, so any alignment other
            // than left would re-centre it inside that rect and cancel the motion out. A scrolling
            // object never wraps (the overflow a ticker carries is what a paragraph absorbs into
            // extra lines), so the line-break mode here is the non-wrapping one by construction.
            attributes = textAttributes(font: font, color: color, alignment: .left,
                                        lineBreakMode: .byClipping)
        }

        let inset = verticalInset(of: text, font: font, attributes: attributes, object: object,
                                  frame: frame, wraps: wraps)
        // `offsetx`/`offsety` shift the *string* inside its own box without moving the box — so the
        // object still measures and hit-tests where it was declared, and its parent still clips it
        // where it was. Big Bento Modern's SUI tab labels are the measured case: `offsetx="35"` puts
        // the label clear of the 40px icon, which in the icons-only tab mode (a 40px-wide strip) is
        // also what pushes it entirely outside the clip. Ignoring the attribute drew every tab's
        // caption straight over its own icon.
        let offsetX = CGFloat(Double(object.attributes["offsetx"] ?? "0") ?? 0)
        let offsetY = CGFloat(Double(object.attributes["offsety"] ?? "0") ?? 0)
        let drawFrame = frame.offsetBy(dx: offsetX, dy: -inset - offsetY)
        // …and when the shift lands the string's own origin in the **last pixel column** of what is
        // still visible, the skin means it to be gone, not to leave a sliver. Big Bento Modern's SUI
        // tab captions land exactly there in the icons-only mode: `offsetx="35"` on a box at x=4
        // starts the string on column 39 of a 40px strip, so a glyph with no left side bearing (`V`,
        // `W`) paints one bright column beside its icon and one of antialiasing beside that, and each
        // caption's first letter decides how much — which is what made the strip look notched. A
        // single column of a 24px letter is never information; it is the fringe of a string the
        // clip was meant to swallow.
        if scroll == nil, alignment == .left {
            let visible = context.boundingBoxOfClipPath.intersection(frame)
            if !visible.isNull, drawFrame.minX >= visible.maxX - 1 { return }
        }

        // **The string's scissor: the box horizontally, and vertically the box too — except a clock
        // taller than its box** (B441). EI's timer is a 35px face in `h="18"`, and its own screenshot
        // shows the whole 22px of every digit; scissored at the box the top seven rows of each were
        // gone. A ticker or label is bounded by its box (BB27). The band is symmetric about the box's
        // midline, so it is the same rect in the mirrored space below.
        let band = clock != nil && size > frame.height ? frame.insetBy(dx: 0, dy: -(size - frame.height)) : frame
        let horizontal = horizontalClip(of: object, text: text, measured: measured, frame: frame,
                                        scrolls: scroll != nil, wraps: wraps, context: context)
        let clip = CGRect(x: horizontal.minX, y: band.minY, width: horizontal.width, height: band.height)
        WasabiTextClipProbe.record(object, text: text, font: font, box: clip.height)
        context.saveGState()
        context.clip(to: clip)
        context.translateBy(x: 0, y: frame.midY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -frame.midY)
        // The rect a string was drawn in was a **vertical** scissor as well as a layout box, and a
        // `CTLine` has no rect at all, so `clip` restores that bound. It is load-bearing wherever a
        // skin declares a font taller than the box it draws into: measured pixel-for-pixel against
        // `NSString.draw` over four faces, a 24pt line in a 16px box differs by ~350 pixels without
        // it and by none with it (`WinampModernTextDrawingTests`). It is the object's own box, not
        // `drawFrame`, which `valign` and `offsety` have moved: a line taller than its box is centred,
        // so scissoring at the shifted rect would carry the cut up with it.
        //
        // Applied *inside* the mirror, which is the space the rect it replaces was read in. The
        // scissor above is the same rect, and a clip applied twice at a fractional edge
        // multiplies its coverage, so the pair is not a no-op.
        if !wraps { context.clip(to: clip) }
        // Where a line's baseline sits inside `drawFrame`, and the one piece of vertical arithmetic
        // the conversion needs. All three branches share it: a clock cell and a ticker use the same
        // rect vertically, and only the horizontal origin differs between them.
        let baseline = drawFrame.maxY - resources.baselineOffset(of: font)
        if let scroll {
            // The rect the string used to be drawn in was exactly `measured` wide, so it never
            // scissored; `clip = frame` above is what bounds a marquee, and it is unchanged.
            var x = drawFrame.minX - scroll.offset
            drawCachedLine(text, font: font, color: color, x: x, baseline: baseline, context: context)
            if scroll.wraps {
                // Continuous mode runs the tail off the left edge, so draw a second copy a gap
                // behind it; otherwise the ticker would blank out between cycles.
                x += measured + Self.tickerGap
                drawCachedLine(text, font: font, color: color, x: x, baseline: baseline, context: context)
            }
        } else if let clock {
            // An edge-aligned run keeps a pixel or two of clearance from its edge — a skin that puts a
            // separator beside a readout counts on it — and is placed by the room the clock holds,
            // then drawn from that room's left edge, so the digits stay in their columns rather than
            // shuffling when the value gains one.
            var origin = clock.origin(in: drawFrame, alignment: alignment)
            // Each cell places its own field, so the object's alignment must not apply a second time
            // inside one: a centred glyph sits in the middle of its fixed-pitch cell, and every other
            // field starts at its own cell's left edge.
            //
            // The cell rect used to be a scissor as well as a box — `.byClipping` was set for that
            // reason — and a `CTLine` has none. The per-cell clip below restores it. It is not
            // hypothetical: a `timecolonwidth` narrower than the colon glyph is exactly the case, and
            // Big Bento Modern declares one. Vertically the cell is the **object's own band**, like the
            // scissor above: `drawFrame` is shifted by the centring, so a font taller than its box
            // (TOX Milla's Impact 24 in a 15px timer) lost the bottom of every digit to it.
            for cell in clock.cells {
                let cellFrame = CGRect(x: origin, y: clip.minY, width: cell.width, height: clip.height)
                let glyphWidth = resources.textWidth(of: cell.text, font: font)
                let x = cell.centred ? cellFrame.minX + (cellFrame.width - glyphWidth) / 2
                                     : cellFrame.minX
                context.saveGState()
                context.clip(to: cellFrame)
                drawCachedLine(cell.text, font: font, color: color, x: x, baseline: baseline,
                               context: context)
                context.restoreGState()
                origin += cell.width
            }
        } else {
            // `forcefixed` outside a clock run reserves a **width**; it does not monospace the glyphs.
            // `measured` above is already the fixed-pitch width, so the box a skin sizes from
            // `getTextWidth()` stays put as the digits change — which is the jitter `forcefixed`
            // exists to stop — while the string itself is drawn with the font's own advances, from
            // that reserved room's left or right edge, or centred on its own drawn width.
            //
            // Drawing each glyph centred in a widest-digit cell was the earlier reading, and cPro2
            // Dark Aluminum rules it out. `info-text.m` places the total time at
            // `trackTime.getTextWidth() - 4 + 21` — a deliberate 4px tuck into the elapsed time's
            // reserved box — and the author's own `screenshot.png` shows a clear gap between `2:16`
            // and the `/`. Under cell drawing the final digit fills its cell, so the ink runs to the
            // box edge and the separator lands on top of it *for every value and every cell width*:
            // clearing a 4px tuck by centring would need a cell 8px wider than the glyph on each
            // side. Only a proportionally drawn string inside a fixed reservation produces the gap.
            //
            // A clock run (`display="time"`) is unaffected: it is handled above and keeps its cells,
            // which is what holds Big Bento Modern's digits in their columns across 9:59 → 10:00.
            //
            // The **widened clip** above is now the only scissor, which is what B87 wanted all
            // along. `NSString.draw(in:)` also cut the string at its own rect, so the rect had to be
            // widened to `max(drawFrame.width, measured)` purely to defeat that second scissor; a
            // `CTLine` draws from an origin and is bounded by the context clip alone, so the
            // widening has nothing left to do and is gone.
            if wraps {
                // The one branch that stays on `NSString.draw`. Here the rect *is* the line-breaking
                // width — the paragraph style breaks and aligns each line inside it, and
                // `boundingRect` on the same attributes decided the block's height above. Replacing
                // it means re-implementing line breaking to keep the draw and the measure agreeing,
                // for a case that is rare and never in a per-row loop.
                context.drawWithAppKit {
                    (text as NSString).draw(in: drawFrame, withAttributes: attributes)
                }
            } else {
                // The object's own alignment, applied to the origin rather than inside a rect —
                // which is what it already was, so cPro2's 4px tuck and Big Bento's clock columns
                // keep the arithmetic they had.
                let x: CGFloat
                switch alignment {
                case .right: x = drawFrame.maxX - measured
                // Centred on the drawn width, not a `forcefixed` reservation: a sentence drawn
                // proportionally from a reservation's left edge sat left of centre (wTunes' About).
                case .center: x = drawFrame.midX - resources.textWidth(of: text, font: font) / 2
                default: x = drawFrame.minX
                }
                drawCachedLine(text, font: font, color: color, x: x, baseline: baseline,
                               context: context)
            }
        }
        context.restoreGState()
    }

    /// Draw one cached line with its **left edge at `x` and its baseline at `y`**, in `color`.
    ///
    /// The context is expected to be inside `drawText`'s local flip, which is the y-up space
    /// CoreText draws upright in — the scene's own transform is top-origin, so the flip is what
    /// makes it y-up rather than something to undo. The colour goes on the context because the line
    /// is cached colourless; see `WasabiTextMetrics.line(for:font:)`.
    private func drawCachedLine(_ text: String, font: NSFont, color: NSColor, x: CGFloat,
                                baseline: CGFloat, context: WasabiDrawList) {
        guard !text.isEmpty, let line = resources.line(for: text, font: font) else { return }
        context.setFillColor(color.cgColor)
        context.draw(line: line, at: CGPoint(x: x, y: baseline))
    }

    /// The attribute dictionary a string draws with — memoized, because it is a pure function of
    /// exactly these four values and it is the **same** dictionary for every row of a list.
    ///
    /// `drawText` and `drawFlippedText` each built one per string, per frame, allocating a fresh
    /// `NSMutableParagraphStyle` inside it; the two clock-cell styles were computed *properties*, so
    /// a skin with a seconds field allocated one per cell per frame. Nothing here depends on the
    /// call, and a dictionary handed to `NSString.draw` is not mutated by it.
    private func textAttributes(font: NSFont, color: NSColor, alignment: NSTextAlignment,
                                lineBreakMode: NSLineBreakMode) -> [NSAttributedString.Key: Any] {
        let key = TextAttributeKey(font: font, color: color, alignment: alignment,
                                   lineBreakMode: lineBreakMode)
        if let cached = cachedTextAttributes[key] { return cached }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = lineBreakMode
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph
        ]
        if cachedTextAttributes.count >= Self.maximumTextAttributes {
            cachedTextAttributes.removeAll(keepingCapacity: true)
        }
        cachedTextAttributes[key] = attributes
        return attributes
    }

    struct TextAttributeKey: Hashable {
        let font: NSFont
        let color: NSColor
        let alignment: NSTextAlignment
        let lineBreakMode: NSLineBreakMode
    }

    /// How far below the top of `frame` the line or paragraph `text` is placed, `valign` and GDI's
    /// line cell applied.
    private func verticalInset(of text: String, font: NSFont, attributes: [NSAttributedString.Key: Any],
                               object: WasabiObject, frame: CGRect, wraps: Bool) -> CGFloat {
        // Wasabi centres a string in its box unless `valign=` says otherwise; `NSString.draw(in:)`
        // starts at the box's top edge, which is `valign="top"` and nothing else. The difference is a
        // whole line's leading on a tall box (Love is War Miku's 30px time readout) and enough on a
        // tight one to push the song ticker's descenders onto the seek bar below it. Under the local
        // mirror below, a rect's *top* edge is its `maxY`, so lowering the text by `inset` means
        // moving the rect down the same amount.
        //
        // **A line taller than its own box is still centred in it**, which is what the negative inset
        // below is for. Clamping it at zero made that case `valign="top"` instead, and a face whose
        // ascender sits far above its cap height then hangs its glyphs off the bottom: Century Gothic
        // reaches 19.3 of a 23.5px cell above the baseline where its digits are only 14 tall, so
        // cPro2 Styler's 24px elapsed clock in a 22px box lost its last row through the 20px-tall
        // `two.info.text.time` group and every round digit came back with a flat bottom. Centred, the
        // same string sits where the author's own Winamp screenshots put it. Winamp's `DT_VCENTER`
        // centres the line rect on the box whether or not it fits, and overflow at the top is what a
        // skin that declares a font taller than its box is asking for; the vertical scissor further
        // down is what keeps it from reaching the row above.
        //
        // A paragraph's "cell" is the height of the whole broken block, not of one line: aligning a
        // nine-line block by a single line's leading would centre its *first* line in the box and
        // run the other eight out of the bottom.
        // The cell a line is centred in is the one the **skin** declared — `fontsize` — not the one
        // the face reports. Winamp hands that number to GDI as the font's height and lays the string
        // out inside it, which is why `WasabiTextMetrics.lineHeight(of:)` (what `getAutoHeight()`
        // answers, and what Big Bento Modern's tab strip is built from) is exactly `fontsize` too.
        // The renderer was centring on `ascender - descender` instead, so the two disagreed by
        // whatever the face's own metrics happened to be, and the gap is worst on a face with a tall
        // ascender and short digits: Century Gothic reports 23.5 for a 24px cell and puts 19.3 of it
        // above the baseline, which drops cPro2 Styler's elapsed clock a pixel low and pushed the
        // bottom of every round digit through its group's clip.
        //
        // Once `WasabiTextMetrics.gdiSized` has fitted the face's cell to GDI's, that cell *is*
        // the face's own line, and DT_VCENTER centres it: TOX Milla's Impact 24 timer in a 15px box
        // lands on the rows its screenshot shows only this way, and loses its top to the box
        // centred on the full `fontsize`.
        //
        // …and it is GDI's cell, OS/2's win metrics, not CoreText's hhea one (`gdiLine`).
        let lineCell = font.ascender - font.descender
        let cell: CGFloat
        var baselineDrop: CGFloat = 0
        if wraps {
            let bounds = (text as NSString).boundingRect(
                with: CGSize(width: frame.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
            cell = max(lineCell, ceil(bounds.height))
        } else {
            (cell, baselineDrop) = WasabiTextMetrics.gdiLine(of: font)
        }
        // A **line** taller than its box is centred in it whatever edge `valign` names; the edge only
        // places a line that fits. Anunaki's digital clock is the measured case: its 60px digits in a
        // 40px `valign="top"` box lost their bottoms pinned to the top edge, and the 25px `AM` beside
        // them (which fits, so it does sit on the edge) only lines up with the digits' tops once they
        // are centred. Its mekanik timer lands where the author's own preview puts it the same way.
        // A paragraph keeps its edge: centring a nine-line block would cut its first line. That
        // holds for a centred paragraph too — GDI's `DT_VCENTER` only acts on a single line — so one
        // taller than its box starts at the top (H2O Liquid's CPU-usage table lost its first row).
        //
        // …but only for a face the skin ships. A **system** face keeps the edge it is given, as GDI's
        // `DT_TOP` does: ClassicPro's Now Playing rating is Arial `*****` at `fontsize="40"` in a
        // `h="20" valign="top"` box at `y="-5"` of a 14px group — the stars fit that group only
        // top-aligned, and centred the group's clip took their upper halves. Anunaki's clock is
        // its own `lcd.ttf`. A face built from a skin's file has no URL; an installed one does.
        let alignedVertically = WasabiTextMetrics.verticalAlignment(of: object)
        let shippedFace = CTFontCopyAttribute(font, kCTFontURLAttribute) == nil
        let placedBy = !wraps && cell > frame.height && shippedFace ? .center : alignedVertically
        let offset = placedBy.offset(cell: cell, in: frame.height)
        return (placedBy == .center && !wraps ? offset : max(0, offset)) + baselineDrop
    }

    /// What a string is scissored to: its own box, or released horizontally to the ambient clip.
    /// The font a clock draws in: smaller when its clip would cut it — NullPlayer's departure from
    /// Winamp, which cuts it: EI_V2's 70px timer in its own Bank Gothic showed `0:23` of a `-10:23`.
    /// Only digits that would be cut count: a clock that overruns its box into room its group
    /// releases to it (cPro2 minimal's `4:05`) draws whole and keeps its size. A colon's declared cell
    /// does not scale, so the ratio can land a pixel over; a second pass settles it. Not a clock: `font`.
    private func clockFittedFont(_ text: String, object: WasabiObject, frame: CGRect,
                                 context: WasabiDrawList, requested: CGFloat, font: NSFont) -> NSFont {
        var font = font
        var requested = requested
        let room = frame.width - WasabiTextMetrics.ClockRun.edgeInset
        for _ in 0..<2 {
            guard let run = WasabiTextMetrics.clockRun(of: object, text: text, font: font),
                  room > 0, run.layoutWidth > room else { break }
            let clip = horizontalClip(of: object, text: text, measured: run.width, frame: frame,
                                      scrolls: false, wraps: false, context: context)
            let start = run.origin(in: frame, alignment: WasabiTextMetrics.horizontalAlignment(of: object))
            guard start < clip.minX - 0.5 || start + run.width > clip.maxX + 0.5 else { break }
            requested = floor(requested * room / run.layoutWidth)
            guard requested >= 1, let smaller = resources.font(identifier: object.attributes["font"],
                                                               size: requested,
                                                               traits: WasabiTextMetrics.traits(of: object))
            else { break }
            font = smaller
        }
        return font
    }

    private func horizontalClip(of object: WasabiObject, text: String, measured: CGFloat,
                                frame: CGRect, scrolls: Bool, wraps: Bool,
                                context: WasabiDrawList) -> CGRect {
        // A `<text>`'s box is a **layout anchor, not a scissor**, horizontally (B87). A skin sizes its
        // own boxes from the very measurement this renderer draws with and then routinely declares one
        // a pixel or two narrower than the string it just measured: ClassicPro's SUI tab is
        // `label.getAutoWidth() + 14` around a `<text w="-15" relatw="1">`, so the label's box is
        // always `measurement - 1`, and its v2 engine is `getTextWidth() + 23` around `w="-26"`, three
        // short. Scissored at its own rect the last glyph is cut through its middle and the strip
        // reads `LIE PLE VII` for `LIB PLE VID` — the shape of B87. The group is what actually bounds
        // the string (the tab is 32 wide and hands its label only 17 of them), so clip horizontally to
        // the ambient clip and keep the object's own rect for the vertical bound — BB27's auto-height
        // still decides whether a line is drawn at all, and a string still cannot bleed onto the row
        // above or below it.
        //
        // A **scrolling** ticker keeps its own box on both axes: the motion is defined by that box, and
        // a marquee let loose in its parent would smear across the whole panel.
        //
        // A **wrapping** object keeps its box on both axes too, and for the same reason as a ticker:
        // the width is not an approximation the skin measured a string against, it is the width the
        // paragraph was broken to. Anything still overrunning it is one unbreakable word, and Winamp
        // cuts it there.
        //
        // The release needs a **group** to hand it to. A text placed straight on a layout has only the
        // window around it, which bounds nothing, so it keeps its own box like Winamp's `DrawText`:
        // JRS's remote turns its 54px song ticker's scrolling off from a script (`ticker="0"` when
        // "Scroll Basic Songticker" is unchecked), and with the layout as the bound the title ran
        // across the remote and off both sides of the window.
        //
        // How far the release reaches depends on **whose string it is**, because the two reasons a
        // string overruns its box are different. The skin's own words — a literal, a frame's component
        // name, a message a script writes (Big Bento's `CROSSFADE OFF`) — were fitted to their box by
        // the author against Winamp's face, so whatever is left over is ours: a substituted or
        // differently-sized font (JRS's `Playlist Editor`, 15px over its 45px box) or a box the skin
        // squeezed (cPro's `alignByResize` shrinks every tab to fit a narrow strip). Those are released
        // to their group, however far over. The **track's** data — a binding, a songticker, or a
        // script's copy of the metadata — has no length the author could size for, and Winamp cuts it
        // at its box. It gets only B87's measurement disagreement, which is bounded by the margin
        // `getTextWidth()` already reports: Anunaki's "Classic No Scroll" songticker turns `ticker` off
        // on a 180px box inside an LCD as wide as the whole player, and a long title released to that
        // group ran across the window's chrome.
        //
        // A box its own padding has closed keeps it too (666HIM666's volume readout: `w="15"
        // leftpadding="12"`, 3px left for a string that draws ~90px, B457): a text the skin keeps out
        // of sight, not a box it undersized. Released, the readout drew over the song title it sits on.
        let padding = WasabiTextMetrics.padding(of: object)
        let closedByPadding = padding.left + padding.right > 0 && frame.width <= WasabiTextMetrics.boxMargin
        guard !scrolls, !wraps, !closedByPadding, object.parent?.tag.is(.layout) != true else { return frame }
        if measured - frame.width <= WasabiTextMetrics.boxMargin
            || !WasabiTextMetrics.showsTrackData(object, text: text, host: host) {
            let ambient = context.boundingBoxOfClipPath
            let minX = min(frame.minX, ambient.minX)
            let maxX = max(frame.maxX, ambient.maxX)
            return CGRect(x: minX, y: frame.minY, width: maxX - minX, height: frame.height)
        }
        return frame
    }

    /// How far to shift an over-long string this frame, and whether the motion wraps.
    ///
    /// `ticker="bounce"` slides to the end and back; any other enabled value scrolls continuously.
    /// A `songticker` scrolls by default — that is the whole point of the object — while a plain
    /// `text` only scrolls when it opts in, so static labels stay put.
    private func tickerMotion(for object: WasabiObject, overflow: CGFloat,
                              textWidth: CGFloat) -> (offset: CGFloat, wraps: Bool)? {
        let isSongticker = object.tag.is(.songticker)
        let mode = (object.attributes["ticker"] ?? (isSongticker ? "1" : "0")).lowercased()
        guard !["0", "off", "false", "no"].contains(mode) else { return nil }
        if mode == "bounce" {
            let span = Double(overflow)
            let cycle = span * 2
            guard cycle > 0 else { return nil }
            let phase = (clock() * Self.tickerSpeed).truncatingRemainder(dividingBy: cycle)
            return (CGFloat(phase <= span ? phase : cycle - phase), false)
        }
        return wrappingMotion(textWidth: textWidth)
    }

    /// The continuous scroll: one cycle carries the string its own width plus the gap, at which
    /// point the trailing copy has taken its place exactly.
    private func wrappingMotion(textWidth: CGFloat) -> (offset: CGFloat, wraps: Bool)? {
        let cycle = Double(textWidth + Self.tickerGap)
        guard cycle > 0 else { return nil }
        return (CGFloat((clock() * Self.tickerSpeed).truncatingRemainder(dividingBy: cycle)), true)
    }

    private func drawBitmapText(_ text: String, definition: WalResourceDefinition,
                                object: WasabiObject, frame: CGRect, context: WasabiDrawList) {
        drawBitmapText(text, definition: definition, frame: frame,
                       alignment: WasabiTextMetrics.horizontalAlignment(of: object),
                       verticalAlignment: WasabiTextMetrics.verticalAlignment(of: object),
                       colonWidth: WasabiTextMetrics.bitmapColonWidth(of: object),
                       ticker: object, context: context)
    }

    /// Draw a run of bitmap-font glyphs. `ticker` is the object whose scroll state applies, or nil for
    /// content NullPlayer draws itself, which scrolls only when `marquee` asks (the playing row).
    private func drawBitmapText(_ text: String, definition: WalResourceDefinition, frame: CGRect,
                                alignment: NSTextAlignment,
                                verticalAlignment: WasabiTextMetrics.VerticalAlignment = .center,
                                colonWidth: CGFloat? = nil,
                                ticker: WasabiObject?, marquee: Bool = false, context: WasabiDrawList) {
        guard let sheet = resources.fontSheet(for: definition) else { return }
        let run = WasabiTextMetrics.BitmapRun(definition: definition, colonWidth: colonWidth)
        let charWidth = run.charWidth
        let charHeight = run.charHeight
        let space = spaceCell(in: sheet, of: definition, charWidth: charWidth, charHeight: charHeight)
        let width = run.width(of: text)
        var startX: CGFloat
        switch alignment {
        case .center: startX = frame.midX - width / 2
        case .right: startX = frame.maxX - width
        default: startX = frame.minX
        }
        // Bitmap-font tickers share the TrueType path's motion model. The previous formula anchored
        // the run at `frame.maxX`, so at rest the text sat entirely off the right edge and a long
        // title simply vanished instead of scrolling.
        var repeats: [CGFloat] = []
        let overflowing = run.advanceLength(of: text) > frame.width
        let tickerMotionIfOverflowing = overflowing
            ? ticker.flatMap({ tickerMotion(for: $0, overflow: width - frame.width, textWidth: width) }) : nil
        let scroll = tickerMotionIfOverflowing ?? (overflowing && marquee ? wrappingMotion(textWidth: width) : nil)
        if let ticker { tickerScrolls[ticker.stableID] = scroll != nil }
        if let scroll {
            startX = frame.minX - scroll.offset
            repeats = scroll.wraps ? [width + Self.tickerGap] : []
        }

        // A sheet's glyphs are a fixed `charheight` tall, so the run's vertical placement is one
        // offset for the whole line. The scene is drawn top-origin (see `draw(in:)`), so this is a
        // distance down from `minY` — it was pinned there, which is `valign="top"` and only correct
        // for the 54 declarations that ask for it. Rounded: a glyph is a blit, and a half-pixel
        // origin resamples an LED readout into a blur. Clamped at zero for the same reason as the
        // Core Text path: a sheet whose glyphs are taller than the box keeps their tops.
        let top = frame.minY + max(0, verticalAlignment
            .offset(cell: CGFloat(charHeight), in: frame.height).rounded())

        // A skin text whose bitmap glyphs are taller than its box keeps its whole cell: a sheet's cell
        // is the glyph, drawn as a blit, so the author sized it to be seen whole. The Two Towers' 28px
        // clock digits sit in an `h="20"` box (B455); Mizuho's and Tessa's 8px bitrate/frequency
        // readouts in `h="5"` lost their top rows (B459). (TrueType keeps the box except a clock, B441.)
        // A box with no height stays shut: Casio-G-Shocked-V2's bucket caption declares no `h`, and
        // nothing says Winamp shows a text sized that way.
        var scissor = frame
        if ticker != nil, frame.height > 0, CGFloat(charHeight) > frame.height {
            scissor.size.height = CGFloat(charHeight)
        }
        if let ticker {
            WasabiTextClipProbe.record(ticker, glyph: top - scissor.minY + CGFloat(charHeight), box: scissor.height)
        }
        context.saveGState()
        context.clip(to: scissor)
        for origin in [CGFloat.zero] + repeats {
            var x = startX + origin
            for character in text.lowercased() {
                let (column, row) = character == " " ? space : Self.bitmapGlyphCell(character) ?? space
                // Top-left origin: `cropping(to:)` indexes pixel rows directly (see `bitmap(identifier:)`).
                let cropRect = CGRect(x: CGFloat(column * charWidth), y: CGFloat(row * charHeight),
                                      width: CGFloat(charWidth), height: CGFloat(charHeight))
                if x + run.advanceWidth(of: character) >= frame.minX, x <= frame.maxX,
                   cropRect.maxY <= CGFloat(sheet.height), cropRect.maxX <= CGFloat(sheet.width),
                   let glyph = cropped(sheet.image, to: cropRect) {
                    drawImage(glyph, in: CGRect(x: x, y: top,
                                                width: CGFloat(charWidth), height: CGFloat(charHeight)),
                              context: context)
                }
                x += run.advanceWidth(of: character)
            }
        }
        context.restoreGState()
    }

    /// Draw one line of NullPlayer-owned content (a playlist row, a status line) with the skin's own
    /// font when it has one, and a system font when it does not. `marquee` scrolls a line that does
    /// not fit, as every family's playlist scrolls its playing row, instead of cutting it short.
    func drawSurfaceText(_ text: String, in rect: CGRect, color: NSColor,
                                 alignment: NSTextAlignment, pointSize: CGFloat,
                                 marquee: Bool = false, context: WasabiDrawList) {
        if let definition = surfaceFont, definition.kind == "bitmapfont" {
            drawBitmapText(text, definition: definition, frame: rect, alignment: alignment,
                           ticker: nil, marquee: marquee, context: context)
            return
        }
        let font = surfaceTextFont(pointSize: pointSize)
        drawFlippedText(text, in: rect, font: font, color: color, alignment: alignment,
                        marquee: marquee, context: context)
    }

    /// How wide `drawSurfaceText` will draw a string. Resolves the font by the same two branches, so
    /// a caller that sizes a box from this gets the box the text actually needs — a tab measured in
    /// one font and drawn in another is a tab whose label runs past its own edge.
    func surfaceTextWidth(_ text: String, pointSize: CGFloat) -> CGFloat {
        if let definition = surfaceFont, definition.kind == "bitmapfont" {
            return WasabiTextMetrics.BitmapRun(definition: definition, colonWidth: nil).width(of: text)
        }
        let font = surfaceTextFont(pointSize: pointSize)
        return resources.textWidth(of: text, font: font)
    }

    /// The face a NullPlayer-owned surface draws in, for a skin whose list font is not a bitmap
    /// sheet.
    ///
    /// **A skin that declares no list font at all is not the same case as one naming a face that
    /// cannot be resolved**, and it is the common case: cPro Bento, cPro2 Dark Aluminum and Anaheim
    /// Player all declare the `wasabi.list.*`/`studio.list.*` *colours* and no list font whatsoever.
    /// Passing that nil id down lands on `WasabiTextMetrics`' monospaced fallback, which is the right
    /// *diagnostic* for a name that resolved to nothing and the wrong *default* for silence — every
    /// playlist row in those skins drew in a console face.
    ///
    /// Winamp does not leave the list unfonted there: the Modern framework supplies the default, a
    /// proportional UI face, which is also what these skins ask for themselves everywhere they do
    /// name one (Anaheim's playlist window says `font="Arial"` on all four of its own `<text>`
    /// objects). So an undeclared list font resolves as `Arial` — through the same installed-family
    /// branch a skin naming it gets — and only a system without it falls back to the proportional
    /// system font. A *declared* font keeps whatever it resolves to, monospaced fallback included.
    private func surfaceTextFont(pointSize: CGFloat) -> NSFont {
        if let identifier = surfaceFont?.identifier,
           let declared = resources.font(identifier: identifier, size: pointSize) {
            return declared
        }
        // `WasabiTextMetrics` substitutes proportionally for anything it cannot produce (B131), so
        // the undeclared case needs no fixed-pitch guard of its own — and asking it by name keeps the
        // two defaults from ever drifting apart.
        let substitute = resources.font(identifier: WasabiTextMetrics.substituteFamily,
                                        size: pointSize)
        return substitute ?? NSFont.systemFont(ofSize: pointSize)
    }

    private func drawFlippedText(_ text: String, in frame: CGRect, font: NSFont, color: NSColor,
                                 alignment: NSTextAlignment, marquee: Bool = false,
                                 context: WasabiDrawList) {
        context.saveGState()
        context.translateBy(x: 0, y: frame.midY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -frame.midY)
        let width = resources.textWidth(of: text, font: font)
        let scroll = marquee && width > frame.width ? wrappingMotion(textWidth: width) : nil
        if width > frame.width, scroll == nil {
            // **The row does not fit, so it keeps `NSString.draw`.** `.byTruncatingTail` is not just
            // a cut: AppKit first tightens inter-character spacing by up to
            // `tighteningFactorForTruncation` (0.05 by default) to save a character, and that drift
            // accumulates across the whole line. A `CTLine` reproduces the cut and not the
            // tightening — measured, the first dozen columns match to the byte and the rest diverge,
            // ~85% of the ink — so an over-long row would visibly re-space itself. Rare enough to be
            // worth the exactness: this is the branch a *widened* playlist column leaves behind.
            let attributes = textAttributes(font: font, color: color, alignment: alignment,
                                            lineBreakMode: .byTruncatingTail)
            context.drawWithAppKit {
                (text as NSString).draw(in: frame, withAttributes: attributes)
            }
        } else {
            // The common case, and the per-row playlist path: one cached line, drawn from the
            // alignment's own origin. `NSString.draw` scissored at the rect, so the rect becomes the
            // clip.
            context.clip(to: frame)
            var x: CGFloat
            switch alignment {
            case .right: x = frame.maxX - width
            case .center: x = frame.midX - width / 2
            default: x = frame.minX
            }
            if let scroll { x = frame.minX - scroll.offset }
            // A scrolling line draws its trailing copy too, so it never blanks between cycles.
            for origin in scroll == nil ? [0] : [0, width + Self.tickerGap] {
                drawCachedLine(text, font: font, color: color, x: x + origin,
                               baseline: frame.maxY - resources.baselineOffset(of: font),
                               context: context)
            }
        }
        context.restoreGState()
    }

    /// A skin declares a handful of faces and a handful of colours. The cap is a guard against a
    /// script driving one of them continuously, not a working limit.
    private static let maximumTextAttributes = 256

    /// Gap between the repeats of a continuously scrolling ticker, in skin pixels.
    private static let tickerGap: CGFloat = 40
    /// Ticker scroll speed, in skin pixels per second.
    private static let tickerSpeed: Double = 30

    /// Where a sheet keeps its space, in cells of row 0.
    ///
    /// Winamp's text-font order ends row 0 (`a`–`z`, `"`, `@`) with cells left for the space, and a
    /// 31-cell classic sheet leaves them all blank, so the old fixed cell 29 was as good as any. A
    /// 32-cell sheet need not: Washed's `font1.PNG` draws placeholder boxes at cells 28, 29 and 31
    /// and keeps its only blank at 30, so every space drew as a box (B416). The space is the first
    /// fully transparent cell from 28 on; a sheet with none keeps 29.
    ///
    /// Keyed by the font's file and cell size, never the image: a sheet the bitmap cache evicts and
    /// reloads is a new image, and two fonts may cut one sheet at different sizes. Alpha survives a
    /// theme switch, so the answer does too. The scan stops at the sheet's own height — past it
    /// every pixel reads clear, and a declared `charheight` is the skin's to make absurd.
    private func spaceCell(in sheet: WasabiBitmap, of definition: WalResourceDefinition,
                           charWidth: Int, charHeight: Int) -> (Int, Int) {
        let key = SpaceCellKey(sheet: (definition.attributes["file"] ?? definition.logicalFile ?? "").lowercased(),
                               charWidth: charWidth, charHeight: charHeight)
        if let hit = spaceCells[key] { return hit }
        func isBlank(_ column: Int) -> Bool {
            for y in 0..<min(charHeight, sheet.height) {
                for x in 0..<charWidth
                where sheet.alpha(at: CGPoint(x: column * charWidth + x, y: y)) != 0 { return false }
            }
            return true
        }
        let columns = sheet.width / max(1, charWidth)
        let cell = ((28..<max(28, columns)).first(where: isBlank) ?? 29, 0)
        spaceCells[key] = cell
        return cell
    }

    /// Where each character sits in a bitmap-font sheet, as `(column, row)`.
    ///
    /// Winamp's sheet is three rows of glyphs. The accented row used to be appended to the second
    /// one, which put it past column 32 — outside every real sheet, so those glyphs cropped out of
    /// bounds and drew nothing.
    ///
    /// The space is not here: `spaceCell` finds the sheet's blank cell.
    ///
    /// Built once. It was built per call — a three-row `[Character]` array and the derived
    /// dictionary, per string per frame — in the path a bitmap-font skin takes for every playlist
    /// row.
    private static let bitmapGlyphPositions: [Character: (Int, Int)] = {
        let rows = [Array("abcdefghijklmnopqrstuvwxyz\"@"),
                    Array("0123456789….:()-'!_+\\/[]^&%,=$#"),
                    Array("åöä?*")]
        var positions: [Character: (Int, Int)] = [:]
        for (row, characters) in rows.enumerated() {
            for (column, character) in characters.enumerated() { positions[character] = (column, row) }
        }
        return positions
    }()

    /// The cell `character` draws from: its own, or else its letter without the accent — `é` is
    /// `e`, as in Winamp's classic text font. Nil when neither has a cell (drawn as a space).
    static func bitmapGlyphCell(_ character: Character) -> (Int, Int)? {
        if let cell = bitmapGlyphPositions[character] { return cell }
        let base = String(character).decomposedStringWithCompatibilityMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }
        guard base.count == 1, let scalar = base.first else { return nil }
        return bitmapGlyphPositions[Character(scalar)]
    }

    /// The font NullPlayer's own surfaces draw with inside this skin.
    ///
    /// A skin's list font may be a bitmap-font *sheet*, which has no `NSFont` at all — passing its id
    /// into a CoreText attribute dictionary is how the Phase 11 `drawText` crash happened. This
    /// returns the resolved resource so the caller can take the right path, never a bare id.
    private var surfaceFont: WalResourceDefinition? {
        for identifier in ["pledit.font", "wasabi.list.font", "studio.list.font"] {
            if let definition = loadedSkin.runtime.resources.resolvedFontDefinition(identifier: identifier),
               definition.kind == "bitmapfont" || definition.kind == "truetypefont" {
                return definition
            }
        }
        return nil
    }
}
