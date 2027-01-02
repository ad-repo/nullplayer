import XCTest
@testable import NullPlayer

@MainActor
final class PlexampLibraryTests: XCTestCase {
    private typealias Item = PlexampSkinLibrary.Item
    private typealias Playing = PlexampSkinLibrary.Playing

    private func album(_ title: String, _ artist: String, _ year: Int?, added: Double = 0, played: Date? = nil) -> Item {
        Item(id: "\(artist)|\(title)", title: title, artist: artist, year: year, tracks: 1, rating: -1, plays: .init(count: 1, last: played), added: added,
              playable: .tracks([]), track: Track(url: URL(fileURLWithPath: "/\(title).mp3"), title: title, artist: artist, album: title))
    }

    private func request(_ json: [String: Any]) throws -> PlexampListRequest { try XCTUnwrap(PlexampListRequest(json)) }

    func testAListHoldsWhatItAsksFor() async throws {
        let all = [album("B", "Cult", 1987, added: 1), album("Other", "Pelican", 2019, added: 9), album("A", "cult", 1984, added: 5), album("C", "Cult", nil)]
        // The song names a guest; its album's artist counts.
        let playing = Playing(album: "b", artist: "Cult feat. Guest")
        func titles(_ json: [String: Any]) async throws -> [String]? {
            try await PlexampSkinLibrary.make(request(json), playing: playing, picks: [], from: all)?.items.map(\.title)
        }
        let added = try await titles(["of": "albums", "sort": "added"])
        XCTAssertEqual(added, ["Other", "A", "B", "C"])
        let byArtist = try await titles(["of": ["moods", "albums"], "by": "artist", "sort": "year"])
        XCTAssertEqual(byArtist, ["C", "A", "B"], "those without a year first, then the oldest")
        let unsorted = try await titles(["of": "albums"]), newest = try await titles(["of": "albums", "by": "artist"])
        XCTAssertEqual(unsorted, ["A", "B", "C", "Other"])
        XCTAssertEqual(newest, ["B", "A", "C"], "an artist's newest first")
        let moods = try await titles(["of": "moods"])
        XCTAssertNil(moods, "can't be had, which is not the same as empty")
        let similar = try await titles(["of": "albums", "similar": "album"])
        XCTAssertNil(similar, "only Plex knows what sounds alike")
    }

    /// A library's songs are cut to the first N in title order when the list names no sort, not the first N the database gives.
    func testAWholeLibraryCutWithoutASortKeepsTheFirstTitles() {
        let songs = ["Zed", "Alpha", "Mid"].map { Item.song(Track(url: URL(fileURLWithPath: "/\($0).mp3"), title: $0), year: nil) }
        XCTAssertEqual(PlexampSkinLibrary.leadingSongs(songs, sort: nil, most: 2).map(\.title), ["Alpha", "Mid"])
    }

    /// The order Plexamp 5.1.0-beta.6 gives the same titles.
    func testTitlesSortWithoutTheirArticlesAndByTheirNumbers() {
        func order(_ titles: [String]) -> [String] { PlexampSkinLibrary.sorted(titles.map { album($0, "A", nil) }, by: "title").map(\.title) }
        XCTAssertEqual(order(["Vertikal", "The Long Road North", "Eternal Kingdom", "A Dawn To Fear", "Cult of Luna", "The Beyond", "Live at the Scala"]),
                       ["The Beyond", "Cult of Luna", "A Dawn To Fear", "Eternal Kingdom", "Live at the Scala", "The Long Road North", "Vertikal"])
        XCTAssertEqual(order(["1000 Homo DJs", "7 Seconds", "3rd Bass", "400 Blows"]), ["3rd Bass", "7 Seconds", "400 Blows", "1000 Homo DJs"])
        var filed = album("The The", "A", nil)
        filed.sortTitle = "Zed"
        XCTAssertEqual(PlexampSkinLibrary.sorted([filed, album("Yes", "A", nil)], by: "title").map(\.title), ["Yes", "The The"], "the server's own place for it")
    }

    /// A style and a genre of one title are two lists, so the one asked for is not the other's (a picked entry's cache key is its id).
    func testTwoTagsOfOneTitleAreTwoEntries() {
        let style = PlexampSkinLibrary.tag(PlexServerClient.Tag(title: "Ambient", kind: .style, key: "1"), bySong: false, from: [])
        let genre = PlexampSkinLibrary.tag(PlexServerClient.Tag(title: "Ambient", kind: .genre, key: "2"), bySong: false, from: [])
        XCTAssertNotEqual(style.id, genre.id)
    }

