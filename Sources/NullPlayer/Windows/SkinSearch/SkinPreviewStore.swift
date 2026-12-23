import AppKit
import ImageIO

/// Skin Search's preview pictures: a snapshot of a skin taken here, else a server's picture of it
/// (nullplayer.fyi's thumbnail or the Webamp museum's screenshot). Each is kept in memory, on disk,
/// and, when the server has none, remembered as a miss for the session.
/// Disk reads, downloads and PNG encodes run off the main thread; only the decoded picture comes back.
@MainActor
enum SkinPreviewStore {
    private static let cache = NSCache<NSString, NSImage>()
    /// Pictures whose download failed this session; not requested again.
    private static var misses = Set<String>()

    private nonisolated static var previewsFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer/SkinPreviews", isDirectory: true)
    }

    /// A snapshot taken here first, else the server's picture: the copy saved by an earlier download,
    /// else downloaded from `thumbnail` and saved, else nil. `key` is the in-memory cache key only;
    /// `snapshot` names the installed skin's snapshot file (`<snapshot>.png`), nil when no skin is installed.
    /// `thumbnail` is nil for a skin no server lists, and nothing is fetched for it. Callers build `thumbnail`
    /// from a checked slug or MD5, so its last path component is a safe file name.
    /// Saved pictures are kept per host (`server/<host>/<file>`), so a `NULLPLAYER_SITE_URL` test build
    /// never fills the production cache.
    /// ponytail: a saved picture is never refreshed; delete `SkinPreviews/server/` to pick up a
    /// changed one, or compare ETags if a server starts replacing pictures.
    static func preview(key: String, snapshot: String?, thumbnail: URL?) async -> NSImage? {
        if let hit = cache.object(forKey: key as NSString) { return hit }
        let download = thumbnail.flatMap { misses.contains($0.absoluteString) ? nil : $0 }
        let saved = thumbnail.map {
            previewsFolder.appendingPathComponent("server/\($0.host ?? "site")/\($0.lastPathComponent)")
        }
        let picture = await loadPicture(snapshot: snapshot.map { previewsFolder.appendingPathComponent("\($0).png") },
                                        saved: saved, download: download)
        // A snapshot saved while a download waited is the preview, not the picture that came back.
        if let hit = cache.object(forKey: key as NSString) { return hit }
        guard let picture else {
            if let download { misses.insert(download.absoluteString) }
            return nil
        }
        let image = NSImage(cgImage: picture, size: .zero)
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    /// Saves the main window as the preview of `skin`, at most 480 px wide. AppKit draws the window
    /// here on the main thread; the scale, encode and write happen off it.
    /// ponytail: `cacheDisplay` sees what AppKit draws; a family drawn through Metal can come out
    /// blank. An offscreen render per family is the fix if one does.
    static func saveShownSkin(of skin: SkinCatalog.LocalSkin?) async {
        guard let skin, let view = WindowManager.shared.mainWindowController?.window?.contentView,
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

    private nonisolated static func decode(url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    private nonisolated static func decode(data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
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
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? png.write(to: folder.appendingPathComponent("\(key).png"))
        return picture
    }
}
