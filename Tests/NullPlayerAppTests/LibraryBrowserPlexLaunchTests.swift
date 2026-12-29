import XCTest
import NullPlayerCore
@testable import NullPlayer

/// A launch with the library open on Plex: the browser is created before plex.tv has listed the servers.
@MainActor
final class LibraryBrowserPlexLaunchTests: XCTestCase {
    private let plex = PlexManager.shared
    private let home = LibraryBrowserSource.plex(serverId: "home")
    private var savedSource: LibraryBrowserSource?
    private var realSession: URLSession!

    override func setUp() async throws {
        savedSource = LibraryBrowserSource.load()
        realSession = plex.authClient.session
        PlexStub.reset()
        PlexStub.exchangeDefaultConfiguration()
        plex.authClient.session = URLSession(configuration: .default)
    }

    override func tearDown() async throws {
        await plex.serverRefreshTask?.value
        plex.unlinkAccount()
        // The preload that follows a connection still finishes; one not yet begun finds no server.
        try await wait("preload") { !self.plex.isPreloading }
        PlexStub.exchangeDefaultConfiguration()
        plex.authClient.session = realSession
        (savedSource ?? .local).save()
    }

    /// The saved login is read, which starts the launch's own listing.
    private func readLogin() {
        let account = Data(#"{"id":1,"uuid":"u","username":"x","email":"x@example.com","title":"x","authToken":"t"}"#.utf8)
        _ = KeychainHelper.shared.setPlexAccount(try! JSONDecoder().decode(PlexAccount.self, from: account))
        plex.loadSavedAccount()
    }

    /// Starts the launch's own listing, then opens the library, saved on `source`, before it is answered.
    private func launch(on source: LibraryBrowserSource) -> LibraryBrowserModel {
        readLogin()
        source.save()
        let model = LibraryBrowserModel(keyPrefix: "Classic")
        model.browseMode = .artists
        model.reloadData()
        return model
    }

    private func wait(_ what: String, line: UInt = #line, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(condition(), what, line: line)
    }

    private var isHomeConnected: Bool { plex.currentServer?.id == "home" }

    /// Every error the list shows from now on.
    private func errors(shownBy model: LibraryBrowserModel) -> () -> [String] {
        var shown: [String] = []
        model.onChange = { [unowned model] _ in if let message = model.errorMessage { shown.append(message) } }
        return { shown }
    }

    private func settle() async throws { try await Task.sleep(nanoseconds: 400_000_000) }

    func testTheLibraryStaysOnPlexWhileItsServersAreListed() async throws {
        let model = launch(on: home)
        XCTAssertEqual(model.currentSource, home)
        XCTAssertEqual(LibraryBrowserSource.load(), home)
        XCTAssertTrue(model.isLoading)
        var shown: [LibraryBrowserSource] = []
        model.onChange = { [unowned model] _ in shown.append(model.currentSource) }
        try await wait("loaded") { model.loadState == .idle && self.isHomeConnected }
        XCTAssertTrue(shown.allSatisfy { $0 == home }, "never another source on the way")
        XCTAssertEqual(PlexStub.connections, 1, "the launch's own connection is waited for, not made again")
    }

    func testAServerNoLongerOnTheAccountGivesWayToTheFirst() async throws {
        let model = launch(on: .plex(serverId: "gone"))
        XCTAssertEqual(model.currentSource, .plex(serverId: "gone"))
        try await wait("first server") { model.currentSource == self.home && model.loadState == .idle }
    }

    func testAServerThatIsOffIsAnErrorNotAnEndlessReconnect() async throws {
        PlexStub.offServers = ["home"]
        let model = launch(on: home)
        try await wait("error") { model.errorMessage != nil && self.plex.serverRefreshTask != nil }
        try await settle()
        let tried = PlexStub.connections
        XCTAssertEqual(tried, 1)
        try await settle()
        XCTAssertEqual(PlexStub.connections, tried, "it stopped trying")
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.currentSource, home)

        PlexStub.offServers = []
        model.refreshCurrentSource()
        try await wait("Refresh connects") { model.loadState == .idle && self.isHomeConnected }
    }

    func testAnAccountWithoutServersIsAnErrorNotAnEndlessListing() async throws {
        PlexStub.servers = []
        let model = launch(on: home)
        try await settle()
        try await settle()
        let listed = PlexStub.listings
        XCTAssertLessThanOrEqual(listed, 3)
        try await settle()
        XCTAssertEqual(PlexStub.listings, listed, "it stopped asking")
        XCTAssertEqual(model.errorMessage, "Server not found")
    }

    func testUnlinkingTheAccountClearsTheList() async throws {
        let model = launch(on: home)
        try await wait("loaded") { model.loadState == .idle && self.isHomeConnected }
        plex.unlinkAccount()
        try await settle()
        XCTAssertEqual(model.loadState, .idle)
        XCTAssertTrue(model.needsPlexLink)
    }

    func testRefreshListsTheServersWhenTheLaunchCouldNot() async throws {
        PlexStub.plexTVIsUp = false
        let model = launch(on: home)
        await plex.serverRefreshTask?.value
        try await settle()
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(LibraryBrowserSource.load(), home)

        PlexStub.plexTVIsUp = true
        let listed = PlexStub.listings
        model.refreshCurrentSource()
        let errors = errors(shownBy: model)
        try await wait("listing") { PlexStub.listings == listed + 1 }
        model.refreshCurrentSource()
        try await wait("Refresh connects") { model.loadState == .idle && self.isHomeConnected }
        XCTAssertEqual(errors(), [], "the second Refresh waits for the first one's listing")
        XCTAssertEqual(PlexStub.listings, listed + 1)
        XCTAssertEqual(PlexStub.connections, 1)
    }

