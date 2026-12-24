import CoreGraphics
import Foundation

/// Draws a laid-out frame (`AIMPSkinLayout`) as AIMP does, in two passes over the tree: every
/// item's picture, then every control, an item's own before its children's. A parent's control lies
/// under its children's (the Mayaks' meter glass under their level bars) and over their pictures
/// (Kenwood KX-800's keys). Each control draws as the layout decided it looks (`Look`), on a
/// canvas of drawing primitives (`AIMPSkinCanvas`); what the frame offers the pointer is read from
/// the tree, not from drawing.
final class AIMPSkinPainter {
    let flow: AIMPSkinDataflow
    let canvas: AIMPSkinCanvas
    var context: CGContext { canvas.context }
    var host: AIMPSkinHostState { flow.host }
    /// Where the keyboard is, for the playlist's selected rows: with it while its window is the key
    /// one and its quick search is not typed into (`AIMPSkinState.Lists.playlistHasKeyboard`).
    let listFocus: AIMPSkinControl.Playlist.Focus

    /// Whether this paints only what lies over a running effect (`AIMPSkinFrame.effectsCover`): each
    /// visualization display wipes what was drawn under it.
    private let coversEffects: Bool

    init(flow: AIMPSkinDataflow, context: CGContext, windowIsKey: Bool, coversEffects: Bool = false) {
        self.flow = flow
        self.coversEffects = coversEffects
        listFocus = .init(hasKeyboard: flow.state.lists.playlistHasKeyboard(windowIsKey: windowIsKey))
        canvas = AIMPSkinCanvas(context: context, clock: flow.host.feedback.clock, fonts: flow.skin.fontShelf)
    }

    func image(_ reference: String?) -> AIMPSkinImage? { flow.image(reference) }

    func paint(_ image: AIMPSkinImage?, in rect: CGRect, frame: Int = 0) { canvas.paint(image, in: rect, frame: frame) }

    /// A control's or item's colour as ARGB, through the resource aliases a script repointed.
    func argb(_ color: AIMPSkinColor?) -> UInt32? { flow.color(color) }

    /// A font as drawn, through the resources a script repointed (`AIMPSkinFont.resolved`).
    func font(_ font: AIMPSkinFont) -> AIMPSkinFont {
        font.resolved(in: flow.skin.resources, links: flow.state.script.resourceLinks)
    }

    /// What a pass over the item tree draws.
    enum Layer { case pictures, controls }

    /// Draws `tree` in both passes; `asItem`: its root is an item of the form, drawn with its own
    /// picture, rather than the form itself.
    func paint(_ tree: AIMPSkinLayout.Item, asItem: Bool) {
        // The cover holds only controls: items' pictures lie under every control, and an opaque one left
        // in an enclosing transparency layer would survive a display's clear (`drawVisualization`).
        for layer in coversEffects ? [Layer.controls] : [.pictures, .controls] {
            if asItem { item(tree, layer) } else { children(of: tree, layer) }
        }
    }

    private func item(_ placed: AIMPSkinLayout.Item, _ layer: Layer) {
        let item = placed.item, rect = placed.rect, shown = placed.visible ?? rect
        if AIMPSkinTrace.items { print("  ITEM \(item.name ?? "?") \(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))") }
        if layer == .pictures {
            // A scroll view's own picture stays put under what scrolls.
            canvas.fill(shown, argb: argb(item.color))
            // An item bound to a `State` shows the frame of its picture that it reads, as AIMP 5.40
            // draws it: X-Metal's `MainDock` (`LayoutTexture`) the brushed metal running on into its
            // docked playlist (frame 1) rather than the main window's own rounded bottom edge
            // (frame 0); Sento Dark Elegance's equalizer panel (`LayoutContainer`) its "EQ DISABLED"
            // frame while the equalizer is off.
            let texture = image(item.texture)
            let frame = item.bindings["State"].map { AIMPSkinFormat.integer(flow.value(of: $0)) } ?? 0
            paint(texture, in: shown, frame: min(max(0, frame), max(0, (texture?.frameCount ?? 1) - 1)))
            paintSplitters(placed)
        }
        // A dock site keeps the form it holds inside it (`AIMPSkinDockSites`); a scroll view shows
        // what it holds within its own rect.
        guard item.isDockSite || placed.visible != nil else { return children(of: placed, layer) }
        context.saveGState()
        context.clip(to: shown)
        children(of: placed, layer)
        context.restoreGState()
    }

