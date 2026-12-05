import AppKit
import CryptoKit

/// Pictures the user set for artists (Set Artist Image… / Find Artist Image Online), drawn in place
/// of the art the local library or a server gives them. Nothing is written back to a server.
///
/// An artist's id is a local artist's name, or `"<source>:<serverId>:<artistId>"` for a server's,
/// so each server's artist has its own picture. One file per id in Application Support, named by
/// the id's SHA-256 (names carry `/`, `:` and case-only twins).
enum ArtistPictures {
    private static let folder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NullPlayer/ArtistImages", isDirectory: true)

    private static func fileName(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Each set picture's modification time by file name: read from disk once, then kept by `set`.
    @MainActor private static var versions: [String: TimeInterval] = {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return Dictionary(files.map { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return (url.lastPathComponent, date?.timeIntervalSince1970 ?? 0)
        }, uniquingKeysWith: { first, _ in first })
    }()

    /// The picture set for `id`, read from disk.
    static func image(_ id: String) -> NSImage? {
        (try? Data(contentsOf: folder.appendingPathComponent(fileName(id)))).flatMap(NSImage.init(data:))
    }

    @MainActor static func has(_ id: String) -> Bool {
        versions[fileName(id)] != nil
    }

    /// The cache key for `id`'s picture, nil when none is set. It changes on every set, so the
    /// browser's memory and on-disk thumbnail caches miss instead of drawing the old picture.
    @MainActor static func cacheKey(_ id: String) -> String? {
        versions[fileName(id)].map { "artist-picture:\(id)#\($0)" }
    }

    /// Set `id`'s picture from image data, or remove it with nil. False when `data` is not an image
    /// or could not be written.
    @MainActor @discardableResult
    static func set(_ data: Data?, for id: String) -> Bool {
        let name = fileName(id)
        let url = folder.appendingPathComponent(name)
        guard let data else {
            try? FileManager.default.removeItem(at: url)
            versions[name] = nil
            return true
        }
        guard NSImage(data: data) != nil else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("ArtistPictures: Failed to save artist picture: %@", error.localizedDescription)
            return false
        }
        versions[name] = Date().timeIntervalSince1970
        return true
    }
}
