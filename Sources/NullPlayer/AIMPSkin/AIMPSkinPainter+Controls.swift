import CoreGraphics
import Foundation

/// Keys, captions, sliders, digit strips and tabs, as the layout decided they look.
extension AIMPSkinPainter {

    /// Where a key's picture bigger than the key every way, with nothing to slice it by, is drawn:
    /// not squeezed, but at its own size, AIMP 5.40 growing the key to it from the sides it is
    /// anchored to, from its middle on a side anchored both ways or neither (Unsquareable's repeat
    /// and shuffle: 31×31 frames on floating 13×13 keys, their 13-px glyphs filling them;
    /// Telefunken Magnetophon 77's and Sharp GF-777's keys, grown right and down from their
    /// top-left anchors). Nil for any other key, drawn into `rect`. The key's click targets use the
    /// same rect, so a hit mask the picture's size maps onto the picture as drawn.
    static func ownSizeRect(_ control: AIMPSkinControl, _ key: AIMPControlClass.Key, image: AIMPSkinImage?, in rect: CGRect) -> CGRect? {
        key.isKey ? ownSizeRect(control, image: image, in: rect) : nil
    }

    /// Where any other control's picture bigger than it every way, with nothing to slice it by, is
    /// placed: at its own size, grown as a key's (`ownSizeRect(_:_:image:in:)`), so its mask, hit
    /// targets and nested controls follow. AIMP 5.40 draws them whole: Antares' 206×206 speaker cones
    /// on 16×16 animators, Pioneer RT-707's reel, 7themes' cover; Sharp GF-777's and Yupiter-203's
    /// grown controls match AIMP's captures to the pixel. Unlike a key, one with no size is left as it is: AIMP was seen growing keys, not a 0×0
    /// animator (Telefunken Magnetophon 77's `AnimatorLeft`, 1×1 frames).
    static func ownSizeRect(placing control: AIMPSkinControl, image: AIMPSkinImage?, in rect: CGRect) -> CGRect? {
        if case .key(let key) = control.kind, key.isKey { return nil }
        return rect.isEmpty ? nil : ownSizeRect(control, image: image, in: rect)
    }

