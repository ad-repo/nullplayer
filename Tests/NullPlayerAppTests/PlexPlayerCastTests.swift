import XCTest
@testable import NullPlayer

final class PlexPlayerCastTests: XCTestCase {
    private func song(_ key: String?, server: String = "server1") -> Track {
        Track(url: URL(string: "http://192.168.1.10:32400/library/parts/1/file.flac")!, title: key ?? "local",
              duration: 218, plexRatingKey: key, plexServerId: server)
    }

    /// On "2" of "1", "2", "3", "4".
    private lazy var queue: PlexCastQueue = {
        var queue = PlexCastQueue(song("1"), upcoming: ["2", "3", "4"].map { song($0) })!
        queue.index = 1
        return queue
    }()

    // MARK: - Discovery

    private func reply(_ changes: [String: String?] = [:]) -> String {
        var headers: [String: String] = [
            "Content-Type": "plex/media-player", "Port": "32500", "Resource-Identifier": "caldera-1",
            "Name": "Living Room: Left", "Product": "Caldera Music",
            "Protocol-Capabilities": "timeline,playback,playqueues,playqueues-creation",
        ]
        for (key, value) in changes { headers[key] = value }
        return "HTTP/1.0 200 OK\r\n" + headers.map { "\($0): \($1)\r\n" }.joined() + "\r\n"
    }

    func testAPlayersReplyBecomesAnAudioOnlyCastDevice() throws {
        let device = try XCTUnwrap(PlexPlayerDiscovery.device(fromReply: reply(), address: "192.168.1.98"))
        XCTAssertEqual(device.id, "plexPlayer:caldera-1")
        XCTAssertEqual(device.name, "Living Room: Left")
        XCTAssertEqual(device.modelName, "Caldera Music")
        XCTAssertEqual(device.address, "192.168.1.98")
        XCTAssertEqual(device.port, 32500)
        XCTAssertEqual(device.type, .plexPlayer)
        XCTAssertFalse(device.supportsVideo)
    }

    func testRepliesThatCannotBePlayedToAreIgnored() {
        let useless: [[String: String?]] = [
            ["Protocol-Capabilities": "timeline,playback"], ["Protocol-Capabilities": nil],
            ["Content-Type": "plex/media-server"], ["Resource-Identifier": nil],
            ["Port": nil], ["Port": "0"], ["Port": "70000"], ["Port": "abc"],
        ]
        for changes in useless {
            XCTAssertNil(PlexPlayerDiscovery.device(fromReply: reply(changes), address: "192.168.1.98"), "\(changes)")
        }
        XCTAssertNil(PlexPlayerDiscovery.device(fromReply: "", address: "192.168.1.98"))
    }

    // MARK: - Status

    func testTheTimelinesMusicLineIsRead() throws {
        let xml = """
        <MediaContainer commandID="1">
          <Timeline type="video" state="playing" time="9000" ratingKey="1"/>
          <Timeline type="music" itemType="music" state="paused" time="61377" ratingKey="181693" playQueueID="12798" volume="35"/>
          <Timeline type="photo" state="stopped"/>
        </MediaContainer>
        """
        XCTAssertEqual(PlexPlayerStatus(timeline: Data(xml.utf8)),
                       PlexPlayerStatus(state: .paused, position: 61.377, ratingKey: "181693", playQueueID: "12798"))
        XCTAssertEqual(PlexPlayerStatus(timeline: Data("<MediaContainer><Timeline type=\"music\" state=\"stopped\"/></MediaContainer>".utf8)),
                       PlexPlayerStatus(state: .stopped))
        XCTAssertNil(PlexPlayerStatus(timeline: Data("<MediaContainer/>".utf8)))
        XCTAssertNil(PlexPlayerStatus(timeline: Data("not xml".utf8)))
    }

    private func reading(_ status: PlexPlayerStatus, hasStarted: Bool = true, at last: TimeInterval? = 60,
                         of duration: TimeInterval = 218) -> PlexPlayerStatus.Reading {
        status.reading(for: queue, hasStarted: hasStarted, lastPosition: last, duration: duration)
    }