    /// A split view's splitter (Bliss Dark SMod's 1-px line between library and playlist), drawn in
    /// the gaps between its clients as they were placed. The gap is read off the placed rects, not
    /// `flow.splitterGap`, so the picture covers what the layout actually left.
    private func paintSplitters(_ placed: AIMPSkinLayout.Item) {
        guard let splitter = image(placed.item.layout.splitter) else { return }
        let row = placed.item.layout.isRow, rect = placed.rect
        let clients = placed.items.filter { $0.item.layout.dock == .client }.map(\.rect)
            .sorted { row ? $0.minX < $1.minX : $0.minY < $1.minY }
        for (a, b) in zip(clients, clients.dropFirst()) {
            let gap = row ? CGRect(x: a.maxX, y: rect.minY, width: b.minX - a.maxX, height: rect.height)
                : CGRect(x: rect.minX, y: a.maxY, width: rect.width, height: b.minY - a.maxY)
            if gap.width > 0, gap.height > 0 { paint(splitter, in: gap, frame: 0) }
        }
    }

    private func children(of placed: AIMPSkinLayout.Item, _ layer: Layer) {
        if layer == .controls { placed.controls.forEach(drawClipped) }
        for child in placed.items { item(child, layer) }
    }

    /// A control, then the controls nested in it, inside its opacity, blend and mask.
    private func control(_ placed: AIMPSkinLayout.Control) {
        let control = placed.control
        // A lamp a script fades with the music, children and all, else the opacity the skin gives it
        // (`BlendingModeOpacity`, 0–255: Soot's 0 over its swipe surfaces, 75 corpus skins' dimmed
        // labels); a layer blended over what is under it (Koyna RN's spectrum: a screened copy and
        // a differenced one, a pixel apart).
        var opacity = control.name.flatMap { flow.state.animation[$0].opacity } ?? control.opacity
        // A control NullPlayer cannot act on is dimmed (`AIMPSkinLayout.unavailable`).
        if placed.unavailable { opacity = (opacity ?? 255) * 0.6 }
        let blend = control.blend
        // A control and the controls it holds draw together, then go over what is under them with
        // its opacity and blend: Telos's backdrop, a dim mask (`bmAddition`) holding its picture
        // multiplied into it (`bmMultiply`), adds a faint pattern, as AIMP 5.40 shows it, where
        // multiplying the picture into the window lit it up.
        let layered = opacity != nil || blend != nil
        // Not grouped on the cover: a display's clear reaches only its own layer, so a control drawn before a
        // translucent panel (or blended one) would stay on the cover over the effect. Ungrouped, the opacity
        // or blend is per control, so overlapping controls of such a group look different from the frame.
        // ponytail: that overlap is the ceiling; group them again if a skin shows it.
        let grouped = layered && !placed.controls.isEmpty && !coversEffects
        if layered {
            context.saveGState()
            if let opacity { context.setAlpha(CGFloat(opacity / 255)) }
            if let blend { context.setBlendMode(blend) }
            if grouped { context.beginTransparencyLayer(auxiliaryInfo: nil) }
        }
        defer {
            if grouped { context.endTransparencyLayer() }
            if layered { context.restoreGState() }
        }
        let masked = clipToMask(placed)
        defer { if masked { context.restoreGState() } }
        mirrored(control, in: placed.rect) { draw(placed) }
        if AIMPSkinTrace.items { traceControl(placed) }
        placed.controls.forEach(drawClipped)
        // Its cover over it and what it holds, mirrored as its picture is (`Control.cover`).
        if let cover = placed.cover { mirrored(control, in: placed.rect) { paint(placed.image, in: coverRect(placed), frame: cover) } }
    }

