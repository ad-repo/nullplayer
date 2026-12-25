import XCTest
@testable import NullPlayer

/// A Jellyfin server counts a song's play from its start or its stop report, depending on the version,
/// so each song has to send one of each, in order.
@MainActor
final class JellyfinPlaybackReporterTests: XCTestCase {
    /// Records the starts and stops instead of sending them.
    private actor Server: JellyfinPlaybackServer {
        private(set) var reports: [String] = []

        func reportPlaybackStart(itemId: String) async {
            // Slow enough that a stop not waiting for it would overtake it.
            try? await Task.sleep(for: .milliseconds(30))
            reports.append("start \(itemId)")
        }

        func reportPlaybackProgress(itemId: String, positionTicks: Int64, isPaused: Bool) {}

        func reportPlaybackStopped(itemId: String, positionTicks: Int64) {
            reports.append("stop \(itemId) \(positionTicks / 10_000_000)")
        }
    }

    private let server = Server()
    private lazy var reporter = JellyfinPlaybackReporter(client: { [server] _ in server })

    func testASongThatEndsInACrossfadeIsStoppedBeforeTheNextStarts() async throws {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        play("a", at: 198)
        reporter.trackStarted(trackId: "b", serverId: "s", duration: 100)

        try await expect(["start a", "stop a 198", "start b"])
    }

    func testACastThatMovesOnStopsThePreviousSong() async throws {
        play("a", at: 0)
        play("a", at: 199)
        play("b", at: 0)

        try await expect(["start a", "stop a 199", "start b"])
    }

    func testAStoppedSongIsNotStoppedAgainByTheNext() async throws {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        play("a", at: 200)
        reporter.trackStopped()
        reporter.trackStarted(trackId: "b", serverId: "s", duration: 100)

        try await expect(["start a", "stop a 200", "start b"])
    }

    func testASongThatNeverGotGoingIsNotStopped() async throws {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        reporter.trackStarted(trackId: "b", serverId: "s", duration: 100)

        try await expect(["start a", "start b"])
    }

    private func play(_ trackId: String, at position: TimeInterval) {
        reporter.updatePlayback(trackId: trackId, serverId: "s", position: position, duration: 200)
    }

    private func expect(_ expected: [String], line: UInt = #line) async throws {
        for _ in 0..<200 {
            if await server.reports.count >= expected.count { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        // Long enough for a report too many to show up.
        try await Task.sleep(for: .milliseconds(80))
        let reports = await server.reports
        XCTAssertEqual(reports, expected, line: line)
    }
}
