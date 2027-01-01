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
        let (source, target) = try XCTUnwrap(model.playingTrackRevealTarget(track(server: "one", artist: "The Cult")))
        XCTAssertEqual(source, .plex(serverId: "one"))
        XCTAssertEqual(target.artist.name, "The Cult")
        XCTAssertEqual(target.album?.name, "Love")
        XCTAssertNil(model.playingTrackRevealTarget(track(server: "one", artist: nil)), "no artist named")
        XCTAssertNil(model.playingTrackRevealTarget(track(server: nil, artist: "The Cult")), "not in the library")
    }

    /// A press while the artist is listed selects it there, with no load of its own.
    func testAListedArtistIsSelectedWithoutALoad() {
        let model = LibraryBrowserModel(keyPrefix: "RevealTests")
        // Setting the source saves it to the real defaults key: put back what was there, or none (nil removes it).
        let key = LibraryBrowserSource.userDefaultsKey
        let saved = UserDefaults.standard.data(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        model.currentSource = .plex(serverId: "one")
        model.browseMode = .artists
        model.loadState = .idle
        model.displayItems = [LibraryBrowserItem(id: "1", title: "The Cult", info: nil, indentLevel: 0, hasChildren: true, type: .localArtist(Artist(id: "1", name: "The Cult", albums: [])))]
        let generation = model.loadGeneration
        for _ in 0..<3 { model.reveal(track(server: "one", artist: "The Cult"), album: false) }
        XCTAssertEqual(model.selectedIndices, [0])
        model.selectedIndices = []
        model.reveal(.init(artist: .init(id: nil, name: "The Cult")))
        XCTAssertEqual(model.selectedIndices, [0], "the row menu's Go to Artist")
        XCTAssertEqual(model.loadGeneration, generation)

        model.selectedIndices = []
        model.loadState = .loading
        model.reveal(.init(artist: .init(id: nil, name: "The Cult")))
        XCTAssertEqual(model.loadGeneration, generation, "the load under way is waited for")
        model.loadState = .idle
        model.resolvePendingReveal()
        XCTAssertEqual(model.selectedIndices, [0])
    }

    func testAQueuesPlaylistIsFoundByItsSourceAndId() {
        func row(_ id: String) -> (LibraryBrowserSource, String)? { QueuePlaylist(name: "Mix", id: id).libraryRow }
        let file = QueuePlaylist(file: URL(fileURLWithPath: "/tmp/Night Drive.m3u")).libraryRow
        XCTAssertEqual(file?.source, .local)
        XCTAssertEqual(file?.id, URL(fileURLWithPath: "/tmp/Night Drive.m3u").standardizedFileURL.path)
        XCTAssertEqual(row("plex:one:42")?.0, .plex(serverId: "one"))
        XCTAssertEqual(row("emby:one:a:b")?.1, "a:b", "an id may hold a colon")
        XCTAssertNil(row("plex::42"), "no server named")
        XCTAssertNil(row("nonsense"))
    }

    /// The row is waited for while its tab loads, and selected once it is there.
    func testAPlaylistIsSelectedOnceItsTabHasLoaded() {
        let model = LibraryBrowserModel(keyPrefix: "RevealTests")
        model.browseMode = .plists
        model.displayItems = []
        model.loadState = .loading
        model.pendingReveal = .playlist("2")
        model.resolvePendingReveal()
        XCTAssertNotNil(model.pendingReveal)
        model.displayItems = ["1", "2"].map { .init(id: $0, title: "Same name", info: nil, indentLevel: 0, hasChildren: true, type: .localArtist(Artist(id: $0, name: $0, albums: []))) }
        model.loadState = .idle
        model.resolvePendingReveal()
        XCTAssertEqual(model.selectedIndices, [1])
        XCTAssertNil(model.pendingReveal)
    }
}
