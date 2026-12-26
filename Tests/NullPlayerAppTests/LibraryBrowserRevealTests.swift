import XCTest
@testable import NullPlayer

/// Go to Artist and Go to Album for a playing track (a Plexamp skin's `showArtist`, `showAlbum`).
@MainActor
final class LibraryBrowserRevealTests: XCTestCase {
    private func track(server: String?, artist: String?) -> Track {
        Track(url: URL(string: "http://reveal-test.invalid/a.mp3")!, title: "a", artist: artist, album: "Love",
              plexRatingKey: server.map { _ in "42" }, plexServerId: server)
    }

    func testAPlayingTracksArtistAndAlbumAreOnItsOwnServer() throws {
        let model = LibraryBrowserModel(keyPrefix: "RevealTests")
        let (source, target) = try XCTUnwrap(model.revealTarget(of: track(server: "one", artist: "The Cult")))
        XCTAssertEqual(source, .plex(serverId: "one"))
        XCTAssertEqual(target.artist.name, "The Cult")
        XCTAssertEqual(target.album?.name, "Love")
        XCTAssertNil(model.revealTarget(of: track(server: "one", artist: nil)), "no artist named")
        XCTAssertNil(model.revealTarget(of: track(server: nil, artist: "The Cult")), "not in the library")
    }

    /// A press while the artist is listed selects it there, with no load of its own.
    func testAListedArtistIsSelectedWithoutALoad() {
        let model = LibraryBrowserModel(keyPrefix: "RevealTests")
        let saved = LibraryBrowserSource.load()
        defer { saved?.save() }
        model.currentSource = .plex(serverId: "one")
        model.browseMode = .artists
        model.loadState = .idle
        model.displayItems = [LibraryBrowserItem(id: "1", title: "The Cult", info: nil, indentLevel: 0, hasChildren: true, type: .localArtist(Artist(id: "1", name: "The Cult", albums: [])))]
        let generation = model.loadGeneration
        for _ in 0..<3 { model.reveal(track(server: "one", artist: "The Cult"), album: false) }
        XCTAssertEqual(model.selectedIndices, [0])
        XCTAssertEqual(model.loadGeneration, generation)
    }
}
