import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// What AIMP draws with, on one flipped bitmap context (top-left origin, a skin pixel a point): its
/// pictures filling a rect as each says, upright images, fills, masks, lines of text. The painter
/// decides what goes where (`AIMPSkinPainter`); this only puts it there.
struct AIMPSkinCanvas {
    let context: CGContext
    /// The clock a running line scrolls by, in seconds.
    let clock: Double
    /// The fonts the skin being drawn ships, for every text drawn or measured here.
    var fonts: AIMPSkinFonts.Shelf? = nil

    // MARK: Pictures

    /// A frame filling `rect` as its picture says (`AIMPSkinImage.Fill`): centred at its own size, or
    /// nine-sliced, the margins' corners unscaled, edges and middle stretched (tiled); a picture
    /// with stretch columns (rows) keeps all but those two columns (rows) their size. A centred
    /// picture with margins is nine-sliced the other way round (`nineSlice`).
    func paint(_ image: AIMPSkinImage?, in rect: CGRect, frame: Int = 0) {
        guard let image, let source = image.frame(frame), rect.width > 0, rect.height > 0 else { return }
        let m = image.margins
        let sw = source.width, sh = source.height
        if let stretch = image.drawnStretch {
            paint(source, stretching: stretch.spans, down: stretch.down, tiles: image.tilesSpans, in: rect)
            return
        }
        let centred = image.fill == .center && rect.width >= CGFloat(sw) && rect.height >= CGFloat(sh)
        if centred, m == .init() {
            drawUpright(source, in: CGRect(x: (rect.midX - CGFloat(sw) / 2).rounded(.down), y: (rect.midY - CGFloat(sh) / 2).rounded(.down),
                                           width: CGFloat(sw), height: CGFloat(sh)))
            return
        }
        let tiled = image.fill == .tile
        guard m != .init(), m.left + m.right <= sw, m.top + m.bottom <= sh else {
            if tiled { tile(source, in: rect) } else { drawUpright(source, in: rect) }
            return
        }
        // A large one is sliced once per picture, size and scale and drawn as made: stretching its
        // middle again every frame cost M5 (a 58-px shadow and a 30-px panel over its window, at 2×)
        // most of its 42 ms a frame.
        let device = context.userSpaceToDeviceSpaceTransform
        let scale = (device.a * device.a + device.b * device.b).squareRoot()
        if rect.width * rect.height > 4_096, scale > 0,
           let sliced = Self.sliced(source, margins: m, tiled: tiled, insideOut: centred, width: Int((rect.width * scale).rounded()),
                                    height: Int((rect.height * scale).rounded()), scale: scale) {
            drawUpright(sliced, in: rect)
            return
        }
        nineSlice(source, margins: m, tiled: tiled, insideOut: centred, in: rect)
    }

    /// `source` over `rect` by its two stretch spans, across it (columns) or `down` it (rows):
    /// fixed, stretched, fixed, stretched, fixed, each stretched span taking half the change (the
    /// near one the smaller half), or all of it where the other has no width (AIMP 5.40).
    /// `tiles`: each span's pixels repeat across its room rather than stretch (`AIMPSkinImage.tilesSpans`).
    private func paint(_ source: CGImage, stretching spans: AIMPSkinImage.StretchColumns, down: Bool, tiles: Bool = false, in rect: CGRect) {
        let (l, r) = (spans.left, spans.right)
        let length = down ? source.height : source.width, room = down ? rect.height : rect.width
        let extra = room - CGFloat(length)
        let toLeft = l.isEmpty ? 0 : r.isEmpty ? extra : (extra / 2).rounded(.down)
        let sizes = [CGFloat(l.lowerBound), CGFloat(l.count) + toLeft, CGFloat(r.lowerBound - l.upperBound),
                     CGFloat(r.count) + extra - toLeft, CGFloat(length - r.upperBound)]
        let starts = [0, l.lowerBound, l.upperBound, r.lowerBound, r.upperBound]
        let lengths = [l.lowerBound, l.count, r.lowerBound - l.upperBound, r.count, length - r.upperBound]
        // Pieces longer than the rect are cut at its edge, not drawn over what is beside it: the
        // fixed ones, or a stretched span shrunk below nothing while the other still draws.
        let overflows = sizes.reduce(0) { $0 + max($1, 0) } > room
        if overflows { context.saveGState(); context.clip(to: rect) }
        defer { if overflows { context.restoreGState() } }
        // Pieces meet on whole device pixels: a rect of fractional length (Windows Media Player 8's
        // 95.67-px thumb), or a whole skin pixel at a fractional scale (1.5), otherwise puts a
        // boundary mid-pixel, two antialiased edges leaving a 1-px seam. One that would round past
        // the rect's edge stays where it falls. The last piece drawn ends where the rect does, though
        // a span running to the picture's edge leaves the far fixed piece empty.
        let start = down ? rect.minY : rect.minX
        let last = (0..<5).last { sizes[$0] > 0 && lengths[$0] > 0 }
        let device = context.userSpaceToDeviceSpaceTransform
        let (scale, offset) = down ? (device.d, device.ty) : (device.a, device.tx)
        func snapped(_ v: CGFloat) -> CGFloat {
            guard scale != 0 else { return v.rounded() }
            let whole = ((v * scale + offset).rounded() - offset) / scale
            return whole > start + room ? v : whole
        }
        let stretchedPieces = [1, 3]
        var at = start, end = start
        for i in 0..<5 where sizes[i] > 0 {
            end += sizes[i]
            let next = i == last ? end : snapped(end)
            if lengths[i] > 0, next > at {
                let cut = down ? CGRect(x: 0, y: starts[i], width: source.width, height: lengths[i])
                    : CGRect(x: starts[i], y: 0, width: lengths[i], height: source.height)
                if let piece = source.cropping(to: cut) {
                    let slot = down ? CGRect(x: rect.minX, y: at, width: rect.width, height: next - at)
                                    : CGRect(x: at, y: rect.minY, width: next - at, height: rect.height)
                    // Only the stretched spans (pieces 1 and 3) repeat, and only across the columns: down the rows they stretch.
                    if tiles, !down, stretchedPieces.contains(i) { repeatAcross(piece, in: slot) } else { drawUpright(piece, in: slot) }
                }
            }
            at = next
        }
    }

