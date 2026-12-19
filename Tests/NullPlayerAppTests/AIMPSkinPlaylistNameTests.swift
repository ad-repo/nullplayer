import AppKit
import XCTest
@testable import NullPlayer

/// The queue's name (`AudioEngine.playlistName`) and the AIMP labels that show it: the queue keeps
/// its name through appends, a replacement that is not a playlist brings back "Default", and each
/// label reads the name the player's snapshot carries.
@MainActor
final class AIMPSkinPlaylistNameTests: XCTestCase {
    private func track(_ name: String) -> Track {
        Track(lightweightURL: URL(fileURLWithPath: "/nullplayer-tests/\(name).mp3"))
    }

    func testTheQueueKeepsItsNameThroughAppendsAndLosesItToAnotherQueue() {
        let engine = AudioEngine()
        XCTAssertNil(engine.playlistName, "a queue built on the fly has none")
        engine.setPlaylistTracks([track("a")])
        engine.playlistName = "Mix"
        engine.appendTracks([track("b")])
        XCTAssertEqual(engine.playlistName, "Mix", "tracks added to a named queue keep its name")
        engine.setPlaylistTracks([track("c")])
        XCTAssertNil(engine.playlistName, "replacing the queue with anything but a playlist brings back Default")
        engine.playlistName = "Mix"
        engine.clearPlaylist()
        XCTAssertNil(engine.playlistName, "clearing the queue brings back Default")
    }

    func testTheSnapshotCarriesTheQueuesNameAndDefaultForAnUnnamedOne() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        XCTAssertEqual(host.snapshot().playlistName, AIMPSkinPlayerSnapshot.defaultPlaylistName)
        engine.playlistName = "Road trip"
        XCTAssertEqual(host.snapshot().playlistName, "Road trip")
    }

    func testTheLabelsFollowTheSnapshotsName() throws {
        var host = AIMPSkinHostState()
        XCTAssertEqual(host.player.playlistName, "Default")
        host.player.playlistName = "Road trip"
        let flow = AIMPSkinDataflow(skin: try AIMPSkinScriptTests.skin(), host: host, state: .init())
        XCTAssertEqual(flow.hostText(of: 0, read: AIMPSkinSource("prvPlaylistManager", "ActivePlaylistName", names: .init())),
                       "Road trip", "a script's ActivePlaylistName and a text binding to it")
        XCTAssertEqual(AIMPSkinTemplate.format("%PlaylistName", host: host), "Road trip", "AIMP 3.0's TabCtrl caption")
    }
}
