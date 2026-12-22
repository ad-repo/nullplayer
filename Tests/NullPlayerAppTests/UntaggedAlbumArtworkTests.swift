import XCTest
@testable import NullPlayer

/// Files with no album tag share one album key; one such file's embedded art must not show on every
/// untagged file in the library (#1033), even when the artist name contains "|". A real album still
/// lends its art to its tracks that have none.
final class UntaggedAlbumArtworkTests: XCTestCase {
    func testUntaggedFileDoesNotBorrowAnotherUntaggedFilesArt() async throws {
        guard let ffmpeg = StreamRipper.resolveTool("ffmpeg") else { throw XCTSkip("ffmpeg not installed") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("UntaggedAlbumArtworkTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let art = folder.appendingPathComponent("art.png")
        let madeArt = try RipProcess.run(ffmpeg, ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "color=c=red:s=16x16",
                                                  "-frames:v", "1", art.path])
        XCTAssertEqual(madeArt.status, 0, madeArt.stderr)
        func mp3(_ name: String, withArt: Bool) throws -> URL {
            let file = folder.appendingPathComponent(name)
            let input = withArt ? ["-i", art.path, "-map", "0:a", "-map", "1:v", "-c:v", "png", "-disposition:v", "attached_pic"] : []
            let made = try RipProcess.run(ffmpeg, ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "sine=d=1"] + input
                                          + ["-c:a", "libmp3lame", "-id3v2_version", "3", file.path])
            XCTAssertEqual(made.status, 0, made.stderr)
            return file
        }
        let untaggedWithArt = try mp3("untagged-art.mp3", withArt: true)
        let untaggedNoArt = try mp3("untagged-none.mp3", withArt: false)
        let albumWithArt = try mp3("album-art.mp3", withArt: true)
        let albumNoArt = try mp3("album-none.mp3", withArt: false)
        let pipeWithArt = try mp3("pipe-art.mp3", withArt: true)
        let pipeNoArt = try mp3("pipe-none.mp3", withArt: false)

        let store = MediaLibraryStore.shared
        store.open(at: folder.appendingPathComponent("library.sqlite"))
        defer { store.close() }
        store.upsertTracks([
            LibraryTrack(url: untaggedWithArt, title: "t", artist: "Me"),
            LibraryTrack(url: untaggedNoArt, title: "t", artist: "Someone Else"),
            LibraryTrack(url: albumWithArt, title: "t", album: "Infinity Gene"),
            LibraryTrack(url: albumNoArt, title: "t", album: "Infinity Gene"),
            LibraryTrack(url: pipeWithArt, title: "t", albumArtist: "Some|Artist"),
            LibraryTrack(url: pipeNoArt, title: "t", albumArtist: "Some|Artist"),
        ].map { (track: $0, sig: nil) })

        let ownArt = await LocalArtwork.image(for: untaggedWithArt)
        XCTAssertNotNil(ownArt, "a file's own art")
        let borrowed = await LocalArtwork.image(for: untaggedNoArt)
        XCTAssertNil(borrowed, "an untagged file borrowed another untagged file's art")
        let unknownAlbumTile = await LocalArtwork.image(forAlbum: "|\(MediaLibraryStore.unknownAlbumName)")
        XCTAssertNil(unknownAlbumTile, "the Unknown Album tile showed an untagged file's art")
        let albumArt = await LocalArtwork.image(for: albumNoArt)
        XCTAssertNotNil(albumArt, "a tagged album's art reaches its track with none")
        let pipeBorrowed = await LocalArtwork.image(for: pipeNoArt)
        XCTAssertNil(pipeBorrowed, "an untagged file borrowed art when its artist name contains \"|\"")
    }

    /// An album keyed "albumArtist|album" whose album artist holds a "|" still lists its tracks (M130).
    func testAnAlbumArtistWithAPipeListsItsTracks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AlbumPipeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MediaLibraryStore.shared
        store.open(at: folder.appendingPathComponent("library.sqlite"))
        defer { store.close() }
        let tracks = [
            LibraryTrack(url: folder.appendingPathComponent("a.mp3"), title: "a", album: "X", albumArtist: "Some|Artist"),
            LibraryTrack(url: folder.appendingPathComponent("b.mp3"), title: "b", album: "X", albumArtist: "Some|Artist"),
            LibraryTrack(url: folder.appendingPathComponent("c.mp3"), title: "c", album: "Artist|X", albumArtist: "Other"),
            LibraryTrack(url: folder.appendingPathComponent("d.mp3"), title: "d", album: "Y|Z"),
        ]
        store.upsertTracks(tracks.map { (track: $0, sig: nil) })

        XCTAssertEqual(store.tracksForAlbum(MediaLibraryStore.albumId(of: tracks[0])).map(\.title), ["a", "b"])
        XCTAssertEqual(store.tracksForAlbum(MediaLibraryStore.albumId(of: tracks[3])).map(\.title), ["d"])
        XCTAssertEqual(store.tracksForAlbum("Other|Artist|X").map(\.title), ["c"])
    }

    /// A "&" in an artist name must stay inside the search term (the iTunes lookup for an
    /// artless local track's cover, #1033).
    @MainActor
    func testWebSearchKeepsAmpersandInsideTheTerm() throws {
        let term = "Earth, Wind & Fire Earth Wind"
        let url = try XCTUnwrap(LibraryArtwork.itunesSearchURL(term: term))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "term" }?.value, term)
        XCTAssertEqual(items.first { $0.name == "entity" }?.value, "album")
    }

    /// A "&" in a movie title stays inside TMDb's `query` value (M131).
    @MainActor
    func testMoviePosterSearchKeepsAmpersandInsideTheTitle() throws {
        let url = try XCTUnwrap(LibraryArtwork.tmdbMovieSearchURL(title: "Fast & Furious", year: 2009))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.map(\.name), ["query", "year"])
        XCTAssertEqual(items.first { $0.name == "query" }?.value, "Fast & Furious")
        XCTAssertEqual(items.first { $0.name == "year" }?.value, "2009")
    }

    func testUITestingLaunchesAllowNoArtworkNetwork() {
        XCTAssertFalse(AppDelegate.networkAllowed(arguments: ["NullPlayer", "--ui-testing"]))
        XCTAssertTrue(AppDelegate.networkAllowed(arguments: ["NullPlayer"]))
    }
}
