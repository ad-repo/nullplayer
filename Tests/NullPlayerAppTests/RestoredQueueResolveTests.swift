import XCTest
@testable import NullPlayer

/// A restored queue's streaming placeholders: asked for in batches, and filled in where they stand.
final class RestoredQueueResolveTests: XCTestCase {
    func testPlexTracksAreAskedForInBatchesAndOnceEach() async {
        let keys = (0..<250).map(String.init)
        var requests: [[String]] = []
        let found = await StreamingTrackResolver.fetchInBatches(ratingKeys: keys + ["7", "7"]) {
            requests.append($0)
            return $0.map(Self.resolved)
        }
        XCTAssertEqual(requests.map(\.count), [100, 100, 50])
        XCTAssertEqual(Set(found.keys), Set(keys))
    }

    /// One unreadable track fails its whole batch, so that batch is asked for singly.
    func testARefusedBatchCostsOnlyTheBadTrack() async {
        let keys = (0..<150).map(String.init)
        var requests = 0
        let found = await StreamingTrackResolver.fetchInBatches(ratingKeys: keys) {
            requests += 1
            if $0.contains("3") { throw PlexServerError.httpError(statusCode: 500) }
            return $0.map(Self.resolved)
        }
        XCTAssertEqual(Set(found.keys), Set(keys).subtracting(["3"]))
        XCTAssertEqual(requests, 1 + 100 + 1)
    }

    func testAnUnreachableServerEndsThePassAndKeepsWhatWasFound() async {
        var requests = 0
        let found = await StreamingTrackResolver.fetchInBatches(ratingKeys: (0..<500).map(String.init)) {
            requests += 1
            if requests == 2 { throw URLError(.cannotConnectToHost) }
            return $0.map(Self.resolved)
        }
        XCTAssertEqual(requests, 2)
        XCTAssertEqual(found.count, 100)
    }

    /// A rejected sign-in, or a server failing whatever it is asked, is not asked for every track.
    func testAServerThatFailsEverythingIsNotAskedForEachTrack() async {
        for (error, expected) in [(PlexServerError.unauthorized, 1), (.httpError(statusCode: 503), 101)] {
            var requests = 0
            let found = await StreamingTrackResolver.fetchInBatches(ratingKeys: (0..<500).map(String.init)) { _ in
                requests += 1
                throw error
            }
            XCTAssertEqual(requests, expected, "\(error)")
            XCTAssertTrue(found.isEmpty)
        }
    }

    /// Tracks deleted from the server cost themselves, not the rest of the queue.
    func testABatchOfDeletedTracksDoesNotEndThePass() async {
        let keys = (0..<200).map(String.init), deleted = Set(keys.prefix(100))
        let found = await StreamingTrackResolver.fetchInBatches(ratingKeys: keys) {
            if !deleted.isDisjoint(with: $0) { throw PlexServerError.httpError(statusCode: 404) }
            return $0.map(Self.resolved)
        }
        XCTAssertEqual(Set(found.keys), Set(keys).subtracting(deleted))
    }

    /// Each server is asked for its own tracks, a failing one costs only its own, and every row of a
    /// track queued twice is resolved under its own ID.
    func testAQueueFromTwoServersKeepsEachRowsID() async {
        func row(_ key: String, _ server: String) -> Track {
            Track(url: URL(string: "about:blank")!, title: key, plexRatingKey: key, plexServerId: server)
        }
        let queue = [row("1", "up"), row("1", "down"), row("2", "up"), row("1", "up")]
        let resolved = await StreamingTrackResolver.resolvePlexQueue(queue) { keys, server in
            if server == "down" { throw URLError(.timedOut) }
            XCTAssertEqual(keys, ["1", "2"])
            return keys.map(Self.resolved)
        }
        XCTAssertEqual(resolved.map(\.id), [queue[0].id, queue[2].id, queue[3].id])
        XCTAssertEqual(resolved.map(\.title), ["1", "2", "1"])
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

        XCTAssertEqual(engine.fillPlaceholders(resolved), 2)

        XCTAssertEqual(engine.playlist.map(\.id), [ids[3], ids[2], ids[0]])
        XCTAssertEqual(engine.playlist.map(\.isStreamingPlaceholder), [true, false, false])
        XCTAssertEqual(engine.playlist.map(\.title), ["3", "2", "0"])
        XCTAssertEqual([recorder.reloads, recorder.repaints], [0, 1])

        XCTAssertEqual(engine.fillPlaceholders(resolved), 0, "a filled row is not filled again")
        XCTAssertEqual([recorder.reloads, recorder.repaints], [0, 1])
    }

    /// Playing a placeholder starts its own resolve, which loads the track when it lands; filling its
    /// row first would make that resolve give up, and the track would never start.
    func testAPlaceholderBeingResolvedToPlayIsLeftToThatResolve() {
        let engine = AudioEngine()
        engine.setPlaylistTracks((0..<2).map(Self.placeholder))
        let ids = engine.playlist.map(\.id)
        engine.placeholderResolutionTasks[ids[0]] = Task {}
        defer { engine.placeholderResolutionTasks = [:] }

        XCTAssertEqual(engine.fillPlaceholders(ids.map { Self.resolved("real").identified(as: $0) }), 1)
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

        XCTAssertEqual(engine.fillPlaceholders(ids.map { Self.resolved("real").identified(as: $0) }), 1)
        XCTAssertEqual(engine.playlist.map(\.isStreamingPlaceholder), [true, false])
    }

    // MARK: - Fixtures

    private static func placeholder(_ index: Int) -> Track {
        Track(url: URL(string: "about:blank")!, title: String(index), plexRatingKey: String(index))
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
