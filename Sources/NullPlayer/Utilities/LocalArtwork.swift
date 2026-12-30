import AppKit
import AVFoundation
import os

/// A local file's cover, resolved one way for every view that shows one: the file's embedded art,
/// else the first embedded art among its album's tracks in the library, else a cover image in its
/// folder (`cover.jpg`, `folder.jpg`, `front.jpg`, `album.jpg`). Files with no album tag are no
/// album, so they lend each other nothing. Results, misses included, are cached per file and per
/// album until the library next changes (a scan, a tag edit). `imageOrWeb(for:)` adds the one
/// online fallback, for the views that show the playing track's cover large.
enum LocalArtwork {
    private final class Box {
        let image: NSImage?
        init(_ image: NSImage?) { self.image = image }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        NotificationCenter.default.addObserver(forName: MediaLibrary.libraryDidChangeNotification, object: nil, queue: nil) { _ in
            generation.withLockUnchecked {
                $0 += 1
                cache.removeAllObjects()
            }
        }
        return cache
    }()
    /// Counts the library's changes, so a lookup one of them overtook is not kept: it may have read the
    /// library as it was before.
    private static let generation = OSAllocatedUnfairLock(initialState: 0)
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
    /// its tracks' folders. `albumId` is the library's `"albumArtist|album"` key. Tracks with no
    /// album tag are skipped: their key is shared by every untagged file (per album artist), so one
    /// file's art would show on all of them, and on the "Unknown Album" tile (#1033).
    static func image(forAlbum albumId: String) async -> NSImage? {
        await cached("album:\(albumId)") {
            let tracks = MediaLibraryStore.shared.tracksForAlbum(albumId).filter { !($0.album ?? "").isEmpty }
            for track in tracks {
                if let image = await embeddedImage(in: track.url) { return image }
            }
            for folder in Set(tracks.map { $0.url.deletingLastPathComponent() }) {
                if let image = folderImage(in: folder) { return image }
            }
            return nil
        }
    }

    /// The playing local track's cover for the library background and Now Playing (the Art window,
    /// Control Center, `.wal` `<AlbumArt>`) and Plexamp skins: `image(for:)`, else a video's film poster, else an
    /// album cover from the iTunes Search API. Every other view stays offline on `image(for:)`.
    static func imageOrWeb(for track: Track) async -> NSImage? {
        if let image = await image(for: track.url) { return image }
        if track.mediaType == .video { return await LibraryArtwork.moviePoster(title: track.title, year: nil) }
        return await LibraryArtwork.web(artist: track.artist, album: track.album, title: track.title)
    }

    /// An artist's cover: the first of the albums they are album artist of that has one.
    static func image(forArtist name: String) async -> NSImage? {
        for album in MediaLibraryStore.shared.albumsForArtist(name) {
            if let image = await image(forAlbum: album.id) { return image }
        }
        return nil
    }

    /// The most folders `image(forFolder:)` looks in, and so the most albums it then asks, so a big tree without
    /// covers can't hold up the rest. An album's own lookup (`image(forAlbum:)`) has no limit, here as anywhere.
    private static let maxFolderTries = 40

    /// A folder's cover, for the Folders tab: its own, else that of the first folder below it that has one, in
    /// the tab's order: a folder before the folders in it, so an album's cover is found from its artist even
    /// when the tracks are all in disc folders. A folder's own cover is its first scanned file's embedded art,
    /// else a cover image in it. That image comes before the album's: one album name can span many folders (a
    /// compilation filed by artist), each with a cover of its own. Only when none of the folders has a picture
    /// are their albums asked, which may have one in a folder elsewhere.
    static func image(forFolder folder: URL) async -> NSImage? {
        await cached("folder:\(folder.path)") {
            let forms = MediaLibrary.watchFolderForms(folder)
            // Each folder's scanned files, by the folder's path below `folder`; empty for `folder` itself.
            var files: [[String]: [URL]] = [:]
            for file in MediaLibraryStore.shared.trackURLs(underFolderPaths: forms) {
                let path = file.deletingLastPathComponent().path
                guard let form = forms.first(where: { MediaLibrary.isPath(path, insideFolderPath: $0) }) else { continue }
                files[path.dropFirst(form.count).split(separator: "/").map(String.init), default: []].append(file)
            }
            var names: [[String]: Set<String>] = [:]
            for path in files.keys {
                for depth in path.indices { names[Array(path[..<depth]), default: []].insert(path[depth]) }
            }
            var folders: [[String]] = []
            func walk(_ path: [String]) {
                guard folders.count < maxFolderTries else { return }
                folders.append(path)
                for name in (names[path] ?? []).sorted(by: LocalFolderTree.inFinderOrder) { walk(path + [name]) }
            }
            walk([])

            for path in folders {
                if let first = files[path]?.first, let image = await embeddedImage(in: first) { return image }
                let directory = path.reduce(folder) { $0.appendingPathComponent($1, isDirectory: true) }
                if let image = folderImage(in: directory) { return image }
            }
            var asked: Set<String> = []
            for path in folders {
                guard let first = files[path]?.first,
                      let albumId = MediaLibraryStore.shared.albumId(containing: first),
                      asked.insert(albumId).inserted else { continue }
                if let image = await image(forAlbum: albumId) { return image }
            }
            return nil
        }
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
        let started = generation.withLock { $0 }
        let image = await resolve()
        generation.withLockUnchecked {
            if $0 == started { cache.setObject(Box(image), forKey: key) }
        }
        return image
    }
}
