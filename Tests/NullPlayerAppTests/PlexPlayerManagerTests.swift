import XCTest
@testable import NullPlayer

/// `PlexPlayerManager` against a player that only records what it is sent.
@MainActor
final class PlexPlayerManagerTests: XCTestCase {
    @MainActor
    private final class Player {
        var commands: [String] = []
        var refuses: Set<String> = []
        var timeline = Player.stopped
        /// Runs before a request's answer is returned, as something that happens while it is under way.
        var during: [String: () async -> Void] = [:]

        static let stopped = "<MediaContainer><Timeline type=\"music\" state=\"stopped\"/></MediaContainer>"

        func plays(_ key: String, at seconds: Int, state: String = "playing", queue: String = "7") {
            timeline = "<MediaContainer><Timeline type=\"music\" state=\"\(state)\" time=\"\(seconds * 1000)\""
                + " ratingKey=\"\(key)\" playQueueID=\"\(queue)\"/></MediaContainer>"
        }

        func answer(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let url = request.url!
            let command = url.lastPathComponent
            if command == "poll" {
                let answer = timeline
                await during.removeValue(forKey: command)?()
                if refuses.contains(command) { throw URLError(.timedOut) }
                return (Data(answer.utf8), response(url))
            }
            commands.append(command)
            await during.removeValue(forKey: command)?()
            if refuses.contains(command) { throw URLError(.timedOut) }
            return (Data(), response(url))
        }

        private func response(_ url: URL) -> URLResponse {
            HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        }
    }

    private var player: Player!
    private var manager: PlexPlayerManager!
    private weak var engine: AudioEngine?
    private let device = CastDevice(id: "plexPlayer:1", name: "Caldera", type: .plexPlayer, address: "192.0.2.1", port: 32500)
    private lazy var songs = [("1", 200.0), ("2", 200), ("3", 100)].map { key, duration in
        Track(url: URL(string: "http://192.0.2.2:32400/\(key).flac")!, title: key, duration: duration,
              plexRatingKey: key, plexServerId: "server1")
    }

    override func setUp() async throws {
        let player = Player()
        self.player = player
        manager = PlexPlayerManager { try await player.answer($0) }
        manager.connect(to: device)
    }

    /// A step's cast task holds its engine. One that has not run yet has to end here, without a
    /// session, and not on the next test's.
    override func tearDown() async throws {
        let deadline = Date(timeIntervalSinceNow: 2)
        while engine != nil, Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
    }

    private func queue(from index: Int = 0) -> PlexCastQueue {
        PlexCastQueue(songs[index], upcoming: Array(songs[(index + 1)...]))!
    }

    private func metadata(_ index: Int = 0) -> CastMetadata {
        CastMetadata(title: songs[index].title, duration: songs[index].duration, plexQueue: queue(from: index))
    }

    /// As if every queue had been sent long ago.
    private func useNoStartupGrace() {
        manager = PlexPlayerManager(startupGrace: 0) { [player] in try await player!.answer($0) }
        manager.connect(to: device)
    }

    private func cast(_ index: Int = 0) async throws {
        try await manager.cast(metadata: metadata(index))
    }