    /// The `AIMPSkinTrace.items` line for one control and its bindings.
    private func traceControl(_ placed: AIMPSkinLayout.Control) {
        let control = placed.control, rect = placed.rect
        let links = control.bindings.links.map {
            "\($0.target ?? "?")<-\($0.source ?? "?").\($0.pin ?? "?")\($0.expression.map { "[\($0)]" } ?? "")"
        }
        print("  CONTROL \(control.name ?? "?") \(control.className ?? "?") \(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height)) \(links.joined(separator: " "))")
    }

    /// Where a control's cover is drawn: a key's picture placement (a button's own size, its glyph
    /// first), else the control's rect.
    private func coverRect(_ placed: AIMPSkinLayout.Control) -> CGRect {
        guard case .key(let key, _, let caption) = placed.look, key.isKey else { return placed.rect }
        return Self.keyPictureRect(placed.control, key, image: placed.image, glyphFirst: caption.glyphFirst, in: placed.rect)
    }

    /// `placed`, within its `cut` where it has one (the item or control holding it).
    private func drawClipped(_ placed: AIMPSkinLayout.Control) {
        if let cut = placed.cut { context.saveGState(); context.clip(to: cut) }
        control(placed)
        if placed.cut != nil { context.restoreGState() }
    }

    /// A control whose picture names a mask frame shows itself and the controls in it only inside
    /// that frame's shape: A4's keys are their state's fill seen through a play or pause glyph (133
    /// corpus skins). Cover art and glass use their masks themselves. True when it clipped (the
    /// caller restores).
    private func clipToMask(_ placed: AIMPSkinLayout.Control) -> Bool {
        switch placed.look {
        case .coverArt, .glass: return false
        default: break
        }
        guard let frame = placed.control.maskFrame, let picture = placed.image, picture.hasPixels else { return false }
        let rect = placed.placed.standardized.integral
        // The mask frame filled as the picture fills (centred glyphs stay their size).
        guard rect.width > 0, rect.height > 0, let mask = AIMPSkinCanvas.mask(picture, frame: frame, size: rect.size) else { return false }
        context.saveGState()
        canvas.clip(to: rect, mask: mask)
        return true
    }

    /// `body` drawn mirrored as `control` is: Akai GX-R60's right reel, the left's strip flipped
    /// and run backwards so both turn the same way.
    private func mirrored(_ control: AIMPSkinControl, in rect: CGRect, _ body: () -> Void) {
        let flipX = control.flipX, flipY = control.flipY
        guard flipX || flipY else { return body() }
        context.saveGState()
        context.translateBy(x: flipX ? rect.minX + rect.maxX : 0, y: flipY ? rect.minY + rect.maxY : 0)
        context.scaleBy(x: flipX ? -1 : 1, y: flipY ? -1 : 1)
        body()
        context.restoreGState()
    }

