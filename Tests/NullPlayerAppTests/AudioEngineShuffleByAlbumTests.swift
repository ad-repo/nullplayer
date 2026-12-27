import AVFoundation
import XCTest
@testable import NullPlayer

/// Shuffle by Album plays runs of neighbouring rows with one album name whole and in queue order.
final class AudioEngineShuffleByAlbumTests: XCTestCase {
    /// Rows 0-2 an album, 3 and 4 songs without one, 5-6 and 8-9 two albums of one name, 7 between them.
    private let albums: [String?] = ["A", "A", "A", nil, nil, "Greatest Hits", "Greatest Hits", "B", "Greatest Hits", "Greatest Hits"]
    private let runs: Set<[Int]> = [[0, 1, 2], [3], [4], [5, 6], [7], [8, 9]]

    override func setUp() {
        for key in ["shuffleByAlbum", "gaplessPlaybackEnabled", "volumeNormalizationEnabled",
                    "sweetFadeEnabled", "sweetFadeOutOnly", "sweetFadeDuration"] {
            let saved = UserDefaults.standard.object(forKey: key)
            addTeardownBlock { UserDefaults.standard.set(saved, forKey: key) }
            UserDefaults.standard.removeObject(forKey: key)  // each engine reads them as it starts
        }
        UserDefaults.standard.set(true, forKey: "shuffleByAlbum")
    }

    func testAlbumsStayWholeAndInOrderWhileTheirOrderIsRandom() {
        var firstAlbums: Set<Int> = []
        let engine = makeEngine()
        for _ in 0..<60 {
            engine.rebuildShufflePlaybackOrder(anchoredAt: nil)
            let order = engine.upcomingIndices
            XCTAssertEqual(Set(split(order)), runs)
            XCTAssertEqual(order.count, albums.count)
            firstAlbums.insert(order[0])
        }
        XCTAssertGreaterThan(firstAlbums.count, 1)
    }

    func testPickingASongPlaysTheRestOfItsAlbumFirst() {
        let engine = makeEngine()
        for _ in 0..<20 {
            engine.debugSelectTrackForShuffleTesting(1)
            XCTAssertEqual(engine.upcomingIndices.first, 2)
            XCTAssertEqual(Set(engine.upcomingIndices), Set(2..<10), "row 0 is behind, as in an unshuffled queue")
            XCTAssertEqual(engine.previousShuffleIndexForManualNavigation(from: 1), 0)
        }
    }

    func testRepeatStartsTheNextRoundWithAnotherAlbum() throws {
        let engine = makeEngine()
        engine.repeatEnabled = true
        for _ in 0..<60 {
            engine.debugStartShuffleCycleForTesting(at: 0)
            for _ in 1..<albums.count { _ = engine.debugAdvanceShuffleIndexForPlayback() }
            let last = engine.currentIndex
            let next = try XCTUnwrap(engine.debugAdvanceShuffleIndexForPlayback())
            XCTAssertFalse(engine.shuffleRun(around: last).contains(next))
            XCTAssertEqual(Set(split([next] + engine.upcomingIndices)), runs)
        }
    }

    func testAnAlbumPlayedNowStartsWithItsFirstSong() {
        let engine = makeEngine()
        for _ in 0..<20 {
            XCTAssertEqual(engine.debugStartPreferredShuffleCycleForTesting([5, 6]), 5)
            XCTAssertEqual(engine.upcomingIndices.first, 6)
        }
    }

    func testTurningItOffAndOnRedrawsTheOrderFromTheCurrentSong() {
        let engine = makeEngine()
        engine.debugSelectTrackForShuffleTesting(1)

        engine.shuffleByAlbum = false
        XCTAssertEqual(engine.currentIndex, 1)
        XCTAssertEqual(Set(engine.upcomingIndices), Set(0..<10).subtracting([1]), "a shuffle of songs")

        engine.shuffleByAlbum = true
        XCTAssertEqual(engine.upcomingIndices.first, 2)
    }

