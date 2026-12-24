import CoreGraphics
import Foundation

/// What a skin shows of the player beyond its pictures: the equalizer curve, cover art, frosted
/// glass, the oscilloscope and the spectrum.
extension AIMPSkinPainter {
    /// An `EqualizerDisplay`: its panel, the bands as a smooth 1-px curve and the preamp level as a
    /// line dashed 3 px on, 1 off, drawn over the curve, ±12 dB over the height, in the skin's
    /// `ColorCurve` and `ColorPreamp`. So AIMP 5.40 draws it, the EQ on or off (Crysis 2 Nanosuite,
    /// captured both ways and with the preamp moved off the curve).
    func drawEqualizer(preamp: UInt32?, curve: UInt32?, image: AIMPSkinImage?, in rect: CGRect) {
        paint(image, in: rect)
        let inner = rect.insetBy(dx: 2, dy: 2)
        func y(_ value: Double) -> CGFloat { inner.midY - CGFloat(value * 2 - 1) * inner.height / 2 }
        if let curve { drawEqualizerCurve(curve, in: rect, inner: inner, y: y) }
        guard let preamp else { return }
        context.saveGState()
        context.setStrokeColor(AIMPSkinText.color(preamp))
        context.setLineWidth(1)
        context.setLineDash(phase: 0, lengths: [3, 1])
        context.strokeLineSegments(between: [CGPoint(x: inner.minX, y: y(host.player.preamp)), CGPoint(x: inner.maxX, y: y(host.player.preamp))])
        context.restoreGState()
    }

    /// The bands as a Catmull–Rom curve through `inner`, clipped to the display's `rect`.
    private func drawEqualizerCurve(_ curve: UInt32, in rect: CGRect, inner: CGRect, y: (Double) -> CGFloat) {
        let gains = host.player.eqGains
        guard gains.count > 1 else { return }
        let points = gains.enumerated().map { i, gain in
            CGPoint(x: inner.minX + inner.width * CGFloat(i) / CGFloat(gains.count - 1), y: y(gain))
        }
        // Catmull–Rom through the bands, as a Bézier path.
        let path = CGMutablePath()
        path.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
            path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                          control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        context.saveGState()
        context.clip(to: rect)
        context.addPath(path)
        context.setStrokeColor(AIMPSkinText.color(curve))
        context.setLineWidth(1)
        context.strokePath()
        context.restoreGState()
    }