    /// `piece` repeated across `rect` from its left, each copy stretched to the rect's height: a span
    /// that tiles along its own direction and stretches plainly down (Fantasy-2's 257-px column,
    /// plain in AIMP 5.40; repeated both ways, its top edge drew a line every 45 px).
    private func repeatAcross(_ piece: CGImage, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0, piece.width > 0 else { return }
        let width = CGFloat(piece.width)
        // Copies sit on the rect's grid (tile alignment is the rect's, not the clip's). Each copy runs to the
        // next one's start, both snapped to device pixels, so copies meet on whole pixels at a fractional
        // scale rather than leaving a seam. Snapping moves a copy's edges by up to a device pixel, so the
        // copy before the one under the clip's left edge is drawn too (it may cover a gap the snap opens),
        // and the walk stops at the first copy whose snapped start is past the clip's right edge.
        let visible = rect.intersection(context.boundingBoxOfClipPath)
        guard !visible.isNull else { return }
        let device = context.userSpaceToDeviceSpaceTransform
        func snapped(_ x: CGFloat) -> CGFloat {
            guard device.a != 0 else { return x }
            return ((x * device.a + device.tx).rounded() - device.tx) / device.a
        }
        context.saveGState()
        context.clip(to: rect)
        var start = rect.minX + ((visible.minX - rect.minX) / width).rounded(.down) * width - width
        while snapped(start) < visible.maxX {
            let left = snapped(start), right = snapped(start + width)
            if right > left {
                drawUpright(piece, in: CGRect(x: left, y: rect.minY, width: right - left, height: rect.height))
            }
            start += width
        }
        context.restoreGState()
    }