    func testAlbumSkipsInAnUnshuffledQueue() {
        let engine = makeEngine()
        engine.shuffleEnabled = false
        func after(_ step: () -> Void, from index: Int) -> Int {
            engine.debugSelectTrackForShuffleTesting(index)
            step()
            return engine.currentIndex
        }
        XCTAssertEqual([0, 1, 2, 3, 5, 7, 9].map { after(engine.nextAlbum, from: $0) }, [3, 3, 3, 4, 7, 8, 0])
        XCTAssertEqual([2, 1, 3, 4, 6, 5, 7, 0].map { after(engine.previousAlbum, from: $0) }, [0, 0, 0, 3, 5, 4, 5, 8])
    }

    func testAlbumSkipsFollowTheAlbumShuffleAndKeepItsOrder() {
        let engine = makeEngine()
        engine.debugSelectTrackForShuffleTesting(1)
        let order = [0, 1] + engine.upcomingIndices
        let starts = split(order).map { $0[0] }

        var visited = [0]
        for _ in 1..<starts.count { engine.nextAlbum(); visited.append(engine.currentIndex) }
        XCTAssertEqual(visited, starts, "each album once, in the order already drawn")

        for start in starts.dropLast().reversed() {
            engine.previousAlbum()
            XCTAssertEqual(engine.currentIndex, start)
        }
        engine.nextAlbum()
        XCTAssertEqual(engine.upcomingIndices, Array(order.drop { $0 != starts[1] }.dropFirst()))
    }

    func testNextAlbumFromTheLastAlbumDrawsAnotherRound() {
        let engine = makeEngine()
        for _ in 0..<20 {
            engine.debugSelectTrackForShuffleTesting(1)
            for _ in 1..<runs.count { engine.nextAlbum() }
            let last = engine.shuffleRun(around: engine.currentIndex)
            engine.nextAlbum()
            XCTAssertFalse(last.contains(engine.currentIndex))
            XCTAssertEqual(engine.upcomingIndices.count + 1, albums.count)
        }
    }

    /// A shuffle of songs has no albums to skip.
    func testAlbumSkipsAreNextAndPreviousInAShuffleOfSongs() throws {
        let engine = makeEngine()
        engine.shuffleByAlbum = false
        engine.debugSelectTrackForShuffleTesting(1)
        let next = try XCTUnwrap(engine.upcomingIndices.first)
        engine.nextAlbum()
        XCTAssertEqual(engine.currentIndex, next)
        engine.previousAlbum()
        XCTAssertEqual(engine.currentIndex, 1)
    }

    /// The menu item's state and action.
    func testShufflingAlbumsTurnsShuffleOnAndLeavesAShuffleOfSongs() {
        let engine = makeEngine()
        engine.shuffleEnabled = false
        XCTAssertFalse(engine.isShufflingAlbums, "the kind used last, while Shuffle is off")

        engine.isShufflingAlbums = true
        XCTAssertTrue(engine.shuffleEnabled)
        XCTAssertEqual(Set(split(engine.upcomingIndices)), runs)

        engine.isShufflingAlbums = false
        XCTAssertTrue(engine.shuffleEnabled)
        XCTAssertFalse(engine.shuffleByAlbum)
    }

    func testChoosingTheShuffleItAlreadyHasKeepsTheOrder() {
        let engine = makeEngine()
        for mode in [AudioEngine.ShuffleMode.songs, .albums] {
            engine.shuffleMode = mode
            engine.debugSelectTrackForShuffleTesting(1)
            engine.next()
            let current = engine.currentIndex, upcoming = engine.upcomingIndices
            engine.shuffleMode = mode
            XCTAssertEqual(engine.shuffleMode, mode)
            XCTAssertEqual(engine.upcomingIndices, upcoming)
            XCTAssertEqual(engine.currentIndex, current)
            engine.previous()
            XCTAssertEqual(engine.currentIndex, 1, "the song played before, \(mode)")
        }
    }