    /// Casts song "1" and has the player report it at `seconds`.
    private func playFirstSong(at seconds: Int) async throws {
        try await cast()
        player.plays("1", at: seconds)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: TimeInterval(seconds), isPlaying: true)))
        player.commands = []
    }

    // MARK: - Starting in mid-song

    func testAPlayerThatIgnoresTheStartIsSentThereOnce() async throws {
        try await manager.cast(metadata: metadata(), from: 90)
        player.plays("1", at: 1)
        let early = await manager.poll()
        XCTAssertEqual(early, .outdated, "0:01 would show for a moment")
        XCTAssertEqual(player.commands, ["createPlayQueue", "seekTo"])
        XCTAssertEqual(manager.activeSession?.position, 90)
        player.plays("1", at: 91)
        let there = await manager.poll()
        XCTAssertEqual(there, .read(.following(position: 91, isPlaying: true)))
        player.plays("1", at: 5)
        _ = await manager.poll()
        XCTAssertEqual(player.commands, ["createPlayQueue", "seekTo"], "someone sought back")
    }

    func testASeekBeforeTheSongStartsIsWhereItIsSent() async throws {
        try await manager.cast(metadata: metadata(), from: 90)
        try await manager.seek(to: 30)
        player.plays("1", at: 1)
        _ = await manager.poll()
        XCTAssertEqual(player.commands, ["createPlayQueue", "seekTo", "seekTo"])
        XCTAssertEqual(manager.activeSession?.position, 30)
    }

    func testAPlayerThatStartsWhereAskedIsNotSentThere() async throws {
        try await manager.cast(metadata: metadata(), from: 90)
        player.plays("1", at: 90)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 90, isPlaying: true)))
        XCTAssertEqual(player.commands, ["createPlayQueue"])
    }

    func testAStartSeekThatFailsIsSentAgain() async throws {
        try await manager.cast(metadata: metadata(), from: 90)
        player.plays("1", at: 1)
        player.refuses = ["seekTo"]
        let failed = await manager.poll()
        XCTAssertEqual(failed, .outdated)
        player.refuses = []
        _ = await manager.poll()
        XCTAssertEqual(player.commands, ["createPlayQueue", "seekTo", "seekTo"])
        XCTAssertEqual(manager.activeSession?.position, 90)
        player.plays("1", at: 91)
        let there = await manager.poll()
        XCTAssertEqual(there, .read(.following(position: 91, isPlaying: true)))
    }

    func testASeekMadeAfterAFailedStartSeekWins() async throws {
        try await manager.cast(metadata: metadata(), from: 90)
        player.plays("1", at: 1)
        player.refuses = ["seekTo"]
        _ = await manager.poll()
        player.refuses = []
        try await manager.seek(to: 30)
        player.plays("1", at: 30)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 30, isPlaying: true)))
        XCTAssertEqual(player.commands, ["createPlayQueue", "seekTo", "seekTo"])
    }

    func testAPlayerThatRefusesToSeekIsFollowedWhereItIs() async throws {
        useNoStartupGrace()
        try await manager.cast(metadata: metadata(), from: 90)
        player.plays("1", at: 1)
        player.refuses = ["seekTo"]
        _ = await manager.poll()
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 1, isPlaying: true)))
        XCTAssertEqual(player.commands, ["createPlayQueue", "seekTo"])
    }

    // MARK: - After a sleep

    private func pass(_ seconds: TimeInterval) {
        manager.activeSession?.playbackStartDate = Date(timeIntervalSinceNow: -seconds)
    }

    private func sleep() { pass(3600) }

    func testAPlayerThatStoppedDuringASleepIsNotTakenForTheSongsEnd() async throws {
        try await playFirstSong(at: 60)
        sleep()
        XCTAssertFalse(manager.clockIsFresh)
        player.timeline = Player.stopped
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.takenOver))
        XCTAssertEqual(manager.activeSession?.position, 60, "the clock kept running through the sleep")
        XCTAssertTrue(player.commands.isEmpty)
    }

    func testAPlayerThatWentOnDuringASleepIsJoinedWhereItIs() async throws {
        try await playFirstSong(at: 60)
        sleep()
        player.plays("2", at: 30)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.moved(to: 1, naturally: false)))
        try await cast(1)
        XCTAssertTrue(player.commands.isEmpty, "it was on the song already")
        XCTAssertEqual(manager.activeSession?.position ?? 0, 30, accuracy: 1)
    }

    func testAStopAtTheEndOfTheSongIsItsEnd() async throws {
        try await playFirstSong(at: 199)
        player.timeline = Player.stopped
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.finished))
        XCTAssertNil(manager.queue)
    }

    func testASongThatEndsBehindOneLostStatusReadHasEnded() async throws {
        try await playFirstSong(at: 195)
        player.refuses = ["poll"]
        let lost = await manager.poll()
        XCTAssertEqual(lost, .unreachable)
        pass(6)
        XCTAssertTrue(manager.clockIsFresh)
        player.refuses = []
        player.timeline = Player.stopped
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.finished))
    }

    // MARK: - Another controller

    func testAPlayerOnSomeoneElsesMusicIsLeftAloneUntilPlay() async throws {
        try await playFirstSong(at: 60)
        player.plays("99", at: 5)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.takenOver))
        try await manager.pause()
        try await manager.seek(to: 90)
        try await manager.stop()
        XCTAssertTrue(player.commands.isEmpty, "someone else's music was changed")

        try await manager.resume(with: metadata())
        try await manager.seek(to: 90)
        try await manager.pause()
        try await manager.stop()
        XCTAssertEqual(player.commands, ["createPlayQueue", "seekTo", "pause", "stop"], "it is ours again")
    }

    func testAnotherQueueOnTheSameSongIsSomeoneElses() async throws {
        useNoStartupGrace()
        try await playFirstSong(at: 60)
        player.plays("1", at: 5, queue: "8")
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.takenOver))
        try await manager.stop()
        XCTAssertTrue(player.commands.isEmpty, "someone else's music was stopped")
    }

    /// As repeat one does: the player first reports the queue from before, on the same song.
    func testTheQueueASongIsSentAgainInIsNotATakeover() async throws {
        try await playFirstSong(at: 199)
        try await cast()
        let early = await manager.poll()
        XCTAssertEqual(early, .read(.waiting), "the end of the song before would end this one")
        player.plays("1", at: 1, queue: "8")
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 1, isPlaying: true)))
        XCTAssertEqual(manager.ongoingCast?.playQueueID, "8")

        player.commands = []
        player.plays("1", at: 0, queue: "9")
        let another = await manager.poll()
        XCTAssertEqual(another, .read(.takenOver), "neither the queue before nor this one")
        try await manager.stop()
        XCTAssertTrue(player.commands.isEmpty, "someone else's music was stopped")
    }

    /// Of a first cast the queue before is not known: here someone else's, on the same song.
    func testAnotherQueueIDRightAfterAFirstCastIsNotATakeover() async throws {
        try await playFirstSong(at: 60)
        player.plays("1", at: 1, queue: "8")
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 1, isPlaying: true)))
        XCTAssertEqual(manager.ongoingCast?.playQueueID, "8")
    }

    /// The first try timed out, but its queue arrived. Sent again, the song has a third id.
    func testAQueueThatArrivedWithoutAnAnswerIsNotATakeover() async throws {
        try await playFirstSong(at: 60)
        player.refuses = ["createPlayQueue"]
        try? await cast()
        player.refuses = []
        try await cast()
        for id in ["8", "9"] {
            player.plays("1", at: 1, queue: id)
            let poll = await manager.poll()
            XCTAssertEqual(poll, .read(.following(position: 1, isPlaying: true)))
        }
    }

    func testAnotherQueueRightAfterARejoinIsSomeoneElses() async throws {
        try await playFirstSong(at: 60)
        let cast = try XCTUnwrap(manager.ongoingCast)
        manager.disconnect()
        manager.rejoin(cast, queue: queue(), status: PlexPlayerStatus(state: .playing, position: 60), metadata: metadata())
        player.plays("1", at: 1, queue: "8")
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.takenOver))
    }

    func testAStatusWithoutAQueueIDIsNotATakeover() async throws {
        useNoStartupGrace()
        try await playFirstSong(at: 60)
        player.timeline = "<MediaContainer><Timeline type=\"music\" state=\"playing\" time=\"61000\" ratingKey=\"1\"/></MediaContainer>"
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 61, isPlaying: true)))
        XCTAssertEqual(manager.ongoingCast?.playQueueID, "7")
    }

    // MARK: - Commands crossing a status read

    func testAStatusReadBeforeACommandIsNotAppliedAfterIt() async throws {
        try await playFirstSong(at: 60)
        player.during["poll"] = { [manager] in try? await manager?.pause() }
        let crossed = await manager.poll()
        XCTAssertEqual(crossed, .outdated)
        XCTAssertEqual(manager.activeSession?.isPlaying, false)

        player.during["poll"] = { [manager] in try? await manager?.stop() }
        let stopped = await manager.poll()
        XCTAssertEqual(stopped, .outdated)
        XCTAssertNil(manager.queue)
    }

    func testAStopAnsweredBeforeTheQueueCanBeRepeated() async throws {
        player.during["createPlayQueue"] = { [manager] in try? await manager?.stop() }
        try await cast()
        player.plays("1", at: 1)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 1, isPlaying: true)), "it started after all")
        try await manager.stop()
        XCTAssertEqual(player.commands, ["createPlayQueue", "stop", "stop"])
        XCTAssertNil(manager.queue)
    }

    func testAStopAnsweredAfterTheQueueIsAStop() async throws {
        var stopping: Task<Void, Error>?
        player.during["createPlayQueue"] = { [manager, player] in
            stopping = Task { try await manager!.stop() }
            while !player!.commands.contains("stop") { await Task.yield() }
        }
        player.during["stop"] = { [manager] in
            while manager!.activeSession?.isPlaying != true { await Task.yield() }
        }
        try await cast()
        try await stopping?.value
        XCTAssertNil(manager.queue)
    }

    func testAVolumeChangeDoesNotDisturbASongChange() async throws {
        try await playFirstSong(at: 199)
        player.plays("2", at: 1)
        player.during["poll"] = { [manager] in await manager?.setVolume(20) }
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.moved(to: 1, naturally: true)))
        await manager.setVolume(30)
        try await cast(1)
        XCTAssertEqual(player.commands, ["setParameters", "setParameters"], "the song was sent again")
    }

    // MARK: - Failures

    func testASongThatCouldNotBeSentLeavesTheEarlierQueue() async throws {
        try await playFirstSong(at: 60)
        player.refuses = ["createPlayQueue"]
        do {
            try await cast(2)
            XCTFail("the refusal was swallowed")
        } catch is URLError {}
        XCTAssertEqual(manager.queue?.current.ratingKey, "1")
        XCTAssertEqual(manager.activeSession?.isPlaying, false, "a running clock would predict the end and try again")
        XCTAssertEqual(manager.activeSession?.duration, 200, "the player is still on the earlier song")

        player.refuses = []
        player.commands = []
        try await manager.resume(with: metadata(2))
        XCTAssertEqual(player.commands, ["createPlayQueue"], "Play must not go on with the earlier song")
        XCTAssertEqual(manager.queue?.current.ratingKey, "3")
        XCTAssertEqual(manager.activeSession?.position, 0)
        XCTAssertEqual(manager.activeSession?.duration, 100)
        XCTAssertEqual(manager.activeSession?.metadata?.title, "3")
    }

    func testTheEarlierSongsEndIsStillItsEndAfterAFailedSkip() async throws {
        try await playFirstSong(at: 120)
        player.refuses = ["createPlayQueue"]
        try? await cast(2)
        let on = await manager.poll()
        XCTAssertEqual(on, .read(.following(position: 120, isPlaying: true)))
        player.timeline = Player.stopped
        let stopped = await manager.poll()
        XCTAssertEqual(stopped, .read(.takenOver), "past the end of the song that was not sent, not of this one")
    }

    func testASongThePlayerNeverGetsToIsNotATakeover() async throws {
        useNoStartupGrace()
        try await cast()
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.neverStarted))
        XCTAssertNil(manager.queue, "Play has to send it again")
    }

    func testAPlayerThatWasQuitIsNoticedWithoutASession() async throws {
        manager.disconnect()
        player.refuses = ["poll"]
        do {
            try await manager.checkAnswer(from: device)
            XCTFail("the silence was swallowed")
        } catch CastError.connectionFailed {}
        XCTAssertNil(manager.activeSession)
    }

    func testAStopThatDidNotArriveIsNotAStop() async throws {
        try await playFirstSong(at: 60)
        player.refuses = ["stop"]
        do {
            try await manager.stop()
            XCTFail("the refusal was swallowed")
        } catch is URLError {}
        XCTAssertNotNil(manager.queue)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.following(position: 60, isPlaying: true)))
    }

    func testASilentPlayerIsUnreachableAndKeepsItsQueue() async throws {
        try await playFirstSong(at: 60)
        player.refuses = ["poll"]
        let poll = await manager.poll()
        XCTAssertEqual(poll, .unreachable)
        XCTAssertNotNil(manager.queue)
    }

    /// It would take the new session's first song change for itself, and drop it.
    func testACancelledLoopDoesNotPollTheNextSession() async throws {
        manager.startPolling(onReading: { _ in }, onLost: {})
        try await Task.sleep(nanoseconds: 20_000_000)  // the loop is asleep
        manager.disconnect()
        let earlier = PlexPlayerCast(deviceID: device.id, deviceName: device.name, product: nil, address: device.address,
                                     port: device.port, playQueueID: "7", serverID: "server1", ratingKeys: [])
        manager.rejoin(earlier, queue: queue(), status: PlexPlayerStatus(state: .playing, position: 60), metadata: metadata())
        player.plays("2", at: 1)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(manager.queue?.index, 0)
        let poll = await manager.poll()
        XCTAssertEqual(poll, .read(.moved(to: 1, naturally: false)))
    }

    // MARK: - Pause, stop and leaving

    func testPlayAfterAPauseGoesOnAndAfterAStopSendsTheQueue() async throws {
        try await playFirstSong(at: 60)
        try await manager.pause()
        try await manager.resume(with: metadata())
        try await manager.stop()
        let idle = await manager.poll()
        XCTAssertEqual(idle, .outdated, "nothing is meant to be playing")
        try await manager.resume(with: metadata())
        XCTAssertEqual(player.commands, ["pause", "play", "stop", "createPlayQueue"])
    }

    func testLeavingThePlayerSendsItNothing() async throws {
        try await playFirstSong(at: 60)
        XCTAssertEqual(manager.ongoingCast?.ratingKeys, ["1", "2", "3"])
        XCTAssertEqual(manager.ongoingCast?.playQueueID, "7")
        manager.disconnect()
        XCTAssertTrue(player.commands.isEmpty)
        XCTAssertNil(manager.activeSession)
        XCTAssertNil(manager.ongoingCast)
    }

    // MARK: - The app's own cast manager

    /// Puts it on the fake player, with an engine of its own, until `restore` is called.
    private func useSharedManager() throws -> (engine: AudioEngine, restore: () -> Void) {
        let shared = CastManager.shared.plexPlayerManager
        try XCTSkipIf(CastManager.shared.activeSession != nil)
        let wasHeadless = AudioEngine.isHeadless
        let transport = shared.transport
        let engine = AudioEngine()
        AudioEngine.isHeadless = true
        CastManager.cliAudioEngine = engine
        self.engine = engine
        shared.transport = { [player] in try await player!.answer($0) }
        return (engine, {
            shared.disconnect()
            shared.transport = transport
            CastManager.cliAudioEngine = nil
            AudioEngine.isHeadless = wasHeadless
        })
    }

    func testStopCastingWhileThePlayerIsAskedDropsTheCast() async throws {
        let shared = CastManager.shared
        let (engine, restore) = try useSharedManager()
        defer { withExtendedLifetime(engine, restore) }
        player.during["poll"] = { await shared.stopCasting() }
        try await shared.castTrack(songs[0], to: device)
        XCTAssertTrue(player.commands.isEmpty, "the cast went on after the stop")
        XCTAssertNil(shared.activeSession)
    }

    func testStopCastingBeforeTheCastsTurnDropsTheCast() async throws {
        let shared = CastManager.shared
        let (engine, restore) = try useSharedManager()
        defer { withExtendedLifetime(engine, restore) }
        player.during["poll"] = {
            let generation = shared.castTrackGeneration
            _ = shared.enqueueInflight {
                try await Task.sleep(nanoseconds: 50_000_000)  // the cast now waits behind this
                Task { await shared.stopCasting() }
                while shared.castTrackGeneration == generation { await Task.yield() }
            }
        }
        try await shared.castTrack(songs[0], to: device)
        await shared.stopCasting()
        XCTAssertTrue(player.commands.isEmpty, "the cast went on after the stop")
        XCTAssertNil(shared.activeSession)
    }

    func testAnEarlierCastIsForgottenOnlyOnceItsPlayerAnswers() async throws {
        let shared = CastManager.shared
        let key = "ongoingPlexPlayerCast"
        let saved = UserDefaults.standard.data(forKey: key)
        let (engine, restore) = try useSharedManager()
        defer {
            withExtendedLifetime(engine, restore)
            UserDefaults.standard.set(saved, forKey: key)
        }
        let cast = PlexPlayerCast(deviceID: device.id, deviceName: device.name, product: nil, address: device.address,
                                  port: device.port, playQueueID: "7", serverID: "server1", ratingKeys: ["1"])
        UserDefaults.standard.set(try JSONEncoder().encode(cast), forKey: key)

        player.refuses = ["poll"]
        await shared.rejoinPlexPlayer()
        shared.leavePlexPlayerPlaying()
        XCTAssertNotNil(UserDefaults.standard.data(forKey: key), "out of reach at one launch")

        player.refuses = []
        await shared.rejoinPlexPlayer()
        XCTAssertNil(UserDefaults.standard.data(forKey: key), "it has stopped")
    }

    // MARK: - Songs the player can't play

    /// The app's own cast manager on the fake player. Unless `body` waits, it is over before the
    /// engine's cast task gets to run, and by then the cast is gone.
    private func whileCasting(_ playlist: [Track], shuffled: Bool = false, at position: TimeInterval = 199,
                              _ body: (AudioEngine) -> Void) throws {
        let shared = CastManager.shared.plexPlayerManager
        let (engine, restore) = try useSharedManager()
        defer { restore() }
        engine.setPlaylistTracks(playlist)
        engine.shuffleEnabled = shuffled
        let queue = try XCTUnwrap(PlexCastQueue(playlist[0], upcoming: Array(playlist.dropFirst())))
        let cast = PlexPlayerCast(deviceID: device.id, deviceName: device.name, product: nil, address: device.address,
                                  port: device.port, playQueueID: "7", serverID: "server1", ratingKeys: [])
        shared.rejoin(cast, queue: queue, status: PlexPlayerStatus(state: .playing, position: position),
                      metadata: CastMetadata(title: "1", duration: 200, plexQueue: queue))
        engine.rejoinCast(at: 0, queue: queue.entries.map(\.trackID), position: position, isPlaying: true)
        body(engine)
    }

    private let local = Track(url: URL(fileURLWithPath: "/Music/a.flac"), title: "local", duration: 100)
    private let otherLocal = Track(url: URL(fileURLWithPath: "/Music/b.flac"), title: "local 2", duration: 100)

    /// Lets the engine's cast task run until `condition` holds.
    private func settle(_ condition: () -> Bool, _ message: String = "", line: UInt = #line) {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !condition(), Date() < deadline { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.002)) }
        XCTAssertTrue(condition(), message, line: line)
    }

    func testNextAndPreviousPassOverSongsThatAreNotOnPlex() throws {
        let playlist = [songs[0], local, songs[1], local, songs[2]]
        try whileCasting(playlist) { engine in
            engine.next()
            settle { engine.currentTrack?.id == songs[1].id }
            XCTAssertEqual(engine.currentIndex, 2)
            XCTAssertEqual(CastManager.shared.plexPlayerManager.queue?.entries.map(\.ratingKey), ["2", "3"],
                           "the player gets the songs after it too")
        }
        try whileCasting([songs[0], local, songs[1], local]) { engine in
            engine.previous()
            settle { engine.currentTrack?.id == songs[1].id }
            XCTAssertEqual(engine.currentIndex, 2)
        }
        try whileCasting([songs[0], local]) { engine in
            engine.next()
            settle({ engine.currentIndex == 0 }, "nothing else to play")
            XCTAssertEqual(engine.currentTrack?.id, songs[0].id)
        }
    }

    /// Two songs on Plex, both played in this round of the shuffle, and forty that are not.
    private func inAMostlyLocalShuffle(at index: Int, _ body: (AudioEngine) -> Void) throws {
        let playlist = [songs[0], songs[1]] + (1...40).map {
            Track(url: URL(fileURLWithPath: "/Music/\($0).flac"), title: "\($0)", duration: 100)
        }
        for _ in 1...10 {
            try whileCasting(playlist, shuffled: true) { engine in
                engine.selectTrackForDisplay(at: index)
                engine.adoptShuffleOrder([1, 0] + Array(2..<playlist.count), at: index)
                body(engine)
            }
        }
    }

    /// Next can have the rest of one shuffled round and all of the next to pass over.
    func testNextInAShuffleFindsTheFewSongsThatAreOnPlex() throws {
        try inAMostlyLocalShuffle(at: 0) { engine in
            engine.next()
            settle { [0, 1].contains(engine.currentIndex) }
        }
    }

    /// So can the end of a song, which must not end the cast there.
    func testARepeatedShuffleGoesOnToTheFewSongsThatAreOnPlex() throws {
        // Not on a Plex song, whose end would be written to the user's own radio history.
        try inAMostlyLocalShuffle(at: 2) { engine in
            engine.repeatEnabled = true
            player.commands = []
            engine.castPlaybackDidEndNaturally()
            settle { !player.commands.isEmpty }
            XCTAssertEqual(player.commands, ["createPlayQueue"])
            XCTAssertTrue([0, 1].contains(engine.currentIndex))
        }
    }

    func testNextWithNothingOnPlexKeepsTheSongPlaying() throws {
        for shuffled in [false, true] {
            try whileCasting([songs[0]], shuffled: shuffled) { engine in
                engine.setPlaylistTracks([local, otherLocal])
                let told = expectation(forNotification: CastManager.errorNotification, object: nil)
                engine.next()
                wait(for: [told], timeout: 2)
                XCTAssertEqual(engine.currentIndex, -1)
                XCTAssertEqual(engine.currentTrack?.id, songs[0].id)
                XCTAssertTrue(player.commands.isEmpty)
            }
        }
    }

    /// As a `.wmz` library does: the playlist is replaced, then a track of it played.
    func testOpeningAPlaylistOnASongThatIsNotOnPlexPlaysTheFirstThatIs() throws {
        try whileCasting([songs[0]]) { engine in
            engine.setPlaylistTracks([local, songs[1]])
            engine.playTrack(at: 0)
            settle { engine.currentTrack?.id == songs[1].id }
            XCTAssertEqual(engine.currentIndex, 1)
            XCTAssertEqual(player.commands, ["createPlayQueue"])
        }
    }

    func testOpeningAPlaylistWithNothingOnPlexKeepsTheSongPlaying() throws {
        try whileCasting([songs[0]]) { engine in
            engine.setPlaylistTracks([local, otherLocal])
            let told = expectation(forNotification: CastManager.errorNotification, object: nil)
            engine.playTrack(at: 0)
            wait(for: [told], timeout: 2)
            XCTAssertEqual(engine.currentIndex, -1)
            XCTAssertEqual(engine.currentTrack?.id, songs[0].id)
            XCTAssertTrue(player.commands.isEmpty)
        }
    }

    /// The tracks after it are looked through before the player is stopped.
    func testTheLastSongOnPlexStaysTheCurrentOneWhenItEnds() throws {
        for shuffled in [false, true] {
            try whileCasting([songs[0], local, otherLocal], shuffled: shuffled) { engine in
                // Not the Plex song, whose end would be written to the user's own radio history.
                engine.selectTrackForDisplay(at: 1)
                engine.adoptShuffleOrder([0, 1, 2], at: 1)
                let stopped = expectation(forNotification: CastManager.playbackStateDidChangeNotification, object: nil)
                engine.castPlaybackDidEndNaturally()
                wait(for: [stopped], timeout: 2)
                XCTAssertEqual(engine.currentIndex, 1)
                XCTAssertEqual(engine.upcomingIndices.first, 2, "the shuffle's position")
                engine.previous()
                XCTAssertEqual(engine.currentIndex, 0)
            }
        }
    }

    /// The shuffle has no end of its own here.
    func testARepeatedShuffleWithNothingOnPlexEnds() throws {
        try whileCasting([songs[0]], shuffled: true) { engine in
            engine.repeatEnabled = true
            engine.setPlaylistTracks([local, otherLocal])
            // Not the Plex song, whose end would be written to the user's own radio history.
            engine.selectTrackForDisplay(at: 0)
            let stopped = expectation(forNotification: CastManager.playbackStateDidChangeNotification, object: nil)
            engine.castPlaybackDidEndNaturally()
            wait(for: [stopped], timeout: 2)
            XCTAssertEqual(player.commands, ["stop"])
        }
    }

    // MARK: - A song that could not be sent

    /// Played here, it would be heard together with the one the player is still on.
    func testAPickedSongThatCouldNotBeSentIsNotPlayedHere() throws {
        try whileCasting(songs, at: 60) { engine in
            player.refuses = ["createPlayQueue"]
            let told = expectation(forNotification: CastManager.errorNotification, object: nil)
            engine.playTrack(at: 1)
            wait(for: [told], timeout: 2)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            XCTAssertEqual(player.commands, ["createPlayQueue"], "sent again")
            XCTAssertFalse(engine.isStreamingPlayback, "playing on the Mac")
            XCTAssertEqual(engine.state, .paused)
            XCTAssertEqual(engine.currentIndex, 0)
            XCTAssertEqual(engine.currentTrack?.id, songs[0].id, "the song the player is on")
        }
    }

    func testAnOpenedPlaylistThatCouldNotBeSentIsNotPlayedHere() throws {
        try whileCasting([songs[0]], at: 60) { engine in
            player.refuses = ["createPlayQueue"]
            let told = expectation(forNotification: CastManager.errorNotification, object: nil)
            engine.loadTracks([songs[1], songs[2]])
            wait(for: [told], timeout: 2)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            XCTAssertEqual(player.commands, ["createPlayQueue"], "sent again")
            XCTAssertFalse(engine.isStreamingPlayback, "playing on the Mac")
            XCTAssertEqual(engine.currentIndex, -1)
            XCTAssertEqual(engine.currentTrack?.id, songs[0].id, "the song the player is on")
        }
    }

    func testASongPickedBeforeTheLastOneFailedIsTheOnePlayed() throws {
        try whileCasting(songs, at: 60) { engine in
            player.refuses = ["createPlayQueue"]
            player.during["createPlayQueue"] = { [player] in
                engine.playTrack(at: 2)
                try? await Task.sleep(nanoseconds: 20_000_000)
                Task { player!.refuses = [] }  // after this one was refused
            }
            engine.playTrack(at: 1)
            settle { player.commands.count == 2 && engine.state == .playing }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            XCTAssertEqual(CastManager.shared.plexPlayerManager.queue?.current.ratingKey, "3")
            XCTAssertEqual(engine.currentIndex, 2)
            XCTAssertEqual(engine.currentTrack?.id, songs[2].id)
        }
    }

    /// The second pick starts from the first, which the player never got either.
    func testTwoPicksThatCouldNotBeSentGoBackToTheSongThePlayerIsOn() throws {
        for shuffled in [false, true] {
            try whileCasting(songs, shuffled: shuffled, at: 60) { engine in
                player.commands = []
                player.refuses = ["createPlayQueue"]
                player.during["createPlayQueue"] = {
                    engine.playTrack(at: 2)
                    try? await Task.sleep(nanoseconds: 20_000_000)  // until it has taken over
                }
                let told = expectation(forNotification: CastManager.errorNotification, object: nil)
                engine.playTrack(at: 1)
                wait(for: [told], timeout: 2)
                XCTAssertEqual(player.commands, ["createPlayQueue", "createPlayQueue"])
                XCTAssertEqual(engine.currentIndex, 0)
                XCTAssertEqual(engine.currentTrack?.id, songs[0].id)
            }
        }
    }

    func testAPickInAnOpenedPlaylistThatCouldNotBeSentEitherKeepsTheSongThePlayerIsOn() throws {
        try whileCasting([songs[0]], at: 60) { engine in
            player.refuses = ["createPlayQueue"]
            player.during["createPlayQueue"] = {
                engine.playTrack(at: 1)
                try? await Task.sleep(nanoseconds: 20_000_000)  // until it has taken over
            }
            let told = expectation(forNotification: CastManager.errorNotification, object: nil)
            engine.loadTracks([songs[1], songs[2]])
            wait(for: [told], timeout: 2)
            XCTAssertEqual(player.commands.count, 2)
            XCTAssertEqual(engine.currentIndex, -1)
            XCTAssertEqual(engine.currentTrack?.id, songs[0].id)
        }
    }

    /// The player has nothing to go back to, so Play tries the picked song again.
    func testASongThatCouldNotBeSentToAStoppedPlayerStaysPicked() throws {
        try whileCasting([songs[0]], at: 60) { engine in
            engine.stop()
            settle { player.commands == ["stop"] && CastManager.shared.activeSession?.position == 0 }
            player.refuses = ["createPlayQueue"]
            let told = expectation(forNotification: CastManager.errorNotification, object: nil)
            engine.loadTracks([songs[1], songs[2]])
            wait(for: [told], timeout: 2)
            XCTAssertFalse(engine.isStreamingPlayback, "playing on the Mac")
            XCTAssertEqual(engine.currentIndex, 0)
            XCTAssertEqual(engine.currentTrack?.id, songs[1].id)
            player.refuses = []
            engine.play()
            settle { engine.state == .playing }
            XCTAssertEqual(CastManager.shared.plexPlayerManager.queue?.entries.map(\.ratingKey), ["2", "3"])
        }
    }

    // MARK: - Following the player

    /// The song after it is the next of the player's queue, not of the song that was playing here.
    func testASkipPastSongsToARemovedOneGoesOnFromThere() throws {
        let last = Track(url: URL(string: "http://192.0.2.2:32400/4.flac")!, title: "4", duration: 100,
                         plexRatingKey: "4", plexServerId: "server1")
        try whileCasting(songs + [last], at: 30) { engine in
            engine.repeatEnabled = true  // would start the current song again
            engine.removeTrack(at: 2)
            player.plays("3", at: 1)
            CastManager.shared.startFollowingPlexPlayer()
            settle { !player.commands.isEmpty && engine.currentTrack?.id == last.id }
            XCTAssertEqual(CastManager.shared.plexPlayerManager.queue?.current.ratingKey, "4")
            XCTAssertEqual(engine.currentIndex, 2)
        }
    }

    func testASkipBackToARemovedSongGoesOnFromThere() throws {
        try whileCasting(songs, at: 30) { engine in
            player.plays("2", at: 1)
            CastManager.shared.startFollowingPlexPlayer()
            settle { engine.currentIndex == 1 && engine.currentTrack?.id == songs[1].id }
            engine.removeTrack(at: 0)
            XCTAssertTrue(player.commands.isEmpty)
            player.plays("1", at: 1)
            settle { !player.commands.isEmpty }
            XCTAssertEqual(CastManager.shared.plexPlayerManager.queue?.current.ratingKey, "2")
            XCTAssertEqual(engine.currentIndex, 0)
        }
    }

    func testASkipToARemovedSongWithNoneLeftAfterItStopsThePlayer() throws {
        try whileCasting(songs, at: 30) { engine in
            engine.removeTrack(at: 2)
            player.plays("3", at: 1)
            CastManager.shared.startFollowingPlexPlayer()
            settle { !player.commands.isEmpty }
            XCTAssertEqual(player.commands, ["stop"])
            XCTAssertEqual(engine.currentTrack?.id, songs[0].id)
        }
    }

    /// The player keeps the song in its queue. A skip there cuts the song that was playing short.
    func testASkipToASongRemovedFromThePlaylistRecordsNoPlay() throws {
        // Not on a Plex song, whose play would be written to the user's own radio history.
        let current = Track(url: URL(fileURLWithPath: "/Music/skipped.flac"), title: "skipped-\(UUID())", duration: 100)
        let history = LocalRadioHistory.shared, retention = history.retentionInterval
        history.retentionInterval = .off
        defer { history.retentionInterval = retention }
        MediaLibraryStore.shared.open()
        try whileCasting([songs[0], current, songs[1], songs[2]], at: 30) { engine in
            engine.selectTrackForDisplay(at: 1)
            engine.removeTrack(at: 2)
            player.plays("2", at: 1)
            CastManager.shared.startFollowingPlexPlayer()
            settle { !player.commands.isEmpty }
            XCTAssertEqual(CastManager.shared.plexPlayerManager.queue?.current.ratingKey, "3", "the song after it here")
            XCTAssertFalse(MediaLibraryStore.shared.fetchPlayEventsWithNullGenre().contains { $0.title == current.title })
        }
    }

    func testPickingASongThatIsNotOnPlexKeepsTheOnePlaying() throws {
        try whileCasting([songs[0], local]) { engine in
            // Waited for here, as the message is an alert once the engine isn't headless any more.
            let told = expectation(forNotification: CastManager.errorNotification, object: nil)
            engine.playTrack(at: 1)
            wait(for: [told], timeout: 2)
            XCTAssertEqual(engine.currentIndex, 0)
            XCTAssertEqual(engine.currentTrack?.id, songs[0].id)
        }
    }

    func testPlayOnASongThatIsNotOnPlexSaysSoEachTime() throws {
        try whileCasting([songs[0], local]) { engine in
            engine.selectTrackForDisplay(at: 1)
            // A running clock would end the song here.
            CastManager.shared.plexPlayerManager.activeSession?.playbackStartDate = nil
            for _ in 1...2 {
                let told = expectation(forNotification: CastManager.errorNotification, object: nil)
                engine.play()
                wait(for: [told], timeout: 2)
            }
        }
    }

    func testThePlayersOwnSongChangeIsWaitedForUnlessSomethingElseComesNext() throws {
        try whileCasting([songs[0], local, songs[1]]) { engine in
            let manager = CastManager.shared
            XCTAssertFalse(manager.castTrackEndIsPredicted, "the player passes over the local file by itself")
            engine.repeatEnabled = true
            XCTAssertTrue(manager.castTrackEndIsPredicted, "it would not repeat the song")
            manager.plexPlayerManager.activeSession?.playbackStartDate = Date(timeIntervalSinceNow: -3600)
            XCTAssertFalse(manager.castTrackEndIsPredicted, "after a sleep the clock says nothing")
        }
        try whileCasting([songs[0], local]) { _ in
            XCTAssertTrue(CastManager.shared.castTrackEndIsPredicted, "the last song it can play")
        }
    }
}
