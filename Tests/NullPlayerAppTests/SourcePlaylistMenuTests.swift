import AppKit
import XCTest
@testable import NullPlayer
@testable import NullPlayerCore

/// **Open Playlist ▸** in the playlist menus.
@MainActor
final class SourcePlaylistMenuTests: XCTestCase {
    private struct Refused: Error {}
    private var engine: AudioEngine!
    /// What the source answers, once `answers` is let go.
    private var answer: Result<[String], Error> = .success([])
    private var asked = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    private var source: SourcePlaylists!
    private var savedSource: Data?

    override func setUp() async throws {
        _ = NSApplication.shared
        savedSource = UserDefaults.standard.data(forKey: "BrowserSource")
        LibraryBrowserSource.local.save()
        engine = AudioEngine()
    }

    override func tearDown() async throws {
        held.forEach { $0.resume() }
        held = []
        source = nil
        UserDefaults.standard.set(savedSource, forKey: "BrowserSource")
    }

    private func makeMenu() -> SourcePlaylistMenu {
        source = SourcePlaylists(engine: engine, list: { [self] _ in
            asked += 1
            await withCheckedContinuation { held.append($0) }
            return try answer.get().map { name in
                let url = URL(fileURLWithPath: "/nullplayer-tests/\(name).m3u")
                return .init(id: url.absoluteString, name: name, playable: .localPlaylist(url))
            }
        })
        return SourcePlaylistMenu(playlists: source)
    }

    /// Lets every question asked so far be answered, and the menus hear of it.
    private func letAnswer() async throws {
        try await wait("the source was not asked") { !self.held.isEmpty }
        held.forEach { $0.resume() }
        held = []
        try await wait("no answer") { !self.source.isListing }
    }

    private func wait(_ failure: String, until condition: () -> Bool) async throws {
        let deadline = Date(timeIntervalSinceNow: 5)
        while !condition(), Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertTrue(condition(), failure)
    }

    private func offered(_ menu: SourcePlaylistMenu) -> NSMenu {
        PlaylistMenuBuilder.menu(target: PlexampQueueMenuTarget(), state: .init(selectedRows: [], hasTracks: false), openPlaylist: { menu.item() })
    }

    private func playlists(_ menu: NSMenu) -> NSMenu? { menu.item(withTitle: "Open Playlist")?.submenu }
    private func titles(_ menu: NSMenu) -> [String]? { playlists(menu)?.items.map(\.title) }

    func testTheFirstMenuIsFilledWhileItIsOpen() async throws {
        answer = .success(["Rock", "blues"])
        let menu = makeMenu()
        XCTAssertEqual(asked, 0, "nothing is looked up before a menu opens")
        let open = offered(menu)
        XCTAssertEqual(open.items.prefix(3).map(\.title), ["Play", "Open Playlist", ""])
        XCTAssertEqual(titles(open), ["Loading…"])
        XCTAssertEqual(playlists(open)?.items[0].isEnabled, false)
        try await letAnswer()
        XCTAssertEqual(titles(open), ["blues", "Rock"])
        XCTAssertEqual(titles(offered(menu)), ["blues", "Rock"])
        XCTAssertEqual(asked, 1, "listed once, not at every menu")
    }

    /// A Plexamp skin's own menu, which has no Play.
    func testAPlayersMenuHasItFirst() async throws {
        answer = .success(["Rock"])
        let menu = makeMenu(), host = NSMenu()
        host.addItem(withTitle: "Skins", action: nil, keyEquivalent: "")
        PlaylistMenuBuilder.offerFirst(menu.item(), in: host)
        XCTAssertEqual(host.items.map(\.title), ["Open Playlist", "", "Skins"])
        try await letAnswer()
        XCTAssertEqual(titles(host), ["Rock"])
    }

    func testASourceWithoutPlaylistsAddsNothingOnceThatIsKnown() async throws {
        let menu = makeMenu(), open = offered(menu)
        try await letAnswer()
        XCTAssertEqual(titles(open), ["No Playlists"])
        XCTAssertEqual(offered(menu).items.prefix(2).map(\.title), ["Play", ""])
    }

    func testRadioAndYouTubeHaveNoneToLoad() {
        for source in [LibraryBrowserSource.radio, .youtube] {
            source.save()
            XCTAssertNil(makeMenu().item(), "\(source)")
        }
        XCTAssertEqual(asked, 0)
    }

    func testAFailedListIsAskedAgainByTheNextMenu() async throws {
        answer = .failure(Refused())
        let menu = makeMenu(), open = offered(menu)
        try await letAnswer()
        XCTAssertEqual(titles(open), ["Couldn't Load Playlists"])
        answer = .success(["Rock"])
        let next = offered(menu)
        XCTAssertEqual(titles(next), ["Loading…"])
        try await letAnswer()
        XCTAssertEqual(titles(next), ["Rock"])
    }

    func testTheOpenOneIsCheckedAndManyAreListedByLetter() async throws {
        answer = .success(["Rock", "Soul"])
        let menu = makeMenu()
        _ = offered(menu)
        try await letAnswer()
        engine.queuePlaylist = LibraryPlayable.localPlaylist(URL(fileURLWithPath: "/nullplayer-tests/Soul.m3u")).queuePlaylist
        XCTAssertEqual(playlists(offered(menu))?.items.map(\.state), [.off, .on])

        answer = .success((0...PlaylistMenuBuilder.flatPlaylistLimit).map { "B\($0)" } + ["Soul"])
        NotificationCenter.default.post(name: MediaLibrary.libraryDidChangeNotification, object: nil)
        try await letAnswer()
        let letters = try XCTUnwrap(playlists(offered(menu)))
        XCTAssertEqual(letters.items.map(\.title), ["B", "S"])
        XCTAssertEqual(letters.items.map(\.state), [.off, .on])
    }

    /// The Playlist window in both looks, a Plexamp skin's queue and a `.wmz` skin's pane and window. A `.wal`
    /// playlist's needs a skin.
    func testEveryPlaylistMenuHasIt() async throws {
        answer = .success(["Rock"])
        let shared = SourcePlaylistMenu.shared
        SourcePlaylistMenu.shared = makeMenu()
        defer { SourcePlaylistMenu.shared = shared }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let frame = NSRect(x: 0, y: 0, width: 300, height: 300)
        let menus = [PlaylistView(frame: frame).menu(for: event), ModernPlaylistView(frame: frame).menu(for: event),
                     PlexampQueueMenuTarget().menu(row: 0), WMPPlaylistSurfaceView(frame: frame).menu(for: event)]
        for menu in menus {
            let menu = try XCTUnwrap(menu)
            XCTAssertEqual(menu.items.prefix(3).map(\.title), ["Play", "Open Playlist", ""])
        }
        let window = try XCTUnwrap(WMPMainView(frame: frame).menu(for: event))
        XCTAssertEqual(window.items.prefix(2).map(\.title), ["Open Playlist", ""])
        try await letAnswer()
        XCTAssertEqual(titles(window), ["Rock"], "the menu opened last")
    }
}