    func testAlbumsOfOneNameFromTwoServersStayApart() {
        let url = URL(string: "about:blank")!
        let engine = makeEngine([
            Track(url: url, title: "0", album: "A"),
            Track(url: url, title: "1", album: "A", plexServerId: "p"),
            Track(url: url, title: "2", album: "A", subsonicServerId: "s1"),
            Track(url: url, title: "3", album: "A", subsonicServerId: "s2"),
            Track(url: url, title: "4", album: "A", subsonicServerId: "s2"),
            Track(url: url, title: "5", album: "A", jellyfinServerId: "j"),
            Track(url: url, title: "6", album: "A", embyServerId: "e")
        ])
        XCTAssertEqual(engine.playlist.indices.map(engine.shuffleRun), [0..<1, 1..<2, 2..<3, 3..<5, 3..<5, 5..<6, 6..<7])
    }

    /// A row dragged inside its album plays where it was dropped, and the album is still one to skip.
    func testAMoveInsideAnAlbumKeepsItInQueueOrder() {
        for _ in 0..<20 {
            let engine = makeEngine()
            engine.debugSelectTrackForShuffleTesting(0)
            let others = Array(engine.upcomingIndices.dropFirst(2))

            engine.moveTracks([1], by: 1)
            XCTAssertEqual(engine.upcomingIndices, [1, 2] + others, "the other albums keep their places")

            engine.nextAlbum()
            XCTAssertEqual(engine.currentIndex, others[0])
        }
    }

    /// Rows dragged out of an album and into one, step by step as a drag moves them. Whatever the queue
    /// holds then, every album in it is whole, and the current song keeps its place.
    func testMovesBetweenAlbumsKeepEveryAlbumWhole() {
        for _ in 0..<20 {
            let engine = makeEngine()
            engine.debugSelectTrackForShuffleTesting(1)
            let current = engine.playlist[1].id
            var rows: Set<Int> = [7]
            for _ in 0..<3 {
                rows = engine.moveTracks(rows, by: -1)
                assertAlbumsAreWhole(engine)
            }
            for _ in 0..<4 {
                engine.moveTracks([0], by: 1)
                engine.moveTracks([2], by: 5)
                assertAlbumsAreWhole(engine)
            }
            XCTAssertEqual(engine.playlist[engine.currentIndex].id, current)
        }
    }

    /// The round drawn ahead for Repeat is carried through a move too.
    func testAMoveKeepsAlbumsWholeInTheNextRound() throws {
        let engine = makeEngine()
        engine.repeatEnabled = true
        for _ in 0..<20 {
            engine.debugSelectTrackForShuffleTesting(0)
            while !engine.upcomingIndices.isEmpty { _ = engine.debugAdvanceShuffleIndexForPlayback() }
            _ = engine.debugPeekNextShuffleIndexForPlayback()
            let row = engine.currentIndex == 0 ? 1 : 0
            engine.moveTracks([row], by: 1)
            let next = try XCTUnwrap(engine.debugAdvanceShuffleIndexForPlayback())
            XCTAssertEqual(engine.upcomingIndices.count + 1, albums.count)
            XCTAssertEqual(engine.shuffleRun(around: next).lowerBound, next)
            assertAlbumsAreWhole(engine)
        }
    }

    /// The next round was drawn from the last album of this one. A move that puts another album behind the
    /// current one leaves it to be played: it ends this round, it does not begin the next.
    func testAMoveThatPutsAnotherAlbumLastDropsTheNextRound() {
        for _ in 0..<20 {
            let engine = makeEngine(["A", "B", "C", "B"].map(track))
            engine.repeatEnabled = true
            engine.debugSelectTrackForShuffleTesting(3)
            engine.shufflePlaybackOrder = [0, 1, 2, 3]
            engine.pendingRepeatShuffleOrder = [2, 0, 1, 3]

            engine.moveTracks([1], by: 2)
            XCTAssertEqual(engine.playOrder, [0, 2, 3, 1])
            engine.nextAlbum()
            XCTAssertEqual(engine.currentIndex, 1)
            XCTAssertEqual(engine.upcomingIndices, [], "the last album of this round")
            XCTAssertNotEqual(engine.debugAdvanceShuffleIndexForPlayback(), 1)
        }
    }

