import CoreGraphics
import Foundation

/// A skin picture: premultiplied BGRA pixels, cut into state frames, with nine-slice margins. Read
/// from its header as the skin loads; the pixels decode when it is first drawn, within the skin's
/// `AIMPSkinPixelBudget`.
///
/// `ACLIMG32` (`.img` entries): chunks after a 16-byte header, each `{ tag, u32 size, data }`:
/// - `bits` u32 format (3), width, height, pixels; `bitz` (`.acs5`) the same with a u32 packed size
///   and zlib pixels;
/// - `layt` u8 orientation (1 stacked), u32 frame count, 4 × u32 nine-slice margins
///   (left, top, right, bottom), 4 × i32 content margins (where a caption goes), then as
///   `ASEIMG32`'s: u8 how it fills and the two stretched columns (`stretchColumns`), or rows
///   where they fit down a frame and not across it (`stretchRows`);
/// - `draw` u32 flags (bit 1: no stretch columns), then u8 how it fills a larger rect (`fill`).
/// An image with no pixel chunk is a solid fill AIMP stores as a colour: it has no pixels.
///
/// `.acs3` skins store `ASEIMG32` instead: a 70-byte header (u32 version, u32 pixel bytes, u32 frame
/// count at 18, u8 stacked at 27, 4 × u32 nine-slice margins at 28, u8 how it fills at 44, the two
/// stretched columns at 45, u32 width and height at 62), the same premultiplied BGRA pixels, then
/// a byte per frame.
struct AIMPSkinImage: Sendable {
    struct Margins: Equatable, Sendable {
        var left = 0, top = 0, right = 0, bottom = 0