    /// Refresh on Local Files scans folders, so there the source menu is the way back to the servers.
    func testTheSourceMenuListsTheServersWhenTheLaunchCouldNot() async throws {
        PlexStub.plexTVIsUp = false
        let model = launch(on: .local)
        await plex.serverRefreshTask?.value
        let actions = LibraryBrowserActions(
            model: model, host: .init(view: { NSView() }, presentLinkSheet: {}, ratingStarColor: { .yellow }, busyChanged: {}))
        PlexStub.plexTVIsUp = true
        let refresh = try XCTUnwrap(actions.sourceMenu().item(withTitle: "Refresh Plex Servers"))
        _ = refresh.target?.perform(refresh.action, with: refresh)
        try await wait("connected") { self.isHomeConnected }

        let refreshed = actions.sourceMenu()
        XCTAssertNotNil(refreshed.item(withTitle: "home"))
        XCTAssertNil(refreshed.item(withTitle: "Refresh Plex Servers"))
        XCTAssertEqual(model.currentSource, .local)
    }

    func testAnotherTabPickedWhilePlexConnectsWaitsForTheSameConnection() async throws {
        PlexStub.offServers = ["home"]
        let model = launch(on: home)
        try await wait("error") { model.errorMessage != nil }
        await plex.serverRefreshTask?.value
        try await settle()

        PlexStub.offServers = []
        let tried = PlexStub.connections
        model.refreshCurrentSource()
        let errors = errors(shownBy: model)
        try await wait("connecting") { PlexStub.connections == tried + 1 }
        model.selectTab(.albums, doubleClick: false)
        try await wait("loaded") { model.loadState == .idle && self.isHomeConnected }
        try await settle()
        XCTAssertEqual(errors(), [])
        XCTAssertEqual(PlexStub.connections, tried + 1)
    }

    /// The launch connects to the server used last, the library to the one it was left on.
    func testTheLibrarysServerIsNotTheOneUsedLast() async throws {
        PlexStub.servers = ["other", "home"]
        for off in [["other"], []] as [Set<String>] {
            plex.unlinkAccount()
            PlexStub.offServers = off
            UserDefaults.standard.set("other", forKey: "PlexCurrentServerID")
            let model = launch(on: home)
            let errors = errors(shownBy: model)
            try await wait("loaded") { model.loadState == .idle && self.isHomeConnected }
            await plex.serverRefreshTask?.value
            try await settle()
            XCTAssertEqual(errors(), [], "the other server's failure is not this one's")
            XCTAssertTrue(isHomeConnected, "the launch does not take the library's server away")
            XCTAssertEqual(model.currentSource, home)
        }
    }

    func testAServerThatDoesNotAnswerIsNotWaitedForOnceAnotherIsPicked() async throws {
        PlexStub.servers = ["other", "home"]
        PlexStub.silentServers = ["other"]
        UserDefaults.standard.set("other", forKey: "PlexCurrentServerID")
        let model = launch(on: .plex(serverId: "other"))
        try await wait("connecting") { PlexStub.connections == 1 }
        let picked = Date(), errors = errors(shownBy: model)
        model.currentSource = home
        try await wait("loaded") { model.loadState == .idle && self.isHomeConnected }
        XCTAssertLessThan(Date().timeIntervalSince(picked), 2, "an address that does not answer takes 5 seconds")
        await plex.serverRefreshTask?.value
        try await settle()
        XCTAssertEqual(errors(), [])
        XCTAssertTrue(isHomeConnected)
        guard case .connected = plex.connectionState else { return XCTFail("\(plex.connectionState)") }
    }

    func testAServerThatCannotListItsLibrariesIsNotConnected() async throws {
        PlexStub.librariesStatus = 503
        let model = launch(on: home)
        try await wait("error") { model.errorMessage != nil }
        await plex.serverRefreshTask?.value
        try await settle()
        XCTAssertEqual(model.errorMessage, "Server error: 503")
        XCTAssertNil(plex.currentServer)

        PlexStub.librariesStatus = 200
        model.refreshCurrentSource()
        try await wait("Refresh connects") { model.loadState == .idle && self.isHomeConnected }
        XCTAssertEqual(plex.currentLibrary?.title, "Music")
    }

    func testAConnectionLeftOverFromAnUnlinkedAccountSetsNothing() async throws {
        let model = launch(on: home)
        try await wait("connecting") { PlexStub.connections == 1 }
        plex.unlinkAccount()
        try await settle()
        XCTAssertNil(plex.currentServer)
        XCTAssertNil(model.errorMessage)
        guard case .disconnected = plex.connectionState else { return XCTFail("\(plex.connectionState)") }
    }