    /// Nor does the next round begin with the current album, when the move joined it to the one drawn first.
    func testAMoveThatJoinsTheNextRoundsFirstAlbumToTheCurrentOneDropsTheNextRound() {
        let engine = makeEngine(["B", "A", "B"].map(track))
        engine.repeatEnabled = true
        engine.debugSelectTrackForShuffleTesting(2)
        engine.shufflePlaybackOrder = [1, 0, 2]
        engine.pendingRepeatShuffleOrder = [0, 1, 2]

        engine.moveTracks([1], by: 1)
        XCTAssertEqual(engine.playOrder, [2, 0, 1])
        XCTAssertEqual(engine.debugAdvanceShuffleIndexForPlayback(), 2)
    }

    /// Any other move keeps the round drawn ahead, whose first song may already be scheduled.
    func testAMoveElsewhereKeepsTheNextRound() {
        let engine = makeEngine(["A", "B", "C", "D"].map(track))
        engine.repeatEnabled = true
        engine.debugSelectTrackForShuffleTesting(3)
        engine.shufflePlaybackOrder = [0, 1, 2, 3]
        engine.pendingRepeatShuffleOrder = [2, 0, 1, 3]

        engine.moveTracks([0], by: 1)
        XCTAssertEqual(engine.pendingRepeatShuffleOrder, [2, 1, 0, 3])
    }

    /// A failed cast puts the shuffle position back. If Shuffle by Album was switched while it ran, the
    /// order from before is of the other kind.
    func testAFailedStepDoesNotBringBackTheOtherKindOfShuffle() {
        let engine = makeEngine()
        engine.shuffleByAlbum = false
        engine.debugSelectTrackForShuffleTesting(1)
        let songs = [1, 9, 3, 6, 0, 8, 2, 7, 4, 5]
        engine.shufflePlaybackOrder = songs
        let snapshot = engine.captureShufflePlaybackState()

        engine.debugSelectTrackForShuffleTesting(9)
        engine.shuffleByAlbum = true
        engine.currentIndex = 1
        engine.restoreShufflePlaybackState(snapshot)
        assertAlbumsAreWhole(engine)
        XCTAssertEqual(engine.upcomingIndices.first, 2)

        engine.shuffleByAlbum = false
        engine.shuffleByAlbum = true
        let order = engine.playOrder
        let albums = engine.captureShufflePlaybackState()
        engine.nextAlbum()
        engine.currentIndex = 1
        engine.restoreShufflePlaybackState(albums)
        XCTAssertEqual(engine.playOrder, order, "nothing was switched")
    }

    /// Play Now puts a song of the playing album behind it, and its cycle starts there: the album is then
    /// in pieces in play order, and a skip steps over the piece that plays, not over the queue's album.
    func testAlbumSkipsAfterPlayNowSplitsAnAlbum() {
        for _ in 0..<40 {
            let engine = makeEngine(["A", "A", "A", "A", "B", "B", "C"].map(track))
            XCTAssertEqual(engine.debugStartPreferredShuffleCycleForTesting([1]), 1)
            let order = engine.playOrder
            var starts = [1]
            for (previous, row) in zip(order, order.dropFirst())
            where !(previous + 1 == row && engine.shuffleRun(around: previous).contains(row)) { starts.append(row) }

            var visited = [1]
            for _ in 1..<starts.count { engine.nextAlbum(); visited.append(engine.currentIndex) }
            XCTAssertEqual(visited, starts)
            for start in starts.dropLast().reversed() {
                engine.previousAlbum()
                XCTAssertEqual(engine.currentIndex, start)
            }
            XCTAssertEqual(engine.playOrder, order)
        }
    }

