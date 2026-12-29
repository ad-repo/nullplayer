import CoreText
import Foundation

extension AIMPSkinFont {
    /// The pixel size a face is drawn at for a `height`: a height of 0 draws at 8; else the size Windows
    /// hints the Windows face to (`hintedSize`, not for `emHeight`), or the line's height over the face's
    /// line per em, rounded (the letters' height for `emHeight` or a line of 0), within `largestSize`.
    static func pixelSize(height: Int, emHeight: Bool, line: CGFloat, own: CTFont?) -> CGFloat {
        guard height != 0 else { return 8 }
        let hinted = emHeight ? nil : own.flatMap { hintedSize($0, line: height) }
        let rounded = (emHeight || line <= 0 ? CGFloat(height) : CGFloat(height) / line).rounded()
        return min(largestSize, max(1, hinted ?? rounded))
    }

    /// The size Windows sets a `line`-px line of `font` at where the font lists its own (`VDMX`: for each
    /// size, how far its hinted letters reach up and down): the first size whose line is exactly `line`,
    /// else the last below it. Trebuchet MS at 16 is 11 px, where its `OS/2` line gives 14: Desktop
    /// Player's "MP3 WMA FLAC APE" ran off its display (#1301). Nil without a list, or outside it.
    static func hintedSize(_ font: CTFont, line: Int) -> CGFloat? {
        guard let table = CTFontCopyTable(font, CTFontTableTag(kCTFontTableVDMX), []) as Data? else { return nil }
        let bytes = [UInt8](table)
        func u16(_ at: Int) -> Int? { bytes.indices.contains(at + 1) ? Int(bytes[at]) << 8 | Int(bytes[at + 1]) : nil }
        func s16(_ at: Int) -> Int? { u16(at).map { Int(Int16(truncatingIfNeeded: $0)) } }
        // The group for square pixels: the first ratio of 1:1, or the one of all zeros, for any.
        guard let ratios = u16(4), let ratio = (0..<ratios).first(where: { i in
            let at = 6 + i * 4
            guard at + 3 < bytes.count else { return false }
            let (x, low, high) = (bytes[at + 1], bytes[at + 2], bytes[at + 3])
            return (x == 0 && low == 0 && high == 0) || (x > 0 && low <= x && x <= high)
        }), let group = u16(6 + ratios * 4 + ratio * 2), let count = u16(group) else { return nil }
        var below: Int?
        for i in 0..<count {
            let at = group + 4 + i * 6
            guard let size = u16(at), let top = s16(at + 2), let bottom = s16(at + 4) else { return nil }
            if top - bottom == line { return CGFloat(size) }
            if top - bottom > line { return below.map { CGFloat($0) } }
            below = size
        }
        return nil
    }
}