    /// `source` repeated over `rect` from its top-left: one tiled draw (a 1-px tile over a window is
    /// thousands of draws), upright, the flipped pattern running up from whole tiles below the top.
    private func tile(_ source: CGImage, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        let rows = (rect.height / CGFloat(source.height)).rounded(.up) * CGFloat(source.height)
        context.saveGState()
        context.clip(to: rect)
        context.translateBy(x: rect.minX, y: rect.minY + rows)
        context.scaleBy(x: 1, y: -1)
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height), byTiling: true)
        context.restoreGState()
    }

    private struct Sliced: Hashable, Sendable {
        let source: ObjectIdentifier
        let margins: [Int]
        let tiled: Bool
        let insideOut: Bool
        let width: Int
        let height: Int
        /// The device pixels a skin pixel: one raster at 1× and at 2× has corners of two sizes.
        let scale: CGFloat
    }

    /// Made slicings, each with its source held weakly (`AIMPDerivedImage`).
    private static let slicings = AIMPSkinCache<Sliced, AIMPDerivedImage>(limit: 64, byteLimit: 256 << 20) { $0.image?.aimpCacheBytes ?? 0 }

    /// `source` nine-sliced by `margins` into `width`×`height` device pixels, `scale` of them a skin pixel.
    private static func sliced(_ source: CGImage, margins m: AIMPSkinImage.Margins, tiled: Bool, insideOut: Bool,
                               width: Int, height: Int, scale: CGFloat) -> CGImage? {
        guard width > 0, height > 0, width * height <= 16_000_000 else { return nil }
        let key = Sliced(source: ObjectIdentifier(source), margins: [m.left, m.top, m.right, m.bottom], tiled: tiled,
                         insideOut: insideOut, width: width, height: height, scale: scale)
        return slicings.value(key, isValid: { $0.isMade(from: source) }) {
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return AIMPDerivedImage(source: source, image: nil) }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            AIMPSkinCanvas(context: context, clock: 0)
                .nineSlice(source, margins: m, tiled: tiled, insideOut: insideOut,
                           in: CGRect(x: 0, y: 0, width: CGFloat(width) / scale, height: CGFloat(height) / scale))
            return AIMPDerivedImage(source: source, image: context.makeImage())
        }.image
    }

    /// `source`'s corners unscaled, its edges and middle stretched over `rect`, or repeated when it
    /// tiles: AIMP keeps a tiled picture's margins too (Terran's 616-px window frame over its 660-px
    /// window, its right corners at the right edge, not a second left edge past a cut-off first copy).
    ///
    /// `insideOut` (a centred picture, in a rect no smaller than it): the middle keeps its size and
    /// the margins stretch over the rest, shared by their widths, the near one rounded; along a side
    /// with no margins the picture stretches whole. AIMP 5.40 draws Kvadro Dark's 4-px group header,
    /// sliced 1 and 1, as a rule the width of the header, and a 20-px test picture sliced 2 and 8 in
    /// 120 px as 22, 10 and 88.
    private func nineSlice(_ source: CGImage, margins m: AIMPSkinImage.Margins, tiled: Bool = false, insideOut: Bool = false,
                           in rect: CGRect) {
        let sw = source.width, sh = source.height
        // Margins wider or taller than the rect keep their corners unscaled, cut at its edge (as a
        // large picture's pre-sliced raster is at its bounds), not drawn over what is beside it.
        let overflows = CGFloat(m.left + m.right) > rect.width || CGFloat(m.top + m.bottom) > rect.height
        if overflows { context.saveGState(); context.clip(to: rect) }
        defer { if overflows { context.restoreGState() } }
        /// How far the near and far margins reach into `extent`.
        func bands(_ near: Int, _ far: Int, of size: Int, in extent: CGFloat) -> (CGFloat, CGFloat) {
            guard insideOut, near + far > 0 else { return (CGFloat(near), CGFloat(far)) }
            let rest = extent - CGFloat(size - near - far)
            let reach = (rest * CGFloat(near) / CGFloat(near + far)).rounded()
            return (reach, rest - reach)
        }
        let (left, right) = bands(m.left, m.right, of: sw, in: rect.width)
        let (top, bottom) = bands(m.top, m.bottom, of: sh, in: rect.height)
        let xs = [(0, m.left, rect.minX, rect.minX + left),
                  (m.left, sw - m.right, rect.minX + left, rect.maxX - right),
                  (sw - m.right, sw, rect.maxX - right, rect.maxX)]
        let ys = [(0, m.top, rect.minY, rect.minY + top),
                  (m.top, sh - m.bottom, rect.minY + top, rect.maxY - bottom),
                  (sh - m.bottom, sh, rect.maxY - bottom, rect.maxY)]
        for (sx0, sx1, dx0, dx1) in xs where sx1 > sx0 && dx1 > dx0 {
            for (sy0, sy1, dy0, dy1) in ys where sy1 > sy0 && dy1 > dy0 {
                if let piece = source.cropping(to: CGRect(x: sx0, y: sy0, width: sx1 - sx0, height: sy1 - sy0)) {
                    let into = CGRect(x: dx0, y: dy0, width: dx1 - dx0, height: dy1 - dy0)
                    if tiled { tile(piece, in: into) } else { drawStretched(piece, in: into) }
                }
            }
        }
    }

    /// Where `paint` puts `image` in `rect`: the middle at its own size for a centred picture with no
    /// margins, the whole rect for one with margins or drawn by its stretch spans.
    static func drawnRect(_ image: AIMPSkinImage, in rect: CGRect) -> CGRect {
        let frame = image.frameSize
        guard image.fill == .center, image.drawnStretch == nil, image.margins == .init(),
              rect.width >= frame.width, rect.height >= frame.height else { return rect }
        return CGRect(x: (rect.midX - frame.width / 2).rounded(.down), y: (rect.midY - frame.height / 2).rounded(.down),
                      width: frame.width, height: frame.height)
    }

    /// `piece` stretched over `rect`. A piece of one opaque colour (a panel's middle: every middle
    /// A4 Negative slices is one colour) is that colour wherever it is sampled, so the rect is filled
    /// with it: the same pixels without resampling the whole rect, which at a new size (a sizing
    /// drag: a new slicing every frame, `sliced`) was 70% of a frame.
    // ponytail: the colour is scanned per draw (a fresh CGImage crop each frame, so no identity cache):
    // up to 9 pieces of at most 4,096 px a frame. Ceiling: a profile shows it; then cache by (source, slice).
    private func drawStretched(_ piece: CGImage, in rect: CGRect) {
        guard let colour = Self.opaqueColour(of: piece) else { return drawUpright(piece, in: rect) }
        context.setFillColor(colour)
        context.fill(rect)
    }

    /// The one colour every pixel of `image` (a nine-slice piece, small) is, when it is opaque; nil
    /// when any pixel differs or shows through.
    private static func opaqueColour(of image: CGImage) -> CGColor? {
        let width = image.width, height = image.height
        guard width * height > 1, width * height <= 4_096, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        guard pixels[3] == 255, (1..<(width * height)).allSatisfy({ i in (0..<4).allSatisfy { pixels[i * 4 + $0] == pixels[$0] } }) else {
            return nil
        }
        return CGColor(colorSpace: space, components: [CGFloat(pixels[0]) / 255, CGFloat(pixels[1]) / 255, CGFloat(pixels[2]) / 255, 1])
    }

    /// An image upright in the flipped context.
    func drawUpright(_ image: CGImage, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// `rect` filled with an ARGB colour; a clear one fills nothing.
    func fill(_ rect: CGRect, argb: UInt32?) {
        guard let argb, argb >> 24 != 0 else { return }
        context.setFillColor(AIMPSkinText.color(argb))
        context.fill(rect)
    }

    /// A 1-pixel dotted rectangle on `rect`'s outermost pixels, every other pixel lit from its top
    /// left corner (Windows' focus rectangle); a clear colour draws nothing.
    func dots(around rect: CGRect, argb: UInt32) {
        guard argb >> 24 != 0, rect.width >= 1, rect.height >= 1 else { return }
        let width = Int(rect.width), height = Int(rect.height)
        // The top and bottom rows, then the left and right columns between them; one when 1 wide.
        let rows = height > 1 ? [0, height - 1] : [0], columns = width > 1 ? [0, width - 1] : [0]
        var dots: [CGRect] = []
        func dot(_ x: Int, _ y: Int) {
            if (x + y) % 2 == 0 { dots.append(CGRect(x: rect.minX + CGFloat(x), y: rect.minY + CGFloat(y), width: 1, height: 1)) }
        }
        for y in rows { for x in 0..<width { dot(x, y) } }
        for x in columns { for y in 1..<max(1, height - 1) { dot(x, y) } }
        context.setFillColor(AIMPSkinText.color(argb))
        context.fill(dots)
    }

    // MARK: Masks

    /// Clips to `mask` (a grayscale image the size of `rect`) over `rect`, inside a saved state the
    /// caller restores. A CGContext mask is upside down in this flipped context, so it is clipped
    /// through a flip and flipped back.
    func clip(to rect: CGRect, mask: CGImage) {
        context.translateBy(x: 0, y: rect.minY * 2 + rect.height)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: rect, mask: mask)
        context.translateBy(x: 0, y: rect.minY * 2 + rect.height)
        context.scaleBy(x: 1, y: -1)
    }

    /// A picture's alpha as a grayscale mask, which `clip(to:mask:)` needs (a skin's mask frame is
    /// a coloured shape on transparency).
    static func grayMask(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard let alpha = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return nil }
        alpha.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let bytes = alpha.data else { return nil }
        let data = Data(bytes: bytes, count: width * height) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Frame `frame` of `picture` filled into `size` as the picture fills, as a grayscale mask; made
    /// once per frame and size (`AIMPSkinImage.mask`).
    static func mask(_ picture: AIMPSkinImage, frame: Int, size: CGSize) -> CGImage? {
        guard AIMPSkinPolicy.isDrawable(size) else { return nil }
        return picture.mask(frame: frame, width: Int(size.width), height: Int(size.height)) {
            guard let shape = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            shape.translateBy(x: 0, y: size.height)
            shape.scaleBy(x: 1, y: -1)
            AIMPSkinCanvas(context: shape, clock: 0).paint(picture, in: CGRect(origin: .zero, size: size), frame: frame)
            return shape.makeImage().flatMap(grayMask)
        }
    }

    /// Frame `frame` of `picture` at its own size as a grayscale mask, made once (a cover display's
    /// round label, stretched over its rect by the clip).
    static func mask(_ picture: AIMPSkinImage, frame: Int) -> CGImage? {
        // Size 0 keys the frame as drawn, apart from the sizes `mask(_:frame:size:)` fills.
        picture.mask(frame: frame, width: 0, height: 0) { picture.frame(frame).flatMap(grayMask) }
    }

    // MARK: Blur

    /// What the canvas holds so far inside `pixels` (whole pixels, top-left origin), copied out of
    /// its rows rather than imaging the whole window for each pane of glass.
    func drawnSoFar(in pixels: CGRect) -> CGImage? {
        guard let base = context.data, let space = context.colorSpace else { return nil }
        let row = context.bytesPerRow, top = Int(pixels.minY), rows = Int(pixels.height)
        guard let provider = CGDataProvider(data: Data(bytes: base + top * row, count: rows * row) as CFData) else { return nil }
        return CGImage(width: context.width, height: rows, bitsPerComponent: context.bitsPerComponent, bitsPerPixel: context.bitsPerPixel,
                       bytesPerRow: row, space: space, bitmapInfo: context.bitmapInfo, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)?
            .cropping(to: CGRect(x: Int(pixels.minX), y: 0, width: Int(pixels.width), height: rows))
    }

    /// `image` blurred by an AIMP `BlurLevel` (0–100): a Gaussian blur, edges held, of
    /// `blurSigma(level:) * scale` pixels of `image`. A glass passes its device scale (`blurSigma` is
    /// then in skin pixels); a cover passes 1, so its sigma is in its own artwork pixels, the measured
    /// Soot backdrop's. Nil for no blur.
    static func blurred(_ image: CGImage, level: Double, scale: Double) -> CGImage? {
        guard level > 0 else { return nil }
        let source = CIImage(cgImage: image)
        let soft = source.clampedToExtent().applyingGaussianBlur(sigma: blurSigma(level: level) * scale).cropped(to: source.extent)
        return blurContext.createCGImage(soft, from: source.extent)
    }

    /// The Gaussian sigma, in skin pixels, of a `BlurLevel`: 3 · (level / 100)^0.57, fitted to AIMP 5.40
    /// under Wine at 1×: Himera 1.1's `BlurLevel` 6 running line (sigma 0.6, by its text's edge
    /// steepness), its `BlurLevel` 8 meter glasses (0.7) and W10's `BlurLevel` 100 glass over the cover
    /// behind its icon bar (3.0, playing a track with cover art). Levels between are the curve's.
    static func blurSigma(level: Double) -> Double { glassSigmaAt100 * pow(level / 100, glassSigmaExponent) }

    /// The two constants of `blurSigma`'s curve: its sigma at `BlurLevel` 100, and its exponent.
    private static let glassSigmaAt100 = 3.0, glassSigmaExponent = 0.57

    /// One Core Image context for every blur (making one is costly; it is safe across threads).
    static let blurContext = CIContext(options: [.cacheIntermediates: false])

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

    /// A rule through each struck-out run of `line` (`AIMPSkinText.strikeout`), drawn from `x` on
    /// `baseline`: half the x-height up, the underline's thickness, in the run's colour (AIMP 5.40
    /// strikes a flat font's style bit 8 through, a test skin's `Tahoma,…,17,8`).
    private func strike(_ line: CTLine, from x: CGFloat, baseline: CGFloat) {
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as? [NSAttributedString.Key: Any] ?? [:]
            // The attributes are CoreText's (`AIMPSkinText`), so a font is one by its type, checked before the cast.
            guard attributes[AIMPSkinText.strikeout] != nil,
                  let value = attributes[NSAttributedString.Key(kCTFontAttributeName as String)],
                  CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID() else { continue }
            let font = value as! CTFont
            var origin = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &origin)
            let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(), nil, nil, nil))
            let thickness = max(1, CTFontGetUnderlineThickness(font).rounded())
            let y = (baseline - CTFontGetXHeight(font) / 2 - thickness / 2).rounded()
            let colourValue = attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)]
            let colour = colourValue.flatMap { CFGetTypeID($0 as CFTypeRef) == CGColor.typeID ? ($0 as! CGColor) : nil }
                ?? CGColor(gray: 0, alpha: 1)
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
