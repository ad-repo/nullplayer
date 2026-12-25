import CoreGraphics
import Foundation

/// `AIMPSkinImage`'s readers: the `ACLIMG32` (AIMP 4 and 5) and `ASEIMG32` (AIMP 3.0) picture headers,
/// their chunks and pixels, read into the picture's size, layout and margins (`AIMPSkinImage`).
extension AIMPSkinImage {
    // MARK: - Formats

    /// What a format's header gives: the size, the layout, and how the pixels are cut from the
    /// entry's bytes (nil when it has none).
    struct Header {
        let width: Int
        let height: Int
        let layout: Layout
        let pixels: ((Data) throws -> Data)?
    }

    /// `ASEIMG32`, or AIMP 3.0's `MySknImg` (Vega AIO), the same layout.
    static func isASE(_ data: Data) -> Bool {
        data.prefix(8) == Data("ASEIMG32".utf8) || data.prefix(8) == Data("MySknImg".utf8)
    }

    /// `ACLIMG32`: chunks after a 16-byte header.
    static func acl(_ data: Data, name: String) throws -> Header {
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
    static func ase(_ data: Data, name: String) throws -> Header {
        let header = AIMPSkinBytes(data, code: .entryUnreadable)
        guard header.end >= 70 else { throw AIMPSkinFinding(.entryUnreadable, "\(name) has a short ASEIMG32 header.") }
        let width = try header.u32(at: 62), height = try header.u32(at: 66)
        var layout = Layout(frames: max(1, try header.u32(at: 18)), stacked: try header.u8(at: 27) == 1, margins: try margins(header, at: 28))
        // The conversion keeps the columns whatever the fill, and AIMP 5.40 draws them so.
        layout.fill = Fill(byte: try header.u8(at: 44), acs3: data.prefix(8) == Data("MySknImg".utf8) ? .mySknImg : .aseimg32)
        layout.columns = try columns(header, at: 45)
        // One fill byte names both: a tiled picture's spans repeat (Trident 4's row of dots).
        layout.tilesSpans = layout.fill == .tile
        // 2 is there too, seen to take no click at all, and read as none for now (backlog row 203).
        if try header.u8(at: 22) == 1 { layout.namedHitFrame = try header.u32(at: 23) }
        // A 0×0 picture: AIMP 3.0 keeps one for every object, drawn or not.
        guard width > 0 || height > 0 else { return Header(width: 0, height: 0, layout: layout, pixels: nil) }
        // The header is 70 bytes (checked above), so the pixels are what follows it: added to 70, a
        // lying size near `Int.max` would overflow.
        guard width > 0, height > 0, data.count - 70 >= (try pixelBytes(width, height, name: name)) else {
            throw AIMPSkinFinding(.entryUnreadable, "\(name) has \(data.count - 70) bytes for \(width)×\(height).")
        }
        return Header(width: width, height: height, layout: layout, pixels: { $0.dropFirst(70) })
    }

    /// The chunks an image's layout and pixels are read from.
    private static let chunkTags: Set<String> = ["bitz", "bits", "draw", "layt"]

    /// `ACLIMG32`'s chunks `{ tag, u32 size, data }` after its 16-byte header, by tag, each a
    /// cursor over its own bytes.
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
