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
}

/// Answers for plex.tv and for the account's servers, each with a music library. Requests are counted as they
/// arrive, and answered 50 ms later.
private final class PlexStub: URLProtocol {
    static var plexTVIsUp = true, servers = ["home"], offServers: Set<String> = [], librariesStatus = 200
    static var silentServers: Set<String> = []
    static var listings = 0, connections = 0

    static func reset() {
        plexTVIsUp = true; servers = ["home"]; offServers = []; silentServers = []; librariesStatus = 200
        listings = 0; connections = 0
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
            if isListing { Self.listings += 1 } else if path.isEmpty || path == "/" { Self.connections += 1 }
        }
        if !isListing, Self.silentServers.contains(server) { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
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
