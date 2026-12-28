import Foundation
import XCTest
@testable import NullPlayer

/// **W170 — `openstatechange` rode the play state, so pausing told every skin a media had opened.**
///
/// Reported live as *"pressing pause does not pause the stream"*, then *"stop does not stop"*, both
/// against `Plus! HueShifter` with a Plex track playing. The skin's `OnOpenStateChange` is a switch
/// whose `osMediaOpen` arm ends in `player.controls.play()`, so the spurious edge restarted
/// playback 16 ms after every pause — and after a stop the re-play found the player stopped and
/// reloaded the track from zero:
///
/// ```
/// 16:32:56.431  StreamingAudioPlayer: State changed from playing to paused
/// 16:32:56.455  play(): Starting streaming playback via AudioStreaming (state: paused)
/// ```
///
/// **109 of the 180 installed archives author `OpenState_onchange`** and three answer it by playing
/// (`Plus! HueShifter`, `Plus! Plasma Ball`, `Plus! SlimLine`), so the wrong edge reached the whole
/// corpus and three skins turned it into a dead transport.
///
/// No headless probe could see it: a sweep seeds one host snapshot and never transitions, so the
/// edge that raises these two events is never computed — W73's class, and the reason this rule is
/// extracted as `stateEdgeEvents` rather than left inline in `refreshHostState`.
final class WMPHostEventEdgeTests: XCTestCase {

    private func snapshot(_ state: WMPHostSnapshot.State, open: Int = 3) -> WMPHostSnapshot {
        var snapshot = WMPHostSnapshot()
        snapshot.state = state
        snapshot.playlistCount = open
        return snapshot
    }

