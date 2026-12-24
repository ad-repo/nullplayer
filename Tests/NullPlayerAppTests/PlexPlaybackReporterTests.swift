import XCTest
@testable import NullPlayer

/// A Plex server counts a song's play from the timeline updates, so a scrobble on top counts it twice.
@MainActor
final class PlexPlaybackReporterTests: XCTestCase {
    /// Records what the reporter sends instead of sending it.
    private actor Server: PlexPlaybackServer {
        private(set) var states: [(state: PlaybackReportState, time: Int, duration: Int)] = []
        private(set) var scrobbles: [String] = []

        func reportPlaybackState(
            ratingKey: String, state: PlaybackReportState, time: Int, duration: Int, type: String
        ) {
            states.append((state, time, duration))
        }

        /// The item whose scrobble hangs until `failHeldScrobble()`, then fails.
        private var heldKey: String?

        func holdScrobble(of ratingKey: String) { heldKey = ratingKey }
        func failHeldScrobble() { heldKey = nil }

        func scrobble(ratingKey: String) async throws {
            scrobbles.append(ratingKey)
            guard ratingKey == heldKey else { return }
            while heldKey != nil { try await Task.sleep(for: .milliseconds(5)) }
            throw URLError(.timedOut)
        }
    }

    private let server = Server()
    private lazy var reporter = PlexPlaybackReporter(client: { [server] in server })

    func testASongPlayedToItsEndIsNotScrobbled() async throws {
        try await play(.audio, stopAt: 200, finished: true)

        // Each report is its own task, so the stop need not arrive last.
        let stop = await server.states.first { $0.state == .stopped }
        XCTAssertEqual(stop?.time, 200_000, "the server counts a play from the position it is told")
        XCTAssertEqual(stop?.duration, 200_000)
        let scrobbles = await server.scrobbles
        XCTAssertEqual(scrobbles, [])
    }

    func testASongStoppedNearItsEndIsNotScrobbled() async throws {
        try await play(.audio, stopAt: 190, finished: false)

        let scrobbles = await server.scrobbles
        XCTAssertEqual(scrobbles, [])
    }

    func testAVideoCastFromTheQueueIsScrobbledOnce() async throws {
        try await play(.video, stopAt: 200, finished: true)

        let scrobbles = await server.scrobbles
        XCTAssertEqual(scrobbles, ["42"])
    }

    func testALateFailureDoesNotScrobbleTheNextVideoTwice() async throws {
        await server.holdScrobble(of: "1")
        reporter.trackDidStart(try item(.video, key: "1"), at: 40)
        reporter.updatePosition(185)
        reporter.trackDidStart(try item(.video, key: "2"), at: 40)
        reporter.updatePosition(185)
        for _ in 0..<200 {
            if await server.scrobbles.count == 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        await server.failHeldScrobble()
        try await Task.sleep(for: .milliseconds(100))
        reporter.updatePosition(186)
        try await Task.sleep(for: .milliseconds(50))
        reporter.stopTracking()

        let scrobbles = await server.scrobbles
        XCTAssertEqual(scrobbles.sorted(), ["1", "2"])
    }

    private func item(_ mediaType: MediaType, key: String = "42") throws -> Track {
        Track(
            url: try XCTUnwrap(URL(string: "http://127.0.0.1/\(key)")), title: "Item", duration: 200,
            plexRatingKey: key, mediaType: mediaType
        )
    }

    /// Plays a 200 s item from 0:40, so the 30 s least play time is already met, past 90%, and stops it.
    private func play(_ mediaType: MediaType, stopAt position: TimeInterval, finished: Bool) async throws {
        reporter.trackDidStart(try item(mediaType), at: 40)
        reporter.updatePosition(120)
        reporter.updatePosition(185)
        reporter.trackDidStop(at: position, finished: finished)

        // Each report is its own task: wait for the last one, then give any other time to arrive.
        for _ in 0..<200 {
            if await server.states.contains(where: { $0.state == .stopped }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(50))
        let stopped = await server.states.contains { $0.state == .stopped }
        XCTAssertTrue(stopped, "the stop never reached the server")
    }
}
