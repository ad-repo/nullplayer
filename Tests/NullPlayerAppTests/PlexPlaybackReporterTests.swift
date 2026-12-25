import XCTest
@testable import NullPlayer

/// A Plex server counts a song's play from the timeline updates alone, so what they say has to be right.
/// `PlexPlaybackServer` has no scrobble: one on top would count the song twice.
@MainActor
final class PlexPlaybackReporterTests: XCTestCase {
    /// Records what the reporter sends instead of sending it.
    private actor Server: PlexPlaybackServer {
        struct Report: Equatable {
            let ratingKey: String
            let state: PlaybackReportState
            let time: Int
            let duration: Int
            let type: String
        }

        private(set) var reports: [Report] = []

        func reportPlaybackState(
            ratingKey: String, state: PlaybackReportState, time: Int, duration: Int, type: String
        ) {
            reports.append(Report(ratingKey: ratingKey, state: state, time: time, duration: duration, type: type))
        }
    }

    private let server = Server()
    private lazy var reporter = PlexPlaybackReporter(client: { [server] in server })

    func testASongPlayedToItsEndIsReportedWithItsPositionAndLength() async throws {
        reporter.trackDidStart(try song(), at: 40)
        reporter.updatePosition(185)
        reporter.trackDidStop(at: 200, finished: true)

        // Each report is its own task, so they need not arrive in order.
        for _ in 0..<200 {
            if await server.reports.count == 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let reports = await server.reports
        XCTAssertEqual(reports.count, 2)
        XCTAssertTrue(reports.contains(.init(ratingKey: "42", state: .playing, time: 40_000, duration: 200_000, type: "music")))
        XCTAssertTrue(reports.contains(.init(ratingKey: "42", state: .stopped, time: 200_000, duration: 200_000, type: "music")))
    }

    private func song() throws -> Track {
        Track(url: try XCTUnwrap(URL(string: "http://127.0.0.1/42")), title: "Song", duration: 200, plexRatingKey: "42")
    }
}
