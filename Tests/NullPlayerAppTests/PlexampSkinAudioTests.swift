import QuartzCore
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
        XCTAssertEqual(audio.take(now: CACurrentMediaTime() + 1).levelL, 0, "with no buffer for a while, the level reads 0")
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
        XCTAssertEqual(f.waveL.map(abs).max() ?? 0, 1, accuracy: 0.05, "the wave is scaled to its recent peak")
        XCTAssertLessThanOrEqual(f.fft.max() ?? 0, 1)
    }
}
