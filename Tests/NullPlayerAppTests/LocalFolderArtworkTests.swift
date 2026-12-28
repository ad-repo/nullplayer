import AppKit
import XCTest
@testable import NullPlayer

/// Which cover a folder in the Folders tab shows (#1259). The tracks are empty files, so every cover is
/// a `cover.png` or `folder.png`, told apart by its width.
final class LocalFolderArtworkTests: XCTestCase {
    private var root: URL!
    private let store = MediaLibraryStore.shared

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("LocalFolderArtworkTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store.open(at: root.appendingPathComponent("library.sqlite"))
    }

    override func tearDownWithError() throws {
        // The store is the one every test shares: back to the test run's own library, not left closed.
        store.open()
        try FileManager.default.removeItem(at: root)
    }

    private func folder(_ path: String) -> URL { root.appendingPathComponent(path) }

    /// Adds scanned tracks, each with an album of its own unless `album` names one. `spelling` turns a file's
    /// URL into the one to store.
    private func addTracks(_ paths: [String], album: String? = nil, spelling: (URL) throws -> URL = { $0 }) throws {
        let tracks = try paths.map { path in
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
            return LibraryTrack(url: try spelling(file), title: path, album: album ?? path)
        }
        store.upsertTracks(tracks.map { (track: $0, sig: nil) })
    }

    /// The URL a directory listing gives for a file, which is what a scan stores.
    private func listed(_ file: URL) throws -> URL {
        let folder = try FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        return try XCTUnwrap(folder.first { $0.lastPathComponent == file.lastPathComponent })
    }

    private func tracks(under path: String) -> [URL] {
        store.trackURLs(underFolderPaths: MediaLibrary.watchFolderForms(folder(path)))
    }