    /// A `CoverArtDisplay`: the playing track's artwork filling its rect, inside the skin's mask
    /// frame (`MaskFrame`: SL-1200's round record label), with the skin's own picture over it: its
    /// `CoverFrame` where it names one (RealPlayer 11's gloss; its frame 0 is "no cover"), else frame 0
    /// (SL-1200's label ring over the art in AIMP 5.40), unless `MaskMode` 1 says the mask only shapes it.
    /// Without artwork, frame 0 is the "no cover" picture, under the `CoverFrame` where the skin names
    /// one, even where frame 0 is also the mask (AIMP 5.40: FUi_Dark's triangle, WMP9's note under its
    /// gloss, Unminable's glyph).
    /// An `.acs3` cover takes AIMP 3's frames (`Cover.aimp3Defaults`).
    func drawCoverArt(_ cover: AIMPControlClass.Cover, mask maskFrame: Int?, image: AIMPSkinImage?, in rect: CGRect) {
        var cover = cover, maskFrame = maskFrame
        if flow.skin.index.dialect.aimp3CoverFrames {
            (cover, maskFrame) = cover.aimp3Defaults(frames: image?.frameCount ?? 0, mask: maskFrame)
        }
        guard let artwork = host.player.coverArt else {
            paint(image, in: rect, frame: 0)
            if let coverFrame = cover.coverFrame { paint(image, in: rect, frame: coverFrame) }
            return
        }
        context.saveGState()
        if let maskFrame, let image, let mask = AIMPSkinCanvas.mask(image, frame: maskFrame) {
            canvas.clip(to: rect, mask: mask)
        }
        // `BlurLevel` blurs it (Soot's backdrop behind its player pane), once per cover and level.
        let art = cover.blur.flatMap { level in
            flow.skin.blurredCovers.image(artwork, level: level) { AIMPSkinCanvas.blurred(artwork, level: level, scale: 1) }
        } ?? artwork
        // Fill: the shorter side fits, the longer is cropped.
        let scale = max(rect.width / CGFloat(art.width), rect.height / CGFloat(art.height))
        let size = CGSize(width: CGFloat(art.width) * scale, height: CGFloat(art.height) * scale)
        let drawn = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        // Cropped to its box: W10's 136×604 strip behind its icon bar spilled a 604-px cover over the page.
        context.clip(to: rect)
        context.translateBy(x: 0, y: drawn.minY * 2 + drawn.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(art, in: drawn)
        context.restoreGState()
        if let coverFrame = cover.coverFrame {
            paint(image, in: rect, frame: coverFrame)
        } else if let maskFrame, maskFrame != 0, !cover.maskOnly {
            paint(image, in: rect, frame: 0)
        }
    }

    /// A `BlurredGlass`: what is drawn under it so far, blurred by `BlurLevel` (0–100), inside its
    /// skin's mask frame (`MaskFrame`: Soot's round 50-px key backs), tinted by its `Color`.
    func drawBlurredGlass(blur: Double?, tint: AIMPSkinColor?, mask maskFrame: Int?, image: AIMPSkinImage?, in rect: CGRect) {
        // The canvas holds device pixels: a frame drawn at the screen's resolution has `scale` of
        // them per skin pixel. The backdrop is read, and blurred as far, in those.
        let scale = abs(context.ctm.a)
        let device = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        let pixels = device.intersection(CGRect(x: 0, y: 0, width: context.width, height: context.height)).integral
        guard pixels.width > 1, pixels.height > 1, let backdrop = canvas.drawnSoFar(in: pixels) else { return }
        let glass = AIMPSkinCanvas.blurred(backdrop, level: blur ?? 50, scale: scale) ?? backdrop
        let drawn = CGRect(x: pixels.minX / scale, y: pixels.minY / scale, width: pixels.width / scale, height: pixels.height / scale)
        // The mask frame names where the glass is; a picture without one is the shape itself.
        context.saveGState()
        context.clip(to: image.map { AIMPSkinCanvas.drawnRect($0, in: rect) } ?? rect)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        canvas.drawUpright(glass, in: drawn)
        if let image, image.hasPixels {
            context.setBlendMode(.destinationIn)
            paint(image, in: rect, frame: maskFrame ?? 0)
        }
        if let tint = argb(tint), tint >> 24 != 0 {
            context.setBlendMode(.sourceAtop)
            canvas.fill(rect, argb: tint)
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// The spectrum's bands as waves, as loud as the output, on the channel the trace names.
    func drawSpectrumBandWaves(_ trace: AIMPControlClass.Trace, image: AIMPSkinImage?, in rect: CGRect) {
        paint(image, in: rect)
        let inner = rect.insetBy(dx: 2, dy: 2)
        let spectrum = host.feedback.spectra.mix
        guard inner.width > 2, AIMPSkinPolicy.isDrawable(inner.size), !spectrum.isEmpty, host.player.playState == .playing else { return }
        let channel = trace.channel == "ssRight" ? host.feedback.levelR : trace.channel == "ssLeft" ? host.feedback.levelL
            : max(host.feedback.levelL, host.feedback.levelR)
        let bands = 12
        let amplitudes = (0..<bands).map { Self.band($0, of: bands, in: spectrum) }
        let total = max(0.001, amplitudes.reduce(0, +))
        let path = CGMutablePath()
        for step in 0...Int(inner.width) {
            let x = Double(step) / Double(inner.width)
            var y = 0.0
            for (band, amplitude) in amplitudes.enumerated() {
                let frequency = Double(band + 1) * 3
                y += amplitude * sin(2 * .pi * frequency * x + host.feedback.clock * Double(band + 2) * 2.3)
            }
            let point = CGPoint(x: inner.minX + CGFloat(step), y: inner.midY - CGFloat(y / total * min(1, channel * 1.4)) * inner.height / 2)
            step == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        context.saveGState()
        context.clip(to: inner)
        context.setStrokeColor(AIMPSkinText.color(trace.color ?? 0xFF80_E0FF))
        context.setLineWidth(1)
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    /// Band `index` of `count` across `levels`: the loudest of its share of them, at least one.
    static func band(_ index: Int, of count: Int, in levels: [Double]) -> Double {
        let from = index * levels.count / count, to = max(from + 1, (index + 1) * levels.count / count)
        return levels[from..<min(to, levels.count)].max() ?? 0
    }

    /// `ColumnsCount` bars across the rect, `ColumnsIndent` apart, each as tall as its share of the
    /// spectrum, in the control's `Color` (a light default when it names none), with its peak lines
    /// (`peakColor`) over them.
    func drawSpectrum(_ spectrum: AIMPControlClass.Spectrum, id: AIMPSkinControl.ID, in rect: CGRect) {
        let levels = host.feedback.spectra[spectrum.source]
        guard !levels.isEmpty, rect.width > 0, rect.height > 0 else { return }
        let columns = spectrum.columns, indent = spectrum.indent
        let width = (rect.width - indent * CGFloat(columns - 1)) / CGFloat(columns)
        guard width > 0 else { return }
        context.setFillColor(AIMPSkinText.color(argb(spectrum.color) ?? 0xD0E0_E8F0))
        // A `PeakColumns` picture is the display fully lit (Sony TC-RX80's LED ladders): each column
        // reveals it up to its level, in whole `PeakColumnsSegmentation`-px segments.
        let lit = spectrum.lit { image($0) }?.frame(0)
        for i in 0..<columns {
            let column = Self.columnRect(i, of: spectrum, level: Self.band(i, of: columns, in: levels), in: rect, width: width,
                                         lit: lit != nil)
            guard let lit else {
                context.fill(column)
                continue
            }
            context.saveGState()
            context.clip(to: column)
            canvas.drawUpright(lit, in: rect)
            context.restoreGState()
        }
        drawPeakLines(spectrum, id: id, in: rect, width: width)
    }

    /// Each column's peak line in `peakColor`: one pixel over the top of the bar, under its bottom when the
    /// bars hang. The peak is never below the bar, so a rising bar takes its peak with it, and a falling one
    /// leaves its peak to fall at the eased pace.
    private func drawPeakLines(_ spectrum: AIMPControlClass.Spectrum, id: AIMPSkinControl.ID, in rect: CGRect, width: CGFloat) {
        guard let color = argb(spectrum.peakColor) else { return }
        context.setFillColor(AIMPSkinText.color(color))
        let levels = host.feedback.spectra[spectrum.source]
        // A `PeakLimits` picture is a ladder of dashes, one of which is the marker, drawn at its own size
        // (7themes: 5 x 2 px, A133), or the whole display lit (ZiX v3.6: 300 x 40, solid), of which each line
        // reveals its own slice, as the bars do `PeakColumns`: one pixel, in AIMP 5.40.
        let limits = image(spectrum.peakLimits)
        let marker = limits?.firstLitCell(Self.peakCell)
        let display = marker == nil && limits?.firstFrameDrawsNothing == false ? limits?.frame(0) : nil
        let thickness = marker.map { CGFloat($0.height) } ?? Self.peakThickness
        var solid: [CGRect] = []
        for column in 0..<spectrum.columns {
            let level = max(Self.band(column, of: spectrum.columns, in: levels), host.feedback.gaugeLevels[id.peak(column)] ?? 0)
            guard level > 0 else { continue }
            let bar = Self.columnRect(column, of: spectrum, level: level, in: rect, width: width, lit: false)
            let line = Self.peakLine(over: bar, hangs: spectrum.hangs, within: rect, thickness: thickness)
            if let marker {
                canvas.drawUpright(marker, in: line)
            } else if display != nil {
                solid.append(line)
            } else {
                context.fill(line)
            }
        }
        // The whole display, once, clipped to the lines: each reveals its own slice of it.
        if let display, !solid.isEmpty {
            context.saveGState()
            context.clip(to: solid)
            canvas.drawUpright(display, in: rect)
            context.restoreGState()
        }
    }

    /// A `PeakLimits` picture's first lit cell: its first run of opaque rows, cut out whole (7themes' is a clear
    /// row, then two lit ones, then a clear one, repeated down the picture). Nil when no second run follows the
    /// first: such a picture is no ladder, and its run can be the display's whole height.
    static func peakCell(_ picture: CGImage) -> CGImage? {
        let (w, h) = (picture.width, picture.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let lit: [Bool]? = pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
            return (0..<h).map { row in (0..<w).contains { raw[(row * w + $0) * 4 + 3] != 0 } }
        }
        guard let lit, let top = lit.firstIndex(of: true) else { return nil }
        guard let bottom = lit[top...].firstIndex(of: false), lit[bottom...].contains(true) else { return nil }
        return picture.cropping(to: CGRect(x: 0, y: top, width: w, height: bottom - top))
    }

    /// A peak line's thickness in skin pixels, and how far it falls in skin pixels a second, as AIMP 5.40
    /// measures it at 60 fps (`peakFallStep` turns the fall into a share of the display's height per thirtieth).
    /// Measured on 50daysS v2.11 and 220V AIO v1.0.0 (A133): 33 px a second on both.
    static let peakThickness: CGFloat = 1
    static let peakFall: CGFloat = 33
    static func peakFallStep(height: CGFloat) -> Double { Double(peakFall / max(1, height)) / 30 }
    /// Seconds a peak line stays where its bar last reached it before it falls. Set to 0.02 s (A133). A133's
    /// 60 fps capture of AIMP 5.40 measured about 0.05 s on 7themes and 50daysS, and 0.02 is not re-measured
    /// against the corrected spectrum: the gap between the two is open (see A133 in `docs/aimp/backlog-archive.md`).
    /// Not `AnalyzerCurve`'s hold: that one counts frames down under gravity fall.
    static let peakHold: Double = 0.02

    /// The inset of a `VisualDisplay`'s spectrum from its box: `drawSpectrum` runs in the inset rect.
    static let visualizationSpectrumInset: CGFloat = 4

    /// The peak line lying on `bar`'s top, or under its bottom when the bars hang, kept inside `rect` (the
    /// spectrum's own rectangle), so a full-height peak lies on its edge rather than over the skin beside it.
    static func peakLine(over bar: CGRect, hangs: Bool, within rect: CGRect, thickness: CGFloat = peakThickness) -> CGRect {
        // A line taller than the spectrum is cut to it: otherwise its bottom edge lies above the top edge.
        let thickness = min(thickness, rect.height)
        let y = hangs ? bar.maxY : bar.minY - thickness
        return CGRect(x: bar.minX, y: min(max(y, rect.minY), rect.maxY - thickness), width: bar.width, height: thickness)
    }

    /// Column `index`'s rect: `level` of the rect's height, standing on its bottom (hanging from its top
    /// when `spectrum.hangs`), and, where it reveals a lit picture, in whole `peakSegment`s.
    static func columnRect(_ index: Int, of spectrum: AIMPControlClass.Spectrum, level: Double, in rect: CGRect, width: CGFloat,
                           lit: Bool) -> CGRect {
        var height = (rect.height * CGFloat(min(1, max(0, level)))).rounded()
        if lit { height = (height / spectrum.peakSegment).rounded(.down) * spectrum.peakSegment }
        return CGRect(x: rect.minX + CGFloat(index) * (width + spectrum.indent),
                      y: spectrum.hangs ? rect.minY : rect.maxY - height, width: width, height: height)
    }
}
