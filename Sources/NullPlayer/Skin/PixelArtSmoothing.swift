import AppKit

/// "Smooth Pixel Art" for classic Winamp skins and Audion faces (UI Size menu, those modes only).
///
/// When on, the classic renderer draws each sprite from an xBR-magnified copy (see
/// `PixelArtUpscaler`) with smooth interpolation, instead of nearest-neighbour from the 1x sheet.
/// Sprites are magnified one at a time — never the whole sheet, so neighbouring sprites on a sheet
/// do not bleed into each other's edges — and cached per sheet until the skin goes away. The
/// marquee magnifies its bitmap-font glyphs the same way, and an Audion face its images whole.
enum PixelArtSmoothing {

    private static let defaultsKey = "smoothPixelArt"

    /// Posted when the option changes, for drawing that does not redraw with its view (the marquee).
    static let didChangeNotification = Notification.Name("PixelArtSmoothingDidChange")

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: defaultsKey) }
        set {
            guard newValue != isEnabled else { return }
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
            redrawAllWindows()
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
    }

    /// On, and a family it serves is the one drawing: classic Winamp skins and Audion faces.
    static var isActive: Bool {
        isEnabled && appliesToCurrentMode
    }

    /// The modes whose artwork is small pixel art, which this option serves (and offers it in).
    static var appliesToCurrentMode: Bool {
        switch WindowManager.shared.uiMode.controllerFamily {
        case .classic, .audion: return true
        default: return false
        }
    }

    /// Magnified sprites, keyed weakly by their sheet so a skin's cache dies with the skin.
    private static let cache = NSMapTable<NSImage, NSMutableDictionary>(keyOptions: .weakMemory,
                                                                         valueOptions: .strongMemory)

    /// The sprite at `sourceRect` (skin coordinates, origin top-left) of `sheet`, magnified enough
    /// for `destRect` in `context`, or nil when it cannot be cut (the caller then draws as usual).
    static func sprite(from sheet: NSImage, sourceRect: NSRect, destRect: NSRect,
                       in context: CGContext) -> NSImage? {
        guard sourceRect.width > 0, sourceRect.height > 0 else { return nil }

        // Device pixels per sprite pixel decide the passes: 2x, 4x or 8x, the least that is not
        // smaller than the drawn size, so the final draw only ever scales down (or barely up).
        let device = context.userSpaceToDeviceSpaceTransform
        let deviceScale = max(abs(device.a), abs(device.d), 1)
        let needed = deviceScale * max(destRect.width / sourceRect.width,
                                       destRect.height / sourceRect.height)
        let passes = needed <= 2 ? 1 : (needed <= 4 ? 2 : 3)

        let key = "\(sourceRect.minX),\(sourceRect.minY),\(sourceRect.width),\(sourceRect.height)@\(passes)" as NSString
        let sprites: NSMutableDictionary
        if let existing = cache.object(forKey: sheet) {
            sprites = existing
        } else {
            sprites = NSMutableDictionary()
            cache.setObject(sprites, forKey: sheet)
        }
        if let cached = sprites[key] as? NSImage { return cached }

        guard let cgImage = sheet.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let pixelScale = CGFloat(cgImage.width) / sheet.size.width
        let pixelRect = CGRect(x: sourceRect.minX * pixelScale, y: sourceRect.minY * pixelScale,
                               width: sourceRect.width * pixelScale,
                               height: sourceRect.height * pixelScale).integral
        guard CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height).contains(pixelRect),
              let cropped = cgImage.cropping(to: pixelRect),
              let magnified = PixelArtUpscaler.upscale(cropped, passes: passes) else { return nil }

        let image = NSImage(cgImage: magnified, size: sourceRect.size)
        sprites[key] = image
        return image
    }

    // MARK: - Marquee glyphs

    /// Magnified TEXT.BMP glyphs for the marquee, which renders on a background queue; guarded by
    /// `glyphLock`. Keyed by the glyph's rect and passes, and emptied when the sheet changes.
    private static let glyphLock = NSLock()
    private static var glyphSheet: CGImage?
    private static var glyphs: [String: CGImage] = [:]

    /// The glyph at `rect` (sheet pixels, origin top-left) of `sheet`, magnified enough to draw at
    /// `devicePixelsPerSkinPixel`, or nil when it cannot be cut. Thread-safe.
    static func glyph(from sheet: CGImage, rect: CGRect, devicePixelsPerSkinPixel: CGFloat) -> CGImage? {
        let passes = devicePixelsPerSkinPixel <= 2 ? 1 : (devicePixelsPerSkinPixel <= 4 ? 2 : 3)
        let key = "\(rect.minX),\(rect.minY),\(rect.width),\(rect.height)@\(passes)"
        glyphLock.lock()
        defer { glyphLock.unlock() }
        if glyphSheet !== sheet {
            glyphSheet = sheet
            glyphs = [:]
        }
        if let cached = glyphs[key] { return cached }
        let pixelRect = rect.integral
        guard CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height).contains(pixelRect),
              let cropped = sheet.cropping(to: pixelRect),
              let magnified = PixelArtUpscaler.upscale(cropped, passes: passes) else { return nil }
        glyphs[key] = magnified
        return magnified
    }

    // MARK: - Whole images (Audion faces)

    /// Magnified whole images, keyed by the image and passes. The source is held with its result so
    /// its identifier cannot be reused while cached; the cache empties past `imageCacheLimit`.
    private static let imageLock = NSLock()
    private static var images: [String: (source: CGImage, result: CGImage)] = [:]
    private static let imageCacheLimit = 2048

    /// `image` xBR-magnified enough to draw at `devicePixelsPerPixel`, or nil when nothing needs
    /// doing (1:1) or it cannot be read. Thread-safe.
    static func magnified(_ image: CGImage, devicePixelsPerPixel: CGFloat) -> CGImage? {
        guard devicePixelsPerPixel > 1 else { return nil }
        let passes = devicePixelsPerPixel <= 2 ? 1 : (devicePixelsPerPixel <= 4 ? 2 : 3)
        let key = "\(ObjectIdentifier(image).hashValue)@\(passes)"
        imageLock.lock()
        defer { imageLock.unlock() }
        if let cached = images[key], cached.source === image { return cached.result }
        guard let result = PixelArtUpscaler.upscale(image, passes: passes) else { return nil }
        if images.count >= imageCacheLimit { images.removeAll() }
        images[key] = (image, result)
        return result
    }

    private static func redrawAllWindows() {
        func mark(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(mark)
        }
        for window in NSApp.windows {
            if let content = window.contentView { mark(content) }
        }
    }
}