    /// Previous from the last song stays in this round, though the next one, already drawn, begins with
    /// the row it goes to.
    func testPreviousFromTheLastSongKeepsTheOrder() {
        let engine = makeEngine(["A", "B", "C"].map(track))
        engine.debugSelectTrackForShuffleTesting(1)
        engine.shufflePlaybackOrder = [2, 0, 1]
        engine.pendingRepeatShuffleOrder = [0, 1, 2]
        engine.previousAlbum()
        XCTAssertEqual(engine.currentIndex, 0)
        XCTAssertEqual(engine.playOrder, [2, 0, 1])
        XCTAssertEqual(engine.upcomingIndices, [1])
    }

    /// A cue sheet's album is one audio file. Its songs follow each other at their marks; without that,
    /// the first plays on to the end of the file and the second starts over from its mark.
    @MainActor
    func testACueSheetsSongsFollowEachOtherInsideTheFile() async throws {
        let engine = try makeCueEngine()
        engine.shuffleEnabled = true
        engine.playTrack(at: 0)
        defer { engine.stop() }
        // What the sleep timer's End of Current Track waits for.
        var finished: [String?] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .audioTrackDidFinishNaturally, object: engine, queue: nil) { note in
            XCTAssertEqual((note.userInfo?["track"] as? Track)?.id, engine.currentTrack?.id, "before the next is current")
            finished.append(engine.currentTrack?.title)
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        for _ in 0..<60 where engine.currentIndex < 2 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(engine.currentIndex, 2)
        XCTAssertEqual(engine.upcomingIndices, [])
        XCTAssertEqual(finished, ["Song 0", "Song 1"])
    }

    /// The audio runs on into the next row at a mark only where that row is the sheet's next song and plays
    /// next. Anywhere else the song ends at its mark, and nothing in the file is played twice.
    @MainActor
    func testACueSongEndsAtItsMarkWhateverPlaysNext() async throws {
        for gapless in [false, true] {
            let removed = try makeCueEngine(songs: 4)
            removed.gaplessPlaybackEnabled = gapless
            try await assertSongs(["Song 0", "Song 2", "Song 3"], of: removed) { removed.removeTrack(at: 1) }

            let moved = try makeCueEngine(songs: 4)
            moved.gaplessPlaybackEnabled = gapless
            try await assertSongs(["Song 0", "Song 2", "Song 1", "Song 3"], of: moved) { moved.moveTrack(from: 1, to: 2) }

            let shuffled = try makeCueEngine(songs: 3)
            shuffled.gaplessPlaybackEnabled = gapless
            shuffled.shuffleByAlbum = false
            shuffled.shuffleEnabled = true
            try await assertSongs(["Song 0", "Song 2"], of: shuffled) { shuffled.shufflePlaybackOrder = [0, 2, 1] }

            let repeated = try makeCueEngine(songs: 3)
            repeated.gaplessPlaybackEnabled = gapless
            repeated.repeatEnabled = true
            try await assertSongs(["Song 0", "Song 0", "Song 0"], of: repeated) {}
        }
    }

    /// The queue's last row can be any song of its sheet.
    @MainActor
    func testTheQueueStopsAtTheMarkOfItsLastCueSong() async throws {
        let engine = try makeCueEngine(songs: 2)
        engine.removeTrack(at: 1)
        defer { engine.stop() }
        try await play(engine)
        for _ in 0..<60 where engine.state == .playing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(engine.state, .stopped, "its file is 10 s long")
        XCTAssertEqual(engine.currentTime, 0)
    }

