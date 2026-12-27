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

    func testThePageIsServedToAnyoneAndHoldsNoKey() async throws {
        let response = await reply(.GET, "/")
        XCTAssertEqual(response.statusCode, .ok)
        let page = String(decoding: try await response.bodyData, as: UTF8.self)
        XCTAssertTrue(page.contains("<!doctype html>"))
        XCTAssertFalse(page.contains(PhoneRemoteServer.pairingKey))
        XCTAssertNotNil(response.headers[HTTPHeader("Content-Security-Policy")])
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
        for field in ["playing", "position", "duration", "volume", "shuffle", "repeats", "queue", "queueCount"] {
            XCTAssertNotNil(state?[field], field)
        }
    }

    func testAnUnknownPathOrCommandIsRefused() async {
        let missing = await reply(.GET, "/etc/passwd", key: "right")
        XCTAssertEqual(missing.statusCode, .notFound)
        for body in ["", "{}", #"{"action":"quit"}"#, #"{"action":"shuffle","shuffle":"artists"}"#] {
            let refused = await reply(.POST, "/api/command", key: "right", body: body)
            XCTAssertEqual(refused.statusCode, .badRequest, body)
        }
        let blank = await reply(.GET, "/api/search", query: [.init(name: "q", value: " ")], key: "right")
        XCTAssertEqual(blank.statusCode, .badRequest)
    }

    // MARK: - Shuffle and sleep

    private func shuffle(_ mode: String) async -> PhoneRemoteState.Shuffle {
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
            XCTAssertEqual(engine.isShufflingAlbums, mode == "albums")
        }
    }

    func testTheSleepTimerIsSetAndEnded() async throws {
        defer { SleepTimerManager.shared.cancel() }
        func sleep(_ rest: String) async -> PhoneRemoteState.Sleep? {
            _ = await reply(.POST, "/api/command", key: "right", body: #"{"action":"sleep"\#(rest)}"#)
            return PhoneRemoteState.current().sleep
        }
        let timed = await sleep(#","value":30"#)
        XCTAssertEqual(try XCTUnwrap(timed?.seconds), 1800, accuracy: 5)
        for bad in ["0", "-5", "1e300"] {
            let kept = await sleep(#","value":\#(bad)"#)
            XCTAssertNotNil(kept?.seconds, "\(bad) minutes changes nothing")
        }
        let song = await sleep(#","end":"song""#)
        XCTAssertEqual(song?.end, .song)
        let queue = await sleep(#","end":"queue""#)
        XCTAssertEqual(queue?.end, .queue)
        let none = await sleep("")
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
        let search = PhoneRemoteSearch.keep(targets.map { MCPTools.Hit(label: "", target: $0, score: 1) }, skipped: [])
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
            return PhoneRemoteSearch.keep([MCPTools.Hit(label: title, target: target, score: 1)], skipped: []).id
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

    // MARK: - The queue

    func testARequestForTheQueueGetsOnlyTheRowsItNames() {
        let songs = tracks(500)
        XCTAssertEqual(PhoneRemoteQueue(of: songs, offset: 300, limit: 2).rows.map(\.title), ["Song 300", "Song 301"])
        XCTAssertEqual(PhoneRemoteQueue(of: songs, offset: 0, limit: .max).rows.count, PhoneRemoteQueue.maxRows)
        XCTAssertEqual(PhoneRemoteQueue(of: songs, offset: 499, limit: 100).rows.count, 1)
        for (offset, limit) in [(500, 10), (.max, .max), (0, 0), (0, -5)] {
            XCTAssertTrue(PhoneRemoteQueue(of: songs, offset: offset, limit: limit).rows.isEmpty, "\(offset), \(limit)")
        }
        XCTAssertEqual(PhoneRemoteQueue(of: songs, offset: .min, limit: 1).rows.first?.title, "Song 0")
    }

    func testTheQueuesRevisionFollowsItsRowsAndTheirOrder() {
        let songs = tracks(3)
        let revision = PhoneRemoteQueue.revision(of: songs)
        XCTAssertEqual(revision, PhoneRemoteQueue.revision(of: songs))
        XCTAssertNotEqual(revision, PhoneRemoteQueue.revision(of: songs.reversed()))
        XCTAssertNotEqual(revision, PhoneRemoteQueue.revision(of: Array(songs.dropLast())))
    }

    func testALargeCoverIsSentAtPhoneSize() throws {
        let large = NSImage(size: NSSize(width: 2000, height: 1000), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
        let jpeg = try XCTUnwrap(PhoneRemoteAPI.encode(large, as: .jpeg, maxPixels: 900))
        let sent = try XCTUnwrap(NSBitmapImageRep(data: jpeg))
        XCTAssertEqual([sent.pixelsWide, sent.pixelsHigh], [900, 450])
    }

    func testTheQRCodeReadsBackAsTheLink() throws {
        let link = "http://192.168.1.20:8767/#0123456789abcdef0123456789abcdef"
        let code = try XCTUnwrap(PhoneRemotePairingWindow.qrCode(for: link)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let scaled = CIImage(cgImage: code).samplingNearest().transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)
        XCTAssertEqual((detector?.features(in: scaled).first as? CIQRCodeFeature)?.messageString, link)
    }
}
