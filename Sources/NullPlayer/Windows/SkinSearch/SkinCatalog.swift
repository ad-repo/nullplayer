import AppKit

/// Skin Search's data: every skin installed on this Mac, nullplayer.fyi's catalog of certified
/// skins, and a preview picture for each. It knows nothing of any one family: a local skin is its
/// family's own Skins-menu row (`ContextMenuBuilder.allSkinRows`), applied by sending that row's
/// action, which switches to the family first when another is on screen.
@MainActor
enum SkinCatalog {
    struct LocalSkin {
        let mode: PlayerUIMode
        let row: NSMenuItem
        var name: String { row.title }
        var slug: String { SkinCatalog.slug(mode: mode, name: name) }
        /// On screen now: a `.wal` row stays ticked while another family is shown.
        var isShown: Bool { row.state == .on && mode == WindowManager.shared.uiMode }

        func apply() { NSApp.sendAction(row.action!, to: row.target, from: row) }
    }

    /// One row of the site's `/app/skins.json`: `[slug, name, family, …]`; columns past the third are ignored.
    struct ServerSkin: Decodable, Equatable {
        let slug: String
        let name: String
        let family: String

        init(slug: String, name: String, family: String) {
            self.slug = slug
            self.name = name
            self.family = family
        }

        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            slug = try row.decode(String.self)
            name = try row.decode(String.self)
            family = try row.decode(String.self)
        }
    }

    /// `NULLPLAYER_SITE_URL` points it at a local build of the site (`npx @11ty/eleventy --serve`).
    static let siteURL = URL(string: ProcessInfo.processInfo.environment["NULLPLAYER_SITE_URL"]
                             ?? "https://nullplayer.fyi")!

    static func localSkins() -> [LocalSkin] {
        ContextMenuBuilder.allSkinRows().map { LocalSkin(mode: $0.mode, row: $0.row) }
    }

    /// The family's slug prefix on nullplayer.fyi (`/img/thumb/<prefix>-<name>.webp`).
    nonisolated static func sitePrefix(_ mode: PlayerUIMode) -> String {
        switch mode {
        case .classic: return "classic"
        case .winampModern, .cube: return "modern"
        case .modern, .metal: return "original"
        case .wmp: return "wmp"
        case .audion: return "audion"
        case .sonique: return "sonique"
        case .aimp: return "aimp"
        }
    }

    /// The site's slug: the family prefix, then the name lowercased with every run of other
    /// characters as one `-` ("Base 2.91" → `classic-base-2-91`).
    nonisolated static func slug(mode: PlayerUIMode, name: String) -> String {
        let words = name.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return ([sitePrefix(mode)] + words.map(String.init)).joined(separator: "-")
    }

    nonisolated static func decodeCatalog(_ data: Data) throws -> [ServerSkin] {
        try JSONDecoder().decode([ServerSkin].self, from: data)
    }

    /// The only request Skin Search makes that is counted on the server: it carries no identifier
    /// beyond the app version in its User-Agent (see PRIVACY.md).
    static func fetchServerCatalog() async throws -> [ServerSkin] {
        var request = URLRequest(url: siteURL.appending(path: "app/skins.json"), timeoutInterval: 15)
        request.setValue("NullPlayer/\(BundleHelper.appVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decodeCatalog(data)
    }

    // MARK: - Previews

    private static let cache = NSCache<NSString, NSImage>()

    private static var previewsFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer/SkinPreviews", isDirectory: true)
    }

    /// A snapshot taken here first, else the site's thumbnail: the copy saved by an earlier download,
    /// else downloaded and saved when `onServer` (the slug is in the fetched catalog), else nil.
    /// Nothing is fetched for a skin the catalog does not list.
    /// ponytail: a saved thumbnail is never refreshed; delete `SkinPreviews/server/` to pick up a
    /// changed one, or compare ETags if the site starts replacing thumbnails.
    static func preview(slug: String, onServer: Bool) async -> NSImage? {
        if let hit = cache.object(forKey: slug as NSString) { return hit }
        let saved = previewsFolder.appendingPathComponent("server/\(slug).webp")
        var image = NSImage(contentsOf: previewsFolder.appendingPathComponent("\(slug).png"))
            ?? NSImage(contentsOf: saved)
        if image == nil, onServer {
            let url = siteURL.appending(path: "img/thumb/\(slug).webp")
            if let (data, response) = try? await URLSession.shared.data(from: url),
               (response as? HTTPURLResponse)?.statusCode == 200, let picture = NSImage(data: data) {
                image = picture
                try? FileManager.default.createDirectory(at: saved.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true)
                try? data.write(to: saved)
            }
        }
        if let image { cache.setObject(image, forKey: slug as NSString) }
        return image
    }

    /// Saves the main window as the preview of the skin on screen, at most 480 px wide.
    /// ponytail: `cacheDisplay` sees what AppKit draws; a family drawn through Metal can come out
    /// blank. An offscreen render per family is the fix if one does.
    static func snapshotShownSkin() -> String? {
        guard let skin = localSkins().first(where: \.isShown),
              let view = WindowManager.shared.mainWindowController?.window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = min(1, 480 / CGFloat(max(rep.pixelsWide, 1)))
        let width = Int(CGFloat(rep.pixelsWide) * scale), height = Int(CGFloat(rep.pixelsHigh) * scale)
        guard width > 0, height > 0, let source = rep.cgImage,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let picture = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else { return nil }
        let slug = skin.slug
        try? FileManager.default.createDirectory(at: previewsFolder, withIntermediateDirectories: true)
        try? png.write(to: previewsFolder.appendingPathComponent("\(slug).png"))
        cache.setObject(NSImage(cgImage: picture, size: .zero), forKey: slug as NSString)
        return slug
    }
}