    /// A song that ends at its mark leaves the album's file open for the next one: opening it again copies it from
    /// a network volume, and measures its loudness anew.
    @MainActor
    func testCueSongsShareTheOpenFile() async throws {
        let shuffled = try makeCueEngine(songs: 4)
        shuffled.shuffleByAlbum = false
        shuffled.shuffleEnabled = true
        let repeated = try makeCueEngine()
        repeated.repeatEnabled = true
        for engine in [shuffled, repeated] {
            defer { engine.stop() }
            try await play(engine)
            if engine === shuffled { engine.shufflePlaybackOrder = [0, 2, 1, 3] }
            let file = try XCTUnwrap(engine.audioFile)
            let ended = finishes(of: engine)
            for end in 1...3 {
                for _ in 0..<60 where ended.titles.count < end || engine.state != .playing {
                    try await Task.sleep(for: .milliseconds(20))
                }
                XCTAssertTrue(engine.audioFile === file, "after \(ended.titles)")
            }
            XCTAssertEqual(ended.titles, engine === shuffled ? ["Song 0", "Song 2", "Song 1"] : ["Song 0", "Song 0", "Song 0"])
            XCTAssertEqual(engine.state, .playing)
            try await play(engine)
            XCTAssertFalse(engine.audioFile === file, "a song the user picks opens its file again")
        }
    }

