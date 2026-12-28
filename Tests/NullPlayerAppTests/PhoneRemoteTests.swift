import AppKit
import FlyingFox
import XCTest
@testable import NullPlayer

/// The phone remote's routes, its pairing key and what it says of the queue. The commands drive the live
/// player and are checked on the running app.
@MainActor
final class PhoneRemoteTests: XCTestCase {
    private func reply(_ method: HTTPMethod = .GET, _ path: String, query: [HTTPRequest.QueryItem] = [],
                       key: String? = nil, body: String = "") async -> HTTPResponse {
        let headers: [HTTPHeader: String] = key.map { [.authorization: "Bearer \($0)"] } ?? [:]
        return await PhoneRemoteAPI.respond(
            to: HTTPRequest(method: method, version: .http11, path: path, query: query, headers: headers, body: Data(body.utf8)),
            key: "right")
    }

    private func tracks(_ count: Int) -> [Track] {
        (0..<count).map { Track(url: URL(fileURLWithPath: "/music/\($0).mp3"), title: "Song \($0)") }
    }

    func testThePageAndItsIconAreServedToAnyone() async throws {
        let response = await reply(.GET, "/")
        XCTAssertEqual(response.statusCode, .ok)
        let page = String(decoding: try await response.bodyData, as: UTF8.self)
        XCTAssertTrue(page.contains("<!doctype html>"))
        let policy = try XCTUnwrap(response.headers[HTTPHeader("Content-Security-Policy")])
        XCTAssertTrue(policy.contains("script-src 'sha256-"), policy)
        XCTAssertEqual(page.components(separatedBy: "<script").count, 2, "only the first script is allowed to run")
        let png = try await reply(.GET, "/icon.png").bodyData
        let icon = try XCTUnwrap(NSBitmapImageRep(data: png))
        XCTAssertEqual([icon.pixelsWide, icon.pixelsHigh], [180, 180])
    }

