import struct NullPlayerCore.PlexTrack
import XCTest
@testable import NullPlayer

/// A restored queue's streaming placeholders: asked for in batches, and filled in where they stand.
final class RestoredQueueResolveTests: XCTestCase {
    func testPlexTracksAreAskedForInBatchesAndOnceEach() async {
        let keys = (0..<250).map(String.init)
        var requests: [[String]] = []
        let found = await PlexServerClient.fetchTracksInBatches(ids: keys + ["7", "7"]) {
            requests.append($0)
            return $0.map(Self.plexTrack)
        }
        XCTAssertEqual(requests.map(\.count), [100, 100, 50])
        XCTAssertEqual(Set(found.keys), Set(keys))
    }

    /// One unreadable track, or a batch too heavy to answer in time, is asked for singly.
    func testAFailedBatchCostsOnlyTheBadTrack() async {
        let keys = (0..<150).map(String.init)
        for error in [PlexServerError.httpError(statusCode: 500), URLError(.timedOut)] as [Error] {
            var requests = 0
            let found = await PlexServerClient.fetchTracksInBatches(ids: keys) {
                requests += 1
                if $0.count == 100 { throw error }
                if $0 == ["3"] { throw PlexServerError.httpError(statusCode: 500) }
                return $0.map(Self.plexTrack)
            }
            XCTAssertEqual(Set(found.keys), Set(keys).subtracting(["3"]), "\(error)")
            XCTAssertEqual(requests, 1 + 100 + 1, "\(error)")
        }
    }

    /// A track the server never answers for times out alone, and its neighbours are still asked for.
    func testATrackThatTimesOutCostsOnlyItself() async {
        let keys = (0..<150).map(String.init), silent: Set = ["3", "5", "99"]
        let found = await PlexServerClient.fetchTracksInBatches(ids: keys) {
            if !silent.isDisjoint(with: $0) { throw URLError(.timedOut) }
            return $0.map(Self.plexTrack)
        }
        XCTAssertEqual(Set(found.keys), Set(keys).subtracting(silent))
    }

    /// Two singles in a row that time out end the pass across a batch boundary too, unless the server
    /// answered in between: with a batch, or with an error for one.
    func testTimeoutsInARowCountAcrossFailedBatches() async {
        let keys = (0..<300).map(String.init)
        func requests(secondBatch: Error?, silent: Set<String>) async -> [[String]] {
            var requests: [[String]] = []
            _ = await PlexServerClient.fetchTracksInBatches(ids: keys) {
                requests.append($0)
                if $0.count == 100, $0[0] == "100" {
                    if let secondBatch { throw secondBatch }
                } else if !silent.isDisjoint(with: $0) {
                    throw URLError(.timedOut)
                }
                return $0.map(Self.plexTrack)
            }
            return requests
        }

        let ended = await requests(secondBatch: URLError(.timedOut), silent: ["99", "100"])
        XCTAssertEqual(ended.last, ["100"])
        let answeredWithAnError = await requests(secondBatch: PlexServerError.httpError(statusCode: 500), silent: ["99", "100"])
        XCTAssertEqual(answeredWithAnError.last?.count, 100)
        let answered = await requests(secondBatch: nil, silent: ["99", "200"])
        XCTAssertEqual(answered.last, ["299"])
    }

    /// Unlinking the account mid-pass fails every request from then on as a rejected sign-in.
    func testARejectedSignInMidPassEndsItAndKeepsWhatWasFound() async {
        var requests = 0
        let found = await PlexServerClient.fetchTracksInBatches(ids: (0..<500).map(String.init)) {
            requests += 1
            if requests > 1 { throw PlexServerError.unauthorized }
            return $0.map(Self.plexTrack)
        }
        XCTAssertEqual(requests, 3)
        XCTAssertEqual(found.count, 100)
    }

    func testAnUnreachableServerEndsThePassAndKeepsWhatWasFound() async {
        for (error, singles) in [(URLError(.cannotConnectToHost), 1), (URLError(.timedOut), 2)] {
            var requests = 0
            let found = await PlexServerClient.fetchTracksInBatches(ids: (0..<500).map(String.init)) {
                requests += 1
                if requests >= 2 { throw error }
                return $0.map(Self.plexTrack)
            }
            XCTAssertEqual(requests, 2 + singles, "\(error.code): the failed batch, then its first tracks")
            XCTAssertEqual(found.count, 100)
        }
    }

