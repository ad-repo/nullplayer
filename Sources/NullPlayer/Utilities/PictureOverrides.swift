import AppKit
import CryptoKit

/// Pictures the user set for an artist, YouTube channel or radio station (Set … Image… / Find …
/// Image Online), drawn in place of the art its source gives it. Nothing is written to a source.
///
/// An id is `"local:<artist name>"` for a local artist, `"<plex|subsonic|jellyfin|emby>:<serverId>:<artistId>"`
/// for a server's artist (so each server's has its own), `"youtube:<channelId>"`, `"radio:<stationURL>"`
/// (the key radio ratings use) or `"missing-album-art"` (the library's missing-art picture).
/// One file per id in Application Support, named by the id's SHA-256
/// (names carry `/`, `:` and case-only twins).
enum PictureOverrides {
    private static let folder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NullPlayer/PictureOverrides", isDirectory: true)

    private static func fileName(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The last write queued per id. Each set or removal waits for it, so writes land and publish
    /// their version in the order they were called, whatever order the disk finishes them in.
    @MainActor private static var pendingWrites: [String: Task<Bool, Never>] = [:]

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
        versions[fileName(id)].map { "picture-override:\(id)#\($0)" }
    }

    /// Set `id`'s picture from image data, or remove it with nil. The decode and the file work run
    /// off the main thread, after any earlier write to `id` has finished. False when `data` is not
    /// an image, or when the file could not be written or deleted (an absent file is removed).
    /// The write is not tied to the caller's task: a cancelled caller still leaves the file as set.
    @MainActor @discardableResult
    static func set(_ data: Data?, for id: String) async -> Bool {
        let name = fileName(id)
        let url = folder.appendingPathComponent(name)
        let previous = pendingWrites[id]
        let write = Task { @MainActor () -> Bool in
            _ = await previous?.value
            let saved = await Task.detached { () -> Bool in
                guard let data else {
                    do {
                        try FileManager.default.removeItem(at: url)
                    } catch let error as CocoaError where error.code == .fileNoSuchFile {
                        return true
                    } catch {
                        NSLog("PictureOverrides: Failed to remove picture: %@", error.localizedDescription)
                        return false
                    }
                    return true
                }
                guard NSImage(data: data) != nil else { return false }
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try data.write(to: url, options: .atomic)
                    return true
                } catch {
                    NSLog("PictureOverrides: Failed to save picture: %@", error.localizedDescription)
                    return false
                }
            }.value
            guard saved else { return false }
            versions[name] = data == nil ? nil : Date().timeIntervalSince1970
            return true
        }
        pendingWrites[id] = write
        return await write.value
    }
}