    func testEverythingAboutThePlayerNeedsTheKey() async {
        for (method, path) in [(HTTPMethod.GET, "/api/state"), (.GET, "/api/queue"), (.GET, "/api/cover"),
                               (.GET, "/api/search"), (.POST, "/api/command"), (.POST, "/api/pick"), (.GET, "/api/nothing")] {
            for key in [nil, "", "wrong"] {
                let response = await reply(method, path, key: key, body: #"{"action":"volume","value":1}"#)
                XCTAssertEqual(response.statusCode, .unauthorized, "\(path) with key \(key ?? "none")")
            }
        }
    }

    func testThePairedPhoneGetsTheState() async throws {
        let response = await reply(.GET, "/api/state", key: "right")
        XCTAssertEqual(response.statusCode, .ok)
        let state = try JSONSerialization.jsonObject(with: await response.bodyData) as? [String: Any]
        for field in ["playing", "position", "duration", "volume", "shuffle", "repeats", "queue", "queueVersion", "queueCount"] {
            XCTAssertNotNil(state?[field], field)
        }
        // Replies can cross on their way: the page keeps the one read last.
        XCTAssertGreaterThan(PhoneRemoteState.current().serial, try XCTUnwrap(state?["serial"] as? Int))
    }

    func testAnUnknownPathOrCommandIsRefused() async {
        let missing = await reply(.GET, "/etc/passwd", key: "right")
        XCTAssertEqual(missing.statusCode, .notFound)
        for body in ["", "{}", #"{"action":"quit"}"#, #"{"action":"shuffle","shuffle":"artists"}"#,
                     #"{"action":"shuffle"}"#, #"{"action":"seek"}"#, #"{"action":"volume"}"#, #"{"action":"repeat"}"#,
                     #"{"action":"jump","value":0}"#, #"{"action":"jump","value":0.5,"id":""}"#, #"{"action":"sleep"}"#] {
            let refused = await reply(.POST, "/api/command", key: "right", body: body)
            XCTAssertEqual(refused.statusCode, .badRequest, body)
        }
        let blank = await reply(.GET, "/api/search", query: [.init(name: "q", value: " ")], key: "right")
        XCTAssertEqual(blank.statusCode, .badRequest)
    }

    // MARK: - Shuffle and sleep

    private func shuffle(_ mode: String) async -> AudioEngine.ShuffleMode {
        _ = await reply(.POST, "/api/command", key: "right", body: #"{"action":"shuffle","shuffle":"\#(mode)"}"#)
        return PhoneRemoteState.current().shuffle
    }

    func testShuffleTakesSongsAlbumsAndOffFromAnyOfThem() async {
        let engine = WindowManager.shared.audioEngine
        let before = (engine.shuffleEnabled, engine.shuffleByAlbum)
        defer { (engine.shuffleEnabled, engine.shuffleByAlbum) = before }
        engine.shuffleEnabled = false
        for mode in ["albums", "songs", "albums", "off", "songs", "off", "albums"] {
            let now = await shuffle(mode)
            XCTAssertEqual(now.rawValue, mode)
            XCTAssertEqual(engine.shuffleEnabled, mode != "off")
            XCTAssertEqual(engine.shuffleMode.rawValue, mode)
        }
    }

    func testTheSleepTimerIsSetAndEnded() async throws {
        defer { SleepTimerManager.shared.cancel() }
        func sleep(_ fields: String) async -> PhoneRemoteState.Sleep? {
            _ = await reply(.POST, "/api/command", key: "right", body: "{\(fields)}")
            return PhoneRemoteState.current().sleep
        }
        let timed = await sleep(#""action":"sleep","value":30"#)
        XCTAssertEqual(try XCTUnwrap(timed?.seconds), 1800, accuracy: 5)
        for bad in ["0", "-5", "1e300"] {
            let refused = await reply(.POST, "/api/command", key: "right", body: #"{"action":"sleep","value":\#(bad)}"#)
            XCTAssertEqual(refused.statusCode, .badRequest, bad)
            let kept = PhoneRemoteState.current().sleep
            XCTAssertNotNil(kept?.seconds, "\(bad) minutes changes nothing")
        }
        let song = await sleep(#""action":"sleep","end":"song""#)
        XCTAssertEqual(song?.end, .song)
        let queue = await sleep(#""action":"sleep","end":"queue""#)
        XCTAssertEqual(queue?.end, .queue)
        let none = await sleep(#""action":"cancelSleep""#)
        XCTAssertNil(none)
    }

    // MARK: - Search

    func testASearchsRowsSayWhatTheyAreAndWhereTheyAre() {
        let track = Track(url: URL(fileURLWithPath: "/music/a.mp3"), title: "Idioteque", artist: "Radiohead", album: "Kid A")
        let targets: [MCPRefTarget] = [
            .resolve(CLIOptions(source: "plex", artist: "Radiohead")),
            .resolve(CLIOptions(source: "plex", artist: "Radiohead", album: "Kid A")),
            .tracks([track]),
            .resolve(CLIOptions(source: "jellyfin", playlist: "Evening")),
            .info,
        ]
        let search = PhoneRemoteSearch.keep(targets.map { MCPTools.Hit(label: "", target: $0, score: 1) }, skipped: [],
                                            in: PhoneRemoteSearch.selections())
        XCTAssertEqual(search.rows.map { [$0.kind.rawValue, $0.title, $0.detail] }, [
            ["artist", "Radiohead", "Plex"],
            ["album", "Kid A", "Radiohead · Plex"],
            ["song", "Idioteque", "Radiohead · Kid A · Local"],
            ["playlist", "Evening", "Jellyfin"],
        ])
    }

    func testARowIsPickedFromTheSearchThatListedIt() {
        func search(_ title: String) -> String {
            let target = MCPRefTarget.resolve(CLIOptions(source: "plex", playlist: title))
            return PhoneRemoteSearch.keep([MCPTools.Hit(label: title, target: target, score: 1)], skipped: [],
                                          in: PhoneRemoteSearch.selections()).id
        }
        let first = search("First"), second = search("Second")
        XCTAssertEqual(PhoneRemoteSearch.hit(0, of: first)?.label, "First")
        XCTAssertEqual(PhoneRemoteSearch.hit(0, of: second)?.label, "Second")
        for row in [-1, 1, .max] { XCTAssertNil(PhoneRemoteSearch.hit(row, of: first)) }
        for number in 0..<8 { _ = search("\(number)") }
        XCTAssertNil(PhoneRemoteSearch.hit(0, of: first), "an old search is let go")
    }

    func testARowThatCannotBePlayedSaysWhy() async throws {
        let response = await reply(.POST, "/api/pick", key: "right", body: #"{"search":"gone","row":0,"how":"play"}"#)
        XCTAssertEqual(response.statusCode, .conflict)
        let reason = String(decoding: try await response.bodyData, as: UTF8.self)
        XCTAssertTrue(reason.contains("Search again"), reason)
    }

    /// An artist's or an album's row is its name, which the library selected since can have too.
    func testARowKeptByNameIsRefusedOnceAnotherLibraryIsSelected() async throws {
        let song = Track(url: URL(fileURLWithPath: "/music/a.mp3"), title: "Idioteque")
        let hits = [MCPRefTarget.resolve(CLIOptions(source: "plex", artist: "Radiohead")),
                    .resolve(CLIOptions(source: "plex", artist: "Radiohead", album: "Kid A")),
                    .resolve(CLIOptions(source: "jellyfin", playlist: "Evening")),
                    .tracks([song])].map { MCPTools.Hit(label: "", target: $0, score: 1) }
        var searched = PhoneRemoteSearch.selections()
        let same = PhoneRemoteSearch.keep(hits, skipped: [], in: searched).id
        XCTAssertEqual((0..<4).map { PhoneRemoteSearch.hit($0, of: same) != nil }, [true, true, true, true])
        searched["plex"] = "another server\nanother library"
        let moved = PhoneRemoteSearch.keep(hits, skipped: [], in: searched).id
        XCTAssertEqual((0..<4).map { PhoneRemoteSearch.hit($0, of: moved) != nil }, [false, false, true, true],
                       "Jellyfin is where it was, and a song holds its own file")
        let response = await reply(.POST, "/api/pick", key: "right", body: #"{"search":"\#(moved)","row":1,"how":"replace"}"#)
        XCTAssertEqual(response.statusCode, .conflict)
        let reason = String(decoding: try await response.bodyData, as: UTF8.self)
        XCTAssertTrue(reason.contains("Search again"), reason)
    }

    /// Play and Replace Queue would leave an empty queue in place of the one playing.
    func testReplacingTheQueueWithFilesThatAreGoneIsRefused() async throws {
        let engine = WindowManager.shared.audioEngine
        let before = engine.playlist
        defer { engine.setPlaylistTracks(before) }
        engine.setPlaylistTracks(tracks(3))
        let gone = Track(url: URL(fileURLWithPath: "/nowhere/\(UUID().uuidString).mp3"), title: "Gone")
        let search = PhoneRemoteSearch.keep([MCPTools.Hit(label: "Gone", target: .tracks([gone]), score: 1)], skipped: [],
                                            in: PhoneRemoteSearch.selections())
        let response = await reply(.POST, "/api/pick", key: "right", body: #"{"search":"\#(search.id)","row":0,"how":"replace"}"#)
        XCTAssertEqual(response.statusCode, .conflict)
        let reason = String(decoding: try await response.bodyData, as: UTF8.self)
        XCTAssertTrue(reason.contains("Gone was not found"), reason)
        XCTAssertEqual(engine.playlist.map(\.title), ["Song 0", "Song 1", "Song 2"])
    }

    /// A Mac showing films stays on them: no other library is selected, and the reason is the phone's to show.
    func testALibraryThatIsNotMusicIsLeftSelected() {
        XCTAssertNil(PlexManager.shared.currentLibrary)
        XCTAssertThrowsError(try CLISourceResolver.ensureMusicLibrarySelected(source: "plex", keepingSelection: true)) {
            XCTAssertEqual($0.localizedDescription, "Choose a music library for Plex on the Mac.")
        }
        for source in ["local", "subsonic", "jellyfin", "emby"] {
            XCTAssertNoThrow(try CLISourceResolver.ensureMusicLibrarySelected(source: source, keepingSelection: true), source)
        }
    }

    // MARK: - Seeking

    func testASeekOnACastIsAnsweredFromWhereItLed() async throws {
        let engine = WindowManager.shared.audioEngine, casts = CastManager.shared
        let before = engine.playlist, session = casts.debugActiveSessionForTesting
        defer {
            casts.debugActiveSessionForTesting = session
            engine.clearPlaylist()
            engine.setPlaylistTracks(before)
        }
        engine.setPlaylistTracks([Track(url: URL(fileURLWithPath: "/music/0.mp3"), title: "Song", duration: 200)])
        engine.selectTrackForDisplay(at: 0)
        casts.debugSetAudioCastSessionForTesting(
            device: CastDevice(id: "seek", name: "Test", type: .sonos, address: "192.0.2.1", port: 1400))
        let cast = try XCTUnwrap(casts.debugActiveSessionForTesting)
        cast.position = 10
        // The speaker answers a moment later.
        let answer = Task { try await Task.sleep(for: .milliseconds(300)); cast.updateTrackingAfterSeek(to: 120) }
        defer { answer.cancel() }
        let response = await reply(.POST, "/api/command", key: "right", body: #"{"action":"seek","value":120}"#)
        let state = try JSONSerialization.jsonObject(with: await response.bodyData) as? [String: Any]
        XCTAssertEqual(try XCTUnwrap(state?["position"] as? Double), 120, accuracy: 1)
    }

    // MARK: - The queue

    func testAJumpPlaysNothingWhenItsSongMovedAway() async {
        let engine = WindowManager.shared.audioEngine
        let before = engine.playlist
        defer { engine.setPlaylistTracks(before) }
        let songs = tracks(3)
        engine.setPlaylistTracks(songs.reversed())
        for (row, song) in [(0, songs[0]), (3, songs[0]), (-1, songs[0])] {
            let body = #"{"action":"jump","value":\#(row),"id":"\#(song.id.uuidString)"}"#
            let response = await reply(.POST, "/api/command", key: "right", body: body)
            XCTAssertEqual(response.statusCode, .ok, "the reply is the queue as it is now")
            XCTAssertEqual(engine.currentIndex, -1, "row \(row)")
        }
    }

    func testNextInAQueueOfOneSongIsAnsweredAtOnce() async {
        let engine = WindowManager.shared.audioEngine
        let before = engine.playlist
        defer { engine.setPlaylistTracks(before) }
        // `next` leaves the song current and playing, which the next test class would find.
        defer { engine.clearPlaylist() }
        engine.setPlaylistTracks([Track(url: URL(string: "about:blank")!, title: "Only")])
        engine.next()
        let started = Date()
        _ = await reply(.POST, "/api/command", key: "right", body: #"{"action":"next"}"#)
        XCTAssertEqual(engine.currentIndex, 0)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
    }

    /// On a cast the queue moves to a file's row at once, and its song is the current one when the device took it.
    func testASkipOnACastIsAnsweredOnceTheDeviceTookTheSong() async throws {
        let engine = WindowManager.shared.audioEngine, casts = CastManager.shared
        let before = engine.playlist, session = casts.debugActiveSessionForTesting
        defer {
            casts.isCastingTrackChange = false
            casts.debugActiveSessionForTesting = session
            engine.clearPlaylist()
            engine.setPlaylistTracks(before)
        }
        engine.setPlaylistTracks(tracks(2))
        engine.selectTrackForDisplay(at: 0)
        casts.debugSetAudioCastSessionForTesting(
            device: CastDevice(id: "skip", name: "Test", type: .sonos, address: "192.0.2.1", port: 1400))
        // A skip is on its way to the speaker, which refuses another until it answered: the queue is on the
        // next row, and the song heard is still the current one.
        engine.currentIndex = 1
        casts.isCastingTrackChange = true
        let answer = Task {
            try await Task.sleep(for: .milliseconds(300))
            casts.isCastingTrackChange = false
            engine.publishCastRow(engine.playlist[1])
        }
        defer { answer.cancel() }
        let response = await reply(.POST, "/api/command", key: "right", body: #"{"action":"next"}"#)
        let state = try JSONSerialization.jsonObject(with: await response.bodyData) as? [String: Any]
        XCTAssertEqual(state?["index"] as? Int, 1)
        XCTAssertEqual(state?["title"] as? String, "Song 1", "the row's own song, not the one before it")
    }

    func testARequestForTheQueueGetsOnlyTheRowsItNames() {
        let songs = tracks(500)
        XCTAssertEqual(PhoneRemoteQueue(of: songs, version: 0, offset: 300, limit: 2).rows.map(\.title), ["Song 300", "Song 301"])
        XCTAssertEqual(PhoneRemoteQueue(of: songs, version: 0, offset: 0, limit: .max).rows.count, PhoneRemoteQueue.maxRows)
        XCTAssertEqual(PhoneRemoteQueue(of: songs, version: 0, offset: 499, limit: 100).rows.count, 1)
        for (offset, limit) in [(500, 10), (.max, .max), (0, 0), (0, -5)] {
            XCTAssertTrue(PhoneRemoteQueue(of: songs, version: 0, offset: offset, limit: limit).rows.isEmpty, "\(offset), \(limit)")
        }
        XCTAssertEqual(PhoneRemoteQueue(of: songs, version: 0, offset: .min, limit: 1).rows.first?.title, "Song 0")
    }

    func testTheQueuesRevisionFollowsItsRowsAndTheirOrder() {
        let songs = tracks(3)
        let revision = PhoneRemoteQueue.revision(of: songs)
        XCTAssertEqual(revision, PhoneRemoteQueue.revision(of: songs))
        XCTAssertNotEqual(revision, PhoneRemoteQueue.revision(of: songs.reversed()))
        XCTAssertNotEqual(revision, PhoneRemoteQueue.revision(of: Array(songs.dropLast())))
    }

    /// A length read later changes what a row says, not which song it is: the page keeps its place.
    func testAFilledInLengthMovesTheVersionButNotTheRevision() {
        let engine = WindowManager.shared.audioEngine
        let before = engine.playlist
        defer { engine.setPlaylistTracks(before) }
        engine.setPlaylistTracks(tracks(3))
        let empty = PhoneRemoteState.current()
        var format = Track.Format()
        format.duration = 200
        engine.applyFormatUpdates([engine.playlist[1].id: format])
        let filled = PhoneRemoteState.current(), page = PhoneRemoteQueue.current(offset: 0, limit: 3)
        XCTAssertEqual(page.rows.map(\.duration), [nil, 200, nil])
        XCTAssertEqual(filled.queue, empty.queue)
        XCTAssertNotEqual(filled.queueVersion, empty.queueVersion)
        XCTAssertEqual(page.version, filled.queueVersion)
        engine.setPlaylistTracks(engine.playlist.reversed())
        XCTAssertNotEqual(PhoneRemoteState.current().queue, filled.queue)
    }

    func testALargeCoverIsSentAtPhoneSize() throws {
        let large = NSImage(size: NSSize(width: 2000, height: 1000), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
        let image = try XCTUnwrap(large.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let jpeg = try XCTUnwrap(PhoneRemoteAPI.encode(image, as: .jpeg, maxPixels: 900))
        let sent = try XCTUnwrap(NSBitmapImageRep(data: jpeg))
        XCTAssertEqual([sent.pixelsWide, sent.pixelsHigh], [900, 450])
    }

    // MARK: - The listener

    func testATakenPortIsReportedAtOnce() async throws {
        let taken = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(taken) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(taken, $0, size) == 0 && getsockname(taken, $0, &size) == 0 }
        }
        XCTAssertTrue(bound)
        let defaults = UserDefaults.standard, before = defaults.object(forKey: PhoneRemoteServer.portKey)
        let enabled = defaults.object(forKey: PhoneRemoteServer.enabledKey)
        defer {
            defaults.set(before, forKey: PhoneRemoteServer.portKey)
            defaults.set(enabled, forKey: PhoneRemoteServer.enabledKey)
        }
        defaults.set(Int(UInt16(bigEndian: address.sin_port)), forKey: PhoneRemoteServer.portKey)

        let server = PhoneRemoteServer(), started = Date()
        server.isAllowed = true
        do { try await server.start(); XCTFail("the port was free") } catch {
            XCTAssertFalse(error is CancellationError, "the reason, not the wait it ended: \(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertFalse(server.isRunning)
    }

    /// After a launch that could not have the port, the switch is still on, and can be switched off.
    func testTheSwitchShowsTheSettingWhileNothingListens() throws {
        let server = PhoneRemoteServer.shared, defaults = UserDefaults.standard
        let before = defaults.object(forKey: PhoneRemoteServer.enabledKey), allowed = server.isAllowed
        defer { server.isAllowed = allowed; defaults.set(before, forKey: PhoneRemoteServer.enabledKey) }
        XCTAssertFalse(server.isRunning)
        server.isAllowed = true
        var items = try XCTUnwrap(ContextMenuBuilder.phoneRemoteItem().submenu).items
        XCTAssertEqual(items[0].state, .on)
        XCTAssertTrue(items[1].title.hasPrefix("Not running"), items[1].title)
        MenuActions.shared.togglePhoneRemote()
        XCTAssertFalse(defaults.bool(forKey: PhoneRemoteServer.enabledKey))
        items = try XCTUnwrap(ContextMenuBuilder.phoneRemoteItem().submenu).items
        XCTAssertEqual(items[0].state, .off)
        XCTAssertFalse(items.contains { $0.title.hasPrefix("Not running") })
    }

    /// A start that fails after the switch went off and on again leaves the switch to the start after it.
    func testAStartOutlivedByTheSwitchLeavesItAlone() async throws {
        let taken = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(taken) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(taken, $0, size) == 0 && getsockname(taken, $0, &size) == 0 }
        }
        XCTAssertTrue(bound)
        let server = PhoneRemoteServer.shared, defaults = UserDefaults.standard
        let port = defaults.object(forKey: PhoneRemoteServer.portKey)
        let enabled = defaults.object(forKey: PhoneRemoteServer.enabledKey), allowed = server.isAllowed
        defer {
            server.isAllowed = allowed
            defaults.set(enabled, forKey: PhoneRemoteServer.enabledKey)
            defaults.set(port, forKey: PhoneRemoteServer.portKey)
        }
        defaults.set(Int(UInt16(bigEndian: address.sin_port)), forKey: PhoneRemoteServer.portKey)
        server.isAllowed = false
        MenuActions.shared.togglePhoneRemote()
        MenuActions.shared.togglePhoneRemote()
        // On again, as the menu sets it before the next start.
        server.isAllowed = true
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(server.isRunning)
        XCTAssertTrue(server.isAllowed)
    }

    /// Switched on and off again before the start asked for ran: nothing may listen while the switch is off.
    func testAStartAskedForBeforeASwitchOffDoesNotListen() async throws {
        // A port nothing has: bound to find it, and closed again.
        let free = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(free, $0, size) == 0 && getsockname(free, $0, &size) == 0 }
        }
        close(free)
        XCTAssertTrue(bound)
        let server = PhoneRemoteServer.shared, defaults = UserDefaults.standard
        let port = defaults.object(forKey: PhoneRemoteServer.portKey)
        let enabled = defaults.object(forKey: PhoneRemoteServer.enabledKey), allowed = server.isAllowed
        defer {
            server.stop()
            server.isAllowed = allowed
            defaults.set(enabled, forKey: PhoneRemoteServer.enabledKey)
            defaults.set(port, forKey: PhoneRemoteServer.portKey)
        }
        defaults.set(Int(UInt16(bigEndian: address.sin_port)), forKey: PhoneRemoteServer.portKey)
        server.isAllowed = false
        MenuActions.shared.togglePhoneRemote()
        MenuActions.shared.togglePhoneRemote()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(server.isAllowed)
        XCTAssertFalse(server.isRunning)
    }

    func testTheQRCodeReadsBackAsTheLink() throws {
        let link = "http://192.168.1.20:8767/#0123456789abcdef0123456789abcdef"
        let code = try XCTUnwrap(PhoneRemotePairingWindow.qrCode(for: link)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let scaled = CIImage(cgImage: code).samplingNearest().transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)
        XCTAssertEqual((detector?.features(in: scaled).first as? CIQRCodeFeature)?.messageString, link)
    }
}
