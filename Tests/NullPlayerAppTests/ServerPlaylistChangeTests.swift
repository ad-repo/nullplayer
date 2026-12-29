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
        ServerStub.listDelays = []
        ServerStub.exchangeDefaultConfiguration()
    }

    override func tearDown() async throws {
        SubsonicManager.shared.servers.filter { $0.name == "stub" }.forEach { SubsonicManager.shared.removeServer(id: $0.id) }
        JellyfinManager.shared.servers.filter { $0.name == "stub" }.forEach { JellyfinManager.shared.removeServer(id: $0.id) }
        EmbyManager.shared.servers.filter { $0.name == "stub" }.forEach { EmbyManager.shared.removeServer(id: $0.id) }
        for (key, id) in savedServers { UserDefaults.standard.set(id, forKey: key) }
        ServerStub.listDelays = []
        ServerStub.exchangeDefaultConfiguration()
        (savedSource ?? .local).save()
    }

    func testASubsonicPlaylistSavedIsListed() async throws {
        let manager = SubsonicManager.shared
        let id = try await manager.addServer(name: "stub", url: "http://stub.test", username: "u", password: "p").id
        try await check(.subsonic(serverId: id), isPreloaded: { manager.isContentPreloaded }) {
            try await manager.createPlaylist(name: "Saved", songIds: ["1"])
        }
    }

    func testAJellyfinPlaylistSavedIsListed() async throws {
        let manager = JellyfinManager.shared
        let id = try await manager.addServer(name: "stub", url: "http://stub.test", username: "u", password: "p").id
        try await check(.jellyfin(serverId: id), isPreloaded: { manager.isContentPreloaded }) {
            try await manager.createPlaylist(name: "Saved", itemIds: ["1"])
        }
    }

    func testAnEmbyPlaylistSavedIsListed() async throws {
        let manager = EmbyManager.shared
        let id = try await manager.addServer(name: "stub", url: "http://stub.test", username: "u", password: "p").id
        try await check(.emby(serverId: id), isPreloaded: { manager.isContentPreloaded }) {
            try await manager.createPlaylist(name: "Saved", itemIds: ["1"])
        }
    }

    /// `save` adds "Saved" to the connected server of `source`.
    private func check(_ source: LibraryBrowserSource, isPreloaded: @escaping () -> Bool, save: @escaping @MainActor () async throws -> Void) async throws {
        source.save()
        try await wait("preloaded", until: isPreloaded)
        let playlists = SourcePlaylists(engine: AudioEngine())
        playlists.follow()
        try await wait("listed") { playlists.names.map(\.name) == ["Rock"] && !playlists.isListing }
        try await save()
        try await wait("the saved one") { playlists.names.map(\.name) == ["Rock", "Saved"] }

        // Of two saves at once, the first one's list lands last, without the second's playlist.
        ServerStub.listDelays = [0.4]
        let first = Task { try await save() }
        try await wait("the first one's list asked for") { ServerStub.listDelays.isEmpty }
        try await save()
        try await first.value
        try await wait("both") { playlists.names.count == 4 && !playlists.isListing }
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
    /// How long the next lists take to arrive, each as it was when asked for.
    @MainActor static var listDelays: [Double] = []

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
            if endpoint.hasPrefix("createPlaylist") || endpoint == "Playlists" { Self.titles.append(value("name") ?? value("Name") ?? "") }
            let isList = endpoint.hasPrefix("getPlaylists") || value("IncludeItemTypes") == "Playlist"
            let listed = isList ? Self.titles.enumerated().map { isSubsonic ? #"{"id":"\#($0)","name":"\#($1)","songCount":1}"#
                                                                            : #"{"Id":"\#($0)","Name":"\#($1)","Type":"Playlist"}"# } : []
            let body = endpoint == "AuthenticateByName" ? #"{"AccessToken":"t","User":{"Id":"u","Name":"u"}}"# : isSubsonic
                ? #"{"subsonic-response":{"status":"ok","version":"1.16.1"\#(isList ? #","playlists":{"playlist":[\#(listed.joined(separator: ","))]}"# : "")}}"#
                : #"{"Items":[\#(listed.joined(separator: ","))],"TotalRecordCount":\#(listed.count)}"#
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            let delay = isList && !Self.listDelays.isEmpty ? Self.listDelays.removeFirst() : 0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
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