    /// The loudness of a file is measured once, however soon a seek or the sheet's next song comes.
    @MainActor
    func testALoudnessAnalysisOutlivesASeekAndTheNextCueSong() async throws {
        let engine = try makeCueEngine(songs: 4)
        engine.volumeNormalizationEnabled = true
        engine.removeTrack(at: 1)
        defer { engine.stop() }
        engine.deferredIOQueue.suspend()  // holds the analysis up
        try await play(engine)
        engine.seek(to: 0)
        for _ in 0..<100 where engine.currentIndex == 0 || engine.state != .playing {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(engine.currentIndex, 1)
        XCTAssertEqual(engine.normalizationGain, 1)
        engine.deferredIOQueue.resume()
        for _ in 0..<100 where engine.normalizationGain == 1 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThan(engine.normalizationGain, 1.1, "the file is silent")
    }

    /// A load that cannot start at once (the audio graph is not ready) leaves the clock running past the mark.
    @MainActor
    func testACueSongEndsOnceWhenTheNextOneCannotLoadYet() async throws {
        let engine = try makeCueEngine(songs: 4)
        engine.removeTrack(at: 1)
        defer { engine.stop() }
        try await play(engine)
        engine.isLoadingTrack = true
        let ended = finishes(of: engine)
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertEqual(ended.titles, ["Song 0"])
        XCTAssertEqual(engine.currentIndex, 1)
    }

    /// The crossfade makes the next song current when it is done, so the mark must not do it before.
    @MainActor
    func testAMarkLeavesARunningCrossfadeAlone() async throws {
        let engine = try makeCueEngine()
        defer { engine.stop() }
        try await play(engine)
        let ended = finishes(of: engine)
        engine.isCrossfading = true
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertEqual(ended.titles, [])
        XCTAssertEqual(engine.currentIndex, 0)

        engine.isCrossfading = false
        for _ in 0..<60 where ended.titles.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(ended.titles, ["Song 0", "Song 1"])
    }

    /// A cast ends its own tracks; the local file only waits for it to be over.
    @MainActor
    func testAMarkLeavesACastAlone() async throws {
        let engine = try makeCueEngine()
        defer { CastManager.shared.debugActiveSessionForTesting = nil; engine.stop() }
        try await play(engine)
        let ended = finishes(of: engine)
        CastManager.shared.debugSetAudioCastSessionForTesting(
            device: CastDevice(id: "mark", name: "Test", type: .chromecast, address: "192.0.2.1", port: 8009))
        CastManager.shared.debugActiveSessionForTesting?.position = 0.5
        XCTAssertTrue(engine.isCastingActive)
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertEqual(ended.titles, [])
        XCTAssertEqual(engine.currentIndex, 0)
    }

    /// The marks are places in the file, whatever the ticks that notice them are late by.
    @MainActor
    func testTheClockStaysWithTheAudioFromMarkToMark() async throws {
        let engine = try makeCueEngine(songs: 5)
        let late = LateTicks(at: 0.35, until: 0.65)
        engine.delegate = late
        defer { engine.stop() }
        try await play(engine)
        let start = Date().addingTimeInterval(-engine.currentTime)
        for _ in 0..<200 where engine.currentIndex < 4 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(engine.currentIndex, 4)
        XCTAssertEqual(2 + engine.currentTime, Date().timeIntervalSince(start), accuracy: 0.05)
    }

    /// A tick that begins before a mark and is held up past it belongs to the song it began in. The next one is
    /// too short to be faded into; it is not faded out of at its first moment either.
    @MainActor
    func testATickHeldUpPastAMarkDoesNotFadeOutTheNextSong() async throws {
        let engine = try makeCueEngine(songs: 3)
        engine.sweetFadeOutOnly = false
        engine.sweetFadeDuration = 0.3
        engine.sweetFadeEnabled = true
        let late = LateTicks(at: 0.35, until: 0.55)
        engine.delegate = late
        defer { engine.stop() }
        try await play(engine)
        var fading: Bool?
        let observer = NotificationCenter.default.addObserver(
            forName: .audioTrackDidFinishNaturally, object: engine, queue: nil) { _ in
            DispatchQueue.main.async { if fading == nil { fading = engine.isCrossfading } }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        for _ in 0..<60 where fading == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(fading, false)
        XCTAssertEqual(engine.currentIndex, 1)
    }

    /// Holds up the first tick of each song that comes after `start` until the song is at `end`.
    private final class LateTicks: AudioEngineDelegate {
        let start, end: TimeInterval
        init(at start: TimeInterval, until end: TimeInterval) { (self.start, self.end) = (start, end) }
        func audioEngineDidUpdateTime(current: TimeInterval, duration: TimeInterval) {
            if current >= start, current < end { Thread.sleep(forTimeInterval: end - current) }
        }
        func audioEngineDidChangeState(_ state: PlaybackState) {}
        func audioEngineDidChangeTrack(_ track: Track?) {}
        func audioEngineDidUpdateSpectrum(_ levels: [Float]) {}
        func audioEngineDidChangePlaylist() {}
        func audioEngineDidFailToLoadTrack(_ track: Track, error: Error) {}
    }

    /// The titles of the songs that ended, in order, until the test is over.
    private final class Finishes { var titles: [String] = [] }
    private func finishes(of engine: AudioEngine) -> Finishes {
        let finishes = Finishes()
        let observer = NotificationCenter.default.addObserver(
            forName: .audioTrackDidFinishNaturally, object: engine, queue: nil) { note in
            finishes.titles.append((note.userInfo?["track"] as? Track)?.title ?? "")
        }
        addTeardownBlock { NotificationCenter.default.removeObserver(observer) }
        return finishes
    }

    /// Plays row 0 and waits until it is heard: its file opens off the main thread.
    @MainActor
    private func play(_ engine: AudioEngine) async throws {
        engine.playTrack(at: 0)
        for _ in 0..<200 where engine.state != .playing { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(engine.state, .playing)
    }

    /// Plays row 0, edits the queue, and waits 3 s at most for `titles` to start, each from its beginning,
    /// after the one before it was reported as finished. The file is 10 s long.
    @MainActor
    private func assertSongs(_ titles: [String], of engine: AudioEngine, after edit: () -> Void,
                             line: UInt = #line) async throws {
        var finished: [String] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .audioTrackDidFinishNaturally, object: engine, queue: nil) { note in
            finished.append((note.userInfo?["track"] as? Track)?.title ?? "")
        }
        defer { NotificationCenter.default.removeObserver(observer); engine.stop() }
        engine.playTrack(at: 0)
        edit()
        for _ in 0..<60 where finished.count < titles.count - 1 || engine.state != .playing {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(finished + [engine.currentTrack?.title ?? ""], titles, line: line)
        XCTAssertEqual(engine.playlist[engine.currentIndex].title, titles.last, line: line)
        XCTAssertLessThan(engine.currentTime, 0.5, line: line)
    }

    /// The album keys work from inside the Playback menu's Shuffle submenu.
    @MainActor
    func testTheAlbumKeysWorkFromTheShuffleSubmenu() throws {
        final class Recorder: NSObject {
            var fired: [String] = []
            @objc func record(_ item: NSMenuItem) { fired.append(item.title) }
        }
        _ = NSApplication.shared  // sends the rows' actions
        let recorder = Recorder()
        let menu = ContextMenuBuilder.buildMenuBarPlaybackMenu()
        XCTAssertNil(menu.item(withTitle: "Next Album"))
        let shuffle = try XCTUnwrap(menu.item(withTitle: "Shuffle")?.submenu)
        XCTAssertEqual(shuffle.items.map { $0.isSeparatorItem ? "---" : $0.title },
                       ["Shuffle", "Shuffle by Album", "---", "Next Album", "Previous Album"])
        for item in shuffle.items { (item.target, item.action) = (recorder, #selector(Recorder.record)) }
        for (character, keyCode) in [("b", 11), ("z", 6)] as [(String, UInt16)] {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command, .option], timestamp: 0, windowNumber: 0,
                context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false,
                keyCode: keyCode))
            XCTAssertTrue(menu.performKeyEquivalent(with: event), character)
        }
        XCTAssertEqual(recorder.fired, ["Next Album", "Previous Album"])
    }

    /// Songs of one cue sheet, marked every 0.5 s of a silent 10 s file. The last one plays to its end.
    private func makeCueEngine(songs: Int = 3) throws -> AudioEngine {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441_000))
        silence.frameLength = 441_000
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: silence)

