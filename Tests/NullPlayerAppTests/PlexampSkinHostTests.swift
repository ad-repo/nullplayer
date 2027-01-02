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

    /// A track of a server nothing answers at; its cover is served when `cover` starts with `good`: blue for `goodblue`, else red.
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

    /// The last cover stays up, and `artCurrent` is off, until the playing track's own has come: `artId` goes up once
    /// for the change, not again for a blank between the two.
    func testTheLastCoverStaysUpUntilTheNextComes() async throws {
        let tracks = [track("a", cover: "good1.png"), track("b", cover: "goodblue-late.png")]
        play([tracks[0]])
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        let window = CGSize(width: 960, height: 640)
        try await run(host, machine, frames: 120) { machine.inputs["artCurrent"].truth }
        let first = try XCTUnwrap(host.update(machine, window: window).cover)
        let id = machine.inputs["artId"].whole
        play(tracks, at: 1)
        XCTAssertTrue(host.update(machine, window: window).cover === first)
        XCTAssertFalse(machine.inputs["artCurrent"].truth)
        XCTAssertEqual(machine.inputs["artId"].whole, id)
        try await run(host, machine, frames: 240) { machine.inputs["artCurrent"].truth }
        let second = try XCTUnwrap(host.update(machine, window: window).cover)
        XCTAssertFalse(second === first)
        XCTAssertEqual(machine.inputs["artId"].whole, id + 1)
    }

    /// An album's files each hold a copy of its cover: the same picture under another key is not another cover.
    func testArtIdStaysForACopyOfTheSamePicture() async throws {
        let tracks = [track("a", cover: "good1.png"), track("b", cover: "good2.png"), track("c", cover: "goodblue.png")]
        play(tracks)
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        var ids: [Int] = []
        for i in tracks.indices {
            play(tracks, at: i)
            _ = host.update(machine, window: CGSize(width: 960, height: 640))
            try await run(host, machine, frames: 120) { machine.inputs["artCurrent"].truth }
            ids.append(machine.inputs["artId"].whole)
        }
        XCTAssertEqual(ids, [1, 1, 2])
    }

    /// Two pictures of one size that differ in a few pixels are two covers, though a small drawing of each is the same.
    func testACoverIsACopyOnlyOfTheSamePixels() async throws {
        func picture(dot: Bool) throws -> CGImage {
            let c = try XCTUnwrap(CGContext.premultipliedSRGB(width: 1200, height: 1200))
            c.setFillColor(CGColor(srgbRed: 0.5, green: 0.2, blue: 0.1, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 1200, height: 1200))
            if dot {
                c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
                c.fill(CGRect(x: 601, y: 601, width: 1, height: 1))
            }
            return try XCTUnwrap(c.makeImage())
        }
        func thumbnail(_ image: CGImage) throws -> Data {
            let c = try XCTUnwrap(CGContext.premultipliedSRGB(width: 32, height: 32))
            c.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
            return Data(bytes: try XCTUnwrap(c.data), count: c.bytesPerRow * 32)
        }
        let plain = try picture(dot: false), dotted = try picture(dot: true)
        XCTAssertEqual(try thumbnail(plain), try thumbnail(dotted))
        let decoded = await [PlexampCover.decode(plain), PlexampCover.decode(dotted), PlexampCover.decode(plain)]
        let (a, b, again) = (try XCTUnwrap(decoded[0]), try XCTUnwrap(decoded[1]), try XCTUnwrap(decoded[2]))
        XCTAssertFalse(a.isCopy(of: b))
        XCTAssertTrue(a.isCopy(of: again))
    }

    /// `queueMoves` counts the playing track's moves and `queueStep` says which way: nothing for the first track, 0 for
    /// a jump, whose last track is no neighbour.
    func testTheQueuesMovesAreCounted() throws {
        let tracks = (0..<9).map { track("t\($0)") }
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        func move(to i: Int) -> [Double] {
            play(tracks, at: i)
            _ = host.update(machine, window: CGSize(width: 960, height: 640))
            return [machine.inputs["queueMoves"].number, machine.inputs["queueStep"].number]
        }
        XCTAssertEqual(move(to: 3), [0, 0])
        XCTAssertEqual(move(to: 4), [1, 1])
        XCTAssertEqual(move(to: 4), [1, 1])
        XCTAssertEqual(move(to: 3), [2, -1])
        XCTAssertEqual(move(to: 8), [3, 0])
    }

    /// The playing track's cover is looked up online when its file has none, its neighbours' never: one that failed as a
    /// neighbour is asked for again as it plays.
    func testOnlyThePlayingTracksCoverIsLookedUpOnline() async throws {
        var asked: [String] = []
        let tracks = ["a", "b"].map { Track(url: URL(fileURLWithPath: "/plexamp-test-missing/\($0).mp3"), title: $0) }
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        let picture = try XCTUnwrap(CGContext.premultipliedSRGB(width: 8, height: 8)?.makeImage())
        host.fetchCover = { track, online in
            asked.append("\(track.title) \(online)")
            return online ? picture : nil
        }
        play(tracks)
        try await run(host, machine, frames: 20)
        XCTAssertEqual(asked.sorted(), ["a true", "b false"])
        XCTAssertTrue(machine.inputs["artCurrent"].truth)
        play(tracks, at: 1)
        try await run(host, machine, frames: 20)
        XCTAssertEqual(asked.sorted(), ["a true", "b false", "b true"])
        XCTAssertTrue(machine.inputs["artCurrent"].truth)
    }

    /// A failed online lookup asks for a frame at once: the cover shown is cleared then, and an idle skin would keep it
    /// until its next poll.
    func testAFailedCoverRequestsAFrame() async throws {
        var asked = false, notes = 0
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        host.fetchCover = { _, online in
            if online { asked = true }
            return nil
        }
        host.onContentChange = { notes += 1 }
        play([track("c")])
        try await run(host, machine, frames: 60) { asked }
        try await run(host, machine, frames: 30)
        // One announcement is the track's rating, which couldn't be read; the other is the cover that didn't come.
        XCTAssertTrue(asked)
        XCTAssertGreaterThanOrEqual(notes, 2, "a failed cover is announced, not left for the next poll")
    }

    /// A rating is not stepped while its read is out: the step would start from nothing, and the read would take it back.
    func testARatingIsNotSteppedWhileItIsBeingRead() throws {
        let rated = Track(url: URL(string: "http://plexamp-test.invalid/rated.mp3")!, title: "rated",
                          plexRatingKey: "42", plexServerId: "server")
        play([rated])
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        _ = host.update(machine, window: CGSize(width: 960, height: 640))
        XCTAssertFalse(host.perform(.stepRating(.track), menuAt: { _ in }, queue: {}))
    }

    /// Nor after a read that failed (no server here): "not known" is not "unrated", so a star would write over the real one.
    func testARatingThatCouldNotBeReadIsNotStepped() async throws {
        play([Track(url: URL(string: "http://plexamp-test.invalid/rated.mp3")!, title: "rated", jellyfinId: "42", jellyfinServerId: "none")])
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        try await run(host, machine, frames: 20)
        XCTAssertFalse(host.perform(.stepRating(.track), menuAt: { _ in }, queue: {}))
        XCTAssertEqual(machine.inputs["rating"], .int(-1))
    }

    /// A play recorded with the skin on counts one more at once, and the rows before it keep what they had.
    func testAPlayRecordedWithTheSkinOnCountsOneMore() async throws {
        let store = MediaLibraryStore.shared, dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Its initializer reopens the store, so it must run before the temporary database opens.
        _ = MediaLibrary.shared
        store.close(); store.open(at: dir.appendingPathComponent("library.sqlite"))
        defer { store.close(); try? FileManager.default.removeItem(at: dir) }
        let tracks = ["a", "b"].map { Track(url: dir.appendingPathComponent("\($0).mp3"), title: $0) }
        func record(_ track: Track) {
            store.insertPlayEvent(trackId: nil, trackURL: track.url.absoluteString, title: nil, artist: nil, album: nil, genre: nil, playedAt: Date(),
                                  durationListened: 1, source: "local", skipped: false)
        }
        record(tracks[0])
        play(tracks)
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        host.readsPlays = true
        func plays(_ i: Int) -> Int { host.plays(of: tracks[i])?.count ?? -1 }
        try await run(host, machine, frames: 120) { plays(0) == 1 && plays(1) == 0 }
        XCTAssertEqual([plays(0), plays(1)], [1, 0])
        record(tracks[0])
        XCTAssertEqual(plays(0), 1, "what was read stays until the next read comes")
        try await run(host, machine, frames: 120) { plays(0) == 2 }
        XCTAssertEqual([plays(0), plays(1)], [2, 0])
    }

    /// Plays from a server that isn't connected throw, so they are read again later; a track with no source has none to read.
    @MainActor func testPlaysAreUnreadFromAnUnconnectedServerAndNoneForANoSourceTrack() async throws {
        let offline = Track(url: URL(string: "http://plexamp-test.invalid/offline.mp3")!, title: "offline", jellyfinId: "42", jellyfinServerId: "none")
        do {
            _ = try await PlexampPlays.read(offline)
            XCTFail("an unconnected server's plays were read")
        } catch {}
        let radio = Track(url: URL(string: "http://plexamp-test.invalid/radio.mp3")!, title: "radio")
        let none = try await PlexampPlays.read(radio)
        XCTAssertNil(none)
    }

    /// A bar's peak stays behind as the bar falls, then comes down after it.
    func testPeaksFallBehindTheirBars() async throws {
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        func peak() -> Double { if case .array(let p) = machine.inputs["peaks"] { return p[0] } else { return -1 } }
        host.spectrum = [Float](repeating: 1, count: 75)
        try await run(host, machine, frames: 40)
        XCTAssertEqual(peak(), 1, accuracy: 0.01)
        host.spectrum = [Float](repeating: 0.2, count: 75)
        try await run(host, machine, frames: 6)
        XCTAssertGreaterThan(peak(), 0.5)
        XCTAssertLessThan(peak(), 1)
    }

    /// `nextAlbum` skips what is left of the album; `next` one track of it.
    func testNextAlbumSkipsTheRestOfTheAlbum() {
        let shuffled = engine.shuffleEnabled
        defer { engine.stop(); engine.shuffleEnabled = shuffled }
        engine.shuffleEnabled = false
        let tracks = ["A", "A", "A", "B"].enumerated().map { i, album in
            Track(url: URL(fileURLWithPath: "/plexamp-test-missing/\(i).mp3"), title: "\(i)", album: album)
        }
        let host = PlexampSkinHost()
        for (action, lands) in [(PlexampAction.next, 1), (.nextAlbum, 3)] {
            play(tracks)
            XCTAssertTrue(host.perform(action, menuAt: { _ in }, queue: {}))
            XCTAssertEqual(engine.currentIndex, lands, "\(action)")
        }
    }

    /// Past 96 pictures the cache lets go of those the queue no longer loads, never the one being shown.
    func testThePlayingCoverSurvivesTheCacheTrim() async throws {
        let tracks = (0..<160).map { track("t\($0)", cover: "good\($0).png") }
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        // Each has 30 more covers either side; the last one's own is in already when its neighbours pass 96.
        for current in [30, 60, 68] {
            play(tracks, at: current)
            var content = PlexampSkinContent()
            for _ in 0..<400 where content.queue.isEmpty || !content.queue.allSatisfy({ $0.cover != nil }) {
                content = host.update(machine, window: CGSize(width: 960, height: 640))
                if current == 68 { XCTAssertTrue(machine.inputs["artCurrent"].truth, "the cover shown was let go") }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            XCTAssertTrue(content.queue.allSatisfy { $0.cover != nil })
        }
    }

    // MARK: - The queue's window

    /// A skin's queue is part of the playlist, so the skin never stands in for NullPlayer's playlist window.
    func testThePlaylistWindowStaysNullPlayers() {
        XCTAssertFalse(PlexampSkinMainWindowController.self is any SkinSurfaceRouter.Type)
    }

    func testTheLoadedEntriesAreThirtyEitherSide() {
        XCTAssertEqual(PlexampSkinHost.loadedPositions(count: 5_000, current: 2_500), 2_470..<2_531)
        XCTAssertEqual(PlexampSkinHost.loadedPositions(count: 5_000, current: 0), 0..<31)
        XCTAssertEqual(PlexampSkinHost.loadedPositions(count: 5_000, current: 4_999), 4_969..<5_000)
        XCTAssertEqual(PlexampSkinHost.loadedPositions(count: 8, current: -1), 0..<8, "nothing playing")
        XCTAssertEqual(PlexampSkinHost.loadedPositions(count: 0, current: -1), 0..<0)
    }

    /// Of a long playlist a skin is given the entries round the playing one, each by its place in the whole of it.
    func testALongPlaylistIsLoadedRoundThePlayingTrack() throws {
        let tracks = (0..<5_000).map { track("t\($0)") }
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        for (current, behind, ahead) in [(2_500, 30, 30), (0, 0, 30), (4_999, 30, 0)] {
            play(tracks, at: current)
            let content = host.update(machine, window: CGSize(width: 960, height: 640))
            XCTAssertEqual(content.queue.count, behind + ahead + 1)
            XCTAssertEqual(content.current, current)
            for i in content.positions {
                XCTAssertEqual(content.entry(at: i)?.title, "t\(i)")
                XCTAssertEqual(PlexampBuiltins.member(content.record(i), "queueIndex").whole, i)
                XCTAssertEqual(PlexampBuiltins.member(machine.queueEntry(i), "rel").whole, i - current)
            }
            XCTAssertEqual(PlexampBuiltins.member(machine.queueEntry(current + behind + ahead + 1), "title").text, "", "past what is loaded")
            XCTAssertEqual(machine.inputs["queueLoadedBehind"].whole, behind)
            XCTAssertEqual(machine.inputs["queueLoadedAhead"].whole, ahead)
            XCTAssertEqual(machine.inputs["queueLength"].whole, 5_000)
            XCTAssertEqual(machine.inputs["queuePosition"].whole, current + 1)
        }
    }

    /// `queueVersion` goes up as the loaded entries shift or change, and not for a change far outside them.
    func testTheQueueVersionFollowsTheLoadedEntries() throws {
        let host = PlexampSkinHost(), machine = try PlexampSkinDefault.skin().machine
        func version() -> Int {
            _ = host.update(machine, window: CGSize(width: 960, height: 640))
            return machine.inputs["queueVersion"].whole
        }
        let tracks = (0..<200).map { track("t\($0)") }
        play(tracks, at: 100)
        XCTAssertEqual(version(), 1)
        XCTAssertEqual(version(), 1)
        play(Array(tracks.dropLast()), at: 100)
        XCTAssertEqual(version(), 1)
        play(tracks, at: 101)
        XCTAssertEqual(version(), 2)
    }

    /// `opens` goes up as the player comes into view, once each time.
    func testOpensCountsTheTimesThePlayerComesIntoView() {
        let host = PlexampSkinHost()
        host.noteVisibility(false)
        XCTAssertEqual(host.opens, 0, "not in view yet")
        host.noteVisibility(true)
        host.noteVisibility(true)
        XCTAssertEqual(host.opens, 1, "still in view")
        host.noteVisibility(false)
        XCTAssertEqual(host.opens, 1, "out of view")
        host.noteVisibility(true)
        XCTAssertEqual(host.opens, 2)
    }

    /// In the window, the row under the pointer is the track it shows, deep in a long playlist: a tap plays it, a
    /// held row dragged down moves it and a swipe takes it out.
    func testARowOfALongPlaylistActsOnItsOwnTrack() throws {
        let url = PlexampCorpus.folder.appendingPathComponent("ipod-nano-4th-generation.plexampskin")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no nano in the corpus") }
        let tracks = (0..<5_000).map { track("t\($0)") }
        play(tracks, at: 2_500)
        PlexampSkinHost.registerDefaults()
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.skin = try PlexampSkin(url: url)
        view.drawFrame(waiting: true)

        /// The middle of a row in the view, and a row's height there.
        func row(_ i: Int) throws -> (at: NSPoint, height: CGFloat) {
            view.drawFrame(waiting: true)
            let f = try XCTUnwrap(view.rowFrame(i), "row \(i) is drawn"), shown = try XCTUnwrap(view.shown)
            let s = shown.layout.scale, column = try XCTUnwrap(shown.layout.column)
            return (NSPoint(x: column.minX + f.midX * s, y: column.minY + (f.midY - shown.columnScroll) * s), f.height * s)
        }
        func event(_ type: NSEvent.EventType, _ p: NSPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }

        var r = try row(2_502)
        view.mouseDown(with: try event(.leftMouseDown, r.at))
        view.pressedTime -= 1
        for k in 1...2 { view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: r.at.x, y: r.at.y + r.height * CGFloat(k)))) }
        view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: r.at.x, y: r.at.y + r.height * 2)))
        XCTAssertEqual(engine.playlist[2_501...2_505].map(\.title), ["t2501", "t2503", "t2504", "t2502", "t2505"], "moved two on")

        r = try row(2_503)
        view.mouseDown(with: try event(.leftMouseDown, r.at))
        for x in [20.0, 200, 420] { view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: r.at.x - x, y: r.at.y))) }
        view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: r.at.x - 420, y: r.at.y)))
        XCTAssertEqual(engine.playlist.count, 4_999)
        XCTAssertEqual(engine.playlist[2_501...2_504].map(\.title), ["t2501", "t2503", "t2502", "t2505"], "t2504 taken out")

        r = try row(2_504)
        view.mouseDown(with: try event(.leftMouseDown, r.at))
        view.mouseUp(with: try event(.leftMouseUp, r.at))
        XCTAssertEqual(engine.currentTrack?.title, "t2505")
        XCTAssertEqual(engine.currentIndex, 2_504)
        engine.stop()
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
        client?.urlProtocol(self, didLoad: url.lastPathComponent.hasPrefix("goodblue") ? Self.blue : Self.red)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static let red = picture(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    private static let blue = picture(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))

    private static func picture(_ color: CGColor) -> Data {
        let c = CGContext.premultipliedSRGB(width: 8, height: 8)!
        c.setFillColor(color)
        c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }
}