    func testTheRequestedSongIsFollowed() {
        XCTAssertEqual(reading(.init(state: .playing, position: 12, ratingKey: "2"), hasStarted: false),
                       .following(position: 12, isPlaying: true))
        XCTAssertEqual(reading(.init(state: .buffering, position: 12, ratingKey: "2")),
                       .following(position: 12, isPlaying: true))
        XCTAssertEqual(reading(.init(state: .paused, position: 12, ratingKey: "2")),
                       .following(position: 12, isPlaying: false))
    }

    /// Between sending a queue and its start the player still reports the last song, which can be in
    /// the new queue as well (Previous), or nothing.
    func testNothingIsDecidedBeforeTheRequestedSongStarts() {
        XCTAssertEqual(reading(.init(state: .stopped), hasStarted: false, at: 0), .waiting)
        XCTAssertEqual(reading(.init(state: .playing, position: 200, ratingKey: "9"), hasStarted: false, at: 0), .waiting)
        XCTAssertEqual(reading(.init(state: .playing, position: 200, ratingKey: "3"), hasStarted: false, at: 0), .waiting)
    }

    func testAStopNearTheEndIsTheEndAndOneEarlierIsNot() {
        XCTAssertEqual(reading(.init(state: .stopped), at: 217), .finished)
        XCTAssertEqual(reading(.init(state: .stopped), at: 100), .takenOver)
        XCTAssertEqual(reading(.init(state: .playing, position: 1, ratingKey: "9"), at: 100), .takenOver)
        XCTAssertEqual(reading(.init(state: .playing, position: 1, ratingKey: "9"), at: 217), .takenOver, "someone else's song")
        XCTAssertEqual(reading(.init(state: .buffering), at: 217), .finished, "between songs")
        XCTAssertEqual(reading(.init(state: .stopped), at: 100, of: 0), .takenOver, "an unknown length has no end")
    }

    /// After a sleep NullPlayer's clock is worth nothing, and starting the next song would be wrong.
    func testWithoutAClockNothingIsTheSongsEnd() {
        XCTAssertEqual(reading(.init(state: .stopped), at: nil), .takenOver)
        XCTAssertEqual(reading(.init(state: .playing, position: 1, ratingKey: "3"), at: nil), .moved(to: 2, naturally: false))
    }

    func testAnotherSongOfTheQueueIsAMove() {
        let next = PlexPlayerStatus(state: .playing, position: 1, ratingKey: "3")
        XCTAssertEqual(reading(next, at: 218), .moved(to: 2, naturally: true))
        XCTAssertEqual(reading(next, at: 205), .moved(to: 2, naturally: true), "faded into the next")
        XCTAssertEqual(reading(next, at: 60), .moved(to: 2, naturally: false), "skipped from elsewhere")
        XCTAssertEqual(reading(.init(state: .playing, position: 1, ratingKey: "4"), at: 218), .moved(to: 3, naturally: false))
        XCTAssertEqual(reading(.init(state: .paused, position: 1, ratingKey: "1"), at: 218), .moved(to: 0, naturally: false))
    }

    // MARK: - Queue

    func testTheQueueNamesTheSongsFromTheCurrentOneOn() {
        XCTAssertEqual(queue.uri, "server://server1/com.plexapp.plugins.library/library/metadata/2,3,4")
        XCTAssertEqual(queue.next?.ratingKey, "3")
        queue.index = 3
        XCTAssertNil(queue.next)
    }

