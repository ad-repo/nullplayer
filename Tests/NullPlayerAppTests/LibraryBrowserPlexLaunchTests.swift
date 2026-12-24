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
        PlexStub.exchangeDefaultConfiguration()
        plex.authClient.session = realSession
        (savedSource ?? .local).save()
    }

    /// Starts the launch's own listing, then opens the library, saved on `source`, before it is answered.
    private func launch(on source: LibraryBrowserSource) -> LibraryBrowserModel {
        let account = Data(#"{"id":1,"uuid":"u","username":"x","email":"x@example.com","title":"x","authToken":"t"}"#.utf8)
        _ = KeychainHelper.shared.setPlexAccount(try! JSONDecoder().decode(PlexAccount.self, from: account))
        plex.loadSavedAccount()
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

    private func settle() async throws { try await Task.sleep(nanoseconds: 400_000_000) }

    func testTheLibraryStaysOnPlexWhileItsServersAreListed() async throws {
        let model = launch(on: home)
        XCTAssertEqual(model.currentSource, home)
        XCTAssertEqual(LibraryBrowserSource.load(), home)
        XCTAssertTrue(model.isLoading)
        var shown: [LibraryBrowserSource] = []
        model.onChange = { [unowned model] _ in shown.append(model.currentSource) }
        try await wait("loaded") { model.loadState == .idle && self.plex.currentServer?.id == "home" }
        XCTAssertTrue(shown.allSatisfy { $0 == home }, "never another source on the way")
        XCTAssertEqual(PlexStub.connections, 1, "the launch's own connection is waited for, not made again")
    }

    func testAServerNoLongerOnTheAccountGivesWayToTheFirst() async throws {
        let model = launch(on: .plex(serverId: "gone"))
        XCTAssertEqual(model.currentSource, .plex(serverId: "gone"))
        try await wait("first server") { model.currentSource == self.home && model.loadState == .idle }
    }

    func testAServerThatIsOffIsAnErrorNotAnEndlessReconnect() async throws {
        PlexStub.serverIsOn = false
        let model = launch(on: home)
        try await wait("error") { model.errorMessage != nil && self.plex.serverRefreshTask != nil }
        try await settle()
        let tried = PlexStub.connections
        XCTAssertLessThanOrEqual(tried, 3)
        try await settle()
        XCTAssertEqual(PlexStub.connections, tried, "it stopped trying")
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.currentSource, home)

        PlexStub.serverIsOn = true
        model.refreshCurrentSource()
        try await wait("Refresh connects") { model.loadState == .idle && self.plex.currentServer?.id == "home" }
    }

    func testAnAccountWithoutServersIsAnErrorNotAnEndlessListing() async throws {
        PlexStub.hasServer = false
        let model = launch(on: home)
        try await settle()
        try await settle()
        let listed = PlexStub.listings
        XCTAssertLessThanOrEqual(listed, 3)
        try await settle()
        XCTAssertEqual(PlexStub.listings, listed, "it stopped asking")
        XCTAssertNotNil(model.errorMessage)
    }

    func testUnlinkingTheAccountClearsTheList() async throws {
        let model = launch(on: home)
        try await wait("loaded") { model.loadState == .idle && self.plex.currentServer?.id == "home" }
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
        model.refreshCurrentSource()
        model.refreshCurrentSource()
        try await wait("Refresh connects") { model.loadState == .idle && self.plex.currentServer?.id == "home" }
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
}

/// Answers for plex.tv and for one server, "home", with a music library.
private final class PlexStub: URLProtocol {
    static var plexTVIsUp = true, hasServer = true, serverIsOn = true, listings = 0, connections = 0

    static func reset() { plexTVIsUp = true; hasServer = true; serverIsOn = true; listings = 0; connections = 0 }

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
        let path = request.url!.path, listing = request.url!.host == "plex.tv" || path.contains("resources")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            if listing { Self.listings += 1 } else if path.isEmpty || path == "/" { Self.connections += 1 }
            guard listing ? Self.plexTVIsUp : Self.serverIsOn else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
                return
            }
            let body = listing
                ? !Self.hasServer ? "[]" : #"[{"name":"Home","clientIdentifier":"home","provides":"server","owned":true,"accessToken":"t","connections":[{"uri":"http://home.test:32400","local":true,"relay":false,"address":"home.test","port":32400,"protocol":"http"}]}]"#
                : path.hasSuffix("/library/sections")
                    ? #"{"MediaContainer":{"size":1,"Directory":[{"key":"1","type":"artist","title":"Music","uuid":"u"}]}}"#
                    : #"{"MediaContainer":{"size":0}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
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
