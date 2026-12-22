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
            if !newValue { releaseCopies() }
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
    /// `imageByteLimit`, and all `setPixels` pixels of the artwork it is drawn with fit
    /// `setByteLimit`; 0 when even one pass does not, and the image is drawn as authored. A large
    /// Audion face at 300% on a Retina display would otherwise ask for gigabytes.
    static func passes(for devicePixelsPerPixel: CGFloat, width: Int, height: Int, setPixels: Int = 0) -> Int {
        var passes = passes(for: devicePixelsPerPixel)
        while passes > 0, (width * height * 4) << (2 * passes) > imageByteLimit
                || (setPixels * 4) << (2 * passes) > setByteLimit { passes -= 1 }
        return passes
    }

    // MARK: - Cache

    private struct Key: Hashable {
        let image: ObjectIdentifier
        let x, y, width, height: Int
        var passes: Int

        var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    /// Holds its source, so the source's identifier cannot be reused while it is cached.
    private struct Entry {
        let source: CGImage
        /// Nil when the source cannot be read: cached too, so it is not tried again every draw.
        let result: CGImage?
        var lastUse: Int

        var bytes: Int { result.map { $0.bytesPerRow * $0.height } ?? 0 }
    }

    /// Guards everything below: a draw asks on the main thread, the marquee on its render queue, and
    /// `queue` stores what it magnified. Never held while magnifying.
    private static let lock = NSLock()
    private static var cache: [Key: Entry] = [:]
    private static var cachedBytes = 0
    private static var useCount = 0
    /// Asked for by a draw and not magnified yet.
    private static var inFlight: Set<Key> = []
    /// A copy landed since `didMagnifyNotification` was last posted.
    private static var hasLanded = false
    /// The views that drew without a copy still in flight, to draw again once it has landed.
    private static let waitingViews = NSHashTable<NSView>.weakObjects()

    /// Serial, so the upscaler's working memory is one image's.
    private static let queue = DispatchQueue(label: "com.nullplayer.pixel-art-smoothing", qos: .userInitiated)

    /// Past this the least recently drawn copies go. One classic skin's sprites at 8x come to well
    /// under half of it.
    private static let byteLimit = 256 << 20
    /// The most one magnified copy may take, which also bounds the upscaler's working memory (about
    /// three times this).
    private static let imageByteLimit = byteLimit / 4
    /// The most the artwork drawn together may take at one pass count. At every pass count it was
    /// drawn at during a resize that is at most 1 + 1/4 + 1/16 times this, which still fits
    /// `byteLimit`: what is on screen never evicts itself, or each redraw would magnify it again.
    private static let setByteLimit = byteLimit / 4 * 3

    /// Posted on the main queue once every copy the draws asked for has landed. A view that asked from
    /// its `draw(_:)` is marked for display then without observing this; it is for what renders outside
    /// one, an Audion face.
    static let didMagnifyNotification = Notification.Name("PixelArtSmoothingDidMagnify")

    /// The pixels at `rect` of `image` (origin top-left; the whole image when nil), xBR-magnified
    /// enough to draw at `devicePixelsPerPixel` (or less, for large artwork). `setPixels` is the pixel
    /// count of all the artwork `image` is drawn with, when that may be large.
    ///
    /// For drawing on the main thread: it never magnifies there. What is not cached yet is magnified in
    /// the background, the view being drawn draws again once it is there (`didMagnifyNotification`), and
    /// this returns the copy at another pass count if there is one (a resize crossing into the next),
    /// else nil: draw it as authored. Nil also when the rect reaches past the image, it cannot be read, or it is too large to magnify at all.
    /// Cached by the image's identity, the rect and the passes. Thread-safe.
    static func magnified(_ image: CGImage, rect: CGRect? = nil, devicePixelsPerPixel: CGFloat,
                          setPixels: Int = 0) -> CGImage? {
        guard let key = key(image, rect, devicePixelsPerPixel, setPixels) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let entry = use(key) { return entry.result }
        if inFlight.insert(key).inserted {
            queue.async { autoreleasepool { land(key, of: image) } }
        }
        if Thread.isMainThread, let view = NSView.focusView { waitingViews.add(view) }
        return standIn(for: key)
    }

    /// `magnified`, waiting for the copy instead of returning without it: for rendering that is
    /// already off the main thread.
    static func magnifiedNow(_ image: CGImage, rect: CGRect? = nil, devicePixelsPerPixel: CGFloat) -> CGImage? {
        guard let key = key(image, rect, devicePixelsPerPixel, 0) else { return nil }
        if let entry = lock.withLock({ use(key) }) { return entry.result }
        let result = upscale(key, of: image)
        lock.withLock { store(result, of: image, for: key) }
        return result
    }

    /// Drops every copy, and those still to be made: the option went off, or the mode changed to a
    /// family it does not serve.
    static func releaseCopies() {
        lock.withLock {
            cache.removeAll()
            cachedBytes = 0
            inFlight.removeAll()
            hasLanded = false
            waitingViews.removeAllObjects()
        }
    }

    private static func key(_ image: CGImage, _ rect: CGRect?, _ devicePixelsPerPixel: CGFloat,
                            _ setPixels: Int) -> Key? {
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let rect = rect?.integral ?? whole
        guard whole.contains(rect) else { return nil }
        let passes = passes(for: devicePixelsPerPixel, width: Int(rect.width), height: Int(rect.height),
                            setPixels: setPixels)
        guard passes > 0 else { return nil }
        return Key(image: ObjectIdentifier(image), x: Int(rect.minX), y: Int(rect.minY),
                   width: Int(rect.width), height: Int(rect.height), passes: passes)
    }

    private static func upscale(_ key: Key, of image: CGImage) -> CGImage? {
        image.cropping(to: key.rect).flatMap { PixelArtUpscaler.upscale($0, passes: key.passes) }
    }

    /// On `queue`: magnifies one copy, and announces once nothing more is waited for.
    private static func land(_ key: Key, of image: CGImage) {
        guard lock.withLock({ inFlight.contains(key) }) else { return }  // `releaseCopies`
        let result = upscale(key, of: image)
        lock.lock()
        defer { lock.unlock() }
        guard inFlight.remove(key) != nil else { return }
        store(result, of: image, for: key)
        hasLanded = hasLanded || result != nil
        guard inFlight.isEmpty, hasLanded else { return }
        hasLanded = false
        DispatchQueue.main.async {
            let views = lock.withLock {
                defer { waitingViews.removeAllObjects() }
                return waitingViews.allObjects
            }
            for view in views { view.needsDisplay = true }
            NotificationCenter.default.post(name: didMagnifyNotification, object: nil)
        }
    }

    // MARK: Under `lock`

    private static func use(_ key: Key) -> Entry? {
        guard cache[key] != nil else { return nil }
        useCount += 1
        cache[key]!.lastUse = useCount
        return cache[key]
    }

    /// The same pixels at another pass count, the largest there is.
    private static func standIn(for key: Key) -> CGImage? {
        var other = key
        for passes in stride(from: Self.passes(for: .infinity), to: 0, by: -1) {
            other.passes = passes
            if let result = use(other)?.result { return result }
        }
        return nil
    }

    private static func store(_ result: CGImage?, of image: CGImage, for key: Key) {
        useCount += 1
        let entry = Entry(source: image, result: result, lastUse: useCount)
        cachedBytes -= cache.removeValue(forKey: key)?.bytes ?? 0
        while cachedBytes + entry.bytes > byteLimit, let oldest = cache.min(by: { $0.value.lastUse < $1.value.lastUse }) {
            cachedBytes -= oldest.value.bytes
            cache[oldest.key] = nil
        }
        cache[key] = entry
        cachedBytes += entry.bytes
    }
}
