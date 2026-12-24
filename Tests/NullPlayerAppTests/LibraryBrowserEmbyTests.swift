import XCTest
@testable import NullPlayer

@MainActor
final class LibraryBrowserEmbyTests: XCTestCase {
    /// Nothing listens on port 9, so each connection is refused at once.
    func testAServerThatIsOffIsAnErrorNotAnEndlessReconnect() async throws {
        let emby = EmbyManager.shared, savedSource = LibraryBrowserSource.load()
        _ = KeychainHelper.shared.addEmbyServer(EmbyServerCredentials(
            id: "off", name: "off", url: "http://127.0.0.1:9", username: "u", password: "p", accessToken: "t", userId: "u"))
        emby.loadSavedServers()
        var tried = 0
        let observer = NotificationCenter.default.addObserver(
            forName: EmbyManager.connectionStateDidChangeNotification, object: emby, queue: nil
        ) { _ in if case .connecting = emby.connectionState { tried += 1 } }
        defer {
            NotificationCenter.default.removeObserver(observer)
            emby.removeServer(id: "off")
            (savedSource ?? .local).save()
        }

        LibraryBrowserSource.emby(serverId: "off").save()
        let model = LibraryBrowserModel(keyPrefix: "Classic")
        model.browseMode = .artists
        model.reloadData()
        let deadline = Date().addingTimeInterval(5)
        while model.errorMessage == nil, Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(tried, 1)

        model.refreshCurrentSource()
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(tried, 2, "Refresh tries once more")
    }
}