    private func addPicture(_ path: String, width: Int) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 8, bitsPerSample: 8,
                                                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
    }

    /// The width of the picture a folder shows, nil for none.
    private func shown(_ path: String) async -> Int? {
        await LocalArtwork.image(forFolder: folder(path))?.representations.first?.pixelsWide
    }

    func testAnAlbumFolderShowsItsCover() async throws {
        try addTracks(["Artist/Album/1.mp3", "Artist/Album/2.mp3"], album: "Album")
        try addPicture("Artist/Album/cover.png", width: 11)
        let album = await shown("Artist/Album")
        XCTAssertEqual(album, 11)
    }

    func testAnArtistFolderShowsItsOwnPictureElseItsFirstCover() async throws {
        try addTracks(["A/Album 10/1.mp3", "A/Album 2/1.mp3", "A/Album 1/1.mp3", "B/Album/1.mp3"])
        try addPicture("A/Album 10/cover.png", width: 20)
        try addPicture("A/Album 2/cover.png", width: 12)
        try addPicture("B/Album/cover.png", width: 13)
        try addPicture("B/folder.png", width: 14)
        let first = await shown("A")
        XCTAssertEqual(first, 12, "Album 1 has no cover, and 2 comes before 10")
        let own = await shown("B")
        XCTAssertEqual(own, 14, "the artist's own picture")
    }

    func testABigAlbumWithoutACoverDoesNotHideTheNextOnes() async throws {
        try addTracks((1...60).map { "Artist/A/\($0).mp3" } + ["Artist/B/1.mp3"])
        try addPicture("Artist/B/cover.png", width: 15)
        let artist = await shown("Artist")
        XCTAssertEqual(artist, 15)
    }

    /// A compilation filed by artist is one album in many folders, each with its own picture. The rest of the
    /// library shows any one of them; a folder shows its own.
    func testAFolderShowsItsOwnPictureWhenItsAlbumSpansMany() async throws {
        try addTracks((1...8).map { "Artist \($0)/Now/\($0).mp3" }, album: "Now")
        for number in 1...8 { try addPicture("Artist \(number)/Now/cover.png", width: 30 + number) }
        for number in 1...8 {
            let artist = await shown("Artist \(number)")
            XCTAssertEqual(artist, 30 + number)
        }
    }

    /// With no picture in the folder, its album's elsewhere still does.
    func testAFolderWithoutAPictureShowsItsAlbumsElsewhere() async throws {
        try addTracks(["Disc 1/1.mp3", "Disc 2/1.mp3"], album: "Double")
        try addPicture("Disc 1/cover.png", width: 19)
        let second = await shown("Disc 2")
        XCTAssertEqual(second, 19)
    }

    func testAFolderTakesNoCoverFromOneWhoseNameStartsTheSame() async throws {
        try addTracks(["Yes/Album/1.mp3", "Yesterday/Album/1.mp3", "Yes & No/Album/1.mp3"])
        try addPicture("Yesterday/Album/cover.png", width: 16)
        try addPicture("Yes & No/Album/cover.png", width: 17)
        let yes = await shown("Yes")
        XCTAssertNil(yes)
        XCTAssertEqual(tracks(under: "Yes").count, 1)
        let missing = await shown("Nothing here")
        XCTAssertNil(missing)
    }

    /// A folder name full of characters a URL escapes.
    func testTracksUnderAFolderWithAnAwkwardNameAreFound() throws {
        let paths = ["Beyoncé & Jay-Z #1?/100% [Live]/1.mp3", "Beyoncé & Jay-Z #1?/2.mp3"]
        try addTracks(paths)
        store.upsertTracks([(track: LibraryTrack(url: try XCTUnwrap(URL(string: "https://example.com/1.mp3")), title: "web"), sig: nil)])
        XCTAssertEqual(Set(tracks(under: "Beyoncé & Jay-Z #1?").map(\.lastPathComponent)), ["1.mp3", "2.mp3"])
        XCTAssertEqual(tracks(under: "").count, 2)
    }

    /// A directory listing escapes ";" and a URL built from a path does not, so the library holds both.
    func testTracksUnderAFolderWithASemicolonAreFoundInEitherSpelling() async throws {
        try addTracks(["Brahms; Schumann/Trios/1.mp3"], spelling: listed)
        try addTracks(["Brahms; Schumann/Lieder/2.mp3"]) { URL(fileURLWithPath: $0.path) }
        try addPicture("Brahms; Schumann/Trios/cover.png", width: 21)
        let stored = tracks(under: "Brahms; Schumann").map(\.absoluteString)
        XCTAssertEqual(stored.count, 2)
        XCTAssertEqual(stored.filter { $0.contains("%3B") }.count, 1, "one of each spelling")
        let composers = await shown("Brahms; Schumann")
        XCTAssertEqual(composers, 21)
    }

    /// An album in disc folders: its cover lies in a folder that holds no track itself.
    func testAnArtistFolderShowsTheCoverOfAnAlbumInDiscFolders() async throws {
        try addTracks(["Artist/Album/CD1/1.mp3", "Artist/Album/CD2/1.mp3"], album: "Album")
        try addPicture("Artist/Album/cover.png", width: 22)
        let artist = await shown("Artist")
        XCTAssertEqual(artist, 22)
        let album = await shown("Artist/Album")
        XCTAssertEqual(album, 22)
    }

    /// The first folder is the tab's first: "Album" comes before "Album (Deluxe)" there, though not when
    /// whole paths are compared, where "Album (Deluxe)" comes before "Album/CD1".
    func testAnArtistFolderShowsTheCoverOfTheFirstAlbumTheTabLists() async throws {
        try addTracks(["Artist/Album (Deluxe)/1.mp3", "Artist/Album/CD1/1.mp3", "Artist/Album - Live/1.mp3"])
        try addPicture("Artist/Album (Deluxe)/cover.png", width: 23)
        try addPicture("Artist/Album/CD1/cover.png", width: 24)
        try addPicture("Artist/Album - Live/cover.png", width: 25)
        XCTAssertEqual(LocalFolderTree.rows(roots: [folder("Artist")], expanded: []).first?.title, "Album")
        let artist = await shown("Artist")
        XCTAssertEqual(artist, 24)
    }

    /// Names the tab's order holds equal, which a set hands over in an order of its own each launch.
    func testFoldersWhoseNamesDifferInDiacriticsOnlyAreTriedInOneOrder() async throws {
        XCTAssertTrue(LocalFolderTree.inFinderOrder("Bjork", "Björk"))
        XCTAssertFalse(LocalFolderTree.inFinderOrder("Björk", "Bjork"))
        XCTAssertTrue(LocalFolderTree.inFinderOrder("Bjork", "Bjorn"), "and still after every name that differs more")
        XCTAssertTrue(LocalFolderTree.inFinderOrder("Björk", "Bjorn"))
        for number in 1...8 {
            try addTracks(["\(number)/Björk/1.mp3", "\(number)/Bjork/1.mp3"])
            try addPicture("\(number)/Björk/cover.png", width: 26)
            try addPicture("\(number)/Bjork/cover.png", width: 27)
            XCTAssertEqual(LocalFolderTree.rows(roots: [folder("\(number)")], expanded: []).first?.title, "Bjork")
            let cover = await shown("\(number)")
            XCTAssertEqual(cover, 27)
        }
    }

    /// The Folders tab lists a new watch folder before its scan has added a file.
    func testAFolderSeenBeforeItsScanGetsItsCoverAfterwards() async throws {
        try addPicture("Artist/Album/cover.png", width: 18)
        let before = await shown("Artist")
        XCTAssertNil(before)
        try addTracks(["Artist/Album/1.mp3"])
        NotificationCenter.default.post(name: MediaLibrary.libraryDidChangeNotification, object: nil)
        let after = await shown("Artist")
        XCTAssertEqual(after, 18)
    }

    @MainActor
    private func source(_ key: String, retries: Bool, load: @escaping () async -> NSImage?) -> LibraryRowThumbnails.Source {
        var source = LibraryRowThumbnails.Source(key: key, load: load)
        source.retriesOnLibraryChange = retries
        return source
    }

    @MainActor
    func testTheThumbnailsAskAgainForAFolderRowOnceTheLibraryChanges() async {
        var asked = 0
        func ask(_ key: String, retries: Bool = false) async {
            _ = await LibraryRowThumbnails.shared.previewImage(for: source(key, retries: retries) { asked += 1; return nil })
        }
        let folder = "local-folder:\(root.path)", album = "local-album:\(root.path)", server = "plex-server/plex:\(root.path)"
        for _ in 1...2 {
            await ask(folder, retries: true)
            await ask(album)
            await ask(server)
        }
        XCTAssertEqual(asked, 3, "a row without art is asked for once")
        NotificationCenter.default.post(name: MediaLibrary.libraryDidChangeNotification, object: nil)
        await ask(folder, retries: true)
        await ask(album)
        await ask(server)
        XCTAssertEqual(asked, 4, "only the folder again")
    }

    /// A load that was running while the library changed may have read it as it was before.
    @MainActor
    func testAFolderRowLoadingWhileTheLibraryChangesIsAskedForAgain() async {
        var asked = 0
        var isFirstHeld = true
        let source = source("local-folder:\(root.path)/loading", retries: true) {
            asked += 1
            // Held by a flag it polls, not a continuation: leaving this test waits for `first`, so a load that
            // started after the test had given up on it would wait for a resume that never comes.
            let isFirst = asked == 1
            while isFirst, isFirstHeld { try? await Task.sleep(nanoseconds: 1_000_000) }
            return nil
        }
        async let first = LibraryRowThumbnails.shared.previewImage(for: source)
        for _ in 0..<2000 where asked == 0 { try? await Task.sleep(nanoseconds: 1_000_000) }
        guard asked == 1 else {
            isFirstHeld = false
            _ = await first
            return XCTFail("the first load did not start")
        }
        NotificationCenter.default.post(name: MediaLibrary.libraryDidChangeNotification, object: nil)
        let redraw = expectation(forNotification: LibraryRowThumbnails.didLoadNotification, object: nil)
        isFirstHeld = false
        _ = await first
        await fulfillment(of: [redraw], timeout: 5)
        _ = await LibraryRowThumbnails.shared.previewImage(for: source)
        XCTAssertEqual(asked, 2, "the change overtook the first load")
        _ = await LibraryRowThumbnails.shared.previewImage(for: source)
        XCTAssertEqual(asked, 2, "and the second stands")
    }

    @MainActor
    func testAFolderRowHasACover() throws {
        let model = LibraryBrowserModel(keyPrefix: "Classic")
        let art = LibraryBrowserArt(model: model, isBackgroundEnabled: { false })
        let row = LibraryBrowserItem(LocalFolderTree.Row.folder(folder("Artist"), indent: 0))
        XCTAssertEqual(art.itemArtwork(for: row).cacheKey, "local-folder:\(folder("Artist").path)")
        XCTAssertEqual(art.rowThumbnailSource(for: row)?.retriesOnLibraryChange, true)
    }
}