        /// `rect` with these taken off its sides.
        func inset(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX + CGFloat(left), y: rect.minY + CGFloat(top),
                   width: rect.width - CGFloat(left + right), height: rect.height - CGFloat(top + bottom))
        }
    }

    /// How a frame fills a rect bigger than itself, from the `draw` chunk's last byte.
    enum Fill: UInt8, Sendable {
        /// Nine-sliced by `margins` (0).
        case stretch = 0
        /// Repeated (1: Soot's noise grain).
        case tile = 1
        /// At its own size in the middle (2: glyphs on flat keys, Soot's 50-px play icon on its
        /// 240-px key); with margins, nine-sliced the other way round: the middle keeps its size and
        /// the margins stretch (`AIMPSkinCanvas.paint`).
        case center = 2

        /// The fill a picture's byte names: `ACLIMG32`'s `draw` byte, or an `.acs3` picture's at 44
        /// (`reference/format.md`). AIMP 5.40's conversion copies `ASEIMG32`'s and lowers AIMP 3.0's
        /// `MySknImg`'s by one (2 tiles: Crysis 2 Nanosuite's hex wallpaper; 3 centres). An unknown
        /// byte stretches.
        init(byte: UInt8, acs3 tag: ACS3Tag? = nil) {
            switch tag {
            case nil, .aseimg32: self = Fill(rawValue: byte) ?? .stretch
            case .mySknImg: self = byte >= 2 ? Fill(rawValue: byte - 1) ?? .stretch : .stretch
            }
        }

        /// The two `.acs3` picture headers, which number their fills differently.
        enum ACS3Tag { case aseimg32, mySknImg }
    }

    /// Two columns that take a wider rect's extra width between them, half each, while the rest
    /// keeps its size (read down a frame, two rows that take a taller rect's extra height) (Vega
    /// AIO's transport panel: its round key stays round and centred as the window widens;
    /// RealPlayer 11's bottom panel keeps its play and record slots). One of no
    /// width takes none of it: the other takes it all (Kibtech skin AIO's 20-px top panel, columns
    /// 10–19 and 20–20, fills its bar in AIMP 5.40).
    struct StretchColumns: Equatable, Sendable {
        let left: Range<Int>
        let right: Range<Int>

        /// The two, in either order, when at least one has some width and they do not overlap.
        init?(_ a: (x: Int, width: Int), _ b: (x: Int, width: Int)) {
            let (l, r) = a.x <= b.x ? (a, b) : (b, a)
            guard l.x >= 0, l.width >= 0, r.width >= 0, l.width + r.width > 0, l.x + l.width <= r.x else { return nil }
            left = l.x..<(l.x + l.width)
            right = r.x..<(r.x + r.width)
        }
    }

    /// How a picture is cut into frames and stretched: what each format's header says (`ASEIMG32`'s,
    /// `ACLIMG32`'s `layt` and `draw`), or `main.ini` for a Windows bitmap (AIMP 3.0's BMPs, AIMP 2's).
    struct Layout: Equatable, Sendable {
        var frames = 1
        var stacked = false
        var margins = Margins()
        /// Where a caption starts (`ACLIMG32`).
        var contentMargins = Margins()
        var fill = Fill.stretch
        var columns: StretchColumns?
        /// `ACLIMG32` whose `layt` lays it out by its columns and whose `draw` tiles (`tilesSpans`).
        var tilesSpans = false
    }

    let fill: Fill
    let width: Int
    let height: Int
    let frameCount: Int
    let stacked: Bool
    let margins: Margins
    let contentMargins: Margins
    /// None when the columns do not fit across a frame. They are drawn over the picture's nine-slice
    /// margins and its fill, as AIMP 5.40 draws them (`ACLIMG32` test pictures with margins and
    /// columns, drawn 0 or 2, stretch by their columns and plainly down the rect).
    let stretchColumns: StretchColumns?
    /// The same two spans read down a frame, where they fit its height and not its width: a tall
    /// bar's stretched rows (CyberLink PowerPlayer's 20×52 scroll track, rows 11–41, runs the length
    /// of its 303-px playlist in AIMP 5.40, its draw byte's "centred" notwithstanding), or a strip's
    /// tall frames' (WMP 12 BS's four 108×200 `Button53` frames, rows 1–22 and 174–200: AIMP 5.40
    /// draws its hover glyph its own size in a 634-px key). At most one of `stretchColumns` and
    /// `stretchRows` is set: columns fit across a frame, rows do not. Only a picture that names no
    /// margins has rows; one that does is stretched whole (`margins`, read as none where spans are
    /// on), though AIMP 5.40 stretches a centred one only down its rect (backlog row 118).
    let stretchRows: StretchColumns?
    /// Its columns repeat their pixels across their room rather than stretch: an `ACLIMG32` picture
    /// whose `layt` fill stretches and whose `draw` fill tiles, as AIMP 5.40 draws a synthetic one
    /// (row 115) and GPbasic's `MainClient.Texture` is written, or a tiled `.acs3` one (Trident 4's
    /// dots). Rows down a tall bar still stretch (Fantasy-2's playlist column, plain in AIMP 5.40).
    let tilesSpans: Bool
    /// The pixels; nil for a solid fill or AIMP 3.0's 0×0 placeholder (it keeps one for every object).
    private let pixels: AIMPSkinPixels?
    /// An ARGB colour the frames are multiplied by (`tinted`): a texture resource's coloration.
    private(set) var tint: UInt32? = nil

    /// Whether the picture draws anything.
    var hasPixels: Bool { pixels != nil }

    /// Nothing drawn in its first frame, however many it has: aero_style's `Spectrum`, all key
    /// colour. Decodes the picture the first time it is asked.
    var firstFrameDrawsNothing: Bool { pixels?.flags()?.firstFrameDrawsNothing == true }
    /// Nothing drawn in the first of several frames: an invisible hit area whose later frames are
    /// its mask (Technics SL-1200's `Navigator`), not states to show.
    var firstFrameBlank: Bool { frameCount > 1 && pixels?.flags()?.firstFrameBlank == true }
    /// The last of several frames is one flat colour where drawn: a hit mask, not a state (Denon
    /// DR-F8's DSP and MENU share a knob, each key's mask its half).
    var lastFrameFlat: Bool { frameCount > 1 && pixels?.flags()?.lastFrameFlat == true }
    var lastFrameGrey: Bool { frameCount > 1 && pixels?.flags()?.lastFrameGrey == true }
    /// Nothing drawn in the last of several frames: no hit mask (M5's radio dots and switches).
    var lastFrameBlank: Bool { frameCount > 1 && pixels?.flags()?.lastFrameBlank == true }
    /// Nothing drawn in the third of three or more frames, a key's pressed one: a key that never
    /// shows anything as it is used (RealPlayer 10's A-B key over its transport row).
    var pressedFrameBlank: Bool { frameCount > 2 && pixels?.flags()?.pressedFrameBlank == true }

    /// Masks made from the picture's frames, by frame and size (`AIMPSkinPainter.clipToMask`): made
    /// once, not every frame for every masked key (A4 has dozens). The picture's own, not the
    /// skin's: a mask is cut from its frames, and goes with it. A window being sized makes a mask
    /// per size; the newest few are what draws. Held to 32 MiB of masks, as the hit masks are
    /// (`AIMPAlphaMask`): each is a full-size grey picture, and a control may be thousands of pixels a side.
    private let masks = AIMPSkinCache<MaskKey, CGImage?>(limit: 32, byteLimit: 32 << 20) { $0?.aimpCacheBytes ?? 0 }

    private struct MaskKey: Hashable, Sendable {
        let frame: Int, width: Int, height: Int
    }

    /// Frame `frame`'s mask at `width`×`height`, as `make` draws it, made once.
    func mask(frame: Int, width: Int, height: Int, making make: () -> CGImage?) -> CGImage? {
        masks.value(MaskKey(frame: frame, width: width, height: height), making: make)
    }

    /// The first run of lit rows of frame 0, cut by `cut` once per tint: a `PeakLimits` marker, drawn every frame.
    private let firstLitCells = AIMPSkinCache<Int, CGImage?>(limit: 8, byteLimit: 4 << 20) { $0?.aimpCacheBytes ?? 0 }

    func firstLitCell(_ cut: (CGImage) -> CGImage?) -> CGImage? {
        firstLitCells.value(tint.map(Int.init) ?? -1) { frame(0).flatMap(cut) }
    }

    var frameSize: CGSize {
        stacked ? CGSize(width: width, height: height / frameCount)
            : CGSize(width: width / frameCount, height: height)
    }

    /// The spans a frame is drawn stretched by (`AIMPSkinCanvas.paint`), and whether they run down
    /// it (rows): columns across any frame, rows only where a frame is the picture's whole height.
    var drawnStretch: (spans: StretchColumns, down: Bool)? {
        let frame = frameSize
        if let stretchColumns { return (stretchColumns, false) }
        if let stretchRows, Int(frame.height) == height { return (stretchRows, true) }
        return nil
    }

    /// One state's frame as the skin stores it, whatever the skin colour: a selector's mask, whose
    /// grey is a position (`AIMPAlphaMask.grey`).
    func untintedFrame(_ index: Int) -> CGImage? { pixels?.frame(index) }

    /// One state's frame, clamped to the last; tinted when the picture is.
    func frame(_ index: Int) -> CGImage? {
        guard let source = pixels?.frame(index) else { return nil }
        guard let tint else { return source }
        return Self.tintings.value(Tinting(source: ObjectIdentifier(source), tint: tint), isValid: { $0.isMade(from: source) }) {
            AIMPDerivedImage(source: source, image: Self.colored(source, as: tint))
        }.image
    }

    /// The picture with its frames in `argb`'s colour, their own alpha kept (AIMP's coloration,
    /// `ColorMode` 0: M5's near-white panels in its theme's `Skin.Color.Content.Bottom+`, light or
    /// dark; Soot's black separator and search box drawn (238, 238, 238) and light grey in its light
    /// scheme by AIMP 5.40, where multiplying left them black).
    func tinted(_ argb: UInt32) -> AIMPSkinImage {
        var image = self
        image.tint = argb
        return image
    }

    private struct Tinting: Hashable, Sendable {
        let source: ObjectIdentifier
        let tint: UInt32
    }

    /// Tinted frames, by frame and colour, shared by every picture: a theme's few colours over a
    /// skin's panels. Held to 128 MiB of tinted output; each holds its source frame weakly
    /// (`AIMPDerivedImage`), so the strip that frame shares is the pixel budget's to let go.
    private static let tintings = AIMPSkinCache<Tinting, AIMPDerivedImage>(limit: 256, byteLimit: 128 << 20) {
        $0.image?.aimpCacheBytes ?? 0
    }

    private static func colored(_ source: CGImage, as argb: UInt32) -> CGImage? {
        let width = source.width, height = source.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let factors = [UInt32(argb >> 16 & 0xFF), UInt32(argb >> 8 & 0xFF), UInt32(argb & 0xFF)]
        // Premultiplied: each channel is the colour's at the pixel's alpha.
        for pixel in 0..<(width * height) {
            let alpha = UInt32(bytes[pixel * 4 + 3])
            for channel in 0..<3 { bytes[pixel * 4 + channel] = UInt8(factors[channel] * alpha / 255) }
        }
        return context.makeImage()
    }

    /// The one initializer every format ends in: the picture's size, how it is cut and stretched,
    /// and where its pixels come from (none for a solid fill or a placeholder).
    private init(width: Int, height: Int, layout: Layout, source: AIMPSkinPixels.Source?) {
        self.width = width
        self.height = height
        frameCount = max(1, layout.frames)
        stacked = layout.stacked
        // Stretch spans, where on, take the place of the margins: drawn across a frame where they fit
        // it, down it where they fit only its height and it names no margins, else the whole picture
        // stretches (AIMP 5.40, a synthetic 12×60 picture with 5-px margins top and bottom and spans
        // at 20 and 40: every part grown alike, margins and spans).
        margins = layout.columns == nil ? layout.margins : Margins()
        contentMargins = layout.contentMargins
        fill = layout.fill
        // Frames side by side each take the columns (AIMP 5.40 stretches a two-frame strip's first
        // frame by them).
        let frameWidth = layout.stacked ? width : width / max(1, layout.frames)
        stretchColumns = layout.columns.flatMap { $0.right.upperBound <= frameWidth ? $0 : nil }
        stretchRows = layout.margins == Margins()
            ? layout.columns.flatMap { $0.right.upperBound > frameWidth && $0.right.upperBound <= height ? $0 : nil } : nil
        tilesSpans = layout.tilesSpans
        pixels = source.map { AIMPSkinPixels(width: width, height: height, frameCount: max(1, layout.frames), stacked: layout.stacked, source: $0) }
    }

    /// Where text starts in from the left: the picture's left content margin, at least `minimum`.
    func textIndent(minimum: CGFloat) -> CGFloat { max(minimum, CGFloat(contentMargins.left)) }

    /// An `ACLIMG32` or `ASEIMG32` picture from its entry's bytes, read again from `source` when it
    /// is drawn.
    init(_ data: Data, name: String, budget: AIMPSkinPixelBudget, source: @escaping () throws -> Data) throws {
        let header = Self.isASE(data) ? try Self.ase(data, name: name) : try Self.acl(data, name: name)
        let decode = header.pixels
        self.init(width: header.width, height: header.height, layout: header.layout,
                  source: decode.map { decode in AIMPSkinPixels.Source(budget: budget) { try decode(source()) } })
    }

    /// A Windows bitmap (AIMP 3.0's BMP skins, AIMP 2's), laid out as its `main.ini` says.
    init(bitmap data: Data, name: String, layout: Layout, budget: AIMPSkinPixelBudget, source: @escaping () throws -> Data) throws {
        let header = try AIMPSkinBitmap.header(data, name: name)
        self.init(width: header.width, height: header.height, layout: layout,
                  source: AIMPSkinPixels.Source(budget: budget) { try AIMPSkinBitmap.pixels(source(), name: name) })
    }

    /// The same picture cut and stretched as `layout` says (AIMP 2's, once its `main.ini` is read).
    func laidOut(_ layout: Layout) -> AIMPSkinImage {
        guard let pixels else { return self }
        return AIMPSkinImage(width: width, height: height, layout: layout, source: pixels.source)
    }

    /// Frame `index` of `frames` stacked ones, as a picture of its own.
    func stackedFrame(_ index: Int, of frames: Int) -> AIMPSkinImage? {
        guard let pixels, frames > 0, height % frames == 0 else { return nil }
        let rows = height / frames
        return AIMPSkinImage(width: width, height: rows, layout: Layout(),
                             source: pixels.source.rows((index * rows)..<((index + 1) * rows), width: width))
    }

    /// Pictures each below the last, as the frames of one, at the first one's size; nil when a later
    /// one is larger, or the strip would pass `AIMPSkinPolicy.decodedPixels` (the caller keeps the
    /// first: an AIMP 2 slider's plain track).
    static func stacking(_ images: [AIMPSkinImage]) -> AIMPSkinImage? {
        let parts = images.compactMap(\.pixels)
        // A later picture smaller than the first sits at its top-left (Hameleon's lit tracks are a
        // pixel short of their tracks); a larger one does not stack.
        // Nor does one past the decoded-pixel limit, which each part alone was checked against.
        guard let first = parts.first, parts.count == images.count,
              parts.allSatisfy({ $0.width <= first.width && $0.height <= first.height }),
              first.width * first.height * parts.count <= AIMPSkinPolicy.decodedPixels,
              let source = AIMPSkinPixels.Source.stacking(parts.map {
                  $0.width == first.width && $0.height == first.height ? $0.source
                      : $0.source.padded(width: $0.width, height: $0.height, toWidth: first.width, toHeight: first.height)
              }, length: first.width * first.height * 4) else { return nil }
        return AIMPSkinImage(width: first.width, height: first.height * parts.count,
                             layout: Layout(frames: parts.count, stacked: true), source: source)
    }

    // MARK: - Formats

    /// What a format's header gives: the size, the layout, and how the pixels are cut from the
    /// entry's bytes (nil when it has none).
    private struct Header {
        let width: Int
        let height: Int
        let layout: Layout
        let pixels: ((Data) throws -> Data)?
    }

    /// `ASEIMG32`, or AIMP 3.0's `MySknImg` (Vega AIO), the same layout.
    private static func isASE(_ data: Data) -> Bool {
        data.prefix(8) == Data("ASEIMG32".utf8) || data.prefix(8) == Data("MySknImg".utf8)
    }

    /// `ACLIMG32`: chunks after a 16-byte header.
    private static func acl(_ data: Data, name: String) throws -> Header {
        let chunks = try chunks(data, name: name)
        var width = 0, height = 0
        // The size is read from the chunk the pixels are (`pixelChunk`), so the two always agree.
        let (pixelChunk, packed) = Self.pixelChunk(chunks)
        if let pixels = pixelChunk, pixels.end >= 12 {
            width = try pixels.u32(at: 4)
            height = try pixels.u32(at: 8)
        }
        let bytes = try pixelBytes(width, height, name: name)
        if let raw = pixelChunk, !packed, raw.end - 12 < bytes {
            throw AIMPSkinFinding(.entryUnreadable, "\(name) has \(raw.end - 12) bytes for \(width)×\(height).")
        }
        var layout = Layout()
        if let draw = chunks["draw"], draw.end >= 5 { layout.fill = Fill(byte: try draw.u8(at: 4)) }
        if let layt = chunks["layt"] {
            layout.stacked = try layt.end >= 1 && layt.u8(at: 0) == 1
            if layt.end >= 5 { layout.frames = max(1, try layt.u32(at: 1)) }
            if layt.end >= 21 { layout.margins = try margins(layt, at: 5) }
            if layt.end >= 37 { layout.contentMargins = try margins(layt, at: 21, signed: true) }
            // Columns given are the ones that stretch, the fill byte at 37 "as is" too (RealPlayer
            // 11's bottom panel names its two), whatever it says unless `draw`'s tiles as well: AIMP
            // 5.40 tiles a picture both name tiled whole, its columns and margins unused (a synthetic
            // skin's, row 115); J.R Black on Black's scroll bar, tiled here and centred in `draw`,
            // keeps its columns. Not where `draw`'s flags have bit 1 (2 or 3): AIMP keeps such a
            // picture's margins and tiles only its middle (the same synthetic picture, flags 3).
            let laytFill: UInt8? = try layt.end >= 38 ? layt.u8(at: 37) : nil
            let columnsOff = try chunks["draw"].map { try $0.end >= 4 && $0.u32(at: 0) & 2 != 0 } ?? false
            let tilesWhole = laytFill == Fill.tile.rawValue && layout.fill == .tile && !columnsOff
            if layt.end >= 54, !tilesWhole { layout.columns = try columns(layt, at: 38) }
            if tilesWhole { layout.margins = .init() }
            layout.tilesSpans = laytFill == Fill.stretch.rawValue && layout.fill == .tile
        }
        // Bit 1 of `draw`'s first word (2 or 3, in some `.acs4` skins) turns the columns off, and the
        // picture fills by its margins and fill alone: AIMP 5.40 frames Terran's windows with a
        // 616-px picture sliced 248 and 247 that also names columns 236–260 and 261–261.
        if let draw = chunks["draw"], draw.end >= 4, try draw.u32(at: 0) & 2 != 0 { layout.columns = nil }
        let pixels: ((Data) throws -> Data)? = width > 0 && height > 0 ? { try aclPixels($0, name: name) } : nil
        return Header(width: width, height: height, layout: layout, pixels: pixels)
    }

    /// The pixels of an `ACLIMG32`'s `bits` chunk, or its `bitz` (a u32 packed size, then zlib).
    private static func aclPixels(_ data: Data, name: String) throws -> Data {
        let chunks = try chunks(data, name: name)
        switch Self.pixelChunk(chunks) {
        case (let packed?, true):
            let bytes = try pixelBytes(try packed.u32(at: 4), try packed.u32(at: 8), name: name)
            return try AIMPSkinZlib.inflate(packed.data.dropFirst(16), expected: bytes, name: name)
        case (let raw?, false) where raw.end >= 12:
            return raw.data.dropFirst(12)
        default:
            throw AIMPSkinFinding(.entryUnreadable, "\(name) has no pixels.")
        }
    }

    /// The chunk an `ACLIMG32`'s pixels are read from: a `bitz` long enough for its packed size
    /// (packed), else `bits` (raw).
    private static func pixelChunk(_ chunks: [String: AIMPSkinBytes]) -> (chunk: AIMPSkinBytes?, packed: Bool) {
        if let packed = chunks["bitz"], packed.end >= 16 { return (packed, true) }
        return (chunks["bits"], false)
    }

    /// `ASEIMG32` or `MySknImg`: a 70-byte header, then the pixels.
    private static func ase(_ data: Data, name: String) throws -> Header {
        let header = AIMPSkinBytes(data, code: .entryUnreadable)
        guard header.end >= 70 else { throw AIMPSkinFinding(.entryUnreadable, "\(name) has a short ASEIMG32 header.") }
        let width = try header.u32(at: 62), height = try header.u32(at: 66)
        var layout = Layout(frames: max(1, try header.u32(at: 18)), stacked: try header.u8(at: 27) == 1, margins: try margins(header, at: 28))
        // The conversion keeps the columns whatever the fill, and AIMP 5.40 draws them so.
        layout.fill = Fill(byte: try header.u8(at: 44), acs3: data.prefix(8) == Data("MySknImg".utf8) ? .mySknImg : .aseimg32)
        layout.columns = try columns(header, at: 45)
        // One fill byte names both: a tiled picture's spans repeat (Trident 4's row of dots).
        layout.tilesSpans = layout.fill == .tile
        // A 0×0 picture: AIMP 3.0 keeps one for every object, drawn or not.
        guard width > 0 || height > 0 else { return Header(width: 0, height: 0, layout: layout, pixels: nil) }
        // The header is 70 bytes (checked above), so the pixels are what follows it: added to 70, a
        // lying size near `Int.max` would overflow.
        guard width > 0, height > 0, data.count - 70 >= (try pixelBytes(width, height, name: name)) else {
            throw AIMPSkinFinding(.entryUnreadable, "\(name) has \(data.count - 70) bytes for \(width)×\(height).")
        }
        return Header(width: width, height: height, layout: layout, pixels: { $0.dropFirst(70) })
    }

    /// `ACLIMG32`'s chunks `{ tag, u32 size, data }` after its 16-byte header, by tag, each a
    /// cursor over its own bytes.
    /// The chunks an image's layout and pixels are read from.
    private static let chunkTags: Set<String> = ["bitz", "bits", "draw", "layt"]

    private static func chunks(_ data: Data, name: String) throws -> [String: AIMPSkinBytes] {
        guard data.count >= 16, data.prefix(8) == Data("ACLIMG32".utf8) else {
            throw AIMPSkinFinding(.entryUnreadable, "\(name) is not an ACLIMG32 image.")
        }
        var reader = AIMPSkinBytes(data, code: .entryUnreadable)
        reader.offset = 16
        var chunks: [String: AIMPSkinBytes] = [:]
        while reader.remaining >= 8 {
            let tag = try reader.ascii(4)
            let size = try reader.u32()
            guard size <= reader.remaining else {
                throw AIMPSkinFinding(.entryUnreadable, "\(name): chunk \(tag) runs past the image.")
            }
            let range = try reader.skip(size)
            // Only the chunks read here are kept, as slices of the entry (a header read copies no pixels).
            guard Self.chunkTags.contains(tag) else { continue }
            chunks[tag] = AIMPSkinBytes(data[(data.startIndex + range.lowerBound)..<(data.startIndex + range.upperBound)],
                                        code: .entryUnreadable)
        }
        return chunks
    }

    /// `width × height` BGRA pixels' bytes; a size no picture can have (the header lies) is a finding.
    private static func pixelBytes(_ width: Int, _ height: Int, name: String) throws -> Int {
        let (pixels, over) = width.multipliedReportingOverflow(by: height)
        guard !over, pixels <= Int.max / 4 else { throw AIMPSkinFinding(.entryUnreadable, "\(name) claims \(width)×\(height) pixels.") }
        return pixels * 4
    }

    /// Four margins, `left, top, right, bottom`; content margins are `signed` (FLAT DARK's text keys
    /// write -1 above and 1 below, AIMP's caption a pixel high).
    private static func margins(_ bytes: AIMPSkinBytes, at: Int, signed: Bool = false) throws -> Margins {
        let read = signed ? bytes.i32 : bytes.u32
        return Margins(left: try read(at), top: try read(at + 4), right: try read(at + 8), bottom: try read(at + 12))
    }

    /// Two columns as four u32s, `x, width, x, width`.
    private static func columns(_ bytes: AIMPSkinBytes, at: Int) throws -> StretchColumns? {
        StretchColumns((try bytes.u32(at: at), try bytes.u32(at: at + 4)), (try bytes.u32(at: at + 8), try bytes.u32(at: at + 12)))
    }
}
