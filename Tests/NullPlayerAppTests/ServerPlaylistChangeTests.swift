import NullPlayerCore
import XCTest
@testable import NullPlayer

/// A playlist saved on a Subsonic, Jellyfin or Emby server is in **Open Playlist ▸** at once. Plex: `LibraryBrowserPlexLaunchTests`.
@MainActor
final class ServerPlaylistChangeTests: XCTestCase {
    private var savedSource: LibraryBrowserSource?
    private var savedServers: [String: String?] = [:]

    override func setUp() async throws {
        savedSource = LibraryBrowserSource.load()
        for key in ["SubsonicCurrentServerID", "JellyfinCurrentServerID", "EmbyCurrentServerID"] {
            savedServers[key] = UserDefaults.standard.string(forKey: key)
        }
        LibraryBrowserSource.local.save()
        ServerStub.titles = ["Rock"]
        ServerStub.holdNext = nil
        ServerStub.exchangeDefaultConfiguration()
    }

    override func tearDown() async throws {
        SubsonicManager.shared.servers.filter { $0.name == "stub" }.forEach { SubsonicManager.shared.removeServer(id: $0.id) }
        JellyfinManager.shared.servers.filter { $0.name == "stub" }.forEach { JellyfinManager.shared.removeServer(id: $0.id) }
        EmbyManager.shared.servers.filter { $0.name == "stub" }.forEach { EmbyManager.shared.removeServer(id: $0.id) }
        for (key, id) in savedServers { UserDefaults.standard.set(id, forKey: key) }
        while !ServerStub.held.isEmpty { ServerStub.releaseOldest() } // a test that failed before releasing must not leave its save hanging
        ServerStub.exchangeDefaultConfiguration()
        (savedSource ?? .local).save()
    }

    func testASubsonicPlaylistSavedIsListed() async throws {
        let manager = SubsonicManager.shared
        let id = try await manager.addServer(name: "stub", url: "http://stub.test", username: "u", password: "p").id
        try await check(.subsonic(serverId: id), isPreloaded: { manager.isContentPreloaded }, cached: { manager.cachedPlaylists.map(\.name) }, switchServer: {
            _ = try await manager.addServer(name: "stub", url: "http://other.test", username: "u", password: "p")
        }) {
            try await manager.createPlaylist(name: "Saved", songIds: ["1"])
        }
    }

    func testAJellyfinPlaylistSavedIsListed() async throws {
        let manager = JellyfinManager.shared
        let id = try await manager.addServer(name: "stub", url: "http://stub.test", username: "u", password: "p").id
        try await check(.jellyfin(serverId: id), isPreloaded: { manager.isContentPreloaded }, cached: { manager.cachedPlaylists.map(\.name) }, switchServer: {
            _ = try await manager.addServer(name: "stub", url: "http://other.test", username: "u", password: "p")
        }) {
            try await manager.createPlaylist(name: "Saved", itemIds: ["1"])
        }
    }

    func testAnEmbyPlaylistSavedIsListed() async throws {
        let manager = EmbyManager.shared
        let id = try await manager.addServer(name: "stub", url: "http://stub.test", username: "u", password: "p").id
        try await check(.emby(serverId: id), isPreloaded: { manager.isContentPreloaded }, cached: { manager.cachedPlaylists.map(\.name) }, switchServer: {
            _ = try await manager.addServer(name: "stub", url: "http://other.test", username: "u", password: "p")
        }) {
            try await manager.createPlaylist(name: "Saved", itemIds: ["1"])
        }
    }