    /// One shown control where the layout put it, as it decided it looks (`control` mirrors it).
    private func draw(_ placed: AIMPSkinLayout.Control) {
        let control = placed.control, rect = placed.rect, image = placed.image
        switch placed.look {
        case .key(let key, let frame, let caption):
            drawKey(control, key, image: image, frame: frame, caption: caption.text, captionFont: caption.font, glyphFirst: caption.glyphFirst, in: rect)
        case .picture: paint(image, in: rect)
        case .frame(let frame): paint(image, in: rect, frame: frame)
        case .bar(let fraction, let edge): drawBar(image, fraction: fraction, edge: edge, in: rect)
        case .digits(let value, let digits): drawDigits(image, value: value, digits: digits, in: rect)
        case .time(let seconds, let digits, let colons): drawTime(image, seconds: seconds, digits: digits, colons: colons, in: rect)
        case .slider(let slider, let fraction, let thumb): drawSlider(slider, image: image, fraction: fraction, thumb: thumb, in: rect)
        case .rating(let rating, let indent): drawRating(image, rating: rating, indent: CGFloat(indent), in: rect)
        case .spectrogram(let background, let content): drawSpectrogram(image, background: background, content: content, in: rect)
        case .pageSelector(let count, let shown): drawPageSelector(image, count: count, shown: shown, in: rect)
        case .playlist(let style, let rows, let shown, let headers):
            paint(image, in: rect)
            drawPlaylist(style, rows: rows, shown: shown, headers: headers, in: rect)
        case .libraryArea(let fill): drawLibraryArea(image, fill: fill, in: rect)
        case .scrollBar(let thumb, let length, let share, let track, let arrows):
            drawScrollBar(image, thumb: thumb, length: length, share: share, track: track, arrows: arrows, in: rect)
        case .search(let text, let font, let fill, let hint, let indent):
            drawSearch(text, font: font, fill: fill, hint: hint, indent: indent, image: image, in: rect)
        case .tabControl(let tabs, let library, let playing): drawTabControl(tabs, library: library, playing: playing, image: image, in: rect)
        case .playlistTabs(let tabs, let playing): drawPlaylistTabs(tabs, playing: playing, image: image, in: rect)
        case .pageTabs(let tabs, let pageTabs): drawPageTabs(tabs, pageTabs, image: image, in: rect)
        case .playlistBox(let font, let centred): drawPlaylistBox(image, font: font, centred: centred, in: rect)
        case .equalizer(let preamp, let curve): drawEqualizer(preamp: preamp, curve: curve, image: image, in: rect)
        case .coverArt(let cover): drawCoverArt(cover, mask: control.maskFrame, image: image, in: rect)
        case .glass(let blur, let tint): drawBlurredGlass(blur: blur, tint: tint, mask: control.maskFrame, image: image, in: rect)
        case .trackWaveform(let peaks, let played, let background, let content, let rest, let thumb):
            drawTrackWaveform(image, peaks: peaks, played: played, background: background, content: content, rest: rest, thumb: thumb, in: rect)
        // AIMP's oscilloscope (the GX-F90's WAVE page, TEAC CD-RW890's two channels): NullPlayer has
        // the spectrum, not the samples, so the trace is its bands as waves, as loud as the output.
        case .spectrumWaves(let trace): drawSpectrumBandWaves(trace, image: image, in: rect)
        case .visualization(let spectrum, let cover): drawVisualization(spectrum, cover: cover, id: control.id, image: image, in: rect)
        case .spectrum(let spectrum): drawSpectrum(spectrum, id: control.id, in: rect)
        }
    }

    /// Its picture under (Pioneer RT-707's frame), the background over it, the spectrum over that,
    /// all mirrored by the control's flips (`draw`): `FlipHorizontally` puts the newest at the left,
    /// `FlipVertically` the low frequencies at the top (AIMP 5.40).
    private func drawSpectrogram(_ image: AIMPSkinImage?, background: UInt32?, content: UInt32, in rect: CGRect) {
        paint(image, in: rect)
        canvas.fill(rect, argb: background)
        let feedback = flow.host.feedback
        if let picture = AIMPSkinSpectrogram.image(feedback.spectrogram, clock: feedback.clock,
                                                   width: Int(rect.width), height: Int(rect.height), content: content) {
            canvas.drawUpright(picture, in: CGRect(origin: rect.origin, size: CGSize(width: picture.width, height: picture.height)))
        }
    }

    private func drawLibraryArea(_ image: AIMPSkinImage?, fill: UInt32?, in rect: CGRect) {
        paint(image, in: rect)
        canvas.fill(rect, argb: fill)
    }

    /// The playlist's scroll bar: the track under the whole bar, the arrow keys over its ends: CMD's
    /// track picture has arrows of its own there, which AIMP 5.40 shows once each.
    private func drawScrollBar(_ image: AIMPSkinImage?, thumb: AIMPSkinImage?, length: CGFloat, share: CGFloat?, track: CGRect,
                               arrows: ScrollArrowPlacement?, in rect: CGRect) {
        paint(image, in: rect)
        if let arrows {
            paint(arrows.top, in: arrows.topRect)
            paint(arrows.foot, in: arrows.footRect)
        }
        guard let thumb, let share else { return }
        paint(thumb, in: CGRect(x: track.minX, y: track.minY + ((track.height - length) * share).rounded(), width: track.width, height: length))
    }

