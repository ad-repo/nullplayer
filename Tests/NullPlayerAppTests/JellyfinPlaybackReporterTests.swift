import XCTest
@testable import NullPlayer

/// A Jellyfin server counts a song's play from its start or its stop report, depending on the version,
/// so each song has to send one of each, in order.
@MainActor
final class JellyfinPlaybackReporterTests: XCTestCase {
    /// Records the reports instead of sending them. Each one is slow enough that a report not
    /// waiting for the one before it would overtake it.
    private actor Server: JellyfinPlaybackServer {
        private(set) var reports: [String] = []

        func reportPlaybackStart(itemId: String) async {
            try? await Task.sleep(for: .milliseconds(30))
            reports.append("start \(itemId)")
        }

        func reportPlaybackProgress(itemId: String, positionTicks: Int64, isPaused: Bool) async {
            try? await Task.sleep(for: .milliseconds(30))
            reports.append("progress \(itemId) \(positionTicks / 10_000_000)")
        }

        func reportPlaybackStopped(itemId: String, positionTicks: Int64) async {
            try? await Task.sleep(for: .milliseconds(30))
            reports.append("stop \(itemId) \(positionTicks / 10_000_000)")
        }
    }

    /// Answers the start of song "a" late, so a report to another server can finish before it.
    private actor SlowStartServer: JellyfinPlaybackServer {
        private(set) var reports: [String] = []

        func reportPlaybackStart(itemId: String) async {
            if itemId == "a" {
                try? await Task.sleep(for: .milliseconds(100))
            }
            reports.append("start \(itemId)")
        }

        func reportPlaybackProgress(itemId: String, positionTicks: Int64, isPaused: Bool) async {}

        func reportPlaybackStopped(itemId: String, positionTicks: Int64) async {
            reports.append("stop \(itemId) \(positionTicks / 10_000_000)")
        }
    }

    private let server = Server()
    private lazy var reporter = JellyfinPlaybackReporter(client: { [server] _ in server })

    func testASongThatEndsInACrossfadeIsStoppedBeforeTheNextStarts() async {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        play("a", at: 198)
        reporter.trackStarted(trackId: "b", serverId: "s", duration: 100)

        await expect(["start a", "progress a 198", "stop a 198", "start b"])
    }

    func testACastThatMovesOnStopsThePreviousSong() async {
        play("a", at: 0)
        play("a", at: 199)
        play("b", at: 0)

        await expect(["start a", "progress a 199", "stop a 199", "start b"])
    }

    func testAStoppedSongIsNotStoppedAgainByTheNext() async {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        play("a", at: 200)
        reporter.trackStopped()
        reporter.trackStarted(trackId: "b", serverId: "s", duration: 100)

        await expect(["start a", "progress a 200", "stop a 200", "start b"])
    }

    func testASongThatNeverGotGoingIsStoppedWhenTheNextStarts() async {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        reporter.trackStarted(trackId: "b", serverId: "s", duration: 100)

        await expect(["start a", "stop a 0", "start b"])
    }

    /// Repeat-one casting recasts the same song, so its completed play has to close at the end before the next starts.
    func testARepeatedCastSongIsStoppedAtItsEndAndStartedAgain() async {
        play("a", at: 0)
        play("a", at: 199)
        reporter.trackReachedEnd(duration: 200)
        reporter.trackStopped()
        play("a", at: 0)

        await expect(["start a", "progress a 199", "stop a 200", "start a"])
    }

    /// The next cast failed, so the finished song is current again: it must not count as a second play.
    func testAFinishedCastSongIsNotStartedAgainWhenTheNextCastFails() async {
        play("a", at: 0)
        play("a", at: 199)
        reporter.trackReachedEnd(duration: 200)
        play("a", at: 200)

        await expect(["start a", "progress a 199"])
    }

    /// A stop waiting on a slow server must not hold back a start on another.
    func testAReportToOneServerDoesNotWaitForAnother() async {
        let slow = SlowStartServer()
        let reporter = JellyfinPlaybackReporter(client: { _ in slow })
        reporter.trackStarted(trackId: "a", serverId: "slow", duration: 200)
        reporter.trackStarted(trackId: "b", serverId: "fast", duration: 200)
        await reporter.drainReports()

        let reports = await slow.reports
        XCTAssertEqual(reports, ["start b", "start a", "stop a 0"])
    }

    /// Casting stops local playback first, and a cast song is only ever reported by its position.
    func testASongCastAfterAStopIsStarted() async {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        play("a", at: 10)
        reporter.trackStopped()
        play("a", at: 10)

        await expect(["start a", "progress a 10", "stop a 10", "start a"])
    }

    func testAProgressReportIsSentBeforeTheStopThatFollowsIt() async {
        reporter.trackStarted(trackId: "a", serverId: "s", duration: 200)
        play("a", at: 5)
        reporter.trackStopped()

        await expect(["start a", "progress a 5", "stop a 5"])
    }

    private func play(_ trackId: String, at position: TimeInterval) {
        reporter.updatePlayback(trackId: trackId, serverId: "s", position: position, duration: 200)
    }

    private func expect(_ expected: [String], line: UInt = #line) async {
        await reporter.drainReports()
        let reports = await server.reports
        XCTAssertEqual(reports, expected, line: line)
    }
}
