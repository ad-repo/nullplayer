import AppKit

/// "Smooth Pixel Art" for the families that draw small pixel art — classic Winamp skins and Audion
/// faces (`PlayerUIControllerFamily.drawsPixelArt`); UI Size menu, those modes only.
///
/// When on, artwork is drawn from xBR-magnified copies (see `PixelArtUpscaler`) with smooth
/// interpolation, instead of nearest-neighbour from the 1x bitmap: the classic renderer's sprites
/// (`SkinRenderer.smoothPixelArt`) and marquee glyphs one at a time — never the whole sheet, so
/// neighbouring sprites do not bleed into each other's edges — and an Audion face's images whole
/// (`AudionFaceScene.smooth`).
enum PixelArtSmoothing {

    private static let defaultsKey = "smoothPixelArt"

    /// Posted when the option changes: `WindowManager` redraws the classic windows, and what renders
    /// outside its view's display (the marquee, an Audion face) renders again.
    static let didChangeNotification = Notification.Name("PixelArtSmoothingDidChange")

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: defaultsKey) }
        set {
            guard newValue != isEnabled else { return }
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
    }

    /// On, and a family it serves is the one drawing.
    static var isActive: Bool {
        isEnabled && WindowManager.shared.uiMode.controllerFamily.drawsPixelArt
    }

    /// The xBR passes for artwork drawn at `devicePixelsPerPixel`: 2x, 4x or 8x, the least that is not
    /// smaller than the drawn size, so the final draw only ever scales down (or barely up).
    static func passes(for devicePixelsPerPixel: CGFloat) -> Int {
        devicePixelsPerPixel <= 2 ? 1 : (devicePixelsPerPixel <= 4 ? 2 : 3)
    }

    /// `passes(for:)` for a `width`×`height` image, lowered until the magnified copy fits
    /// `imageByteLimit`; 0 when even one pass does not, and the image is drawn as authored. A large
    /// Audion face at 300% on a Retina display would otherwise ask for gigabytes.
    static func passes(for devicePixelsPerPixel: CGFloat, width: Int, height: Int) -> Int {
        var passes = passes(for: devicePixelsPerPixel)
        while passes > 0, (width * height * 4) << (2 * passes) > imageByteLimit { passes -= 1 }
        return passes
    }

    // MARK: - Cache

    private struct Key: Hashable {
        let image: ObjectIdentifier
        let x, y, width, height: Int
        let passes: Int
    }

    /// Every magnified image, guarded by `lock` (the marquee renders on a background queue). Each
    /// entry holds its source, so the source's identifier cannot be reused while it is cached.
    private static let lock = NSLock()
    private static var cache: [Key: (source: CGImage, result: CGImage)] = [:]
    private static var cachedBytes = 0
    /// Past this the cache empties, dropping skins and faces no longer drawn. One skin's sprites at
    /// 8x come to well under half of it.
    private static let byteLimit = 256 << 20
    /// The most one magnified copy may take: a quarter of the cache, so a face's few large images stay
    /// cached together, and the upscaler's working memory (about three times this) stays bounded.
    private static let imageByteLimit = byteLimit / 4

    /// The pixels at `rect` of `image` (origin top-left; the whole image when nil), xBR-magnified
    /// enough to draw at `devicePixelsPerPixel` (or less, for a large image), or nil when the rect
    /// reaches past the image, it cannot be read, or it is too large to magnify at all.
    /// Cached by the image's identity, the rect and the passes. Thread-safe.
    static func magnified(_ image: CGImage, rect: CGRect? = nil, devicePixelsPerPixel: CGFloat) -> CGImage? {
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pixelRect = rect?.integral ?? whole
        let passes = passes(for: devicePixelsPerPixel, width: Int(pixelRect.width), height: Int(pixelRect.height))
        guard passes > 0 else { return nil }
        let key = Key(image: ObjectIdentifier(image), x: Int(pixelRect.minX), y: Int(pixelRect.minY),
                      width: Int(pixelRect.width), height: Int(pixelRect.height), passes: passes)
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key], cached.source === image { return cached.result }
        guard whole.contains(pixelRect),
              let source = pixelRect == whole ? image : image.cropping(to: pixelRect),
              let result = PixelArtUpscaler.upscale(source, passes: passes) else { return nil }
        func bytes(_ image: CGImage) -> Int { image.bytesPerRow * image.height }
        if let replaced = cache[key] { cachedBytes -= bytes(replaced.result) }
        if cachedBytes + bytes(result) > byteLimit {
            cache.removeAll()
            cachedBytes = 0
        }
        cache[key] = (image, result)
        cachedBytes += bytes(result)
        return result
    }
}