    func testTheQueueLeavesOutWhatIsNotOnPlexAndEndsBeforeWhatWouldConfuseIt() {
        func keys(_ upcoming: [Track]) -> [String]? { PlexCastQueue(song("1"), upcoming: upcoming)?.entries.map(\.ratingKey) }
        let video = Track(url: URL(string: "http://192.168.1.10:32400/a.mkv")!, title: "v", plexRatingKey: "8",
                          plexServerId: "server1", mediaType: .video)
        XCTAssertEqual(keys([song("2"), song(nil), song("3")]), ["1", "2", "3"], "not on Plex")
        XCTAssertEqual(keys([video, song("2")]), ["1", "2"], "a video")
        XCTAssertNil(PlexCastQueue(video))
        XCTAssertEqual(keys([song("2"), song("3", server: "server2")]), ["1", "2"], "on another server")
        XCTAssertEqual(keys([song("2"), song("1"), song("3")]), ["1", "2"], "a repeat")
        XCTAssertEqual(keys((2...500).map { song("\($0)") })?.count, PlexCastQueue.limit)
    }

    // MARK: - Relaunch

    private func earlierCast(_ keys: [String]) -> PlexPlayerCast {
        PlexPlayerCast(deviceID: "plexPlayer:1", deviceName: "Caldera", product: "Caldera Music", address: "192.0.2.1",
                       port: 32500, playQueueID: "7", serverID: "server1", ratingKeys: keys)
    }

    func testAnEarlierQueueIsFoundInTheRestoredPlaylist() throws {
        let playlist = ["9", "3", "1", "2", "3"].map { song($0) }
        let queue = try XCTUnwrap(PlexCastQueue(earlierCast(["1", "2", "3"]), on: "2", in: playlist))
        XCTAssertEqual(queue.entries.map(\.trackID), [playlist[2].id, playlist[3].id, playlist[1].id])
        XCTAssertEqual(queue.current.ratingKey, "2")
        XCTAssertEqual(queue.next?.ratingKey, "3")
    }

    func testAnEarlierQueueEndsBeforeASongThePlaylistNoLongerHas() {
        let cast = earlierCast(["1", "2", "3"])
        let playlist = [song("1"), song("2", server: "server2"), song("3")]
        XCTAssertEqual(PlexCastQueue(cast, on: "1", in: playlist)?.entries.map(\.ratingKey), ["1"])
        XCTAssertNil(PlexCastQueue(cast, on: "3", in: playlist), "past the end")
        XCTAssertNil(PlexCastQueue(cast, on: nil, in: playlist))
        XCTAssertNil(PlexCastQueue(cast, on: "1", in: []))
    }

    func testAnUnresolvedSongIsNotRejoined() {
        let unresolved = Track(url: URL(string: "about:blank")!, title: "1", plexRatingKey: "1", plexServerId: "server1")
        XCTAssertNil(PlexCastQueue(earlierCast(["1"]), on: "1", in: [unresolved]))
    }

    @MainActor
    func testARejoinedShuffleFollowsThePlayersQueue() {
        let engine = AudioEngine()
        let tracks = (0..<5).map { song("\($0)") }
        engine.setPlaylistTracks(tracks)
        engine.shuffleEnabled = true
        engine.rejoinCast(at: 4, queue: [3, 4, 0].map { tracks[$0].id }, position: 12, isPlaying: false)
        XCTAssertEqual(engine.currentTrack?.id, tracks[4].id)
        XCTAssertEqual(engine.state, .paused)
        XCTAssertEqual(engine.upcomingIndices.first, 0)
        XCTAssertEqual(Set(engine.upcomingIndices), [0, 1, 2])
    }

    func testASongThatIsNotOnPlexIsRefused() async throws {
        let local = Track(url: URL(fileURLWithPath: "/Music/a.flac"), title: "A")
        XCTAssertNil(PlexCastQueue(local, upcoming: [song("2")]))
        let player = CastDevice(id: "plexPlayer:1", name: "Caldera", type: .plexPlayer, address: "192.0.2.1", port: 32500)
        do {
            try await CastManager.shared.castTrack(local, to: player)
            XCTFail("a local file was cast to a Plex player")
        } catch CastError.notOnPlex {}
        guard case .notOnPlex? = await CastManager.refusal(of: local, by: player) else { return XCTFail("not passed over") }
        let refusal = await CastManager.refusal(of: song("2"), by: player)
        XCTAssertNil(refusal)
    }
}
