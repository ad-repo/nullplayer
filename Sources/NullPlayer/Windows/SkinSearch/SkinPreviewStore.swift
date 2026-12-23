import AppKit
import ImageIO

/// Skin Search's preview pictures: a snapshot of a skin taken here, else the site's thumbnail. Each
/// is kept in memory, on disk, and, when the site has none, remembered as a miss for the session.
/// Disk reads, downloads and PNG encodes run off the main thread; only the decoded picture comes back.
@MainActor
enum SkinPreviewStore {
    private static let cache = NSCache<NSString, NSImage>()
    /// Slugs whose thumbnail download failed this session; not requested again.
    private static var misses = Set<String>()

    private nonisolated static var previewsFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer/SkinPreviews", isDirectory: true)
    }

    /// A snapshot taken here first, else the site's thumbnail: the copy saved by an earlier download,
    /// else downloaded and saved when `onServer` (the slug is in the fetched catalog), else nil.
    /// Nothing is fetched for a skin the catalog does not list. `key` names the snapshot; `slug` names
    /// the site's thumbnail.
    /// Saved thumbnails are kept per site host, so a `NULLPLAYER_SITE_URL` test build never fills the production cache.
    /// ponytail: a saved thumbnail is never refreshed; delete `SkinPreviews/server/` to pick up a
    /// changed one, or compare ETags if the site starts replacing thumbnails.
    static func preview(key: String, slug: String, onServer: Bool) async -> NSImage? {
        if let hit = cache.object(forKey: key as NSString) { return hit }
        let download = onServer && !misses.contains(slug)
        let site = SkinCatalog.siteURL
        let thumbnail = previewsFolder.appendingPathComponent("server/\(site.host ?? "site")/\(slug).webp")
        let picture = await loadPicture(key: key, saved: thumbnail,
                                        download: download ? site.appending(path: "img/thumb/\(slug).webp") : nil)
        // A snapshot saved while a download waited is the preview, not the thumbnail that came back.
        if let saved = cache.object(forKey: key as NSString) { return saved }
        guard let picture else {
            if download { misses.insert(slug) }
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
    private nonisolated static func loadPicture(key: String, saved: URL, download: URL?) async -> CGImage? {
        if let picture = decode(url: previewsFolder.appendingPathComponent("\(key).png")) ?? decode(url: saved) {
            return picture
        }
        guard let download, let fetched = try? await URLSession.shared.data(from: download),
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
