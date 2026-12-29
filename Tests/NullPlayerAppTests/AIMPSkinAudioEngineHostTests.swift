import AppKit
import XCTest
@testable import NullPlayer

/// `AIMPSkinAudioEngineHost`: what the skin reads of the player, and where its actions go.
@MainActor
final class AIMPSkinAudioEngineHostTests: XCTestCase {
    /// Two snapshots of an unchanged player are equal, so the runtime skips the second
    /// (`AIMPSkinRuntime.update(player:)`): the date for `%DC` is the day, not the instant, which
    /// made every snapshot new and ran a frame for each.
    func testAnUnchangedPlayerSnapshotsEqual() {
        _ = NSApplication.shared
        let host = AIMPSkinAudioEngineHost(engine: AudioEngine()) {}
        defer { host.stop() }
        // The clock moves each second: should it tick between the two, that is the one thing that moved.
        let first = host.snapshot()
        var second = host.snapshot()
        XCTAssertLessThanOrEqual(second.timeOfDay - first.timeOfDay, 1)
        second.timeOfDay = first.timeOfDay
        XCTAssertEqual(first, second)
        XCTAssertNotNil(host.snapshot().today, "the day is still there for %DC")
    }

    /// The playing entry's identity through the host's own rebuild: replaced where it stands
    /// (`AudioEngine.replaceTrack`, as a resolve or a tag reread does) it is the same track, and the
    /// playlist's entries have not moved; another playlist of the same length, playing the same
    /// row, is a new track.
    func testAReplacedPlayingEntryKeepsItsIdentityThroughARebuild() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        func load(_ name: String) {
            engine.clearPlaylist()
            engine.appendTracks((0..<4).map { Track(url: URL(fileURLWithPath: "/nonexistent/\(name)-\($0).mp3"), title: "\(name) \($0)") })
            engine.currentIndex = 1
            engine.currentTrack = engine.playlist[1]
        }
        func snapshot() -> AIMPSkinPlayerSnapshot {
            host.playlistChanged()
            host.refreshPlaylist()
            return host.snapshot()
        }
        load("first")
        let before = snapshot()
        XCTAssertNotNil(before.playingEntry)
        let playing = engine.playlist[1]
        let reread = Track(url: playing.url, title: "first 1, read again")
        // The engine's playing track stays the one it loaded (`replaceTrack` leaves `currentTrack`).
        engine.replaceTrack(id: playing.id, with: reread)
        let after = snapshot()
        XCTAssertEqual(after.playingEntry, before.playingEntry, "the same track")
        XCTAssertEqual(after.playlist.order, before.playlist.order, "the same entries in the same rows")
        XCTAssertNotEqual(after.playlist.generation, before.playlist.generation, "its row reads anew")
        // Played again from its row, then its tags read again with others': still the same entry.
        engine.currentTrack = reread
        XCTAssertEqual(snapshot().playingEntry, before.playingEntry)
        // Reload Tags on every row, as the menu does it: the host is told, then the engine replaces.
        let again = engine.playlist.map { (old: $0.id, track: Track(url: $0.url, title: "\($0.title), again")) }
        host.noteReplacements(again.map { (old: $0.old, new: $0.track.id) })
        for each in again { engine.replaceTrack(id: each.old, with: each.track) }
        let reloaded = snapshot()
        XCTAssertEqual(reloaded.playingEntry, before.playingEntry, "the playing track, replaced twice, is still its entry's")
        XCTAssertEqual(reloaded.playlist.order, before.playlist.order, "every row the same entry")
        // Read again twice before the host rebuilds: each row still leads back to its entry.
        for _ in 0..<2 {
            let twice = engine.playlist.map { (old: $0.id, track: Track(url: $0.url, title: $0.title)) }
            host.noteReplacements(twice.map { (old: $0.old, new: $0.track.id) })
            for each in twice { engine.replaceTrack(id: each.old, with: each.track) }
        }
        let twice = snapshot()
        XCTAssertEqual(twice.playingEntry, before.playingEntry)
        XCTAssertEqual(twice.playlist.order, before.playlist.order)
        load("second")
        XCTAssertNotEqual(snapshot().playingEntry, before.playingEntry, "another playlist's entry")
    }

    /// Stopped, the player has no playing file, as AIMP 5.40 shows none (A4 Negative's title and
    /// artist lines, Golden Lady's bit rate): the playing row is still known.
    func testAStoppedPlayerShowsNoPlayingFile() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        engine.appendTracks([Track(url: URL(fileURLWithPath: "/nonexistent/a.mp3"), title: "Funkorama")])
        engine.currentIndex = 0
        engine.currentTrack = engine.playlist[0]
        host.playlistChanged()
        host.refreshPlaylist()
        var details = AIMPSkinAudioEngineHost.Details()
        details.inLibrary = true
        details.year = 1999
        details.rating = 4
        host.details = details
        let stopped = host.snapshot()
        XCTAssertEqual(stopped.playState, .stopped)
        XCTAssertEqual(stopped.title, "")
        XCTAssertEqual(stopped.fileType, "", "not MP3")
        XCTAssertEqual(stopped.fileName, "")
        XCTAssertNotNil(stopped.playingEntry, "the playing row is still marked")
        XCTAssertEqual(stopped.year, 0, "the playing file's library details go with it")
        XCTAssertEqual(stopped.mark, .unavailable, "and so does the mark")
    }

    /// A script's seek: a non-finite one goes nowhere (a cast session would take it unclamped); a
    /// track of unknown length, as a cast of one is, still seeks; a known one is held a second short.
    func testASeekDropsNonFiniteTimesAndSeeksATrackOfUnknownLength() {
        XCTAssertNil(AIMPSkinAudioEngineHost.seekTime(.infinity, duration: 0))
        XCTAssertNil(AIMPSkinAudioEngineHost.seekTime(.nan, duration: 200))
        XCTAssertNil(AIMPSkinAudioEngineHost.seekTime(-.infinity, duration: 200))
        XCTAssertEqual(AIMPSkinAudioEngineHost.seekTime(30, duration: 0), 30)
        XCTAssertEqual(AIMPSkinAudioEngineHost.seekTime(500, duration: 200), 199)
        XCTAssertEqual(AIMPSkinAudioEngineHost.seekTime(-5, duration: 200), 0)
    }

    /// A finite seek past the end of a track of unknown length is held to the ceiling, not forwarded as
    /// it is: the engine takes a time it can represent.
    func testASeekPastAnUnknownLengthIsHeldToTheCeiling() {
        XCTAssertEqual(AIMPSkinAudioEngineHost.seekTime(1e308, duration: 0), AIMPSkinAudioEngineHost.unknownLengthCeiling)
        XCTAssertEqual(AIMPSkinAudioEngineHost.seekTime(1e308, duration: 200), 199)
        XCTAssertEqual(AIMPSkinAudioEngineHost.seekTime(30, duration: 0), 30)
    }

    /// A host released without `stop` leaves no observer behind: an effect switched afterwards no
    /// longer reaches the skin it served.
    func testAHostReleasedUnstoppedStopsObserving() {
        _ = NSApplication.shared
        var updates = 0
        var host: AIMPSkinAudioEngineHost? = AIMPSkinAudioEngineHost(engine: AudioEngine()) { updates += 1 }
        NotificationCenter.default.post(name: .soundEffectsDidChange, object: nil)
        XCTAssertEqual(updates, 1)
        XCTAssertNotNil(host)
        host = nil
        NotificationCenter.default.post(name: .soundEffectsDidChange, object: nil)
        XCTAssertEqual(updates, 1)
    }

    /// While a video plays, the skin's transport keys act on it, as NullPlayer's own windows' do;
    /// nothing else is the video's.
    func testTheTransportKeysAreTheVideosWhileOnePlays() {
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPlay), .play)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPlayPause), .pause)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPause), .pause)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerStop), .stop)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerPrevTrack), .previous)
        XCTAssertEqual(AIMPSkinAudioEngineHost.videoTransport(.playerNextTrack), .next)
        XCTAssertNil(AIMPSkinAudioEngineHost.videoTransport(.playerVolumeUp))
        XCTAssertNil(AIMPSkinAudioEngineHost.videoTransport(.playerSeekForward))
    }

    /// The tabs show the app's one list of the source's playlists, which a menu opens from too.
    func testTheSkinHearsOfTheSourcesPlaylistsUntilStopped() {
        _ = NSApplication.shared
        var refreshed = 0
        let host = AIMPSkinAudioEngineHost(engine: AudioEngine()) { refreshed += 1 }
        func change() { NotificationCenter.default.post(name: SourcePlaylists.didChangeNotification, object: SourcePlaylists.shared) }
        change()
        XCTAssertEqual(refreshed, 1)
        host.stop()
        change()
        XCTAssertEqual(refreshed, 1)
    }

    /// The skin's EQ key switches the equalizer as NullPlayer's EQ window's ON key does
    /// (`AudioEngine.setEQEnabled`, which says so), so that window hears it; switched from anywhere
    /// else (that window, a menu, the MCP server), the skin hears it at once, stopped or not.
    func testTheEqualizerKeyAndTheEQWindowSwitchTheSameWay() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        engine.setEQEnabled(false)
        var refreshed = 0
        let host = AIMPSkinAudioEngineHost(engine: engine) { refreshed += 1 }
        defer { host.stop() }

        let announced = expectation(forNotification: .eqChangedOutsideEqualizer, object: engine)
        host.perform(.action(.equalizerSwitch), window: nil)
        wait(for: [announced], timeout: 2)
        XCTAssertTrue(engine.isEQEnabled())
        XCTAssertTrue(host.snapshot().eqEnabled, "the key's State reads it")

        let before = refreshed
        engine.setEQEnabled(false)
        let heard = expectation(description: "the skin refreshes")
        DispatchQueue.main.async { heard.fulfill() }
        wait(for: [heard], timeout: 2)
        XCTAssertGreaterThan(refreshed, before, "switched elsewhere, the skin refreshes")
        XCTAssertFalse(host.snapshot().eqEnabled)

        // Another engine's switch is not this skin's.
        let other = AudioEngine()
        let settled = refreshed
        other.setEQEnabled(true)
        let after = expectation(description: "a turn later")
        DispatchQueue.main.async { after.fulfill() }
        wait(for: [after], timeout: 2)
        XCTAssertEqual(refreshed, settled)
    }

    /// A skin's band slider tells NullPlayer's Equalizer window, as a preset does; the skin's preset
    /// read-out (`prvEqualizer.Preset`) names the preset the EQ is set to, "Custom" once a band moves.
    func testASkinBandWriteIsAnnouncedAndThePresetNameFollows() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        let rock = EQPreset.rock
        rock.apply(to: engine)
        XCTAssertEqual(host.snapshot().eqPreset, rock.name)

        let announced = expectation(forNotification: .eqChangedOutsideEqualizer, object: engine)
        host.perform(.set(.equalizerBand(0), 0.1), window: nil)
        wait(for: [announced], timeout: 2)
        XCTAssertEqual(host.snapshot().eqPreset, "Custom")
    }

    /// A script's tick writes every band it moves; the open Equalizer window reloads once for the
    /// batch, not once per band.
    func testABatchOfSkinBandWritesIsAnnouncedOnce() {
        _ = NSApplication.shared
        let engine = AudioEngine()
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        var announced = 0
        let token = NotificationCenter.default.addObserver(forName: .eqChangedOutsideEqualizer, object: engine, queue: nil) { _ in
            announced += 1
        }
        defer { NotificationCenter.default.removeObserver(token) }
        for band in 0..<5 { host.perform(.set(.equalizerBand(band), 0.6), window: nil) }
        let drained = expectation(description: "the queued announcement")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)
        XCTAssertEqual(announced, 1, "five band writes, one announcement")
    }

    /// A preset picked from an AIMP skin's EQ menu, the EQ already on and nothing playing, moves the
    /// skin's sliders and curve at once: no playing tick would redraw them (Loreen's presets seemed
    /// to do nothing until playback started).
    func testAnEQPresetRefreshesTheSkinWhileStopped() throws {
        _ = NSApplication.shared
        let engine = AudioEngine()
        engine.setEQEnabled(true)
        XCTAssertNotEqual(engine.state, .playing, "nothing playing: no tick redraws the skin")
        var refreshed = 0
        let host = AIMPSkinAudioEngineHost(engine: engine) { refreshed += 1 }
        defer { host.stop() }
        let menu = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.equalizer, playlist: AIMPSkinPlaylistMenuTarget(), clickedRow: nil, engine: engine, perform: { _ in }))
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == EQPreset.allPresets.last?.name })
        let before = refreshed
        menu.performActionForItem(at: index)
        let heard = expectation(description: "a turn later")
        DispatchQueue.main.async { heard.fulfill() }
        wait(for: [heard], timeout: 2)
        XCTAssertGreaterThan(refreshed, before, "the skin refreshes")
    }

    /// SRS changed from Playback ▸ Effects ▸ SRS while stopped: the skin's True Bass and Enhancer knobs
    /// follow (`.srsSettingsDidChange`), as the EQ does.
    func testAnSRSMenuLevelRefreshesTheSkinWhileStopped() {
        _ = NSApplication.shared
        // On the app's engine: `MenuActions` writes to it and takes no engine. Restored below.
        let engine = WindowManager.shared.audioEngine
        let wow = engine.wmpWOWController
        let (enabled, level, bass) = (wow.enabled, wow.level, wow.bassLevel)
        // The levels first: the setters keep them while the flag is off, and the flag last.
        defer {
            wow.setBassLevel(bass)
            wow.setLevel(level)
            wow.setEnabled(enabled)
        }
        XCTAssertNotEqual(engine.state, .playing, "nothing playing: no tick redraws the skin")
        var refreshed = 0
        let host = AIMPSkinAudioEngineHost(engine: engine) { refreshed += 1 }
        defer { host.stop() }
        let item = NSMenuItem()
        item.representedObject = 50.0
        let before = refreshed
        MenuActions.shared.setSRSTruBassLevel(item)
        XCTAssertGreaterThan(refreshed, before, "the skin refreshes")
        XCTAssertEqual(host.snapshot().trueBass, 0.5, accuracy: 0.001, "and reads the new level")
    }

    /// A preset picked from an AIMP skin's EQ menu shows in NullPlayer's EQ window open beside it:
    /// the window keeps its own copy of the gains, which the preset's engine writes did not reach.
    func testAnAIMPEQMenuPresetShowsInTheEQWindow() throws {
        _ = NSApplication.shared
        // On the app's engine: the EQ window reads its gains from `WindowManager`'s engine. Restored below.
        let engine = WindowManager.shared.audioEngine
        let (preamp, bands, enabled) = (engine.getPreamp(), (0..<10).map { engine.getEQBand($0) }, engine.isEQEnabled())
        defer {
            engine.setPreamp(preamp)
            for (i, gain) in bands.enumerated() { engine.setEQBand(i, gain: gain) }
            engine.setEQEnabled(enabled)
        }
        engine.setPreamp(0)
        for i in 0..<10 { engine.setEQBand(i, gain: 0) }
        let eq = EQView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
        let menu = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.equalizer, playlist: AIMPSkinPlaylistMenuTarget(), clickedRow: nil, perform: { _ in }))
        let index = try XCTUnwrap(menu.items.firstIndex { item in
            EQPreset.allPresets.contains { $0.name == item.title && ($0.preamp != 0 || $0.bands.contains { $0 != 0 }) }
        })
        menu.performActionForItem(at: index)
        XCTAssertTrue(eq.bands.contains { $0 != 0 } || eq.preamp != 0, "the preset's gains")
        XCTAssertEqual(eq.preamp, engine.getPreamp(), accuracy: 0.001)
        for i in 0..<10 { XCTAssertEqual(eq.bands[i], engine.getEQBand(i), accuracy: 0.001, "band \(i)") }
    }
}