    /// The search typed so far over its box (while the window's field types over it, the field shows
    /// it). A coloured box is filled first, over what the window drew there: AIMP 3.0 fills
    /// `[QuickSearch]`'s `Bounds` with its `Color`, hiding Windows 7's own "Поиск…" in the window's
    /// picture (AIMP 5.40 draws its "Quick search" on flat (235, 243, 250)).
    private func drawSearch(_ text: String?, font: AIMPSkinFont, fill: UInt32?, hint: AIMPSkinSearchHint?, indent: CGFloat,
                            image: AIMPSkinImage?, in rect: CGRect) {
        canvas.fill(rect, argb: fill)
        paint(image, in: rect)
        guard let text else { return }
        // A `SearchEdit`'s hint: its `HintTextColor`, and its `TextAlign` (Urania centres it).
        var drawFont = self.font(font)
        var anchor = CGPoint(x: rect.minX + indent, y: rect.midY)
        var centredIn: CGRect?
        var rightAligned = false
        if let hint, let hintColour = flow.visibleColor(hint.color) {
            drawFont = drawFont.withColor(hintColour)
            switch hint.alignment {
            case .left: break
            case .center: anchor.x = rect.midX; centredIn = rect
            case .right: anchor.x = rect.maxX - 4; rightAligned = true
            }
        }
        canvas.draw(text, font: drawFont, at: anchor, centeredIn: centredIn, clippedTo: rect, rightAligned: rightAligned)
    }

    /// The playlist chooser: NullPlayer has the one playlist.
    private func drawPlaylistBox(_ image: AIMPSkinImage?, font: AIMPSkinFont?, centred: Bool, in rect: CGRect) {
        paint(image, in: rect)
        if let font {
            canvas.draw(host.player.playlistName, font: self.font(font), at: CGPoint(x: rect.minX + 4, y: rect.midY), centeredIn: centred ? rect : nil, clippedTo: rect)
        }
    }

    /// The track's waveform, `played` of it lit (`draw`), its thumb at the played point.
    private func drawTrackWaveform(_ image: AIMPSkinImage?, peaks: [UInt16], played: Double, background: UInt32?, content: UInt32?,
                                   rest: UInt32?, thumb: AIMPSkinImage?, in rect: CGRect) {
        canvas.fill(rect, argb: background)
        paint(image, in: rect)
        drawWaveform(peaks, played: played, content: content ?? 0xFFFF_FFFF, rest: rest, in: rect)
        if let thumb, thumb.hasPixels {
            let size = thumb.frameSize, x = (rect.minX + rect.width * CGFloat(min(1, max(0, played))) - size.width / 2).rounded()
            paint(thumb, in: CGRect(x: x, y: rect.minY, width: max(1, size.width), height: rect.height), frame: thumb.frameCount - 1)
        }
    }

    /// AIMP's visualization paints its whole box over whatever the skin put behind it for when none
    /// runs (RealPlayer 11's "NO VISUAL" picture, the display's own picture: Red Bias 2.0's logo,
    /// Hameleon's AIMP 2 logo); with none running, that shows. Only its `CoverFrame` lies over it
    /// (RealPlayer's gloss).
    private func drawVisualization(_ spectrum: AIMPControlClass.Spectrum, cover: Int?, id: AIMPSkinControl.ID, image: AIMPSkinImage?, in rect: CGRect) {
        let mode = flow.state.script.visualMode
        if coversEffects {
            context.clear(rect)
        } else if mode != .off {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(rect)
        }
        switch mode {
        case .off: paint(image, in: rect)
        case .spectrum:
            drawSpectrum(spectrum, id: id, in: rect.insetBy(dx: Self.visualizationSpectrumInset, dy: Self.visualizationSpectrumInset))
        case .scope:
            drawSpectrumBandWaves(AIMPControlClass.Trace(color: argb(spectrum.color), channel: nil), image: nil, in: rect)
        case .vu:
            drawMeters(in: rect, id: id)
        // The window's effects surface draws over the box (`AIMPSkinMainView+Effects`).
        case .effects: break
        }
        if let cover, cover >= 0 { paint(image, in: rect, frame: cover) }
    }
}
