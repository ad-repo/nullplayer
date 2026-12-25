import AppKit
import XCTest
@testable import NullPlayer

/// The queue's name (`AudioEngine.queuePlaylist`) and the AIMP labels that show it: the queue keeps
/// its name through appends, a replacement that is not a playlist brings back "Default", and each
/// label reads the name the player's snapshot carries.
@MainActor
final class AIMPSkinPlaylistNameTests: XCTestCase {
    private func track(_ name: String) -> Track {
        Track(lightweightURL: URL(fileURLWithPath: "/nullplayer-tests/\(name).mp3"))
    }

    private func named(_ name: String) -> QueuePlaylist { QueuePlaylist(name: name, id: name) }

    func testTheQueueKeepsItsNameThroughAppendsAndLosesItToAnotherQueue() {
        let engine = AudioEngine()
        XCTAssertNil(engine.queuePlaylist?.name, "a queue built on the fly has none")
        engine.setPlaylistTracks([track("a")])
        engine.queuePlaylist = named("Mix")
        engine.appendTracks([track("b")])
        XCTAssertEqual(engine.queuePlaylist?.name, "Mix", "tracks added to a named queue keep its name")
        engine.setPlaylistTracks([track("c")])
        XCTAssertNil(engine.queuePlaylist?.name, "replacing the queue with anything but a playlist brings back Default")
        engine.queuePlaylist = named("Mix")
        engine.clearPlaylist()
        XCTAssertNil(engine.queuePlaylist?.name, "clearing the queue brings back Default")
    }

    func testTheSnapshotCarriesTheQueuesNameAndDefaultForAnUnnamedOne() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        XCTAssertEqual(host.snapshot().playlistName, AIMPSkinPlayerSnapshot.defaultPlaylistName)
        engine.queuePlaylist = named("Road trip")
        XCTAssertEqual(host.snapshot().playlistName, "Road trip")
    }

    func testTheLabelsFollowTheSnapshotsName() throws {
        var host = AIMPSkinHostState()
        XCTAssertEqual(host.player.playlistName, "Default")
        host.player.playlistName = "Road trip"
        let flow = AIMPSkinDataflow(skin: try AIMPScriptFixtures.skin(), host: host, state: .init())
        XCTAssertEqual(flow.hostText(of: 0, read: AIMPSkinSource("prvPlaylistManager", "ActivePlaylistName", names: .init())),
                       "Road trip", "a script's ActivePlaylistName and a text binding to it")
        XCTAssertEqual(AIMPSkinTemplate.format("%PlaylistName", host: host), "Road trip", "AIMP 3.0's TabCtrl caption")
    }

    /// A trigger on the queue's name moves with the name: its number is 0 whatever the name is.
    func testAPlaylistNameTriggerMovesWithTheName() throws {
        let skin = try AIMPScriptFixtures.skin()
        let link = AIMPSkinLink(try AIMPTestProject.node(#"<link Source="prvPlaylistManager" SourcePin="ActivePlaylistName" TargetPin="Handler"/>"#),
                                names: skin.index.names)
        func inputs(_ name: String) -> [AIMPSkinDataflow.Trigger] {
            var host = AIMPSkinHostState()
            host.player.playlistName = name
            return AIMPSkinDataflow(skin: skin, host: host, state: .init()).inputs(of: link)
        }
        XCTAssertNotEqual(inputs("Mix"), inputs("Road trip"), "a rename moves the trigger")
        XCTAssertEqual(inputs("Mix"), inputs("Mix"), "an unchanged name does not")
    }

    /// Adding files to an empty named queue keeps its name; files that import nothing change nothing.
    func testAppendingToAnEmptyNamedQueueKeepsItsName() {
        let engine = AudioEngine()
        engine.queuePlaylist = named("Mix")
        engine.appendFiles([URL(fileURLWithPath: "/nullplayer-tests/missing-\(UUID().uuidString).mp3")])
        XCTAssertTrue(engine.playlist.isEmpty)
        XCTAssertEqual(engine.queuePlaylist?.name, "Mix", "adding to an empty named queue is not a replacement")
    }
}
