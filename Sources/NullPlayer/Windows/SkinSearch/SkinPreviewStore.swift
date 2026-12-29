import AppKit
import ImageIO

/// Skin Search's preview pictures: a snapshot of a skin taken here, else a server's picture of it
/// (nullplayer.fyi's thumbnail or the Webamp museum's screenshot), else, for an installed skin, one drawn
/// here without applying it (`SkinHeadlessRenderer`). Each is kept in memory, on disk,
/// and, when the server has none, remembered as a miss for the session.
/// Disk reads, downloads and PNG encodes run off the main thread; only the decoded picture comes back.
@MainActor
enum SkinPreviewStore {
    /// Snapshots and server pictures. A drawn fallback is kept apart, so a server picture that arrives later still wins.
    private static let cache = NSCache<NSString, NSImage>()
    private static let drawnCache = NSCache<NSString, NSImage>()
    /// Pictures whose download failed this session, and skins that would not draw; not tried again.
    private static var misses = Set<String>()

    private nonisolated static var previewsFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer/SkinPreviews", isDirectory: true)
    }

    /// The picture already in memory, so a redrawn card shows it at once instead of its icon.
    static func cached(key: String) -> NSImage? { cache.object(forKey: key as NSString) }

    /// The drawn fallback already in memory: shown while a server picture is still on its way.
    static func drawnFallback(key: String) -> NSImage? { drawnCache.object(forKey: key as NSString) }

    /// A snapshot taken here first, else the server's picture: the copy saved by an earlier download,
    /// else downloaded from `thumbnail` and saved, else drawn from the installed skin and saved, else nil.
    /// `key` is the in-memory cache key only; `skin` is the installed skin, nil when it is not installed.
    /// `download` is nil for a skin no loaded catalog lists: its saved copy still shows, and nothing is
    /// fetched. `thumbnail` names the saved copy and is fetched from only when `download` is set; callers
    /// build it from a checked slug or MD5, so its last path component is a safe file name.
    /// Saved pictures are kept per host (`server/<host>/<file>`), so a `NULLPLAYER_SITE_URL` test build
    /// never fills the production cache.
    /// ponytail: a saved picture is never refreshed; delete `SkinPreviews/server/` to pick up a
    /// changed one, or compare ETags if a server starts replacing pictures.
    static func preview(key: String, skin: SkinCatalog.LocalSkin?, thumbnail: URL?, download: URL?) async -> NSImage? {
        if let hit = cached(key: key) { return hit }
        let download = download.flatMap { misses.contains($0.absoluteString) ? nil : $0 }
        let saved = thumbnail.map {
            previewsFolder.appendingPathComponent("server/\($0.host ?? "site")/\($0.lastPathComponent)")
        }
        let snapshot = skin.map { previewsFolder.appendingPathComponent("\($0.previewKey).png") }
        let picture = await loadPicture(snapshot: snapshot, saved: saved, download: download)
        // The card scrolled away: nothing is drawn for it, and a download it cut short is no miss.
        if picture == nil, Task.isCancelled { return nil }
        if picture == nil, let download { misses.insert(download.absoluteString) }
        // A snapshot saved while a download waited is the preview, not the picture that came back.
        if let hit = cached(key: key) { return hit }
        if let picture { return remember(picture, in: cache, key: key) }
        guard let skin else { return nil }
        if let drawn = drawnFallback(key: key) { return drawn }
        let drawn = await draw(skin)
        // A snapshot saved while the draw ran is the preview, not the fallback.
        if let hit = cached(key: key) { return hit }
        return drawn.map { remember($0, in: drawnCache, key: key) }
    }

    private static func remember(_ picture: CGImage, in store: NSCache<NSString, NSImage>, key: String) -> NSImage {
        let image = NSImage(cgImage: picture, size: .zero)
        store.setObject(image, forKey: key as NSString)
        return image
    }

    /// The last skin asked to be drawn: each waits for the one before, so a screenful of cards never loads
    /// a screenful of skins at once.
    /// ponytail: one serial chain across every family, no timeout. A renderer that hangs (AIMP's worker has
    /// none) stalls every later draw for the session; per-family chains or a draw timeout are the fix if that shows.
    private static var lastDraw: Task<CGImage?, Never>?

    /// Draws `skin` without applying it, or reads the copy an earlier draw saved in `drawn/`, apart from the
    /// snapshots, which are of the real window and win. A card that scrolled away gives up its turn.
    /// ponytail: a skin replaced by another of its name keeps its picture until it is next applied here;
    /// compare file dates if that shows.
    private static func draw(_ skin: SkinCatalog.LocalSkin) async -> CGImage? {
        let key = skin.previewKey, folder = previewsFolder.appendingPathComponent("drawn", isDirectory: true)
        let (mode, name, classicFile) = (skin.mode, skin.name, skin.classicFile)
        guard !misses.contains(key) else { return nil }
        // A saved copy is read at once: it neither waits for a render nor becomes the tail a later render waits on.
        let savedFile = folder.appendingPathComponent("\(key).png")
        if FileManager.default.fileExists(atPath: savedFile.path),
           let saved = await Task.detached(priority: .utility, operation: { decode(url: savedFile) }).value {
            return saved
        }
        let before = lastDraw
        let turn = Task.detached(priority: .utility) { () -> CGImage? in
            _ = await before?.value
            guard !Task.isCancelled else { return nil }
            guard let drawn = await SkinHeadlessRenderer.picture(mode: mode, name: name, classicFile: classicFile),
                  let picture = writeSnapshot(drawn, key: key, folder: folder) else {
                await MainActor.run { _ = misses.insert(key) }
                return nil
            }
            return picture
        }
        lastDraw = turn
        return await withTaskCancellationHandler { await turn.value } onCancel: { turn.cancel() }
    }

    /// Saves the main window as the preview of `skin`, at most 480 px wide. AppKit draws the window
    /// here on the main thread; the scale, encode and write happen off it. Rolled up, it shows a strip and not
    /// the skin, so the picture there is stays.
    /// ponytail: `cacheDisplay` sees what AppKit draws; a family drawn through Metal can come out
    /// blank. An offscreen render per family is the fix if one does.
    static func saveShownSkin(of skin: SkinCatalog.LocalSkin?) async {
        guard let skin, !WindowManager.shared.isRolledUp(.main),
              let view = WindowManager.shared.mainWindowController?.window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let source = rep.cgImage else { return }
        let key = skin.previewKey
        let folder = previewsFolder
        let saved = await Task.detached { writeSnapshot(source, key: key, folder: folder) }.value
        if let saved { cache.setObject(NSImage(cgImage: saved, size: .zero), forKey: key as NSString) }
    }

    /// Disk first (the snapshot, then the saved thumbnail), then the site when `download` is set.
    private nonisolated static func loadPicture(snapshot: URL?, saved: URL?, download: URL?) async -> CGImage? {
        if let picture = snapshot.flatMap(decode(url:)) ?? saved.flatMap(decode(url:)) {
            return picture
        }
        guard let saved, let download, let fetched = try? await URLSession.shared.data(from: download),
              (fetched.1 as? HTTPURLResponse)?.statusCode == 200, let picture = decode(data: fetched.0) else { return nil }
        try? FileManager.default.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fetched.0.write(to: saved)
        return picture
    }

    /// Decodes here, off the main thread; ImageIO otherwise puts it off until the picture is first drawn.
    private nonisolated static var decodeNow: CFDictionary { [kCGImageSourceShouldCacheImmediately: true] as CFDictionary }

    private nonisolated static func decode(url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, decodeNow) }
    }

    private nonisolated static func decode(data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, decodeNow) }
    }

    /// Scales the render to 480 px wide, writes it as `<key>.png`, and returns the scaled picture.
    private nonisolated static func writeSnapshot(_ source: CGImage, key: String, folder: URL) -> CGImage? {
        let scale = min(1, 480 / CGFloat(max(source.width, 1)))
        let width = Int(CGFloat(source.width) * scale), height = Int(CGFloat(source.height) * scale)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let picture = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: folder.appendingPathComponent("\(key).png"))
        } catch {
            NSLog("SkinPreviewStore: could not save the preview for %@: %@", key, error.localizedDescription)
        }
        return picture
    }
}