    func testUnlinkingAsTheServersArriveIsNotAnError() async throws {
        let model = launch(on: home)
        var isUnlinked = false
        let observer = NotificationCenter.default.addObserver(
            forName: PlexManager.serversDidChangeNotification, object: plex, queue: nil
        ) { _ in
            // After the listing, before whoever waits for it.
            DispatchQueue.main.async { if !isUnlinked { isUnlinked = true; self.plex.unlinkAccount() } }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try await wait("unlinked") { isUnlinked }
        await plex.serverRefreshTask?.value
        try await settle()
        XCTAssertNil(model.errorMessage)
        guard case .disconnected = plex.connectionState else { return XCTFail("\(plex.connectionState)") }
    }

    func testAnotherSourcePickedWhilePlexConnectsStays() async throws {
        let model = launch(on: home)
        model.currentSource = .radio
        await plex.serverRefreshTask?.value
        try await settle()
        XCTAssertEqual(model.currentSource, .radio)
    }

    /// The login can be unreadable for one launch: access to the Keychain is asked for after an update.
    func testLocalShownForWantOfTheAccountIsNotSaved() {
        plex.unlinkAccount()
        home.save()
        let model = LibraryBrowserModel(keyPrefix: "Classic")
        XCTAssertEqual(model.currentSource, .local)
        XCTAssertEqual(LibraryBrowserSource.load(), home)
        model.currentSource = .local
        XCTAssertEqual(LibraryBrowserSource.load(), .local, "picked by the user")
    }

    func testLocalShownForWantOfTheAccountGivesWayWhenItIsBack() async throws {
        plex.unlinkAccount()
        home.save()
        let model = LibraryBrowserModel(keyPrefix: "Classic"), picked = LibraryBrowserModel(keyPrefix: "Classic")
        picked.currentSource = .local
        home.save()
        XCTAssertEqual(LibraryBrowserSource.restored(), .local)
        readLogin()
        try await wait("loaded") { model.currentSource == self.home && model.loadState == .idle && self.isHomeConnected }
        XCTAssertEqual(LibraryBrowserSource.restored(), home, "what a .wmz skin shows")
        XCTAssertEqual(picked.currentSource, .local, "Local picked by the user stays")
    }

    func testAWMPCatalogWhoseSourceWasReplacedMeanwhileIsDropped() async throws {
        readLogin()
        await plex.serverRefreshTask?.value
        for replaced in [.local, home] {
            let library = WMPLibrarySource()
            replaced.save()
            // Main is not free for the newer one before the older has read its source and waits.
            let newer = Task {
                LibraryBrowserSource.radio.save()
                _ = await library.rebuild()
            }
            let olderChangedIt = await library.rebuild()
            await newer.value
            XCTAssertFalse(olderChangedIt)
            XCTAssertEqual(library.catalog.sourceID, "radio", "\(replaced)")
        }
    }

    func testAWMPCatalogBeingReplacedIsNotFilledFromTheNewSource() async throws {
        readLogin()
        await plex.serverRefreshTask?.value
        let library = WMPLibrarySource()
        LibraryBrowserSource.local.save()
        _ = await library.rebuild()
        home.save()
        let demand = Task { await library.fetch("query:search:x") }
        _ = await library.rebuild()
        XCTAssertEqual(library.catalog.sourceID, "plex:home")
        let isFetched = await demand.value
        XCTAssertFalse(isFetched, "Plex is not asked while the catalog is still Local Files")
    }

    /// Runs `body` over a `.wmz` skin on `home`, its menu that of `playlists`. Its one button saves the current
    /// playlist's name, which `current` reads, and its other plays the first of its own list, as the pointer
    /// moving over it does.
    private func overAWMPSkin(_ body: (_ playlists: SourcePlaylists, _ view: () -> WMPMainView?, _ current: () -> String?) async throws -> Void) async throws {
        readLogin()
        await plex.serverRefreshTask?.value
        home.save()
        let suite = "WMPOpenPlaylist.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let importer = WMPSkinImporter(directoryURL: try WMPSkinTestSupport.temporaryDirectory(), defaults: defaults)
        _ = try await importer.importSkin(from: WMPSkinTestSupport.makeArchive([WMPTestArchiveEntry("skin.wms", data: Data("""
        <THEME><VIEW id="main" width="120" height="80"><SUBVIEW id="probe" left="0" top="0" width="60" height="80" backgroundColor="#224466"
          onClick="JScript:theme.savePreference('current',player.currentPlaylist.name);"/><SUBVIEW id="first" left="60" top="0" width="60"
          height="80" backgroundColor="#446622" onClick="JScript:player.currentPlaylist = player.playlistCollection.getAll().item(0);"
          onMouseOver="JScript:player.currentPlaylist = player.playlistCollection.getAll().item(0);"
          selectedItem_onChange="JScript:player.currentPlaylist = player.playlistCollection.getAll().item(0);"/></VIEW></THEME>
        """.utf8))], filename: "OpenPlaylist.wmz"))
        let engine = WindowManager.shared.audioEngine, volume = engine.volume, shared = SourcePlaylistMenu.shared
        let playlists = SourcePlaylists(engine: engine)
        SourcePlaylistMenu.shared = SourcePlaylistMenu(playlists: playlists)
        engine.volume = 0
        engine.clearPlaylist()
        defer { engine.stop(); engine.clearPlaylist(); engine.volume = volume; SourcePlaylistMenu.shared = shared }
        let controller = WMPMainWindowController(importer: importer)
        defer { controller.prepareForUITeardown(); controller.window?.close() }
        let view = { controller.window?.contentView as? WMPMainView }
        _ = SourcePlaylistMenu.shared.item()
        try await wait("listed") { !playlists.names.isEmpty }
        // The skin's own list comes with the preload.
        try await wait("shown") { view()?.onScriptEvent != nil && self.plex.isContentPreloaded }
        try await settle()
        try await body(playlists, view, {
            defaults.dictionaryRepresentation().lazy.filter { $0.key.hasPrefix("wmp.preferences.") }
                .compactMap { ($0.value as? [String: String])?["current"] }.first
        })
    }

    /// A playlist chosen in the menu over a `.wmz` skin: fetched, the queue replaced, and the skin's current one.
    /// The server down at the first choice, the next asks it again. Another server's are never listed as the source's.
    func testAPlaylistChosenOverAWMPSkinIsPlayedAndAskedForAgainAfterAFailure() async throws {
        PlexStub.servers = ["home", "away"]
        try await overAWMPSkin { playlists, view, current in
            let engine = WindowManager.shared.audioEngine
            @MainActor func list() -> NSMenu? { SourcePlaylistMenu.shared.item()?.submenu }
            try await wait("listed") { list()?.items.map(\.title) == ["home mix"] }

            PlexStub.offServers = ["home"]
            let earlier = TrackVerb.supersedePendingPlays()
            list()?.performActionForItem(at: 0)
            XCTAssertFalse(TrackVerb.isCurrentPlay(earlier), "a play from the library still on its way")
            try await wait("asked") { !PlexStub.itemsAsked.isEmpty }
            try await settle()
            XCTAssertTrue(engine.playlist.isEmpty)

            PlexStub.offServers = []
            let asked = PlexStub.itemsAsked.count
            list()?.performActionForItem(at: 0)
            try await wait("played") { engine.playlist.map(\.title) == ["home track"] }
            engine.stop()
            XCTAssertGreaterThan(PlexStub.itemsAsked.count, asked)
            view()?.onScriptEvent?("click", "probe", nil)
            try await wait("known to the skin") { current() == "home mix" }

            LibraryBrowserSource.plex(serverId: "away").save()
            try await wait("home's gone") { playlists.names.isEmpty }
            try await settle()
            XCTAssertNil(list(), "home is still the one connected")
        }
    }

    /// Of the menu's choice and the skin's own, made while the first one's tracks are on their way, the later plays.
    /// A row picked in the skin's list is a choice like a click.
    func testTheLaterOfTheMenusAndAWMPSkinsChoicesPlays() async throws {
        for (isMenuLater, act) in [(true, "click"), (false, "click"), (false, "selecteditem_onchange")] {
            PlexStub.itemsDelay = 0.05
            try await overAWMPSkin { playlists, view, current in
                let engine = WindowManager.shared.audioEngine
                @MainActor func list() -> NSMenu? { SourcePlaylistMenu.shared.item()?.submenu }
                PlexStub.itemsDelay = 0.6
                PlexStub.itemsAsked = []
                @MainActor func chooseInTheMenu() { list()?.performActionForItem(at: 0) }
                func chooseInTheSkin() { view()?.onScriptEvent?(act, "first", nil) }
                isMenuLater ? chooseInTheSkin() : chooseInTheMenu()
                try await wait("asked") { PlexStub.itemsAsked.count == 1 }
                isMenuLater ? chooseInTheMenu() : chooseInTheSkin()
                try await wait("asked again") { PlexStub.itemsAsked.count == 2 }
                XCTAssertEqual(playlists.openingID != nil, isMenuLater)
                XCTAssertTrue(engine.playlist.isEmpty)
                try await wait("played") { engine.playlist.map(\.title) == ["home track"] }
                try await settle()
                engine.stop()
                XCTAssertEqual(engine.queuePlaylist != nil, isMenuLater, "only the menu's is known to the queue")
                view()?.onScriptEvent?("click", "probe", nil)
                try await wait("known to the skin") { current() == "home mix" }
            }
        }
    }

    /// The skin's current playlist is the one the queue is, whatever was chosen before it played or has been since:
    /// a choice another play ended is never named, one whose source the library left meanwhile is, and once
    /// the queue is replaced the skin can choose the same one again.
    func testAWMPSkinNamesThePlaylistTheQueueIs() async throws {
        try await overAWMPSkin { playlists, view, current in
            let engine = WindowManager.shared.audioEngine
            func named(_ name: String, _ message: String) async throws {
                try await wait("\(message): \(current() ?? "")") {
                    view()?.onScriptEvent?("click", "probe", nil)
                    return current() == name
                }
            }
            @MainActor func open() { SourcePlaylistMenu.shared.item()?.submenu?.performActionForItem(at: 0) }
            PlexStub.itemsDelay = 0.3
            open()
            try await wait("asked") { PlexStub.itemsAsked.count == 1 }
            var isEnded = false
            TrackVerb.playAndReplaceQueue.run({ nil }, on: engine) { isEnded = true }
            try await wait("a later play of nothing") { isEnded }
            try await Task.sleep(nanoseconds: 600_000_000)
            XCTAssertTrue(engine.playlist.isEmpty)
            try await named("Now Playing", "ended by the later play")

            open()
            try await wait("asked again") { PlexStub.itemsAsked.count == 2 }
            LibraryBrowserSource.local.save()
            try await wait("played") { engine.playlist.map(\.title) == ["home track"] }
            engine.stop()
            try await named("home mix", "the library is on Local Files")

            home.save()
            try await wait("listed again") { !playlists.names.isEmpty }
            try await settle()
            engine.setPlaylistTracks([Track(url: URL(fileURLWithPath: "/nullplayer-tests/other.mp3"))])
            try await named("Now Playing", "the queue was replaced")
            view()?.onScriptEvent?("click", "first", nil)
            try await wait("played by the skin") { engine.playlist.map(\.title) == ["home track"] }
            engine.stop()
            try await named("home mix", "the skin's own choice")
        }
    }

    /// A playlist a script asks for ends a play from the library still on its way only if the user ran it: its
    /// fetch can fail, and then nothing would play.
    func testOnlyTheUsersOwnActInAWMPSkinEndsAPlayOnItsWay() async throws {
        for (event, isEnded) in [("mouseover", false), ("click", true)] {
            PlexStub.offServers = []
            PlexStub.itemsAsked = []
            try await overAWMPSkin { _, view, _ in
                PlexStub.offServers = ["home"]
                let earlier = TrackVerb.supersedePendingPlays()
                view()?.onScriptEvent?(event, "first", nil)
                try await wait("asked") { !PlexStub.itemsAsked.isEmpty }
                try await settle()
                XCTAssertEqual(TrackVerb.isCurrentPlay(earlier), !isEnded, event)
                XCTAssertTrue(WindowManager.shared.audioEngine.playlist.isEmpty)
            }
        }
    }

    /// Chosen in the menu, a playlist whose files are all gone leaves the queue and the skin's current playlist as they are.
    func testAPlaylistOfMissingFilesChosenOverAWMPSkinChangesNothing() async throws {
        try await overAWMPSkin { _, view, current in
            let engine = WindowManager.shared.audioEngine
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("wmp-menu-\(UUID().uuidString).m3u")
            try Data("/nullplayer-tests/gone.mp3\n".utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            let gone = SourcePlaylists(engine: engine, list: { _ in [.init(id: "7", name: "Gone", playable: .localPlaylist(file))] })
            SourcePlaylistMenu.shared = SourcePlaylistMenu(playlists: gone)
            @MainActor func list() -> NSMenu? { SourcePlaylistMenu.shared.item()?.submenu }
            try await wait("listed") { list()?.items.map(\.title) == ["Gone"] }
            let queued = [Track(lightweightURL: file)]
            engine.setPlaylistTracks(queued)
            list()?.performActionForItem(at: 0)
            XCTAssertNotNil(gone.openingID)
            try await wait("ended") { gone.openingID == nil }
            XCTAssertEqual(engine.playlist.map(\.id), queued.map(\.id))
            view()?.onScriptEvent?("click", "probe", nil)
            try await wait("the skin's current one") { current() == "Now Playing" }
        }
    }

    // MARK: An AIMP skin's playlist tabs

    /// Two servers, each with a playlist 7. The library is saved on a server before that connects: its
    /// tabs are never the other's, and come once it has connected, though it failed to at first.
    func testAnAIMPSkinsTabsAreTheConnectedServersOnly() async throws {
        PlexStub.servers = ["home", "away"]
        readLogin()
        await plex.serverRefreshTask?.value
        home.save()
        let away = LibraryBrowserSource.plex(serverId: "away")
        let engine = AudioEngine()
        engine.queuePlaylist = QueuePlaylist(name: "Mix", id: "mix")
        let playlists = SourcePlaylists(engine: engine)
        playlists.follow()
        func names() -> [String] { playlists.names.map(\.name) }
        try await wait("home's") { names() == ["home mix"] }
        let homes = try XCTUnwrap(playlists.names.first).id

        away.save()
        try await wait("home's gone") { names().isEmpty }
        try await settle()
        XCTAssertEqual(names(), [], "home is still the one connected")
        let sharedList = try await LibrarySourcePlaylist.list(of: away)
        XCTAssertEqual(sharedList.map(\.name), ["home mix"], "a .wmz skin's list, as it always was")
        playlists.open(homes)
        XCTAssertNil(playlists.openingID)

        PlexStub.offServers = ["away"]
        try? await plex.connect(toServerID: "away")
        try await settle()
        XCTAssertEqual(names(), [], "it could not be reached")

        PlexStub.offServers = []
        try await plex.connect(toServerID: "away")
        try await wait("away's") { names() == ["away mix"] }
        let aways = try XCTUnwrap(playlists.names.first).id
        XCTAssertNotEqual(aways, homes)
        playlists.open(homes)
        XCTAssertNil(playlists.openingID, "a tab of home's")

        // Another server connected while the tracks are on their way, from the menu: the library stays on away.
        PlexStub.itemsDelay = 0.6
        playlists.open(aways)
        XCTAssertEqual(playlists.openingID, aways)
        try await plex.connect(toServerID: "home")
        try await wait("away's gone") { names().isEmpty }
        XCTAssertEqual(playlists.openingID, aways, "still on their way")
        try await wait("ended") { playlists.openingID == nil }
        XCTAssertEqual(PlexStub.itemsAsked, ["away"])
        XCTAssertTrue(engine.playlist.isEmpty, "not away's playlist as home's tracks")
        XCTAssertEqual(engine.queuePlaylist?.name, "Mix")

        // Back again: listed, and opened from the server it is of.
        try await plex.connect(toServerID: "away")
        try await wait("away's again") { names() == ["away mix"] }
        playlists.open(aways)
        XCTAssertEqual(playlists.openingID, aways)
        try await wait("asked") { PlexStub.itemsAsked.count == 2 }
        XCTAssertEqual(PlexStub.itemsAsked, ["away", "away"])
        // Not played: nothing real is behind the stub's addresses.
        TrackVerb.supersedePendingPlays()
        XCTAssertNil(playlists.openingID)
    }

    /// A list still on its way when the server changes is not shown as the new one's.
    func testAListOnItsWayWhenTheServerChangesIsDropped() async throws {
        PlexStub.servers = ["home", "away"]
        readLogin()
        await plex.serverRefreshTask?.value
        home.save()
        var answer: CheckedContinuation<Void, Never>?
        let mix = LibrarySourcePlaylist(id: "7", name: "Mix", playable: .localPlaylist(URL(fileURLWithPath: "/nullplayer-tests/Mix.m3u")))
        let playlists = SourcePlaylists(engine: AudioEngine(), list: { _ in
            await withCheckedContinuation { waiting in
                answer?.resume()
                answer = waiting
            }
            return [mix]
        })
        playlists.follow()
        defer { answer?.resume() }
        // The preload that follows the launch lists them again.
        try await wait("preload") { self.plex.isContentPreloaded && answer != nil }
        try await plex.connect(toServerID: "away")
        answer?.resume()
        answer = nil
        try await settle()
        XCTAssertEqual(playlists.names, [])
        try await plex.connect(toServerID: "home")
        try await wait("asked again") { answer != nil }
        answer?.resume()
        answer = nil
        try await wait("listed") { !playlists.names.isEmpty }
    }

    /// A list the manager was still fetching when the server changed goes to whoever asked, but is not kept
    /// as the new server's. A reconnection to the same server keeps it.
    func testPlaylistsThatArriveAfterTheServerChangedAreNotCached() async throws {
        PlexStub.servers = ["home", "away"]
        readLogin()
        await plex.serverRefreshTask?.value
        let server = try XCTUnwrap(plex.currentServer)
        PlexStub.playlistsDelay = 0.6
        for next in ["home", "away"] {
            plex.clearCachedContent()
            PlexStub.playlistsAsked = []
            let late = Task { try await plex.fetchPlaylists() }
            try await wait("asked") { PlexStub.playlistsAsked == ["home"] }
            let client = plex.serverClient
            // `server` again is a new client of it.
            try await plex.connect(to: next == "home" ? server : XCTUnwrap(plex.servers.first { $0.id == next }))
            XCTAssertFalse(plex.serverClient === client)
            XCTAssertTrue(plex.cachedPlaylists.isEmpty, "still on its way")
            let homes = try await late.value
            XCTAssertEqual(homes.map(\.title), ["home mix"])
            XCTAssertEqual(plex.cachedPlaylists.map(\.title), next == "home" ? ["home mix"] : [])
        }
        let aways = try await LibrarySourcePlaylist.list(of: .plex(serverId: "away"))
        XCTAssertEqual(aways.map(\.name), ["away mix"])
    }

    /// A playlist saved to Plex, and the library's Refresh on a tab that lists none, reach **Open Playlist ▸**.
    /// A server left without any is not asked without end.
    func testPlaylistsChangedOnPlexAreListedAgain() async throws {
        PlexStub.playlistTitles = ["Rock"]
        let model = launch(on: home), playlists = SourcePlaylists(engine: AudioEngine())
        try await wait("loaded") { model.loadState == .idle && self.isHomeConnected && self.plex.isContentPreloaded }
        // An open `.wmz` skin lists them too, and first.
        let library = WMPLibrarySource()
        let skin = LibrarySourceObserver(listed: { library.source }) { Task { _ = await library.rebuild() } }
        defer { withExtendedLifetime(skin) {} }
        playlists.follow()
        try await wait("listed") { playlists.names.map(\.name) == ["Rock"] }

        try await plex.createPlaylist(name: "Saved", ratingKeys: ["1"])
        try await wait("the saved one") { playlists.names.map(\.name) == ["Rock", "Saved"] }

        PlexStub.isListingOff = true
        try await plex.createPlaylist(name: "Unlisted", ratingKeys: ["1"])
        try await wait("asked in vain") { playlists.hasFailed }
        XCTAssertEqual(playlists.names.map(\.name), ["Rock", "Saved"], "those known stay")
        PlexStub.isListingOff = false
        playlists.follow()
        try await wait("the one a failed refresh missed") { playlists.names.map(\.name) == ["Rock", "Saved", "Unlisted"] }

        PlexStub.playlistTitles = ["Elsewhere"]
        XCTAssertEqual(model.browseMode, .artists)
        model.refreshCurrentSource()
        try await wait("refreshed") { playlists.names.map(\.name) == ["Elsewhere"] }

        PlexStub.playlistTitles = []
        PlexStub.playlistsAsked = []
        model.refreshCurrentSource()
        try await wait("none left") { playlists.names.isEmpty && !playlists.isListing }
        try await settle()
        let asked = PlexStub.playlistsAsked.count
        try await settle()
        XCTAssertEqual(PlexStub.playlistsAsked.count, asked, "asked without end")
    }

    /// A `.wmz` skin's lists outlive a Refresh, which drops the artists until the library is loaded again, and a
    /// server that cannot list its playlists. It is told once it can, though the list is the one from before.
    func testAWMPCatalogKeepsItsNamesThroughARefreshAndAFailure() async throws {
        PlexStub.playlistTitles = ["Rock"]
        PlexStub.artists = ["Ada Field"]
        let model = launch(on: home), library = WMPLibrarySource()
        try await wait("loaded") { model.loadState == .idle && self.isHomeConnected && self.plex.isContentPreloaded }
        _ = await library.rebuild()
        @MainActor func names() -> [[String]] { [library.catalog.playlists.map(\.name), library.catalog.strings["artist"] ?? []] }
        XCTAssertEqual(names(), [["Rock"], ["Ada Field"]])

        PlexStub.isListingOff = true
        plex.refreshCachedContent()
        XCTAssertTrue(plex.cachedArtists.isEmpty)
        let isChanged = await library.rebuild()
        XCTAssertFalse(isChanged)
        XCTAssertEqual(names(), [["Rock"], ["Ada Field"]])
        XCTAssertTrue(plex.cachedPlaylists.isEmpty)
        let isFetched = await library.fetch("playlist:7")
        XCTAssertTrue(isFetched)
        XCTAssertEqual(library.catalog.playlists.first?.tracks.count, 1, "one that was kept can be played")

        PlexStub.isListingOff = false
        let told = expectation(forNotification: PlexManager.playlistsDidChangeNotification, object: plex)
        _ = try await plex.fetchPlaylists()
        await fulfillment(of: [told], timeout: 1)

        PlexStub.artists = []
        await plex.preloadLibraryContent()
        _ = await library.rebuild()
        XCTAssertEqual(names(), [["Rock"], []], "loaded again, and without any")
    }

    /// A listing given up for a newer one is no failure: the list told of last is still no news. Otherwise a menu and
    /// a skin, each asking again when told, would keep telling each other of a server without playlists.
    func testAListingGivenUpIsNoFailure() async throws {
        PlexStub.playlistTitles = []
        readLogin()
        await plex.serverRefreshTask?.value
        _ = try await plex.fetchPlaylists()
        var told = 0
        let observer = NotificationCenter.default.addObserver(forName: PlexManager.playlistsDidChangeNotification, object: plex,
                                                              queue: .main) { _ in told += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        PlexStub.playlistsAsked = []
        let givenUp = Task { try await self.plex.fetchPlaylists() }
        try await wait("asked") { !PlexStub.playlistsAsked.isEmpty }
        givenUp.cancel()
        let result = await givenUp.result
        XCTAssertThrowsError(try result.get())
        _ = try await plex.fetchPlaylists()
        XCTAssertEqual(told, 0)
    }

    /// Of two saves at once, the first one's list fails after the second's is in: that one stays.
    func testAFailedListAfterASaveLeavesALaterSavesList() async throws {
        PlexStub.playlistTitles = ["Rock"]
        readLogin()
        await plex.serverRefreshTask?.value
        PlexStub.playlistsAsked = []
        PlexStub.playlistsDelay = 0.5
        let first = Task { try await self.plex.createPlaylist(name: "First", ratingKeys: ["1"]) }
        try await wait("the first one's list asked for") { PlexStub.playlistsAsked.count == 2 }
        PlexStub.playlistsDelay = 0.01
        try await plex.createPlaylist(name: "Second", ratingKeys: ["1"])
        XCTAssertEqual(plex.cachedPlaylists.map(\.title), ["Rock", "First", "Second"])
        PlexStub.isListingOff = true
        try await first.value
        XCTAssertEqual(plex.cachedPlaylists.map(\.title), ["Rock", "First", "Second"])
    }

    /// A playlist whose tracks were on their way when the catalog was rebuilt is asked for again, not taken as empty.
    func testAPlaylistGivenUpForARebuildIsNotEmpty() async throws {
        PlexStub.playlistTitles = ["Rock"]
        // With genres to keep, the second rebuild asks the server for nothing: it is done before the tracks are given up.
        PlexStub.genres = ["Folk"]
        readLogin()
        await plex.serverRefreshTask?.value
        home.save()
        let library = WMPLibrarySource()
        _ = await library.rebuild()
        PlexStub.itemsDelay = 0.3
        let first = Task { await library.fetch("playlist:7") }
        try await wait("asked") { !PlexStub.itemsAsked.isEmpty }
        _ = await library.rebuild()
        _ = await first.value
        let isFetched = await library.fetch("playlist:7")
        XCTAssertTrue(isFetched)
        XCTAssertEqual(library.catalog.playlists.first?.tracks.count, 1)
    }

    /// Two rebuilds of one source at once, as a fetched list begins another: the skin's views are loaded again for
    /// one only, and the older never lands last.
    func testOverlappingRebuildsOfAWMPCatalogChangeItOnce() async throws {
        PlexStub.playlistTitles = ["Rock"]
        readLogin()
        await plex.serverRefreshTask?.value
        home.save()
        let library = WMPLibrarySource()
        _ = await library.rebuild()
        PlexStub.playlistTitles = ["Rock", "Saved"]
        plex.clearCachedContent()
        async let first = library.rebuild()
        async let second = library.rebuild()
        let changed = await [first, second]
        XCTAssertEqual(changed.filter { $0 }.count, 1)
        XCTAssertEqual(library.catalog.playlists.map(\.name), ["Rock", "Saved"])
    }

    /// Only who asks hears of a connection: a .wmz skin builds its catalog when it always did.
    func testOnlyAnObserverThatAsksHearsOfConnections() async throws {
        readLogin()
        await plex.serverRefreshTask?.value
        try await wait("preload") { self.plex.isContentPreloaded }
        home.save()
        try await settle()
        var asked = 0, others = 0
        let hears = LibrarySourceObserver(listed: { .restored() }, hearsConnections: true) { asked += 1 }
        let other = LibrarySourceObserver(listed: { .restored() }) { others += 1 }
        NotificationCenter.default.post(name: PlexManager.connectionStateDidChangeNotification, object: nil)
        NotificationCenter.default.post(name: SubsonicManager.connectionStateDidChangeNotification, object: nil)
        XCTAssertEqual([asked, others], [1, 0], "Plex's, the source's")
        withExtendedLifetime((hears, other)) {}
    }
}

/// Answers for plex.tv and for the account's servers, each with a music library. Requests are counted as they
/// arrive, and answered 50 ms later.
private final class PlexStub: URLProtocol {
    static var plexTVIsUp = true, servers = ["home"], offServers: Set<String> = [], librariesStatus = 200
    static var silentServers: Set<String> = []
    static var listings = 0, connections = 0
    /// How long a playlist's tracks take, and the servers asked for one's.
    static var itemsDelay = 0.05, itemsAsked: [String] = []
    /// The same for a server's list of playlists.
    static var playlistsDelay = 0.05, playlistsAsked: [String] = []
    /// Its playlists, "<server> mix" when nil. A saved one is added. Listing them can fail alone.
    static var playlistTitles: [String]?, isListingOff = false
    /// The artists of its music library, and its genres.
    static var artists: [String] = [], genres: [String] = []

    static func reset() {
        plexTVIsUp = true; servers = ["home"]; offServers = []; silentServers = []; librariesStatus = 200
        listings = 0; connections = 0; itemsDelay = 0.05; itemsAsked = []
        playlistsDelay = 0.05; playlistsAsked = []; playlistTitles = nil; isListingOff = false; artists = []; genres = []
    }

    /// Every Plex client makes its session from `.default`; a second call puts it back.
    static func exchangeDefaultConfiguration() {
        method_exchangeImplementations(
            class_getClassMethod(URLSessionConfiguration.self, #selector(getter: URLSessionConfiguration.default))!,
            class_getClassMethod(URLSessionConfiguration.self, #selector(URLSessionConfiguration.plexStubbed))!)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!, path = url.path, isListing = url.host == "plex.tv" || path.contains("resources")
        let server = url.host?.replacingOccurrences(of: ".test", with: "") ?? ""
        DispatchQueue.main.async {
            if path.hasSuffix("/items") { Self.itemsAsked.append(server) }
            if path.hasSuffix("/playlists") { Self.playlistsAsked.append(server) }
            if isListing { Self.listings += 1 } else if path.isEmpty || path == "/" { Self.connections += 1 }
        }
        if !isListing, Self.silentServers.contains(server) { return }
        let delay = path.hasSuffix("/items") ? Self.itemsDelay : path.hasSuffix("/playlists") ? Self.playlistsDelay : 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard isListing ? Self.plexTVIsUp : !Self.offServers.contains(server) else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
                return
            }
            var status = 200, body = #"{"MediaContainer":{"size":0}}"#
            if isListing {
                body = "[" + Self.servers.map { id in
                    #"{"name":"\#(id)","clientIdentifier":"\#(id)","provides":"server","owned":true,"accessToken":"t","connections":[{"uri":"http://\#(id).test:32400","local":true,"relay":false,"address":"\#(id).test","port":32400,"protocol":"http"}]}"#
                }.joined(separator: ",") + "]"
            } else if path.hasSuffix("/library/sections") {
                status = Self.librariesStatus
                body = #"{"MediaContainer":{"size":1,"Directory":[{"key":"1","type":"artist","title":"Music","uuid":"u"}]}}"#
            } else if path.hasSuffix("/library/sections/1/all"), url.query?.contains("type=8") == true {
                body = #"{"MediaContainer":{"size":\#(Self.artists.count),"totalSize":\#(Self.artists.count),"Metadata":["# + Self.artists.enumerated().map {
                    #"{"ratingKey":"a\#($0)","key":"/library/metadata/a\#($0)","type":"artist","title":"\#($1)"}"#
                }.joined(separator: ",") + "]}}"
            } else if path.hasSuffix("/library/sections/1/genre") {
                body = #"{"MediaContainer":{"Directory":["# + Self.genres.map { #"{"key":"\#($0)","title":"\#($0)"}"# }.joined(separator: ",") + "]}}"
            } else if path.hasSuffix("/playlists") {
                var titles = Self.playlistTitles ?? ["\(server) mix"]
                if request.httpMethod == "POST" {
                    titles.append(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "title" }?.value ?? "")
                    Self.playlistTitles = titles
                } else if Self.isListingOff { status = 500 }
                body = #"{"MediaContainer":{"size":\#(titles.count),"Metadata":["# + titles.enumerated().map {
                    #"{"ratingKey":"\#(7 + $0)","key":"/playlists/\#(7 + $0)/items","type":"playlist","title":"\#($1)","playlistType":"audio","smart":false}"#
                }.joined(separator: ",") + "]}}"
            } else if path.hasSuffix("/playlists/7/items") {
                body = #"{"MediaContainer":{"size":1,"Metadata":[{"ratingKey":"1","key":"/library/metadata/1","type":"track","title":"\#(server) track","duration":1000,"Media":[{"id":1,"Part":[{"id":1,"key":"/library/parts/1/file.mp3"}]}]}]}}"#
            }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

private extension URLSessionConfiguration {
    /// The real `.default`, once the two are exchanged, with the stub in front.
    @objc dynamic class func plexStubbed() -> URLSessionConfiguration {
        let configuration = plexStubbed()
        configuration.protocolClasses = [PlexStub.self]
        return configuration
    }
}
