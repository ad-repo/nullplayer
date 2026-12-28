import XCTest
@testable import NullPlayer

/// The song a radio station names, in every place that shows the playing track (#1262).
@MainActor
final class RadioSongTitleTests: XCTestCase {
    private let radio = RadioManager.shared
    /// One of the stations already there: adding one of the test's own would save it.
    private var station: RadioStation!
    private let engine = AudioEngine()

    override func setUp() async throws {
        _ = NSApplication.shared
        radio.stop()
        station = try XCTUnwrap(radio.stations.first)
        radio.reactivateIfNeeded(for: station.url)
        play(station.toTrack(), in: engine)
    }

    override func tearDown() async throws {
        radio.stop()
    }

    private func play(_ track: Track, in engine: AudioEngine) {
        engine.playlist = [track, Track(url: URL(string: "http://radio-test.invalid/other")!, title: "Other")]
        engine.currentIndex = 0
        engine.currentTrack = track
    }

    private func name(_ song: String) { radio.streamDidReceiveMetadata(["StreamTitle": song]) }

    /// The split AIMP 5.40 makes, measured against it.
    func testTheTextSplitsAtItsFirstDash() {
        func split(_ text: String) -> [String?] { let song = Track.radioSong(text); return [song.artist, song.title] }
        XCTAssertEqual(split("The Lanterns - Blue Harbor"), ["The Lanterns", "Blue Harbor"])
        XCTAssertEqual(split("Ada Field - Paper - Moons"), ["Ada Field", "Paper - Moons"])
        XCTAssertEqual(split("Station break"), [nil, "Station break"])
        XCTAssertEqual(split("Jean-Luc"), [nil, "Jean-Luc"])
        XCTAssertEqual(split(" - Blue Harbor"), [nil, " - Blue Harbor"])
    }

    func testAStationsTrackTakesTheSongAndDropsItsAlbum() {
        let track = Track(url: station.url, title: "Harbor FM", album: "Ambient")
        let song = track.playing("The Lanterns - Blue Harbor")
        XCTAssertEqual([song.artist, song.title, song.album], ["The Lanterns", "Blue Harbor", nil])
        XCTAssertEqual(song.id, track.id, "the same track")
        XCTAssertNil(track.playing("Station break").artist)
    }

    func testOnlyAPlayingStationTakesTheSong() {
        XCTAssertEqual(engine.playingTrack?.title, station.name, "no song named yet")
        name("The Lanterns - Blue Harbor")
        XCTAssertEqual(engine.playingTrack?.displayTitle, "The Lanterns - Blue Harbor")
        XCTAssertEqual(engine.currentTrack?.title, station.name)
        engine.currentTrack = engine.playlist[1]
        XCTAssertEqual(engine.playingTrack?.title, "Other")
        XCTAssertNil(engine.radioSong)
        engine.currentTrack = engine.playlist[0]
        radio.stop()
        XCTAssertEqual(engine.playingTrack?.title, station.name, "the station's name comes back")
    }

    /// A cast device plays the stream itself, so the last title the Mac read there would never change.
    func testACastDropsTheTitleTheMacRead() throws {
        radio.stop()
        // Not a SomaFM one, whose titles are then looked up over the network.
        let station = try XCTUnwrap(radio.stations.first { $0.url.host?.contains("somafm.com") == false })
        radio.reactivateIfNeeded(for: station.url)
        play(station.toTrack(), in: engine)
        name("The Lanterns - Blue Harbor")
        XCTAssertEqual(engine.playingTrack?.title, "Blue Harbor")
        radio.castDidConnect()
        XCTAssertEqual(engine.playingTrack?.title, station.name)
    }

    func testEverySkinFamilyReadsTheSong() {
        name("The Lanterns - Blue Harbor")

        let wal = WinampModernAudioEngineHost(engine: engine)
        XCTAssertEqual([wal.trackArtist, wal.trackTitle, wal.trackAlbum, wal.trackDisplayTitle],
                       ["The Lanterns", "Blue Harbor", "", "The Lanterns - Blue Harbor"])

        let wmp = WMPAudioEngineHost(audioEngine: engine).snapshot
        XCTAssertEqual([wmp.metadata.artist, wmp.metadata.title], ["The Lanterns", "Blue Harbor"])
        XCTAssertEqual(wmp.radioSong, "The Lanterns - Blue Harbor")

        let audion = AudionFaceAudioEngineHost.snapshot(engine, isWindowActive: true)
        XCTAssertEqual([audion.artist, audion.title], ["The Lanterns", "Blue Harbor"])

        XCTAssertEqual(SoniqueSkinAudioEngineHost.snapshot(engine, blinkersLit: false).title, "The Lanterns - Blue Harbor")
    }

    /// Stopped, an AIMP skin has no playing track, but the row holds what the station plays, as AIMP's does.
    func testAnAIMPSkinsPlayingRowAndPlayerTakeTheSong() {
        let defaults = UserDefaults.standard
        for key in [PlaylistRowFields.hideArtistKey, PlaylistRowFields.showAlbumKey] {
            let kept = defaults.object(forKey: key)
            addTeardownBlock { defaults.set(kept, forKey: key) }
            defaults.set(false, forKey: key)
        }
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        func titles() -> [String] {
            host.playlistChanged()
            host.refreshPlaylist()
            return host.snapshot().playlist.rows.map(\.title)
        }
        XCTAssertEqual(titles(), [station.name, "Other"])
        name("The Lanterns - Blue Harbor")
        XCTAssertEqual(titles(), ["The Lanterns - Blue Harbor", "Other"])
        name("Ada Field - Paper Moons")
        XCTAssertEqual(titles(), ["Ada Field - Paper Moons", "Other"])
        XCTAssertEqual(host.snapshot().playlist.rows[0].group, station.genre ?? "", "still in the station's group")
        XCTAssertEqual(engine.playlist[0].title, station.name, "the queue keeps the station")
        engine.appendTracks([engine.playlist[0]])
        XCTAssertEqual(titles(), ["Ada Field - Paper Moons", "Other", station.name], "queued again, under the same ID")
        engine.currentIndex = 2
        XCTAssertEqual(titles(), [station.name, "Other", "Ada Field - Paper Moons"], "and played from there")
        XCTAssertEqual(host.snapshot().title, "", "stopped")
        engine.state = .paused
        let player = host.snapshot()
        XCTAssertEqual([player.artist, player.title, player.album], ["Ada Field", "Paper Moons", ""])
    }

    func testAPlexampSkinReadsTheSong() throws {
        let shared = WindowManager.shared.audioEngine
        let kept = (shared.playlist, shared.currentIndex, shared.currentTrack)
        defer { (shared.playlist, shared.currentIndex, shared.currentTrack) = kept }
        play(station.toTrack(), in: shared)
        name("The Lanterns - Blue Harbor")
        let machine = try PlexampSkinDefault.skin().machine
        let content = PlexampSkinHost().update(machine, window: CGSize(width: 960, height: 640))
        XCTAssertEqual([content.fields["artist"], content.fields["title"]], ["The Lanterns", "Blue Harbor"])
    }
}
