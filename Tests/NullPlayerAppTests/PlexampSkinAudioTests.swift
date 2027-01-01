import XCTest
@testable import NullPlayer

/// P10: the audio a skin reads, from the tap's buffers (`PlexampSkinAudio`).
final class PlexampSkinAudioTests: XCTestCase {
    private func tone(_ hz: Double, amplitude: Float, frames: Int = 2048, rate: Double = 44_100, offset: Int = 0) -> [Float] {
        (0..<frames).map { amplitude * Float(sin(2 * .pi * hz * Double($0 + offset) / rate)) }
    }

    func testLevelIsEachChannelsRMSSinceTheLastFrame() {
        let audio = PlexampSkinAudio()
        audio.process(left: tone(1_000, amplitude: 0.5), right: [Float](repeating: 0, count: 2048), sampleRate: 44_100)
        let f = audio.take()
        XCTAssertEqual(f.levelL, 0.5 / 2.0.squareRoot(), accuracy: 0.005, "a sine's RMS is its amplitude over √2")
        XCTAssertEqual(f.levelR, 0)
        XCTAssertEqual(f.peak, 0.5, accuracy: 0.01)
        // A frame drawn before the next buffer (60 fps against the tap's 20–45 ms) holds the reading.
        XCTAssertEqual(audio.take().levelL, f.levelL, "between buffers, the last reading holds")
        XCTAssertEqual(audio.take(now: ProcessInfo.processInfo.systemUptime + 1).levelL, 0, "with no buffer for a while, the level reads 0")
    }

    func testABassToneLightsBassOverItsLongRunAverage() {
        let audio = PlexampSkinAudio()
        // A long quiet stretch of treble sets the long-run averages; then a loud 100 Hz tone arrives.
        for i in 0..<60 { audio.process(left: tone(8_000, amplitude: 0.05, offset: i * 2048), right: tone(8_000, amplitude: 0.05, offset: i * 2048), sampleRate: 44_100) }
        _ = audio.take()
        audio.process(left: tone(100, amplitude: 0.8), right: tone(100, amplitude: 0.8), sampleRate: 44_100)
        let f = audio.take()
        XCTAssertGreaterThan(f.bands.x, 1.5, "bass jumps over its long-run average")
        XCTAssertLessThan(f.bands.z, 1, "treble falls below its own")
        XCTAssertTrue(f.bandBeats[0])
        XCTAssertLessThanOrEqual(f.fft.max() ?? 0, 1)
    }

    /// The tap can bring a buffer only every sixth frame (100 ms): the smoothed bands move on every frame between two,
    /// where they stood still and then jumped (#1312).
    func testTheSmoothedBandsEaseBetweenBuffers() {
        let audio = PlexampSkinAudio()
        let start = ProcessInfo.processInfo.systemUptime
        func feed(_ amplitude: Float) {
            audio.process(left: tone(100, amplitude: amplitude), right: tone(100, amplitude: amplitude), sampleRate: 44_100)
        }
        for _ in 0..<20 { feed(0.1) }
        let quiet = audio.take(now: start).attack.x
        feed(0.8)
        let frames = (1...6).map { audio.take(now: start + Double($0) / 60).attack.x }
        // fedAt is the real clock at the last feed, never before `start`, so 0.14 s after it is inside the 0.15 s hold.
        let target = audio.take(now: start + 0.14).attack.x
        XCTAssertGreaterThan(target, quiet + 0.5)
        for (a, b) in zip([quiet] + frames, frames) {
            XCTAssertGreaterThan(b, a, "it moves on every frame")
            XCTAssertLessThan(b - a, (target - quiet) * 0.4, "and never most of the way in one")
        }
        let paused = ProcessInfo.processInfo.systemUptime
        _ = audio.take(now: paused + 1)
        XCTAssertEqual(audio.take(now: paused + 1.02).attack.x, 0, "paused, they read 0")
    }

    /// A scope moves at the music's pace: the chunks of one 100 ms tap buffer are read one after another, where the last
    /// of them stood still until the next buffer (#1386).
    func testTheWaveMovesOnBetweenBuffers() {
        let audio = PlexampSkinAudio()
        audio.process(left: tone(1_000, amplitude: 0.5), right: tone(1_000, amplitude: 0.5), sampleRate: 44_100)
        let fed = ProcessInfo.processInfo.systemUptime
        for k in 1...7 {
            let chunk = [UInt8](repeating: UInt8(128 + 9 * k), count: 576)
            audio.wave.playout.receive(left: chunk, right: WaveformPlayout.silence, sampleRate: 44_100, at: fed)
        }
        let frames = (0..<6).map { audio.waves(at: fed + Double($0) / 60) }
        for (a, b) in zip(frames, frames.dropFirst()) {
            XCTAssertGreaterThan(b.left[0], a.left[0], "every frame shows audio the one before did not")
        }
        XCTAssertEqual(frames[0].left[0], 9.0 / 127 / 0.5, accuracy: 0.01, "scaled to the recent peak")
        XCTAssertEqual(frames[5].right, [Double](repeating: 0, count: 576), "each channel its own")
        XCTAssertEqual(audio.waves(at: fed + 1).left, [Double](repeating: 0, count: 576), "paused, it is flat")
    }
}
