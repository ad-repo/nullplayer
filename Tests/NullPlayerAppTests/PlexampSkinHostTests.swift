import CoreGraphics
import XCTest
@testable import NullPlayer

/// The window's host (`PlexampSkinHost`): the player's state handed to a skin, frame by frame.
@MainActor
final class PlexampSkinHostTests: XCTestCase {
    private var kept: (playlist: [Track], index: Int, track: Track?) = ([], -1, nil)
    private var engine: AudioEngine { WindowManager.shared.audioEngine }

    override func setUp() async throws {
        kept = (engine.playlist, engine.currentIndex, engine.currentTrack)
        URLProtocol.registerClass(StubCovers.self)
        StubCovers.requests = [:]
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(StubCovers.self)
        engine.playlist = kept.playlist; engine.currentIndex = kept.index; engine.currentTrack = kept.track
    }

    /// A track of a server nothing answers at; its cover is served when `cover` starts with `good`.
    private func track(_ title: String, cover: String? = nil, artist: String? = nil) -> Track {
        Track(url: URL(string: "http://plexamp-test.invalid/\(title).mp3")!, title: title, artist: artist,
              artworkThumb: cover.map { "http://plexamp-test.invalid/\($0)" })
    }

    private func play(_ tracks: [Track], at index: Int = 0) {
        engine.playlist = tracks; engine.currentIndex = index; engine.currentTrack = tracks[index]
    }

    /// Updates until `done`, a frame apart, for up to `frames`.
    private func run(_ host: PlexampSkinHost, _ machine: PlexampMachine, frames: Int, until done: () -> Bool = { false }) async throws {
        for _ in 0..<frames where !done() {
            _ = host.update(machine, window: CGSize(width: 960, height: 640))
            try await Task.sleep(nanoseconds: 16_000_000)
        }
    }

    /// A cover that doesn't come is asked for once, not again every frame.
    func testAFailedCoverIsNotAskedForEveryFrame() async throws {
        play([track("a", cover: "missing.png")])
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        try await run(host, machine, frames: 60)
        XCTAssertEqual(StubCovers.requests["missing.png"], 1)
    }

    /// `artId` goes up when the cover shown becomes another: as it comes, not for a track that shares it, and as a
    /// track without one plays.
    func testArtIdGoesUpWithTheCoverShown() async throws {
        let tracks = [track("a", cover: "good1.png"), track("b", cover: "good1.png"), track("c")]
        play(tracks)
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        func id() -> Int { machine.inputs["artId"].whole }
        _ = host.update(machine, window: CGSize(width: 960, height: 640))
        XCTAssertEqual(id(), 0, "nothing shown yet")
        try await run(host, machine, frames: 120) { id() > 0 }
        XCTAssertEqual(id(), 1)
        XCTAssertTrue(machine.inputs["artCurrent"].truth)
        play(tracks, at: 1)
        try await run(host, machine, frames: 3)
        XCTAssertEqual(id(), 1, "the same picture")
        play(tracks, at: 2)
        try await run(host, machine, frames: 3)
        XCTAssertEqual(id(), 2)
    }

    /// A skin's texts say how far the skip keys go, as their icons do.
    func testTheSkipTimesAreTheIcons() throws {
        play([track("a")])
        let machine = try PlexampSkinDefault.skin().machine
        _ = PlexampSkinHost().update(machine, window: CGSize(width: 960, height: 640))
        XCTAssertEqual(machine.inputs["skipBackSecs"], .float(10))
        XCTAssertEqual(machine.inputs["skipForwardSecs"], .float(30))
    }
}

/// Covers on `plexamp-test.invalid`: a small picture for a name that starts with `good`, no connection for any other.
private final class StubCovers: URLProtocol {
    nonisolated(unsafe) static var requests: [String: Int] = [:]

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "plexamp-test.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.requests[url.lastPathComponent, default: 0] += 1
        guard url.lastPathComponent.hasPrefix("good"),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.picture)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static let picture: Data = {
        let c = CGContext.premultipliedSRGB(width: 8, height: 8)!
        c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }()
}
