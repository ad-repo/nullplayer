import CoreGraphics
import CryptoKit

/// A fetched cover: the picture a skin draws, and a digest of all its pixels, so a copy of a picture (an album's files
/// each hold one) is told from another picture of the same size (`artId`).
struct PlexampCover {
    let image: CGImage
    private let digest: SHA256.Digest

    /// Nil when the picture can't be drawn. Off the main thread: every pixel is read to make the digest.
    static func decode(_ image: CGImage) async -> PlexampCover? {
        let size = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let c = CGContext.premultipliedSRGB(width: image.width, height: image.height) else { return nil }
        c.draw(image, in: size)
        guard let pixels = c.data else { return nil }
        // The context owns the pixels, and its memory goes to another picture as it is let go: held until they are read.
        let digest = withExtendedLifetime(c) {
            SHA256.hash(data: UnsafeRawBufferPointer(start: pixels, count: c.bytesPerRow * image.height))
        }
        return PlexampCover(image: image, digest: digest)
    }

    func isCopy(of other: PlexampCover) -> Bool {
        image.width == other.image.width && image.height == other.image.height && digest == other.digest
    }
}
