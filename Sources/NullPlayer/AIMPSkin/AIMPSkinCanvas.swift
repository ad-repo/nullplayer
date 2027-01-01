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

    /// One piece of a picture along one axis: the source pixels it cuts, the span of the room it is
    /// drawn over, and whether it stretches (`paint`).
    struct Band {
        let source: Range<Int>
        let at: CGFloat
        let length: CGFloat
        let stretched: Bool
    }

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
            drawUpright(source, in: Self.drawnRect(image, in: rect))
            return
        }
        let tiled = image.fill == .tile
        let isSliced = m != .init() && m.left + m.right <= sw && m.top + m.bottom <= sh
        if tiled, !isSliced { tile(source, in: rect); return }
        // A large one is made once per picture, size and scale and drawn as made: stretching its
        // middle again every frame cost M5 (a 58-px shadow and a 30-px panel over its window, at 2×)
        // most of its 42 ms a frame, and CYBERWAVE's plain pictures most of its 15 ms (#1295).
        // A sliced raster keeps CoreGraphics' default quality, as it always has; a plain one is
        // resampled at the caller's quality, as the direct draw it replaces used.
        let device = context.userSpaceToDeviceSpaceTransform
        let scale = (device.a * device.a + device.b * device.b).squareRoot()
        let width = Int((rect.width * scale).rounded()), height = Int((rect.height * scale).rounded())
        if rect.width * rect.height > 4_096, scale > 0, isSliced || width != sw || height != sh,
           let made = Self.resampled(source, margins: isSliced ? m : nil, tiled: tiled, insideOut: centred, width: width, height: height,
                                     scale: scale, quality: isSliced ? .default : context.interpolationQuality) {
            drawUpright(made, in: rect)
            return
        }
        guard isSliced else { drawUpright(source, in: rect); return }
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
        let pieces: [(source: Range<Int>, size: CGFloat, stretched: Bool)] = [
            (Self.span(0, l.lowerBound), CGFloat(l.lowerBound), false),
            (l, CGFloat(l.count) + toLeft, true),
            (Self.span(l.upperBound, r.lowerBound), CGFloat(r.lowerBound - l.upperBound), false),
            (r, CGFloat(r.count) + extra - toLeft, true),
            (Self.span(r.upperBound, length), CGFloat(length - r.upperBound), false),
        ]
        // Pieces longer than the rect are cut at its edge, not drawn over what is beside it: the
        // fixed ones, or a stretched span shrunk below nothing while the other still draws.
        let overflows = pieces.reduce(0) { $0 + max($1.size, 0) } > room
        let along = down ? bands(pieces, from: rect.minY, room: room, device: deviceY)
                         : bands(pieces, from: rect.minX, room: room, device: deviceX)
        let across = [Band(source: 0..<(down ? source.width : source.height), at: down ? rect.minX : rect.minY,
                           length: down ? rect.width : rect.height, stretched: false)]
        drawGrid(source, down ? across : along, down ? along : across, clip: overflows ? rect : nil) { piece, slot, x, _ in
            // Only the stretched spans repeat, and only across the columns: down the rows they stretch.
            if tiles, !down, x.stretched { repeatAcross(piece, in: slot) } else { drawUpright(piece, in: slot) }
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

    private struct Stretched: Hashable, Sendable {
        let source: ObjectIdentifier
        /// Nil for a plain picture, stretched whole.
        let margins: AIMPSkinImage.Margins?
        let tiled: Bool
        let insideOut: Bool
        let width: Int
        let height: Int
        /// The device pixels a skin pixel: one raster at 1× and at 2× has corners of two sizes.
        let scale: CGFloat
        let quality: CGInterpolationQuality.RawValue
    }

    /// Made pictures, each with its source held weakly (`AIMPDerivedImage`), kept within `byteLimit`.
    // 512 entries: CyberLink PowerPlayer's 411 frames of animated pictures over 4,096 px, drawn at 2× in one cycle, all
    // missed at 64 (~500 µs a draw, against 305 µs drawn direct) and hit at 512 (130–200 µs), within the byte limit.
    private static let stretchings = AIMPSkinCache<Stretched, AIMPDerivedImage>(limit: 512, byteLimit: 256 << 20) { $0.image?.aimpCacheBytes ?? 0 }

    /// `source` nine-sliced by `margins`, or stretched whole without them, into `width`×`height` device pixels,
    /// `scale` of them a skin pixel, resampled at `quality`. Internal for the tests.
    static func resampled(_ source: CGImage, margins m: AIMPSkinImage.Margins?, tiled: Bool, insideOut: Bool,
                          width: Int, height: Int, scale: CGFloat, quality: CGInterpolationQuality) -> CGImage? {
        guard width > 0, height > 0, width * height <= 16_000_000 else { return nil }
        let key = Stretched(source: ObjectIdentifier(source), margins: m, tiled: tiled,
                            insideOut: insideOut, width: width, height: height, scale: scale, quality: quality.rawValue)
        return stretchings.value(key, isValid: { $0.isMade(from: source) }) {
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return AIMPDerivedImage(source: source, image: nil) }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            context.interpolationQuality = quality
            let canvas = AIMPSkinCanvas(context: context, clock: 0)
            let rect = CGRect(x: 0, y: 0, width: CGFloat(width) / scale, height: CGFloat(height) / scale)
            if let m { canvas.nineSlice(source, margins: m, tiled: tiled, insideOut: insideOut, in: rect) } else { canvas.drawUpright(source, in: rect) }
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
        /// How far the near and far margins reach into `extent`.
        func reach(_ near: Int, _ far: Int, of size: Int, in extent: CGFloat) -> (CGFloat, CGFloat) {
            guard insideOut, near + far > 0 else { return (CGFloat(near), CGFloat(far)) }
            let rest = extent - CGFloat(size - near - far)
            let margin = (rest * CGFloat(near) / CGFloat(near + far)).rounded()
            return (margin, rest - margin)
        }
        let (left, right) = reach(m.left, m.right, of: sw, in: rect.width)
        let (top, bottom) = reach(m.top, m.bottom, of: sh, in: rect.height)
        let xs = sliceBands(Self.span(0, m.left), Self.span(m.left, sw - m.right), Self.span(sw - m.right, sw),
                            near: left, far: right, from: rect.minX, room: rect.width)
        let ys = sliceBands(Self.span(0, m.top), Self.span(m.top, sh - m.bottom), Self.span(sh - m.bottom, sh),
                            near: top, far: bottom, from: rect.minY, room: rect.height)
        // Margins wider or taller than the rect keep their corners unscaled, cut at its edge (as a
        // large picture's pre-sliced raster is at its bounds), not drawn over what is beside it.
        let overflows = CGFloat(m.left + m.right) > rect.width || CGFloat(m.top + m.bottom) > rect.height
        drawGrid(source, xs, ys, clip: overflows ? rect : nil) { piece, slot, _, _ in
            if tiled { tile(piece, in: slot) } else { drawStretched(piece, in: slot) }
        }
    }

    /// One nine-slice axis: the near margin from `start`, the middle up to where the far margin starts,
    /// and the far margin against the room's end (a margin is placed from the far edge, so it keeps its
    /// size even where the near margin and the middle overrun the room). No edge snaps: a nine-slice keeps
    /// the edges it has always drawn, since snapping them moved 249 corpus renders with no AIMP 5.40
    /// evidence either way. Empty sources and non-positive sizes are left out.
    private func sliceBands(_ near: Range<Int>, _ middle: Range<Int>, _ far: Range<Int>,
                            near nearSize: CGFloat, far farSize: CGFloat, from start: CGFloat, room: CGFloat) -> [Band] {
        let nearEnd = start + nearSize
        let farStart = start + room - farSize
        let middleSize = room - nearSize - farSize
        var bands: [Band] = []
        if nearSize > 0, !near.isEmpty {
            bands.append(Band(source: near, at: start, length: nearEnd - start, stretched: false))
        }
        let middleFrom = nearSize > 0 ? nearEnd : start
        if middleSize > 0, !middle.isEmpty, farStart > middleFrom {
            bands.append(Band(source: middle, at: middleFrom, length: farStart - middleFrom, stretched: false))
        }
        if farSize > 0, !far.isEmpty {
            bands.append(Band(source: far, at: farStart, length: start + room - farStart, stretched: false))
        }
        return bands
    }

    /// `pieces` laid along one axis from `start` over `room`, each piece's source the range it cuts
    /// and its size the room it takes (a non-positive size takes none). Each edge falls on a whole
    /// device pixel (`device`: the axis's scale and offset in device pixels); one that would round
    /// past the room's end stays where it falls, and the last piece ends where the room does. Pieces
    /// with nothing to draw are left out.
    private func bands(_ pieces: [(source: Range<Int>, size: CGFloat, stretched: Bool)], from start: CGFloat, room: CGFloat,
                       device: (scale: CGFloat, offset: CGFloat)) -> [Band] {
        let last = pieces.lastIndex { $0.size > 0 && !$0.source.isEmpty }
        func snapped(_ v: CGFloat) -> CGFloat {
            guard device.scale != 0 else { return v.rounded() }
            let whole = ((v * device.scale + device.offset).rounded() - device.offset) / device.scale
            return whole > start + room ? v : whole
        }
        var at = start, end = start
        var bands: [Band] = []
        for (i, piece) in pieces.enumerated() where piece.size > 0 {
            end += piece.size
            let next = i == last ? end : snapped(end)
            if !piece.source.isEmpty, next > at {
                bands.append(Band(source: piece.source, at: at, length: next - at, stretched: piece.stretched))
            }
            at = next
        }
        return bands
    }

    /// `source` cut into the pieces on the grid `xs` by `ys` and drawn by `body` into each one's slot,
    /// with the two bands it came from; `clip` cuts the drawing at a rect (the room, when the pieces overflow it).
    private func drawGrid(_ source: CGImage, _ xs: [Band], _ ys: [Band], clip: CGRect?,
                          _ body: (CGImage, CGRect, Band, Band) -> Void) {
        if let clip { context.saveGState(); context.clip(to: clip) }
        defer { if clip != nil { context.restoreGState() } }
        for x in xs {
            for y in ys {
                guard let piece = source.cropping(to: CGRect(x: x.source.lowerBound, y: y.source.lowerBound,
                                                             width: x.source.count, height: y.source.count)) else { continue }
                body(piece, CGRect(x: x.at, y: y.at, width: x.length, height: y.length), x, y)
            }
        }
    }

    /// The device scale and offset of each axis: `context`'s transform, across (x) and down (y).
    private var deviceX: (scale: CGFloat, offset: CGFloat) { let t = context.userSpaceToDeviceSpaceTransform; return (t.a, t.tx) }
    private var deviceY: (scale: CGFloat, offset: CGFloat) { let t = context.userSpaceToDeviceSpaceTransform; return (t.d, t.ty) }

    /// `lower..<upper`, empty where `upper` is not past `lower` (a span that a picture's margins leave none of).
    private static func span(_ lower: Int, _ upper: Int) -> Range<Int> { lower..<max(lower, upper) }

    /// Where `paint` puts `image` in `rect`: the middle at its own size for a centred picture with no
    /// margins (its own width down the whole rect for one that `stretchesDownWhole`), the whole rect for
    /// one with margins or drawn by its stretch spans.
    static func drawnRect(_ image: AIMPSkinImage, in rect: CGRect) -> CGRect {
        let frame = image.frameSize
        guard image.fill == .center, image.drawnStretch == nil, image.margins == .init(),
              rect.width >= frame.width, rect.height >= frame.height else { return rect }
        if image.stretchesDownWhole { return CGRect(x: rect.minX, y: rect.minY, width: frame.width, height: rect.height) }
        return CGRect(x: (rect.midX - frame.width / 2).rounded(.down), y: (rect.midY - frame.height / 2).rounded(.down),
                      width: frame.width, height: frame.height)
    }

    /// `piece` stretched over `rect`. A piece of one opaque colour (a panel's middle: every middle
    /// A4 Negative slices is one colour) is that colour wherever it is sampled, so the rect is filled
    /// with it: the same pixels without resampling the whole rect, which at a new size (a sizing
    /// drag: a new slicing every frame, `resampled`) was 70% of a frame.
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
}