        let engine = AudioEngine()
        let marks = (0..<songs).map { TimeInterval($0) * 0.5 }
        engine.setPlaylistTracks(marks.enumerated().map { index, mark in
            Track(url: url, title: "Song \(index)", album: "Cue",
                  duration: index + 1 < marks.count ? 0.5 : nil, cueStartOffset: mark,
                  cueEndOffset: index + 1 < marks.count ? marks[index + 1] : nil, cueSourceURL: url)
        })
        return engine
    }

    private func track(album: String?) -> Track {
        Track(url: URL(string: "about:blank")!, title: "Track", album: album)
    }

    private func makeEngine(_ tracks: [Track]? = nil) -> AudioEngine {
        let engine = AudioEngine()
        engine.setPlaylistTracks(tracks ?? albums.map(track))
        engine.shuffleEnabled = true
        return engine
    }

    /// Every album of the queue is one unbroken piece of the play order, and the current song has its place.
    private func assertAlbumsAreWhole(_ engine: AudioEngine, line: UInt = #line) {
        let order = engine.playOrder
        XCTAssertEqual(Set(order), Set(engine.playlist.indices), line: line)
        for (position, row) in order.enumerated() {
            let run = engine.shuffleRun(around: row), start = position - (row - run.lowerBound)
            guard start >= 0, start + run.count <= order.count else { return XCTFail("\(order)", line: line) }
            XCTAssertEqual(Array(order[start..<(start + run.count)]), Array(run), line: line)
        }
        XCTAssertEqual(order[order.count - engine.upcomingIndices.count - 1], engine.currentIndex, line: line)
    }

    /// `order` cut where a row does not follow the one before it, or starts another run.
    private func split(_ order: [Int]) -> [[Int]] {
        let starts = Set(runs.map { $0[0] })
        return order.reduce(into: []) { parts, index in
            if let last = parts.last?.last, last + 1 == index, !starts.contains(index) {
                parts[parts.count - 1].append(index)
            } else {
                parts.append([index])
            }
        }
    }
}