    /// A song's server title sort places it, not its display title: the server put "Alpha" first, as its titleSort.
    func testASongsServerTitleSortPlacesIt() {
        var zebra = Item.song(Track(url: URL(fileURLWithPath: "/z.mp3"), title: "Zebra"), year: nil)
        zebra.sortTitle = "Alpha"
        let beta = Item.song(Track(url: URL(fileURLWithPath: "/b.mp3"), title: "Beta"), year: nil)
        XCTAssertEqual(PlexampSkinLibrary.sorted([beta, zebra], by: "title").map(\.title), ["Zebra", "Beta"])
    }

    func testAPickedTagAsksForWhatHasIt() async throws {
        let all = [album("A", "Cult", 1984), album("B", "Pelican", 2019)]
        var tag = Item.group(.tag, "Doom", of: [])
        tag.fetchMembers = { [all[1]] }
        let found = try await PlexampSkinLibrary.make(request(["of": "albums", "by": "picked"]), playing: nil, picks: [tag], from: all)
        XCTAssertEqual(found?.items.map(\.title), ["B"])
    }

    private func songs(_ titles: [String], of album: Item, genre: String? = nil) -> Item {
        var album = album
        album.genre = genre
        album.playable = .tracks(titles.map { Track(url: URL(fileURLWithPath: "/\($0).mp3"), title: $0, artist: album.artist, album: album.title) })
        return album
    }

    func testArtistsGenresAndSongsAreMadeFromTheAlbums() async throws {
        let all = [songs(["b1", "b2"], of: album("B", "Cult", 1987), genre: "Rock"), songs(["a1"], of: album("A", "cult", 1984), genre: "rock"),
                   songs(["p1"], of: album("P", "Pelican", 2019), genre: "Metal")]
        let playing = Playing(album: "B", artist: "Cult", song: "b2", genre: "Metal")
        func made(_ json: [String: Any], picks: [Item] = []) async throws -> [Item]? {
            try await PlexampSkinLibrary.make(request(json), playing: playing, picks: picks, from: all)?.items
        }
        let artists = try await made(["of": "artists"])
        XCTAssertEqual(artists?.map(\.title), ["Cult", "Pelican"])
        XCTAssertEqual(PlexampSkinLibrary.place(of: playing, in: artists ?? []), 0)
        let genres = try await made(["of": ["styles", "genres"], "by": "album"])
        XCTAssertEqual(genres?.map(\.title), ["Rock"], "no source has styles, so its genres")
        let own = try await made(["of": "genres", "by": ["track", "album"]])
        XCTAssertEqual(own?.map(\.title), ["Metal"], "the song's own before its album's")
        let album = try await made(["of": "tracks", "by": "album"])
        XCTAssertEqual(album?.map(\.title), ["b1", "b2"])
        XCTAssertEqual(PlexampSkinLibrary.place(of: playing, in: album ?? []), 1)
        let every = try await made(["of": "tracks"])
        XCTAssertNil(every, "a whole library's songs can't be had")
        // Artist, then one of its albums: the albums stay the artist's as the songs become the album's.
        let cult = try XCTUnwrap(artists?.first), a = all[1]
        let albums = try await made(["of": "albums", "by": "picked", "sort": "year"], picks: [cult, a])
        XCTAssertEqual(albums?.map(\.title), ["A", "B"])
        let songs = try await made(["of": "tracks", "by": "picked"], picks: [cult, a])
        XCTAssertEqual(songs?.map(\.title), ["a1"])
        let plays = try await cult.songs()
        XCTAssertEqual(plays.map(\.title), ["a1", "b1", "b2"], "oldest album first")
        let epoch = TrackVerb.currentPlayEpoch
        XCTAssertTrue(PlexampSkinLibrary().perform("play", on: try XCTUnwrap(genres?.first), in: nil))
        XCTAssertEqual(TrackVerb.currentPlayEpoch, epoch, "a genre only opens")
        let ofGenre = try await made(["of": "albums", "by": "picked"], picks: [XCTUnwrap(genres?.first)])
        XCTAssertEqual(ofGenre?.map(\.title), ["B"])
    }

