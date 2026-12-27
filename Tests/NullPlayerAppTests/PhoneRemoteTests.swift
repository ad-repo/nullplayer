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
                               (.POST, "/api/command"), (.GET, "/api/nothing")] {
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
        for body in ["", "{}", #"{"action":"quit"}"#] {
            let refused = await reply(.POST, "/api/command", key: "right", body: body)
            XCTAssertEqual(refused.statusCode, .badRequest, body)
        }
    }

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