    private static func ownSizeRect(_ control: AIMPSkinControl, image: AIMPSkinImage?, in rect: CGRect) -> CGRect? {
        guard let image, image.fill == .stretch, image.margins == .init(), image.drawnStretch == nil,
              image.frameSize.width > rect.width, image.frameSize.height > rect.height else { return nil }
        let size = image.frameSize, a = control.placement?.anchors ?? [1, 1, 0, 0]
        func grown(_ near: Bool, _ far: Bool, _ low: CGFloat, _ mid: CGFloat, _ high: CGFloat, _ length: CGFloat) -> CGFloat {
            near && !far ? low : far && !near ? high - length : (mid - length / 2).rounded(.down)
        }
        let x = grown(a.count > 2 && a[0] != 0, a.count > 2 && a[2] != 0, rect.minX, rect.midX, rect.maxX, size.width)
        let y = grown(a.count > 3 && a[1] != 0, a.count > 3 && a[3] != 0, rect.minY, rect.midY, rect.maxY, size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
    /// Where a key's picture is drawn within `rect`: its centred glyph at the left when `glyphFirst`,
    /// else its own size (`ownSizeRect`), else `rect`. A key's cover is drawn here too, so it lands
    /// where its picture does.
    static func keyPictureRect(_ control: AIMPSkinControl, _ key: AIMPControlClass.Key, image: AIMPSkinImage?,
                               glyphFirst: Bool, in rect: CGRect) -> CGRect {
        if glyphFirst, let image {
            let size = image.frameSize
            return CGRect(x: rect.minX, y: rect.midY - (size.height / 2).rounded(), width: size.width, height: size.height)
        }
        return ownSizeRect(control, key, image: image, in: rect) ?? rect
    }

    /// A key, or a control drawn as one: its picture at `frame`, a panel's fill, its caption.
    func drawKey(_ control: AIMPSkinControl, _ key: AIMPControlClass.Key, image: AIMPSkinImage?, frame: Int, caption: String,
                 captionFont: AIMPSkinFont, glyphFirst: Bool, in rect: CGRect) {
        // A panel's `Color` fills it under its picture (Unsquareable's light theme: a #DDDDDD panel
        // over the whole customize window).
        if key.fill != nil { canvas.fill(rect, argb: argb(key.fill)) }
        paint(image, in: Self.keyPictureRect(control, key, image: image, glyphFirst: glyphFirst, in: rect), frame: frame)
        guard key.showsText, !caption.isEmpty else { return }
        let text = control.text, font = self.font(captionFont)
        // A display that wraps runs down from its top (FLAT DARK's tips; 200 corpus displays), or sits
        // about its middle where it says so, within its picture's content margins (AIMP 5.40 draws
        // Soot's "Restore hidden elements" so, 13 px in).
        if key.role == .textDisplay, text.wraps {
            var box = image.map { $0.contentMargins.inset(rect) } ?? rect
            let lines = canvas.lines(caption, font: font, width: box.width)
            if text.centresLines {
                let height = CGFloat(lines.count) * AIMPSkinText.lineHeight(font, shelf: canvas.fonts)
                box = box.offsetBy(dx: 0, dy: max(0, ((box.height - height) / 2).rounded()))
            }
            canvas.draw(lines, font: font, in: box, alignment: text.alignment)
            return
        }
        // A display sized to its text sets it past its picture's left content margin too (FLAT
        // DARK's track info: 8 px in from its box, as AIMP 5.40 draws it).
        let indent = key.role == .textDisplay && text.sizesWidth ? image?.textIndent(minimum: 0) ?? 0 : 0
        // One sized to its lines draws each of them (SocueLyricSkin's and Chroma's lyrics), in the box
        // `AIMPSkinLayout.autoSized` measured them into: the widest line 4 px in from each side (past
        // the left content margin when left-aligned), one line's height a line.
        if key.role == .textDisplay, text.sizesHeight, caption.contains(where: \.isNewline) {
            let inset = rect.insetBy(dx: AIMPSkinPolicy.multilineInset, dy: 0)
            let box = text.alignment == nil || text.alignment == .left ? inset.offsetBy(dx: indent, dy: 0) : inset
            canvas.draw(canvas.lines(caption, font: font, width: AIMPSkinPolicy.unwrapped), font: font,
                        in: box, alignment: text.alignment)
            return
        }
        // A key's caption sits in its picture's content margins, centred unless its `Alignment` says
        // otherwise (FLAT DARK's text keys); a display's `Alignment` (`taCenter`, `taRightJustify`)
        // places its text in its box; a running line scrolls what does not fit, a display ends it in "...".
        let isButton = key.role == .button, running = key.role == .runningLine
        let box = isButton ? image.map { $0.contentMargins.inset(rect) } ?? rect : rect
        let alignment = running ? nil : text.alignment ?? (isButton ? .center : nil)
        canvas.draw(caption, font: font, at: CGPoint(x: isButton ? box.minX : rect.minX + indent + 4, y: box.midY),
                    centeredIn: alignment == .center ? box : nil,
                    clippedTo: isButton ? nil : rect, overflow: running ? .scroll : key.role == .textDisplay ? .ellipsize : .clip,
                    rightAligned: alignment == .right, alignedIn: isButton ? box : nil)
    }

    /// `places` frames of a digit strip (0–9 first), zero-padded, left to right, each overlapping
    /// the last by `-indent`. A one-digit display of a one-frame image is a picture the value picks.
    func drawDigits(_ image: AIMPSkinImage?, value: Double, digits: AIMPControlClass.Digits, in rect: CGRect) {
        guard let image else { return }
        let number = max(0, AIMPSkinFormat.integer(value))
        let size = image.frameSize, indent = CGFloat(digits.indent), declared = min(digits.places ?? 0, Self.mostPlaces)
        // No `Digits`: as many as the box holds, the number to the right, the places before it
        // blank when the strip has a blank (TEAC CD-RW890's VOLUME and minutes: three in 57 px,
        // 13 frames, the last blank); a counter's higher places roll off. A box one digit wide is a
        // number label instead: it grows to the left of the box to hold the number (RealPlayer 11's
        // "44 kHz" and "320 kbps", set against their labels).
        let fits = Int((rect.width + indent) / max(1, size.width + indent))
        let places = declared > 0 ? declared : fits <= 1 ? String(number).count : fits
        let blank = declared > 0 ? nil : image.frameCount >= 13 ? 12 : image.frameCount == 11 ? 10 : nil
        let text = String(String(number).suffix(places))
        let padded = String(repeating: blank == nil ? "0" : " ", count: max(0, places - text.count)) + text
        let overflow = declared > 0 ? 0 : CGFloat(max(0, places - max(1, fits))) * (size.width + indent)
        let glyphs = Array(padded)
        paintCells(image, Self.strip(size: size, from: rect.minX - overflow, step: size.width + indent, y: rect.minY, count: glyphs.count)) {
            glyphs[$0].wholeNumberValue ?? blank ?? 0
        }
    }

    /// `count` cells of `size` on the row at `y`, the first at `x` and each `step` past the last.
    static func strip(size: CGSize, from x: CGFloat, step: CGFloat, y: CGFloat, count: Int) -> [CGRect] {
        (0..<count).map { CGRect(x: x + CGFloat($0) * step, y: y, width: size.width, height: size.height) }
    }

    /// Paints `image` in each of `cells`, in the frame `frame` gives for the cell's index.
    func paintCells(_ image: AIMPSkinImage, _ cells: [CGRect], frame: (Int) -> Int) {
        for (i, cell) in cells.enumerated() { paint(image, in: cell, frame: frame(i)) }
    }

    /// The most places a skin's `Digits` declares that a digit strip or time display pads to: a
    /// `Digits` of a billion would pad a billion glyphs. Readouts declare a handful (GREEX's sleep
    /// timer eight).
    static let mostPlaces = 64

    /// A 13-frame strip: digits 0–9, then the separator, the minus and a blank. `Digits` places show
    /// the seconds as [-]MM:SS, right-aligned, `IndentBetweenDigits` apart (Denon's -4 packs six 20-px
    /// glyphs into its 100-px box).
    func drawTime(_ image: AIMPSkinImage?, seconds: Int, digits: AIMPControlClass.Digits, colons: Bool, in rect: CGRect) {
        guard let image else { return }
        // Eight places or more hold hours too (GREEX's sleep timer, `00:00:00`).
        let text = (digits.places ?? 0) >= 8
            ? String(format: "%02d:%02d:%02d", (seconds / 3600) % 100, (seconds / 60) % 60, seconds % 60)
            : String(format: "%02d:%02d", (seconds / 60) % 100, seconds % 60)
        let places = min(max(0, digits.places ?? text.count), Self.mostPlaces)
        let glyphs = Array(String(repeating: " ", count: max(0, places - text.count)) + text)
        let size = image.frameSize
        paintCells(image, Self.strip(size: size, from: rect.minX, step: size.width + CGFloat(digits.indent), y: rect.minY, count: glyphs.count)) {
            let character = glyphs[$0]
            return character.wholeNumberValue ?? (character == ":" && colons ? 10 : character == "-" ? 11 : 12)
        }
    }

    /// A page selector's cells across from its left, the shown page's lit (its second frame).
    func drawPageSelector(_ image: AIMPSkinImage?, count: Int, shown: Int, in rect: CGRect) {
        guard let image else { return }
        let size = image.frameSize
        paintCells(image, Self.strip(size: size, from: rect.minX, step: size.width, y: rect.minY, count: count)) { $0 == shown ? 1 : 0 }
    }

    /// The track's rating: its star picture (empty, lit, …) in each of `ratingCells`, lit up to the rating.
    func drawRating(_ image: AIMPSkinImage?, rating: Int, indent: CGFloat, in rect: CGRect) {
        guard let image else { return }
        paintCells(image, Self.ratingCells(star: image.frameSize, indent: indent, in: rect)) { $0 < rating ? 1 : 0 }
    }

    /// Where a rating's stars go: five, `indent` apart (negative overlaps them), fewer if the strip
    /// is too narrow, at least one. AIMP 5.40 draws MESS v1.1's 38-px stars at -10, five in 150 px,
    /// and hm Touch's 12-px stars at 0, five in 60.
    static func ratingCells(star: CGSize, indent: CGFloat, in rect: CGRect) -> [CGRect] {
        let step = star.width + indent
        let fits = step > 0 ? Int((rect.width + indent) / step) : 5
        return (0..<min(5, max(1, fits))).map {
            CGRect(x: rect.minX + CGFloat($0) * max(0, step), y: rect.minY, width: star.width, height: star.height)
        }
    }

    /// A slider's track, its progress frame up to `fraction`, and its thumb there.
    func drawSlider(_ slider: AIMPControlClass.Slider, image: AIMPSkinImage?, fraction: Double, thumb: AIMPSkinImage?, in rect: CGRect) {
        // `SliderVertical`, or any slider turned upright (Kenwood KX-4520's EQ: `Orientation` oVertical).
        let vertical = slider.isVertical
        // A track drawn centred runs the slider's length at its own thickness (Unsquareable's
        // customize sliders: a 10×5 line under a 350-px slider).
        // Across it, the track's slice margins place it: equal ones centre it, a picture sliced only
        // at its far side sits at the near edge. AIMP 5.40 draws Unsquareable's 36-px text-strip
        // sliders (a 10×3 line sliced 0 above, 1 below) as a 1-px line at the strip's top, not
        // through the track title, and its customize sliders (10×5, sliced 2 and 2) centred.
        // A track sliced only along its length fills the slider across, as AIMP 5.40 drew a synthetic
        // 40×8 track sliced 6 and 6 over a 20-px slider.
        var lane = rect
        let m = image?.margins ?? .init()
        let (near, far) = vertical ? (CGFloat(m.left), CGFloat(m.right)) : (CGFloat(m.top), CGFloat(m.bottom))
        let slicedAlongOnly = near + far == 0 && m != .init()
        if let image, image.fill == .center, image.hasPixels, !slicedAlongOnly {
            let thickness = vertical ? image.frameSize.width : image.frameSize.height
            let share = near + far > 0 ? near / (near + far) : 0.5
            lane = Self.trackLane(in: rect, thickness: thickness, share: share, vertical: vertical)
            // Along it, the track is drawn as its picture fills (`AIMPSkinCanvas.paint`): by its columns
            // or margins, else at its own size, centred. AIMP 5.40 keeps J.R ThunderStorm's 50-px seek
            // track (columns 17 and 30) round-ended over its 218-px slider, and draws Unminable's volume
            // glyph as a dot and three bars; stretched whole, the one tapered and the other smeared.
            paint(image, in: lane)
        } else {
            paint(image, in: rect)
        }
        // A vertical slider fills from the bottom; its thumb, either way, rides inside the track, as
        // a Windows trackbar's (Technics SL-1200's volume; Soot's 200-px seek-bar tail, whose bright
        // end meets the playhead only so; AIMP Modern's volume thumb stays off its mute key at 0).
        let thumbRect = thumb.map { AIMPSkinPainter.thumbRect(in: rect, thumb: $0.frameSize, fraction: fraction, vertical: vertical) }
        let filled = AIMPSkinPainter.filledRect(in: rect, thumb: thumbRect, fraction: fraction, vertical: vertical)
        // The progress frame is the track's lit twin: revealed up to the value, never squeezed.
        if let image, image.frameCount > 1, filled.width > 0, filled.height > 0 {
            context.saveGState()
            context.clip(to: filled)
            // A centred track's lit frame runs its lane as the track does (Unsquareable's red line).
            paint(image, in: lane, frame: 1)
            context.restoreGState()
        }
        if let thumb, let thumbRect { paint(thumb, in: thumbRect) }
    }

    /// The lane a centred track runs in across `rect`: `thickness` across it (upright: the width),
    /// placed by `share` (0.5 centred, else at that share of the room left over).
    static func trackLane(in rect: CGRect, thickness: CGFloat, share: CGFloat, vertical: Bool) -> CGRect {
        let room = (vertical ? rect.width : rect.height) - thickness
        let offset = share == 0.5 ? (room / 2).rounded() : (room * share).rounded()
        if vertical {
            return CGRect(x: share == 0.5 ? rect.midX - (thickness / 2).rounded() : rect.minX + offset, y: rect.minY, width: thickness, height: rect.height)
        }
        return CGRect(x: rect.minX, y: share == 0.5 ? rect.midY - (thickness / 2).rounded() : rect.minY + offset, width: rect.width, height: thickness)
    }

    /// A bar gauge: frame 0 whole, and frame 1, its lit twin, revealed `fraction` of the way from its
    /// `edge`, as a slider's progress frame is; a one-frame picture is the lit bar alone, over
    /// whatever lies under it.
    func drawBar(_ image: AIMPSkinImage?, fraction: Double, edge: AIMPControlClass.Gauge.Edge, in rect: CGRect) {
        guard let image else { return }
        let twoFrames = image.frameCount > 1
        if twoFrames { paint(image, in: rect, frame: 0) }
        let shown = Self.barRect(in: rect, fraction: fraction, edge: edge)
        guard shown.width > 0, shown.height > 0 else { return }
        context.saveGState()
        context.clip(to: shown)
        paint(image, in: rect, frame: twoFrames ? 1 : 0)
        context.restoreGState()
    }

    /// The part of a bar gauge lit at `fraction`, from its left, right or bottom edge (top-left origin).
    static func barRect(in rect: CGRect, fraction: Double, edge: AIMPControlClass.Gauge.Edge) -> CGRect {
        switch edge {
        case .right:
            let reach = (rect.width * fraction).rounded()
            return CGRect(x: rect.maxX - reach, y: rect.minY, width: reach, height: rect.height)
        case .bottom: return filledRect(in: rect, thumb: nil, fraction: fraction, vertical: true)
        case .left: return filledRect(in: rect, thumb: nil, fraction: fraction, vertical: false)
        }
    }

    /// The part of a slider's track its lit frame shows at `fraction`, from the start (the bottom when
    /// upright): to the middle of a thumb riding the track, so a thumb that is the fill's end cap meets
    /// it (AIMP 5.40 draws AndroEvolution's seek fill unbroken into its 18-px thumb's cap, columns
    /// 7–14, where a fill to the value stopped 6 px short of it near the start); else to the value,
    /// a thumb longer than its track being held still (`thumbRect`).
    static func filledRect(in rect: CGRect, thumb: CGRect?, fraction: Double, vertical: Bool) -> CGRect {
        let reach: CGFloat
        if let thumb, vertical ? thumb.height <= rect.height : thumb.width <= rect.width {
            reach = vertical ? rect.maxY - thumb.midY : thumb.midX - rect.minX
        } else {
            reach = ((vertical ? rect.height : rect.width) * fraction).rounded()
        }
        return vertical
            ? CGRect(x: rect.minX, y: rect.maxY - reach, width: rect.width, height: reach)
            : CGRect(x: rect.minX, y: rect.minY, width: reach, height: rect.height)
    }

    /// Where a slider's thumb of size `s` sits in its track at `fraction`: across it centred, along
    /// it over the track's length less its own (top for 1 when upright). A track shorter than its
    /// thumb holds it still, centred: the travel, negative, ran it backwards (Loreen's EQ bands,
    /// squeezed in a window opened too short, rose as their band fell).
    static func thumbRect(in rect: CGRect, thumb s: CGSize, fraction: Double, vertical: Bool) -> CGRect {
        let travel = vertical ? rect.height - s.height : rect.width - s.width
        let along = travel >= 0 ? (travel * (vertical ? 1 - fraction : fraction)).rounded() : (travel / 2).rounded()
        return vertical
            ? CGRect(x: rect.minX + ((rect.width - s.width) / 2).rounded(), y: rect.minY + along, width: s.width, height: s.height)
            : CGRect(x: rect.minX + along, y: rect.minY + ((rect.height - s.height) / 2).rounded(), width: s.width, height: s.height)
    }

    /// AIMP 4's playlist tabs (`TabControl` over `prvPlaylistManager`): NullPlayer's one playlist (or
    /// its library), its tab lit, in `FontPlayingActive` while it plays (FUi's red "Default").
    func drawTabControl(_ tabs: AIMPSkinControl.Tabs, library: Bool, playing: Bool, image: AIMPSkinImage?, in control: CGRect) {
        let caption = library ? (tabs.listsSources ? "Local files" : "Music Library") : host.player.playlistName
        let font = self.font(playing && !library ? tabs.playingFont : tabs.font)
        inTabRow(tabs, image: image, control: control, clipsWithoutOffsets: true) { rect, clip in
            drawTab(tabs, caption: caption, font: font, vertical: control.height > control.width, in: rect, clip: clip ?? control)
        }
    }

    private func drawTab(_ tabs: AIMPSkinControl.Tabs, caption: String, font: AIMPSkinFont, vertical: Bool, in rect: CGRect, clip: CGRect) {
        let tabImage = self.image(tabs.picture) ?? self.image(tabs.optionsPicture)
        let size = tabImage?.frameSize ?? CGSize(width: rect.width, height: 20)
        // A row of tabs: as wide as its caption needs, at least its picture.
        let width = vertical ? rect.width : min(rect.width, max(size.width, canvas.width(caption, font: font) + 24))
        // The tab at its picture's height, the control cutting off what runs past it: AIMP Modern
        // v3.63's 35-px library tab in a 25-px control set 9 px above its row, its caption centred on
        // the whole tab, in the part that shows.
        let box = CGRect(x: rect.minX, y: rect.minY, width: width, height: vertical ? min(rect.height, size.height) : size.height)
        drawTabBox(tabs, picture: tabImage, caption: caption, font: font, lit: true, box: box, clip: clip)
    }

    /// One tab in `box`: its picture (the second frame when `lit`), and its caption `TextOffsetsActive`
    /// in from the tab's edges, centred unless `TextAlignment` says not: AIMP 5.40 starts FUi's
    /// left-justified "Default" at its 30-px offset.
    private func drawTabBox(_ tabs: AIMPSkinControl.Tabs, picture: AIMPSkinImage?, caption: String, font: AIMPSkinFont, lit: Bool,
                            box: CGRect, clip: CGRect) {
        paint(picture, in: box, frame: picture?.litFrame(lit) ?? 0)
        let inner = tabs.offsets?.inset(box) ?? box.insetBy(dx: 6, dy: 0)
        canvas.draw(caption, font: font, at: CGPoint(x: inner.minX, y: inner.midY), centeredIn: tabs.alignment == .center ? inner : nil,
                    clippedTo: box.intersection(clip), rightAligned: tabs.alignment == .right, alignedIn: inner)
    }

    /// A tab control's tabs over a tabbed group's pages: each its picture's first frame, the shown
    /// page's its second (Bliss_AIO's lit tab), its caption `TextOffsetsActive` in, as `drawTab`.
    func drawPageTabs(_ tabs: AIMPSkinControl.Tabs, _ pageTabs: [AIMPSkinPageTab], image: AIMPSkinImage?, in control: CGRect) {
        inTabRow(tabs, image: image, control: control, clipsWithoutOffsets: true) { _, clip in
            let picture = self.image(tabs.picture) ?? self.image(tabs.optionsPicture)
            for tab in pageTabs {
                drawTabBox(tabs, picture: picture, caption: tab.caption, font: self.font(tab.font), lit: tab.lit,
                           box: tab.rect, clip: clip ?? control)
            }
        }
    }

    /// The playlist tabs: NullPlayer has the one playlist, its tab lit (the active frame, the
    /// second), at the start of the row or the top of the column.
    func drawPlaylistTabs(_ tabs: AIMPSkinControl.Tabs, playing: Bool, image: AIMPSkinImage?, in control: CGRect) {
        inTabRow(tabs, image: image, control: control, clipsWithoutOffsets: false) { rect, clip in
            let tab = self.image(tabs.optionsPicture)
            let size = tab?.frameSize ?? CGSize(width: min(rect.width, 100), height: min(rect.height, 20))
            let box = CGRect(origin: rect.origin, size: CGSize(width: tabs.isVertical ? rect.width : size.width, height: size.height))
            paint(tab, in: box, frame: tab?.litFrame(true) ?? 0)
            let inner = tabs.offsets?.inset(box) ?? box
            canvas.draw(host.player.playlistName, font: self.font(playing ? tabs.playingFont : tabs.activeFont), at: CGPoint(x: inner.minX + 4, y: inner.midY),
                        centeredIn: tabs.alignment == .center ? inner : nil, clippedTo: clip.map(inner.intersection) ?? inner)
        }
    }

    /// A tab control's background, then `draw(row, clip)` in its row of tabs (`Tabs.row(in:)`),
    /// clipped to the row within the control: a negative top offset paints nothing above the
    /// control, a right or bottom one nothing past the row. Nothing more when the row has no room.
    /// With no `TabsOffset`, a control that never clipped its tab (`PlaylistTabs`, whose picture
    /// may be wider than it) still does not: `clip` is nil.
    private func inTabRow(_ tabs: AIMPSkinControl.Tabs, image: AIMPSkinImage?, control: CGRect, clipsWithoutOffsets: Bool,
                          _ draw: (CGRect, CGRect?) -> Void) {
        paint(image, in: control)
        guard let row = tabs.row(in: control) else { return }
        guard tabs.rowOffsets != nil || clipsWithoutOffsets else { return draw(row, nil) }
        let clip = row.intersection(control)
        guard !clip.isEmpty else { return }
        context.saveGState()
        context.clip(to: clip)
        draw(row, clip)
        context.restoreGState()
    }

    /// A waveform as a column of a pixel's bar per point of `rect`, each its peak's height about
    /// the middle: the part already `played` in `content`, the rest in it at two fifths.
    func drawWaveform(_ peaks: [UInt16], played: Double, content: UInt32, rest: UInt32? = nil, in rect: CGRect) {
        guard !peaks.isEmpty, rect.width >= 1, rect.height >= 1, AIMPSkinPolicy.isDrawable(rect.size) else { return }
        let columns = Int(rect.width), split = rect.minX + rect.width * CGFloat(min(1, max(0, played)))
        let faded = rest ?? (content & 0x00FF_FFFF) | (UInt32(Double(content >> 24) * 0.4) << 24)
        for (column, peak) in WaveformDrawing.makeColumnAmplitudes(samples: peaks, pixelWidth: columns).enumerated() {
            let peak = CGFloat(peak) / CGFloat(UInt16.max)
            let height = max(1, (rect.height * peak).rounded())
            let x = rect.minX + CGFloat(column)
            canvas.fill(CGRect(x: x, y: rect.midY - height / 2, width: 1, height: height), argb: x < split ? content : faded)
        }
    }
}