    /// The steps as Plexamp 5.1.0-beta.6 took them on the same skin.
    func testPicksAndScreensStepBack() throws {
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": "albums"])]
        library.screenRequests = ["page": try XCTUnwrap(PlexampScreenRequest(["seconds": 0.4])), "auto": try XCTUnwrap(PlexampScreenRequest(["opens": "lists.mine"]))]
        let artist = Item.group(.artist, "Cult", of: []), a = album("A", "Cult", 1984), b = album("B", "Cult", 1987)
        library.pick(artist, in: "artists")
        library.pick(a, in: "mine")
        library.pick(b, in: "mine")
        XCTAssertEqual(library.picks.map(\.item.title), ["Cult", "B"], "another of the same list takes its place")
        library.pick(artist, in: "artists")
        XCTAssertEqual(library.picks.count, 1)
        library.showScreen("page")
        library.pick(a, in: "mine")
        XCTAssertTrue(library.back(), "the last pick first")
        XCTAssertEqual(library.lastPicked?.title, "Cult", "the one gone back to is the picked one")
        XCTAssertTrue(library.back())
        XCTAssertEqual(library.upScreen, "page")
        XCTAssertEqual(library.lastPicked?.title, "Cult", "its words stay as its page leaves")
        XCTAssertTrue(library.back())
        XCTAssertNil(library.upScreen)
        XCTAssertFalse(library.back())
        (library.items["mine"], library.lists["mine"]) = ([a, b], PlexampLibraryList(state: .ready, entries: [a.entry, b.entry]))
        func follow() { library.followScreen(holds: { _ in true }, place: { _ in nil }) }
        library.showScreen("auto"); follow()
        XCTAssertEqual(library.picks.map(\.item.title), ["A"], "it opens on the first")
        library.unpick(); follow()
        XCTAssertEqual(library.upScreen, "auto", "unpick goes to its list")
        XCTAssertTrue(library.picks.isEmpty)
        _ = library.back()
        library.showScreen("auto"); follow()
        XCTAssertTrue(library.back(), "one step in is one step out")
        XCTAssertNil(library.upScreen)
    }

    func testOnlyTheKeysOfTheScreenThatIsUpCanBePressed() throws {
        let key: [String: Any] = ["type": "button", "action": "next", "style": ["width": 40, "height": 40]]
        let json: [String: Any] = ["format": 0, "name": "s", "landscape": "root", "screens": ["page": ["seconds": 0.4]],
                                   "root": ["type": "box", "style": ["flex": 1], "children": [key, ["type": "box", "screen": "page", "children": [key]]]]]
        func keys(_ screen: PlexampScreen?) throws -> [Bool] {
            let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/s.json"), name: "s", json: json, root: nil)), shaders: nil)
            stage.content.screens = screen.map { ["page": $0] } ?? [:]
            _ = stage.frame(window: CGSize(width: 600, height: 600), pixelRatio: 1)
            var found: [Bool] = []
            try XCTUnwrap(stage.lastScene).visit { if $0.type == "button" { found.append($0.isControl) } }
            return found
        }
        XCTAssertEqual(try keys(nil), [true], "a screen that is away isn't there")
        var screen = PlexampScreen(isUp: true)
        XCTAssertEqual(try keys(screen), [false, true])
        screen.move(0.2, over: 0.4)
        XCTAssertEqual(screen.shown, 0.5)
        screen.isUp = false
        XCTAssertEqual(try keys(screen), [true, false], "one that is leaving is drawn and dead")
    }

