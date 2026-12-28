import XCTest
@testable import NullPlayer

/// The song a radio station names, in every place that shows the playing track (#1262).
@MainActor
final class RadioSongTitleTests: XCTestCase {
    private let radio = RadioManager.shared
    private let station = RadioStation(name: "Harbor FM", url: URL(string: "http://radio-test.invalid/live")!)
    private let engine = AudioEngine()

    override func setUp() async throws {
        _ = NSApplication.shared
        radio.stop()
        radio.addStation(station)
        radio.reactivateIfNeeded(for: station.url)
        play(station.toTrack(), in: engine)
    }

    override func tearDown() async throws {
        radio.stop()
        radio.removeStation(station)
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

    func testOnlyAStationTakesTheSong() {
        let track = station.toTrack()
        XCTAssertEqual(track.asPlaying.title, "Harbor FM", "no song named yet")
        name("The Lanterns - Blue Harbor")
        XCTAssertEqual(track.asPlaying.displayTitle, "The Lanterns - Blue Harbor")
        XCTAssertEqual(track.asPlaying.id, track.id, "the same track")
        XCTAssertEqual(track.title, "Harbor FM")
        XCTAssertEqual(Track(url: station.url, title: "A file").asPlaying.title, "A file")
        radio.stop()
        XCTAssertEqual(track.asPlaying.title, "Harbor FM", "the station's name comes back")
    }

    func testEverySkinFamilyReadsTheSong() {
        name("The Lanterns - Blue Harbor")

        let wal = WinampModernAudioEngineHost(engine: engine)
        XCTAssertEqual([wal.trackArtist, wal.trackTitle, wal.trackDisplayTitle],
                       ["The Lanterns", "Blue Harbor", "The Lanterns - Blue Harbor"])

        let wmp = WMPAudioEngineHost(audioEngine: engine).snapshot
        XCTAssertEqual([wmp.metadata.artist, wmp.metadata.title], ["The Lanterns", "Blue Harbor"])
        XCTAssertEqual(wmp.radioSong, "The Lanterns - Blue Harbor")

        let audion = AudionFaceAudioEngineHost.snapshot(engine, isWindowActive: true)
        XCTAssertEqual([audion.artist, audion.title], ["The Lanterns", "Blue Harbor"])

        XCTAssertEqual(SoniqueSkinAudioEngineHost.snapshot(engine, blinkersLit: false).title, "The Lanterns - Blue Harbor")
    }

    /// Stopped, an AIMP skin has no playing track, but the row holds what the station plays, as AIMP's does.
    func testAnAIMPSkinsPlayingRowTakesTheSong() {
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        func titles() -> [String] {
            host.playlistChanged()
            host.refreshPlaylist()
            return host.snapshot().playlist.rows.map(\.title)
        }
        XCTAssertEqual(titles(), ["Harbor FM", "Other"])
        name("The Lanterns - Blue Harbor")
        XCTAssertEqual(titles(), ["The Lanterns - Blue Harbor", "Other"])
        name("Ada Field - Paper Moons")
        XCTAssertEqual(titles(), ["Ada Field - Paper Moons", "Other"])
        // Its own playing track is the same reading as every family's.
        XCTAssertEqual(engine.playlist[0].title, "Harbor FM", "the queue keeps the station")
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
