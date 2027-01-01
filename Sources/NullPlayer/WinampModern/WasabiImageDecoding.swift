import CoreGraphics
import Foundation
import ImageIO

/// A skin's image file, decoded as Winamp decodes it: the stored colours, whatever the file says
/// about them.
extension WasabiResourceCache {
    /// Every skin image file comes through here, script maps included: their channels are data.
    static func decodedImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return withoutColourTag(image)
    }

    /// `image` in the colour space an untagged file gets. ImageIO turns a PNG's `gAMA`, `cHRM` or `iCCP`
    /// chunk into a colour space of its own and leaves the pixels alone, so every draw then shifts them;
    /// Winamp 5.9.2 ignores the chunks. Minima's sheets carry gamma 0.40 and came out lilac, and no two
    /// pieces of a skin need agree: one file may be tagged and the next not.
    private static func withoutColourTag(_ image: CGImage) -> CGImage {
        guard let tagged = image.colorSpace, let untagged = untagged(tagged), untagged != tagged else { return image }
        return image.copy(colorSpace: untagged) ?? image
    }

    private static func untagged(_ space: CGColorSpace) -> CGColorSpace? {
        switch space.model {
        case .rgb: return CGColorSpace(name: CGColorSpace.sRGB)
        case .monochrome: return CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)
        case .indexed:
            guard let base = space.baseColorSpace.flatMap(untagged), let table = space.colorTable,
                  base.numberOfComponents > 0 else { return nil }
            return CGColorSpace(indexedBaseSpace: base, last: table.count / base.numberOfComponents - 1,
                                colorTable: table)
        default: return nil
        }
    }
}