    func testPlayedSortsByWhenAndReadsAsDaysAndWords() async throws {
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 2)))
        let all = [album("Never", "A", nil), album("Old", "A", nil, played: now - 48 * 86400), album("New", "A", nil, played: now - 3 * 3600)]
        let sorted = try await PlexampSkinLibrary.make(request(["of": "albums", "sort": "played"]), playing: nil, picks: [], from: all)
        XCTAssertEqual(sorted?.items.map(\.title), ["New", "Old", "Never"])
        // As measured in Plexamp 5.1.0-beta.6: three hours ago was yesterday, by the calendar.
        func read(_ last: Date?) -> [String?] {
            let f = PlexampPlays(count: 1, last: last).fields(now: now)
            return [f["lastPlayed"]?.text, f["lastPlayed.words"]?.text]
        }
        XCTAssertEqual(read(now - 3 * 3600), ["1", "3 hours ago"])
        XCTAssertEqual(read(now - 48 * 86400), ["48", "2 months ago"])
        XCTAssertEqual(read(now - 330 * 86400), ["330", "a year ago"])
        XCTAssertEqual(read(nil), ["-1", ""])
    }

    /// Local plays come from `play_events` (what playback records), by file and by album in one read; skipped events aren't plays.
    func testLocalPlaysAreReadFromTheRecordedEvents() throws {
        let store = MediaLibraryStore.makeForTesting()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PlexampLibraryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { store.close(); try? FileManager.default.removeItem(at: dir) }
        store.open(at: dir.appendingPathComponent("library.sqlite"))
        let a = URL(fileURLWithPath: "/music/a.mp3"), b = URL(fileURLWithPath: "/music/b.mp3"), now = Date()
        store.upsertTracks([(track: LibraryTrack(url: a, title: "a", artist: "X", album: "Al", albumArtist: "X"), sig: nil),
                            (track: LibraryTrack(url: b, title: "b", artist: "X", album: "Al", albumArtist: "X"), sig: nil)])
        for (url, at, skipped) in [(a, now - 100, false), (a, now - 50, false), (b, now - 10, false), (a, now - 5, true)] {
            store.insertPlayEvent(trackId: nil, trackURL: url.absoluteString, title: nil, artist: nil, album: nil, genre: nil, playedAt: at,
                                  durationListened: 1, source: "local", skipped: skipped)
        }
        let file = store.playTotals(forURL: a)
        XCTAssertEqual(file.count, 2)
        XCTAssertEqual(try XCTUnwrap(file.last).timeIntervalSince1970, (now - 50).timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.playTotals(forURL: URL(fileURLWithPath: "/music/none.mp3")).count, 0)
        let songs = store.localSongPlayTotals()
        XCTAssertEqual([songs["file:///music/a.mp3"]?.count, songs["file:///music/b.mp3"]?.count], [2, 1], "a song's plays, skipped ones not")
        let album = try XCTUnwrap(store.localAlbumPlayTotals()["X|Al"])
        XCTAssertEqual(album.count, 3)
        XCTAssertEqual(try XCTUnwrap(album.last).timeIntervalSince1970, (now - 10).timeIntervalSince1970, accuracy: 0.001)
    }

    /// The probe's `player_own` cell (l39-names.json): `player.lyricsOn` is the engine's flag, whatever the skin's own `lyricsOn` is.
    func testThePlayersLyricsFlagIsTheEnginesNotTheSkinsOwn() throws {
        let machine = try compiled("state float lyricsOn = 7.0;\nout bool engine;\nout bool own;\nvoid main() { engine = player.lyricsOn; own = lyricsOn == 7.0 && float(player.lyricsOn) < 2.0; }")
        machine.inputs["lyricsOn"] = .bool(false)
        machine.runMain()
        XCTAssertFalse(machine["engine"].truth, "down: the engine's flag, not the skin's 7.0 that a dotted lookup would give")
        XCTAssertTrue(machine["own"].truth)
        machine.inputs["lyricsOn"] = .bool(true)
        machine.runMain()
        XCTAssertTrue(machine["engine"].truth && machine["own"].truth)
    }

    private func compiled(_ program: String) throws -> PlexampMachine {
        try PlexampSkinProgram.makeMachine(program: program, library: nil, settings: [], published: [])
    }

    func testAPlayersDottedNameIsTheEnginesEvenBesideTheSkinsOwn() throws {
        let machine = try compiled("state float lyricsOn = 7.0;\nout bool ok;\nvoid main() { ok = lyricsOn == 7.0 && player.playing == playing && player.guestDj == \"\"; }")
        machine.inputs["playing"] = .bool(true)
        machine.runMain()
        XCTAssertTrue(machine["ok"].truth)
        for name in ["nonsense", "track", "player"] {
            XCTAssertThrowsError(try compiled("out float x;\nvoid main() { x = player.\(name); }"), name)
        }
    }

    // MARK: - On a stage

    private func stage(_ nodes: String, albums: Int, program: String = "") throws -> PlexampSkinStage {
        let json = #"""
        { "name": "l", "scale": { "fit": [400, 400] }, "lists": { "all": { "of": "albums" }, "other": { "of": "albums" } },
          "program": "\#(program)", "root": { "type": "box", "style": { "flex": 1 }, "children": [\#(nodes)] } }
        """#
        let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l",
                                         json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
        let stage = PlexampSkinStage(skin: try PlexampSkin(package: package), shaders: nil)
        stage.content.hasLibrary = true
        stage.content.lists["all"] = PlexampLibraryList(state: .ready, entries: (0..<albums).map { .init(title: "Album \($0)") })
        return stage
    }

    private func draw(_ stage: PlexampSkinStage) throws -> PlexampSceneNode {
        XCTAssertNotNil(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
        return try XCTUnwrap(stage.lastScene).root
    }

    private func index(_ node: PlexampSceneNode) -> Int? {
        if case .album(_, let index, _)? = node.source { return index } else { return nil }
    }

    func testABrowsedListOfThousandsLaysOutOnlyTheRowsInView() throws {
        let list = #"{ "type": "repeat", "of": "lists.all", "browse": true, "style": { "flex": 1 }, "item": { "type": "button", "action": "open", "style": { "height": 50, "marginBottom": 10 } } }"#
        let stage = try stage(list, albums: 6000)
        _ = try draw(stage)
        stage.browseLibrary(try draw(stage).children[0], by: -60 * 100 - 5)
        var rows = try draw(stage).children[0].children
        XCTAssertLessThan(rows.count, 12)
        XCTAssertEqual(rows.first { index($0) == 100 }?.frame.minY ?? 0, -5, accuracy: 0.01)
        XCTAssertEqual(rows.first?.frame.height, 50)
        // Held at both ends.
        stage.browseLibrary(try draw(stage).children[0], by: -1_000_000)
        rows = try draw(stage).children[0].children
        XCTAssertEqual(rows.last.flatMap(index), 5999)
        XCTAssertEqual(rows.last?.frame.maxY ?? 0, 390, accuracy: 0.5)
        stage.browseLibrary(try draw(stage).children[0], by: 1_000_000)
        XCTAssertEqual(try draw(stage).children[0].children.first?.frame.minY, 0)
    }

    func testAListIsAskedForOnlyWhileSomethingShowingReadsIt() throws {
        func asked(_ nodes: String, program: String = "") throws -> Set<String> {
            let stage = try stage(nodes, albums: 0, program: program)
            _ = try draw(stage)
            return stage.askedLists
        }
        let other = #"{ "type": "repeat", "of": "lists.other", "item": { "type": "box" } }"#
        XCTAssertEqual(try asked(other), ["other"])
        XCTAssertEqual(try asked(#"{ "type": "box", "when": "=lists.available > 5", "children": [\#(other)] }"#), [])
        XCTAssertEqual(try asked(#"{ "type": "box", "when": "=lists.all.state == 1 && playing" }"#), ["all"], "it waits for its own list")
    }

    func testAListMadeForAnotherArtistLoadsAgainWithoutTheOldAlbums() throws {
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": "albums", "by": "artist"])]
        (library.source, library.sourceReadAt, library.asked) = (.local, Date(), ["mine"])
        func playing(_ title: String, _ artist: String) -> Track { Track(url: URL(fileURLWithPath: "/\(title).mp3"), title: title, artist: artist, album: title) }
        library.follow(playing("B", "Cult"), onChange: nil)
        library.items["mine"] = [album("B", "Cult", 1987), album("A", "Cult", 1984)]
        library.lists["mine"] = PlexampLibraryList(state: .ready, entries: [.init(title: "B"), .init(title: "A")], current: 0)
        library.drawn = ["mine": 0..<2]
        // Another artist's track makes the list another one: it is loading, and what it showed goes with it.
        library.follow(playing("Z", "Pelican"), onChange: nil)
        var content = PlexampSkinContent()
        library.show(&content) { _ in nil }
        XCTAssertEqual(content.lists["mine"]?.state, .loading)
        XCTAssertEqual(content.lists["mine"]?.entries.count, 0)
    }

    /// An artist's entry shows their own picture, whatever else the skin reads, and an album's cover where none is known.
    func testAnArtistsEntryShowsTheirOwnPicture() throws {
        func loaded(thumb: String?, of item: Item? = nil) throws -> [Track] {
            let library = PlexampSkinLibrary()
            library.requests = ["mine": try request(["of": "artists"])]
            (library.source, library.sourceReadAt, library.asked) = (.local, Date(), ["mine"])
            library.readsArtistPicture = item != nil
            var artist = item ?? Item.group(.artist, "Cult", of: [album("B", "Cult", 1987)])
            artist.artistTrack = Item.artist("Cult", thumb: thumb, server: "s")
            library.items["mine"] = [artist]
            library.lists["mine"] = PlexampLibraryList(state: .ready, entries: [.init(title: "Cult")], current: 0)
            library.drawn = ["mine": 0..<1]
            var content = PlexampSkinContent()
            library.show(&content) { _ in nil }
            return library.inView
        }
        XCTAssertEqual(try loaded(thumb: nil).map(\.title), ["B"])
        XCTAssertEqual(try loaded(thumb: "/library/metadata/9/thumb").map(\.artworkThumb), ["/library/metadata/9/thumb", nil], "and its album stays its fallback")
        let listed = try loaded(thumb: "/library/metadata/9/thumb", of: album("B", "Cult", 1987))
        XCTAssertEqual(listed.map(\.artworkThumb), [nil, "/library/metadata/9/thumb"], "an album's, for `itemArtist`, is kept while it shows")
    }

    /// An artist whose picture fails to load keeps its album's cover, as its row did before the picture was asked for.
    func testAnArtistsRowFallsBackToItsAlbumCoverWhenThePictureIsMissing() throws {
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": "artists"])]
        (library.source, library.sourceReadAt, library.asked) = (.local, Date(), ["mine"])
        var artist = Item.group(.artist, "Cult", of: [album("B", "Cult", 1987)])
        artist.artistTrack = Item.artist("Cult", thumb: "/library/metadata/9/thumb", server: "s")
        library.items["mine"] = [artist]
        library.lists["mine"] = PlexampLibraryList(state: .ready, entries: [.init(title: "Cult")], current: 0)
        library.drawn = ["mine": 0..<1]
        var content = PlexampSkinContent()
        let cover = try XCTUnwrap(try XCTUnwrap(CGContext.premultipliedSRGB(width: 2, height: 2)).makeImage())
        library.show(&content) { $0.title == "B" ? cover : nil }
        XCTAssertTrue(content.lists["mine"]?.entries[0].cover === cover)
    }

    /// A settled trail over a row keeps its picture: the artist's picture that arrives after it settled is drawn, not the cover it held.
    func testASettledTrailShowsAnArtistPictureThatArrivesLater() throws {
        let row = #"{ "type": "feedback", "settle": 1, "style": { "width": 400, "height": 400 }, "children": [{ "type": "art", "image": "itemArtist", "style": { "width": 400, "height": 400 } }] }"#
        let stage = try stage(#"{ "type": "repeat", "of": "lists.all", "count": 1, "item": \#(row) }"#, albums: 1)
        func plain(_ color: NSColor) throws -> CGImage {
            let c = try XCTUnwrap(CGContext.premultipliedSRGB(width: 20, height: 20))
            c.setFillColor(color.cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
            return try XCTUnwrap(c.makeImage())
        }
        func centre() throws -> [Int] {
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
            let c = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: 200, y: 200))
            return [c.redComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
        }
        stage.content.lists["all"]?.entries[0].cover = try plain(NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        stage.machine.inputs["realDt"] = .float(1.0 / 60); stage.machine.inputs["dt"] = .float(1.0 / 60)
        for t in [1.0, 2.0, 4.0] { stage.machine.inputs["realTime"] = .float(t); stage.machine.inputs["time"] = .float(t); _ = try centre() }
        XCTAssertEqual(try centre(), [0, 255], "settled on the cover")
        stage.content.lists["all"]?.entries[0].artistCover = try plain(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        stage.machine.inputs["realTime"] = .float(5); stage.machine.inputs["time"] = .float(5)
        XCTAssertEqual(try centre(), [255, 0], "the artist's picture once it has come")
    }

    /// The settle check reads an `art`'s picture as the `art` itself binds it: an expression on `self` that the trail's own
    /// frame settles one way and the row's own frame draws another must not keep the trail on the cover.
    func testASettledTrailChecksTheSameArtistPictureItDraws() throws {
        let row = #"{ "type": "feedback", "settle": 1, "as": "row", "style": { "width": 400, "height": 400 }, "children": [{ "type": "art", "as": "pic", "image": "= self.as == \"row\" ? \"item\" : \"itemArtist\"", "style": { "width": 400, "height": 400 } }] }"#
        let stage = try stage(#"{ "type": "repeat", "of": "lists.all", "count": 1, "item": \#(row) }"#, albums: 1)
        func plain(_ color: NSColor) throws -> CGImage {
            let c = try XCTUnwrap(CGContext.premultipliedSRGB(width: 20, height: 20))
            c.setFillColor(color.cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
            return try XCTUnwrap(c.makeImage())
        }
        func centre() throws -> [Int] {
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
            let c = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: 200, y: 200))
            return [c.redComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
        }
        stage.content.lists["all"]?.entries[0].cover = try plain(NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        stage.machine.inputs["realDt"] = .float(1.0 / 60); stage.machine.inputs["dt"] = .float(1.0 / 60)
        for t in [1.0, 2.0, 4.0] { stage.machine.inputs["realTime"] = .float(t); stage.machine.inputs["time"] = .float(t); _ = try centre() }
        XCTAssertEqual(try centre(), [0, 255], "settled on the cover, which an artist's picture with none yet falls back to")
        stage.content.lists["all"]?.entries[0].artistCover = try plain(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        stage.machine.inputs["realTime"] = .float(5); stage.machine.inputs["time"] = .float(5)
        XCTAssertEqual(try centre(), [255, 0], "the artist's picture once it has come")
    }

    func testTheWindowIsToldWhatIsDrawnAndWhatIsBrowsed() throws {
        let list = #"{ "type": "repeat", "of": "lists.all", "count": 10, "item": { "type": "box", "style": { "height": 10 } } }"#
        let plain = try stage(list, albums: 500)
        plain.content.lists["all"]?.current = 400
        _ = try draw(plain)
        XCTAssertEqual(plain.libraryRows, ["all": 0..<10], "it begins at its first entry, wherever the one playing is")
        XCTAssertTrue(plain.listViews.isEmpty)
        let browsed = try stage(list.replacingOccurrences(of: #""count": 10"#, with: #""browse": true"#), albums: 0)
        _ = try draw(browsed)
        XCTAssertEqual(Array(browsed.listViews.keys), ["all"], "known before its first entries, so all of them are loaded")
    }

    func testARandomListIsWholeUntilItIsCut() async throws {
        let all = (0..<201).map { album("Album \($0)", "Cult", nil) }
        let made = try await PlexampSkinLibrary.make(request(["of": "albums", "sort": "random"]), playing: nil, picks: [], from: all)
        XCTAssertEqual(made?.items.count, 201, "a browsed random list is all of them; the app cuts one that isn't browsed at 200")
    }

    func testAnAlbumWithoutAnAlbumArtistIsByItsTracks() {
        let track = Track(url: URL(fileURLWithPath: "/a.mp3"), title: "A", artist: "Cult", album: "Love")
        XCTAssertEqual(PlexampSkinLibrary.albumArtist(nil, track), "Cult")
        XCTAssertEqual(PlexampSkinLibrary.albumArtist("", track), "Cult")
        XCTAssertEqual(PlexampSkinLibrary.albumArtist("Pelican", track), "Pelican", "an explicit album artist stays authoritative")
        XCTAssertEqual(PlexampSkinLibrary.albumArtist(nil, nil), "")
    }

    func testAPressOnAnAlbumTheListNoLongerHoldsDoesNothing() {
        let library = PlexampSkinLibrary()
        library.items["mine"] = [album("B", "Cult", 1987)]
        XCTAssertTrue(library.perform("play", on: "mine", 0, id: "Pelican|Other"), "handled, so the key is not taken as a player key")
    }

    func testAShorterListReplacingADeeplyScrolledOneShowsItsEnd() throws {
        let list = #"{ "type": "repeat", "of": "lists.all", "browse": true, "style": { "flex": 1 }, "item": { "type": "button", "action": "open", "style": { "height": 50, "marginBottom": 10 } } }"#
        let stage = try stage(list, albums: 6000)
        _ = try draw(stage)
        stage.browseLibrary(try draw(stage).children[0], by: -60 * 100 - 5)
        stage.content.lists["all"] = PlexampLibraryList(state: .ready, entries: (0..<3).map { .init(title: "Short \($0)") })
        let rows = try draw(stage).children[0].children
        XCTAssertEqual(rows.compactMap { index($0) }, [0, 1, 2])
    }

    func testAListReadInAnItemOrAtTheRootIsAsked() throws {
        func asked(_ root: String) throws -> Set<String> {
            let json = #"{ "name": "l", "scale": { "fit": [400, 400] }, "lists": { "all": { "of": "albums" }, "other": { "of": "albums" } }, "root": \#(root) }"#
            let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l",
                                             json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
            let stage = PlexampSkinStage(skin: try PlexampSkin(package: package), shaders: nil)
            stage.content.hasLibrary = true
            _ = try draw(stage)
            return stage.askedLists
        }
        // An item's own `when` reads a list that the repeat's entries wait on.
        let item = try asked(#"{ "type": "box", "children": [{ "type": "repeat", "of": "lists.other", "item": { "type": "box", "when": "=lists.all.length > 0" } }] }"#)
        XCTAssertEqual(item, ["all", "other"])
        XCTAssertEqual(try asked(#"{ "type": "repeat", "of": "lists.all", "item": { "type": "box" } }"#), ["all"], "a root that is a repeat")
    }

    func testASourceWhoseLibraryChangesLoadsAgain() throws {
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": "albums"])]
        library.asked = ["mine"]
        library.follow(nil, onChange: nil)
        library.items["mine"] = [album("B", "Cult", 1987)]
        // The library the lists came from is not the one the manager has now, with the source the same.
        library.sourceLibrary = "Another library"
        library.sourceReadAt = .distantPast
        library.follow(nil, onChange: nil)
        XCTAssertNil(library.items["mine"], "what the other library held goes")
    }

    /// A library that changed is read again once it has settled, and what a list holds stays until then.
    func testAChangedLibraryIsReadAgainBehindWhatShows() async throws {
        let store = MediaLibraryStore.shared, dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store.close(); store.open(at: dir.appendingPathComponent("library.sqlite"))
        defer { store.close(); try? FileManager.default.removeItem(at: dir) }
        func add(_ album: String) {
            store.upsertTracks([(track: LibraryTrack(url: URL(fileURLWithPath: "/music/\(album).mp3"), title: album, artist: "X", album: album, albumArtist: "X"), sig: nil)])
        }
        add("One")
        let library = PlexampSkinLibrary()
        library.requests = ["all": try request(["of": "albums"])]
        library.asked = ["all"]
        func titles() -> [String]? { library.items["all"]?.map(\.title) }
        func follow(until done: () -> Bool) async throws {
            for _ in 0..<200 where !done() {
                (library.source, library.sourceReadAt) = (.local, Date())
                library.follow(nil, onChange: nil)
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        try await follow { titles() == ["One"] }
        XCTAssertEqual(titles(), ["One"])
        add("Two")
        NotificationCenter.default.post(name: PlexManager.libraryContentDidPreloadNotification, object: nil)
        XCTAssertNil(library.changedAt, "another source's change")
        NotificationCenter.default.post(name: MediaLibrary.libraryDidChangeNotification, object: nil)
        library.follow(nil, onChange: nil)
        XCTAssertEqual(titles(), ["One"], "not before it has settled")
        library.changedAt = Date() - PlexampSkinLibrary.settles - 1
        library.follow(nil, onChange: nil)
        XCTAssertEqual(library.lists["all"]?.state, .ready, "what it held shows meanwhile")
        try await follow { titles() == ["One", "Two"] }
        XCTAssertEqual(titles(), ["One", "Two"])
    }

    func testAPickedListRefreshedWhileBackAtItsPickFillsAgainWhenPickedAgain() async throws {
        let store = MediaLibraryStore.shared, dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store.close(); store.open(at: dir.appendingPathComponent("library.sqlite"))
        defer { store.close(); try? FileManager.default.removeItem(at: dir) }
        func add(_ album: String, _ artist: String) {
            store.upsertTracks([(track: LibraryTrack(url: URL(fileURLWithPath: "/music/\(album).mp3"), title: album, artist: artist, album: album, albumArtist: artist), sig: nil)])
        }
        add("One", "X")
        add("Two", "Y")
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": "albums", "by": "picked"])]
        (library.source, library.sourceReadAt, library.asked) = (.local, Date(), ["mine"])
        func titles() -> [String]? { library.items["mine"]?.map(\.title) }
        func follow(until done: () -> Bool) async throws {
            for _ in 0..<200 where !done() {
                (library.source, library.sourceReadAt) = (.local, Date())
                library.follow(nil, onChange: nil)
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        library.pick(.group(.artist, "X", of: [album("One", "X", nil)]), in: "artists")
        try await follow { titles() == ["One"] }
        XCTAssertEqual(titles(), ["One"])
        // Back out of the pick, then the library changes and its lists are made again with no pick.
        _ = library.back()
        library.changedAt = Date() - PlexampSkinLibrary.settles - 1
        for _ in 0..<30 {
            library.follow(nil, onChange: nil)
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(titles(), ["One"], "what it held stays until it is made again")
        // Picked again: the list must fill for X, not stay as the refresh left it.
        library.pick(.group(.artist, "X", of: [album("One", "X", nil)]), in: "artists")
        try await follow { titles() == ["One"] }
        XCTAssertEqual(titles(), ["One"], "the refreshed list is not read again for the same pick")
    }

    func testATrackListHoldsWhileItsSongsChangeWithinAGenre() throws {
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": "genres", "by": "track"])]
        (library.source, library.sourceReadAt, library.asked) = (.local, Date(), ["mine"])
        func playing(_ title: String) -> Track { Track(url: URL(fileURLWithPath: "/\(title).mp3"), title: title, artist: "Cult", album: "B", genre: "Rock") }
        library.follow(playing("B1"), onChange: nil)
        library.lists["mine"] = PlexampLibraryList(state: .ready, entries: [.init(title: "Rock")])
        library.follow(playing("B2"), onChange: nil)
        XCTAssertEqual(library.lists["mine"]?.state, .ready, "another song of the same genre makes the same list")
    }

    func testGoingIntoAnEntryOfAListOfTwoKindsLeavesItAsItIs() throws {
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": ["artists", "tracks"], "by": "picked"])]
        (library.source, library.sourceReadAt, library.asked) = (.local, Date(), ["mine"])
        library.pick(.group(.tag, "Rock", of: []), in: "genres")
        library.follow(nil, onChange: nil)
        let artist = Item.group(.artist, "Cult", of: [])
        library.lists["mine"] = PlexampLibraryList(state: .ready, entries: [artist.entry])
        library.pick(artist, in: "mine")
        library.follow(nil, onChange: nil)
        XCTAssertEqual(library.lists["mine"]?.state, .ready, "its tracks would change, but it shows artists")
    }

    func testAChangedScreenMakesItsListsAgain() throws {
        let library = PlexampSkinLibrary()
        library.requests = ["mine": try request(["of": "albums"])]
        library.screenRequests = ["page": try XCTUnwrap(PlexampScreenRequest(["seconds": 0.4]))]
        library.lists["mine"] = PlexampLibraryList(state: .ready, entries: [album("A", "Cult", 1984).entry])
        library.screenRequests = ["page": try XCTUnwrap(PlexampScreenRequest(["seconds": 0.8]))]
        XCTAssertTrue(library.lists.isEmpty, "a skin whose screens differ starts its lists over")
    }

    func testOnlyTheKeysOfAPickedEntryAreTakenAsPicked() {
        XCTAssertEqual(PlexampAction(key: "open:picked"), .picked("open"))
        XCTAssertEqual(PlexampAction(key: "flip:picked"), .flip("picked"), "a variable named picked")
        XCTAssertNil(PlexampAction(key: "lyric:picked"))
    }
}