    /// A rejected sign-in, or a server failing whatever it is asked, is not asked for every track.
    func testAServerThatFailsEverythingIsNotAskedForEachTrack() async {
        for (error, expected) in [(PlexServerError.unauthorized, 2), (.httpError(statusCode: 503), 101)] {
            var requests = 0
            let found = await PlexServerClient.fetchTracksInBatches(ids: (0..<500).map(String.init)) { _ in
                requests += 1
                throw error
            }
            XCTAssertEqual(requests, expected, "\(error)")
            XCTAssertTrue(found.isEmpty)
        }
    }

    /// Tracks deleted from the server cost themselves, not the rest of the queue: not in a batch of
    /// nothing else (the server's 404, an empty answer), nor alone in a batch asked for singly.
    func testDeletedTracksDoNotEndThePass() async {
        let keys = (0..<300).map(String.init), deleted = Set(keys.prefix(200))
        var requests = 0
        let found = await PlexServerClient.fetchTracksInBatches(ids: keys) {
            requests += 1
            if $0.count == 100, $0.contains("100") { throw PlexServerError.httpError(statusCode: 500) }
            return $0.filter { !deleted.contains($0) }.map(Self.plexTrack)
        }
        XCTAssertEqual(Set(found.keys), Set(keys).subtracting(deleted))
        XCTAssertEqual(requests, 3 + 100)
    }

    /// Each server is asked for its own tracks, and every row of a track queued twice is resolved
    /// under its own ID.
    @MainActor
    func testAQueueFromTwoServersKeepsEachRowsID() async {
        let queue = [Self.row("1", "up"), Self.row("1", "down"), Self.row("2", "up"), Self.row("1", "up")]
        var deliveries: [[Track]] = []
        await StreamingTrackResolver.resolveQueue(queue, plexTracks: { keys, server in
            if server == "down" { return [:] }
            return Dictionary(keys.map { ($0, Self.resolved($0)) }, uniquingKeysWith: { first, _ in first })
        }, deliver: { deliveries.append($0) })
        let resolved = deliveries.flatMap { $0 }
        XCTAssertEqual(resolved.map(\.id), [queue[0].id, queue[2].id, queue[3].id])
        XCTAssertEqual(resolved.map(\.title), ["1", "2", "1"])
    }

    /// A server that does not answer holds back neither another Plex server's rows nor the other
    /// services'. "down" answers only once both have been delivered.
    @MainActor
    func testASilentServerHoldsBackOnlyItsOwnRows() async {
        let subsonic = Track(url: URL(string: "about:blank")!, title: "s", subsonicId: "s")
        let queue = [Self.row("1", "down"), Self.row("2", "up"), subsonic]
        let others = expectation(description: "the other rows are delivered while one server is silent")
        others.expectedFulfillmentCount = 2
        let (answer, answerNow) = AsyncStream.makeStream(of: Void.self)
        var delivered: [UUID] = []

        let pass = Task {
            await StreamingTrackResolver.resolveQueue(queue, plexTracks: { keys, server in
                if server == "down" { for await _ in answer {} }
                return Dictionary(uniqueKeysWithValues: keys.map { ($0, Self.resolved($0)) })
            }, otherTrack: { _ in Self.resolved("s") }, deliver: { tracks in
                delivered += tracks.map(\.id)
                if tracks.first?.id != queue[0].id { others.fulfill() }
            })
        }
        await fulfillment(of: [others], timeout: 5)
        XCTAssertEqual(Set(delivered), [queue[1].id, queue[2].id])

        answerNow.finish()
        await pass.value
        XCTAssertEqual(delivered.last, queue[0].id)
        XCTAssertEqual(delivered.count, 3)
    }