    /// The defect, in the two gestures that reported it.
    func testPausingAndStoppingRaiseThePlayStateEdgeAndNotTheOpenStateOne() {
        let playing = snapshot(.playing)
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: playing,
                                                               current: snapshot(.paused)),
                       ["playstatechange"],
                       "a pause changes the play state and nothing about what is open")
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: playing,
                                                               current: snapshot(.stopped)),
                       ["playstatechange"],
                       "a stop leaves the same media open — HueShifter reloaded the track from zero")
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: snapshot(.paused),
                                                               current: playing),
                       ["playstatechange"],
                       "and resuming is the same edge in the other direction")
    }

    /// The other half: the event still has to be raised for its own quantity, or 109 archives'
    /// handler never runs at all.
    func testOpeningAndClosingMediaRaiseTheOpenStateEdge() {
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: nil, current: snapshot(.stopped)),
                       ["playstatechange", "openstatechange"],
                       "the first snapshot with something open is a media that opened")
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: snapshot(.playing, open: 0),
                                                               current: snapshot(.playing)),
                       ["openstatechange"],
                       "a queue that gains its first item opened a media without touching play state")
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: snapshot(.stopped),
                                                               current: snapshot(.stopped, open: 0)),
                       ["openstatechange"],
                       "and emptying the queue closes it")
        XCTAssertTrue(WMPMainWindowController.stateEdgeEvents(previous: snapshot(.playing),
                                                             current: snapshot(.playing))
                        .isEmpty,
                      "an unchanged snapshot is not an edge")
    }

    /// **W275 — an audio track change raised no open edge, so `pharaoh`'s title froze.**
    ///
    /// `pharaoh.js` writes its `metadata` readout only from `OnOpenStateChange`, and the open state
    /// answers `osMediaOpen` for as long as the queue is non-empty, so after a Clear and re-add the
    /// title read "Stopped" through any number of played tracks. Measured live 2026-09-24 on a
    /// 3-track cue with the rule switched off: the clock reset on every next and the title stayed
    /// on the first track. WMP steps through `osMediaChanging` … `osMediaOpen` for every new media.
    func testANewMediaOpeningRaisesTheOpenStateEdgeWithoutTheQueueEmptying() {
        func media(_ url: String, _ title: String, index: Int,
                   _ state: WMPHostSnapshot.State = .playing) -> WMPHostSnapshot {
            var snapshot = snapshot(state)
            snapshot.metadata = WMPMediaMetadata(title: title, sourceURL: url)
            snapshot.playlistIndex = index
            return snapshot
        }
        let first = media("C:\\music\\a.mp3", "A", index: 0)
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: first,
                                                               current: media("C:\\music\\b.mp3", "B", index: 1)),
                       ["openstatechange"], "a different file opened")
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: media("C:\\music\\b.mp3", "B", index: 1, .stopped),
                                                               current: media("C:\\music\\c.mp3", "C", index: 2, .stopped)),
                       ["openstatechange"], "next while stopped opens a media too — as it does in WMP")

        // The tracks of one cue sheet share a file: the index and the metadata move together.
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: media("C:\\album.flac", "One", index: 0),
                                                               current: media("C:\\album.flac", "Two", index: 1)),
                       ["openstatechange"], "a cue track change")

        // Neither half alone is a media opening.
        XCTAssertTrue(WMPMainWindowController.stateEdgeEvents(previous: first,
                                                              current: media("C:\\music\\a.mp3", "A", index: 4))
                        .isEmpty, "a sort or move changes the index with nothing opened")

        // A station's next song is new media to a skin while it plays. The song going away is not: a stop
        // clears it while the player still reads as playing, and a skin that plays from this event started
        // the station again (`Plus! HueShifter`, W170's class).
        func radio(_ song: String?, _ state: WMPHostSnapshot.State = .playing) -> WMPHostSnapshot {
            var snapshot = media("http://radio/x", song ?? "Station", index: 0, state)
            snapshot.radioSong = song
            return snapshot
        }
        func edges(_ previous: WMPHostSnapshot, _ current: WMPHostSnapshot) -> [String] {
            WMPMainWindowController.stateEdgeEvents(previous: previous, current: current)
        }
        let song = WMPMainWindowController.radioSongEdge
        XCTAssertEqual(edges(radio(nil), radio("Song 1")), [song], "the first song")
        XCTAssertEqual(edges(radio("Song 1"), radio("Song 2")), [song], "the next one")
        XCTAssertEqual(edges(radio("Song 1"), radio(nil)), [], "stopping: the song first")
        XCTAssertEqual(edges(radio(nil), radio(nil, .stopped)), ["playstatechange"], "then the player")
        XCTAssertEqual(edges(radio("Song 1", .paused), radio("Song 2", .paused)), [])

        // A song named during a pause is owed until the station plays again, and told once.
        func told(from first: WMPHostSnapshot = radio("Song 1"), _ refreshes: [WMPHostSnapshot]) -> [[String]] {
            var last = first
            return refreshes.map { current in
                let events = edges(last, current)
                last = WMPMainWindowController.lastTold(previous: last, current: current, events: events)
                return events
            }
        }
        let open = [song], play = ["playstatechange"]
        XCTAssertEqual(told([radio("Song 1", .paused), radio("Song 2", .paused), radio("Song 2"), radio("Song 2"), radio("Song 2")]),
                       [play, [], play, open, []], "resumed on another song")
        XCTAssertEqual(told([radio("Song 2", .paused), radio("Song 1", .paused), radio("Song 1"), radio("Song 1")]),
                       [play, [], play, []], "resumed on the same one")
        XCTAssertEqual(told([radio("Song 2", .paused), radio(nil, .paused), radio(nil, .stopped), radio(nil), radio(nil), radio("Song 1")]),
                       [play, [], play, play, [], open], "stopped from the pause, then played again")

        // The edge waits for the dispatch, and a stop or a pause can come first. A skin gets it only while
        // the station still plays a song; a media that opened is always due, whichever was queued first.
        func dispatched(_ pending: [String], _ live: WMPHostSnapshot) -> [String] {
            WMPMainWindowController.hostEvents(pending: pending, live: live)
        }
        XCTAssertEqual(dispatched([song], radio("Song 2")), ["openstatechange"], "still playing")
        XCTAssertEqual(dispatched([song], radio(nil)), [], "stopping: the song is gone first")
        XCTAssertEqual(dispatched([song, "playstatechange"], radio(nil, .stopped)), play, "stopped")
        XCTAssertEqual(dispatched([song, "playstatechange"], radio("Song 2", .paused)), play, "paused")
        XCTAssertEqual(dispatched([song, "playstatechange"], radio("Song 2")), ["openstatechange"] + play, "paused and resumed")
        for pending in [[song, "openstatechange"], ["openstatechange", song]] {
            XCTAssertEqual(dispatched(pending, radio("Song 2")), ["openstatechange"], "told once")
            XCTAssertEqual(dispatched(pending, radio(nil, .stopped)), ["openstatechange"], "a media opened")
        }

        // A dropped edge leaves the skin told of no song, so the one playing on resume is news.
        XCTAssertEqual(told(from: radio(nil, .paused), [radio("Song 2", .paused), radio("Song 2"), radio("Song 2"), radio("Song 2")]),
                       [[], play, open, []], "dropped by a pause, then resumed")

        // Pause and stop still raise no open edge (W170), with a media carrying a URL.
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: first,
                                                               current: media("C:\\music\\a.mp3", "A", index: 0, .paused)),
                       ["playstatechange"])
    }

    /// The value the event carries and the property a handler reads must agree, because
    /// `OnOpenStateChange` branches on one of them — HueShifter reads `player.OpenState`, and
    /// `arguments(for:)` hands the same number to a handler that reads `NewState` instead.
    func testTheOpenStateEdgeAgreesWithTheValueTheEventCarries() {
        for open in [0, 1, 4] {
            let snapshot = snapshot(.playing, open: open)
            let argument = WMPMainWindowController.arguments(for: "openstatechange", snapshot)["NewState"]
            XCTAssertEqual(argument, .number(Double(WMPMainWindowController.openState(snapshot))),
                           "the edge and the argument are one derivation, at playlistCount \(open)")
        }
        XCTAssertEqual(WMPMainWindowController.openState(nil), WMPScriptConstants.osUndefined,
                       "before anything is open")
    }

    /// **W252 — a video played with no picture in the skin, because a media that was still opening
    /// claimed to be open.**
    ///
    /// `Revert`'s `vwPlayer_SelectVideoOrVis()` shows its `<VIDEO>` only when
    /// `player.openState == 13` *and* `imageSourceWidth`/`Height` are both above zero, and hides it
    /// otherwise — and the only thing that raises it is `openstatechange`. Reported live
    /// 2026-09-21; measured on the running app with `WMP_VIDEO_TRACE=1` and a 2560x1440 film:
    ///
    /// ```
    /// VIDEOEDGE state=stopped->transitioning  openState=0->13   imageSource=0x0        events=[…, "openstatechange"]
    /// VIDEOEDGE state=transitioning->playing  openState=13->13  imageSource=2560x1440  events=["videostart", "playstatechange"]
    /// ```
    ///
    /// The one edge the skin gets arrives before VLC has reported a size, so the handler latches
    /// the visualizer on, and the size arriving raises nothing. Reporting `osMediaOpening` for the
    /// transition restores the second edge, which is the sequence WMP itself produces.
    func testAMediaThatIsStillOpeningIsNotYetOpenSoTheSizeArrivingRaisesTheEdge() {
        var opening = snapshot(.transitioning, open: 1)
        XCTAssertEqual(WMPMainWindowController.openState(opening), WMPScriptConstants.osMediaOpening,
                       "VLC is running the media and has not answered with a picture size")

        var open = snapshot(.playing, open: 1)
        open.video = WMPVideoSnapshot(width: 2560, height: 1440)
        open.videoEvent = open.video
        XCTAssertEqual(WMPMainWindowController.openState(open), WMPScriptConstants.osMediaOpen)
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: opening, current: open),
                       ["playstatechange", "openstatechange"],
                       "the decoder answering is the edge Revert reads imageSourceWidth on")

        // **A media opens once.** `transitioning` is raised again mid-film while VLC rebuilds its
        // drawable output, and a `13 -> 12 -> 13` round trip there would hide and re-show the
        // picture on every rebuild. The latched `videoEvent` survives that gap and keeps it open.
        var rebuilding = snapshot(.transitioning, open: 1)
        rebuilding.videoEvent = open.videoEvent
        XCTAssertEqual(WMPMainWindowController.openState(rebuilding), WMPScriptConstants.osMediaOpen)
        XCTAssertEqual(WMPMainWindowController.stateEdgeEvents(previous: open, current: rebuilding),
                       ["playstatechange"],
                       "a vout rebuild is not a media opening")

        // Audio never transitions, so nothing outside video moves.
        opening.state = .playing
        XCTAssertEqual(WMPMainWindowController.openState(opening), WMPScriptConstants.osMediaOpen,
                       "an audio track with no picture is open the moment it is queued")
    }
}
