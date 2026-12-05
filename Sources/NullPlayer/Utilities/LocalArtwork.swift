import AppKit
import AVFoundation
import CryptoKit

/// A local file's cover, resolved one way for every view that shows one: the file's embedded art,
/// else the first embedded art among its album's tracks in the library, else a cover image in its
/// folder (`cover.jpg`, `folder.jpg`, `front.jpg`, `album.jpg`). Results, misses included, are
/// cached per file and per album until the library next changes (a scan, a tag edit).
enum LocalArtwork {
    private final class Box {
        let image: NSImage?
        init(_ image: NSImage?) { self.image = image }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        NotificationCenter.default.addObserver(forName: MediaLibrary.libraryDidChangeNotification,
                                               object: nil, queue: nil) { _ in cache.removeAllObjects() }
        return cache
    }()
    private static let folderImageNames: Set<String> = ["cover", "folder", "front", "album"]
    private static let folderImageExtensions: Set<String> = ["jpg", "jpeg", "png"]

    /// A file's cover: its own, its album's, or its folder's.
    static func image(for url: URL) async -> NSImage? {
        await cached("file:\(url.path)") {
            if let image = await embeddedImage(in: url) { return image }
            if let albumId = MediaLibraryStore.shared.albumId(containing: url),
               let image = await image(forAlbum: albumId) {
                return image
            }
            return folderImage(in: url.deletingLastPathComponent())
        }
    }

    /// An album's cover: the first of its tracks with embedded art, else a cover image in one of
    /// its tracks' folders. `albumId` is the library's `"albumArtist|album"` key.
    static func image(forAlbum albumId: String) async -> NSImage? {
        await cached("album:\(albumId)") {
            let tracks = MediaLibraryStore.shared.tracksForAlbum(albumId)
            for track in tracks {
                if let image = await embeddedImage(in: track.url) { return image }
            }
            for folder in Set(tracks.map { $0.url.deletingLastPathComponent() }) {
                if let image = folderImage(in: folder) { return image }
            }
            return nil
        }
    }

    /// An artist's picture: the one the user set, else the first cover among the albums they are
    /// album artist of.
    static func image(forArtist name: String) async -> NSImage? {
        if let data = try? Data(contentsOf: artistImageURL(name)), let image = NSImage(data: data) {
            return image
        }
        for album in MediaLibraryStore.shared.albumsForArtist(name) {
            if let image = await image(forAlbum: album.id) { return image }
        }
        return nil
    }

    // MARK: - Artist pictures

    /// The pictures set with Set Artist Image… / Find Artist Image Online, one file per artist,
    /// named by a hash of the artist's name (names carry `/`, `:` and case-only differences).
    private static let artistImagesFolder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NullPlayer/ArtistImages", isDirectory: true)

    private static func artistImageURL(_ name: String) -> URL {
        let digest = SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
        return artistImagesFolder.appendingPathComponent(digest)
    }

    /// Each set picture's modification time by file name: read from disk once, then kept by
    /// `setArtistImage`.
    @MainActor private static var artistImageVersions: [String: TimeInterval] = {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: artistImagesFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return Dictionary(files.map { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return (url.lastPathComponent, date?.timeIntervalSince1970 ?? 0)
        }, uniquingKeysWith: { first, _ in first })
    }()

    @MainActor static func hasArtistImage(_ name: String) -> Bool {
        artistImageVersions[artistImageURL(name).lastPathComponent] != nil
    }

    /// The cache key for an artist's art. It changes whenever their picture is set or removed, so
    /// the browser's memory and on-disk thumbnail caches miss instead of drawing the old one.
    @MainActor static func artistArtworkKey(_ name: String) -> String {
        guard let version = artistImageVersions[artistImageURL(name).lastPathComponent] else {
            return "local-artist:\(name)"
        }
        return "local-artist:\(name)#\(version)"
    }

    /// Set an artist's picture from image data, or remove it with nil. False when `data` is not an
    /// image or could not be written.
    @MainActor @discardableResult
    static func setArtistImage(_ data: Data?, for name: String) -> Bool {
        let url = artistImageURL(name)
        guard let data else {
            try? FileManager.default.removeItem(at: url)
            artistImageVersions[url.lastPathComponent] = nil
            return true
        }
        guard NSImage(data: data) != nil else { return false }
        do {
            try FileManager.default.createDirectory(at: artistImagesFolder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("LocalArtwork: Failed to save artist image: %@", error.localizedDescription)
            return false
        }
        artistImageVersions[url.lastPathComponent] = Date().timeIntervalSince1970
        return true
    }

    /// The first picture embedded in a file.
    static func embeddedImage(in url: URL) async -> NSImage? {
        await embeddedImages(in: url).first
    }

    /// Every picture embedded in a file, de-duplicated across the metadata formats that repeat
    /// them: the common metadata, then the ID3 and iTunes atoms.
    static func embeddedImages(in url: URL) async -> [NSImage] {
        guard url.isFileURL else { return [] }
        let asset = AVURLAsset(url: url)
        var items = (try? await asset.load(.metadata)) ?? []
        for format in [AVMetadataFormat.id3Metadata, .iTunesMetadata] {
            items += (try? await asset.loadMetadata(for: format)) ?? []
        }
        var seen = Set<Data>()
        var images: [NSImage] = []
        for item in items where item.commonKey == .commonKeyArtwork {
            guard let data = try? await item.load(.dataValue), seen.insert(data).inserted,
                  let image = NSImage(data: data) else { continue }
            images.append(image)
        }
        return images
    }

    private static func folderImage(in folder: URL) -> NSImage? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        for name in names.sorted() {
            let file = name as NSString
            guard folderImageNames.contains(file.deletingPathExtension.lowercased()),
                  folderImageExtensions.contains(file.pathExtension.lowercased()),
                  let image = NSImage(contentsOf: folder.appendingPathComponent(name)) else { continue }
            return image
        }
        return nil
    }

    private static func cached(_ key: String, _ resolve: () async -> NSImage?) async -> NSImage? {
        let key = key as NSString
        if let box = cache.object(forKey: key) { return box.image }
        let image = await resolve()
        cache.setObject(Box(image), forKey: key)
        return image
    }
}