    /// `save` adds "Saved" to the connected server, `source`'s until `switchServer`; `cached` are its manager's playlists.
    private func check(_ source: LibraryBrowserSource, isPreloaded: @escaping () -> Bool, cached: () -> [String],
                       switchServer: () async throws -> Void, save: @escaping @MainActor () async throws -> Void) async throws {
        source.save()
        try await wait("preloaded", until: isPreloaded)
        let playlists = SourcePlaylists(engine: AudioEngine())
        playlists.follow()
        try await wait("listed") { playlists.names.map(\.name) == ["Rock"] && !playlists.isListing }
        try await save()
        try await wait("the saved one") { playlists.names.map(\.name) == ["Rock", "Saved"] }

        // Of two saves at once, the first one's list lands last, without the second's playlist.
        ServerStub.holdNext = .list
        let first = Task { try await save() }
        try await wait("the first one's list held") { ServerStub.held.count == 1 }
        try await save()
        ServerStub.releaseOldest()
        try await first.value
        try await wait("both") { playlists.names.count == 4 && !playlists.isListing }

        // A save answered after its server was left does not drop the list of one on the server now connected.
        ServerStub.holdNext = .creation
        let left = Task { try await save() }
        try await wait("the save held") { ServerStub.held.count == 1 }
        try await switchServer()
        try await wait("the other server preloaded", until: isPreloaded)
        ServerStub.holdNext = .list
        let current = Task { try await save() }
        try await wait("its list held") { ServerStub.held.count == 2 }
        ServerStub.releaseOldest()
        try await left.value
        ServerStub.releaseOldest()
        try await current.value
        XCTAssertEqual(cached(), ServerStub.titles)
    }

    private func wait(_ what: String, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition(), what)
    }
}

/// A Subsonic, Jellyfin and Emby server in one, with no music, that keeps the playlists it is given.
private final class ServerStub: URLProtocol {
    @MainActor static var titles: [String] = []
    /// Holds the answer to the next such request, as it was when asked for, until `releaseOldest()`.
    enum Request { case list, creation }
    @MainActor static var holdNext: Request?
    @MainActor static private(set) var held: [() -> Void] = []

    @MainActor static func releaseOldest() { held.removeFirst()() }

    /// Every client makes its session from `.default`; a second call puts it back.
    static func exchangeDefaultConfiguration() {
        method_exchangeImplementations(
            class_getClassMethod(URLSessionConfiguration.self, #selector(getter: URLSessionConfiguration.default))!,
            class_getClassMethod(URLSessionConfiguration.self, #selector(URLSessionConfiguration.serverStubDefault))!)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!, endpoint = url.lastPathComponent
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        DispatchQueue.main.async { [self] in
            let isSubsonic = url.path.contains("/rest/")
            let isCreation = endpoint.hasPrefix("createPlaylist") || endpoint == "Playlists"
            if isCreation { Self.titles.append(value("name") ?? value("Name") ?? "") }
            let isList = endpoint.hasPrefix("getPlaylists") || value("IncludeItemTypes") == "Playlist"
            let listed = isList ? Self.titles.enumerated().map { isSubsonic ? #"{"id":"\#($0)","name":"\#($1)","songCount":1}"#
                                                                            : #"{"Id":"\#($0)","Name":"\#($1)","Type":"Playlist"}"# } : []
            let body = endpoint == "AuthenticateByName" ? #"{"AccessToken":"t","User":{"Id":"u","Name":"u"}}"# : isSubsonic
                ? #"{"subsonic-response":{"status":"ok","version":"1.16.1"\#(isList ? #","playlists":{"playlist":[\#(listed.joined(separator: ","))]}"# : "")}}"#
                : #"{"Items":[\#(listed.joined(separator: ","))],"TotalRecordCount":\#(listed.count)}"#
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            let deliver = { [self] in
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            if let request = Self.holdNext, request == .list ? isList : isCreation {
                Self.holdNext = nil
                Self.held.append(deliver)
            } else {
                DispatchQueue.main.async(execute: deliver)
            }
        }
    }
}

private extension URLSessionConfiguration {
    @objc class func serverStubDefault() -> URLSessionConfiguration {
        let configuration = serverStubDefault() // the original, exchanged
        configuration.protocolClasses = [ServerStub.self]
        return configuration
    }
}