    /// Filling the rows in is a repaint: a reload dropped the selection and scrolled to the top.
    func testFillingPlaceholdersRepaintsAndKeepsEachRowsID() {
        let engine = AudioEngine()
        let recorder = Recorder()
        engine.setPlaylistTracks((0..<4).map(Self.placeholder))
        engine.delegate = recorder
        let ids = engine.playlist.map(\.id)
        // Row 3 is left unresolved, and one resolved track has since left the queue.
        let resolved = engine.playlist.prefix(3).map { Self.resolved($0.title).identified(as: $0.id) }
        engine.removeTrack(at: 1)
        engine.reversePlaylist()
        recorder.reloads = 0

        engine.fillPlaceholders(resolved)

        XCTAssertEqual(engine.playlist.map(\.id), [ids[3], ids[2], ids[0]])
        XCTAssertEqual(engine.playlist.map(\.isStreamingPlaceholder), [true, false, false])
        XCTAssertEqual(engine.playlist.map(\.title), ["3", "2", "0"])
        XCTAssertEqual([recorder.reloads, recorder.repaints], [0, 1])

        engine.fillPlaceholders(resolved)
        XCTAssertEqual([recorder.reloads, recorder.repaints], [0, 1], "a filled row is not filled again")
    }

    /// Playing a placeholder starts its own resolve, which loads the track when it lands; filling its
    /// row first would make that resolve give up, and the track would never start.
    func testAPlaceholderBeingResolvedToPlayIsLeftToThatResolve() {
        let engine = AudioEngine()
        engine.setPlaylistTracks((0..<2).map(Self.placeholder))
        let ids = engine.playlist.map(\.id)
        engine.placeholderResolutionTasks[ids[0]] = Task {}
        defer { engine.placeholderResolutionTasks = [:] }

        engine.fillPlaceholders(ids.map { Self.resolved("real").identified(as: $0) })
        XCTAssertEqual(engine.playlist.map(\.isStreamingPlaceholder), [true, false])
    }

    /// The current track's artwork loads when its ID changes, so filled under the same ID it would
    /// stay without any; playing it resolves it.
    func testTheCurrentPlaceholderIsLeftToBeResolvedWhenPlayed() {
        let engine = AudioEngine()
        engine.setPlaylistTracks((0..<2).map(Self.placeholder))
        let ids = engine.playlist.map(\.id)
        engine.currentIndex = 0
        engine.currentTrack = engine.playlist[0]

        engine.fillPlaceholders(ids.map { Self.resolved("real").identified(as: $0) })
        XCTAssertEqual(engine.playlist.map(\.isStreamingPlaceholder), [true, false])
    }

    // MARK: - Fixtures

    private static func placeholder(_ index: Int) -> Track {
        Track(url: URL(string: "about:blank")!, title: String(index), plexRatingKey: String(index))
    }

    private static func row(_ key: String, _ server: String) -> Track {
        Track(url: URL(string: "about:blank")!, title: key, plexRatingKey: key, plexServerId: server)
    }

    private static func plexTrack(_ id: String) -> PlexTrack {
        PlexTrack(id: id, key: "", title: id, parentTitle: nil, grandparentTitle: nil, parentKey: nil,
                  grandparentKey: nil, summary: nil, duration: 0, index: nil, parentIndex: nil, thumb: nil,
                  media: [], addedAt: nil, updatedAt: nil, genre: nil, parentYear: nil, ratingCount: nil,
                  userRating: nil)
    }

    private static func resolved(_ title: String) -> Track {
        Track(url: URL(string: "http://127.0.0.1:9/\(title)")!, title: title, plexRatingKey: title)
    }

    private final class Recorder: AudioEngineDelegate {
        var reloads = 0
        var repaints = 0
        func audioEngineDidChangeState(_ state: PlaybackState) {}
        func audioEngineDidUpdateTime(current: TimeInterval, duration: TimeInterval) {}
        func audioEngineDidChangeTrack(_ track: Track?) {}
        func audioEngineDidUpdateSpectrum(_ levels: [Float]) {}
        func audioEngineDidChangePlaylist() { reloads += 1 }
        func audioEngineDidUpdatePlaylistRows() { repaints += 1 }
        func audioEngineDidFailToLoadTrack(_ track: Track, error: Error) {}
    }
}
