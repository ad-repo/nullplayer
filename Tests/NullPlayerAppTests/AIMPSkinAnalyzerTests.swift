import XCTest
import Foundation
@testable import NullPlayer

/// `AIMPSkinAnalyzer`'s mapping and easing, pinned without audio: the magnitudes come from the shared
/// `PCMSpectrum` over synthetic PCM, and the easing is driven tick by tick (AIMP 5.40, A133).
final class AIMPSkinAnalyzerTests: XCTestCase {
    private let sampleRate = 44_100.0

    private func magnitudes(for samples: [Float]) -> [Float] {
        PCMSpectrum().magnitudes(left: samples, right: []) ?? []
    }

    private func levels(for samples: [Float]) -> [Double] {
        AIMPSkinAnalyzer.levels(fromMagnitudes: magnitudes(for: samples), sampleRate: sampleRate)
    }

    private func sine(hz: Double, amplitude: Double) -> [Float] {
        (0..<PCMSpectrum.fftSize).map { Float(amplitude * sin(2 * .pi * hz * Double($0) / sampleRate)) }
    }

    /// Deterministic full-scale noise, so the test is the same on every run.
    private func fullScaleNoise() -> [Float] {
        var state: UInt32 = 0x1234_5678
        return (0..<PCMSpectrum.fftSize).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(state) / Float(UInt32.max) * 2 - 1
        }
    }

    private func bandCentre(_ band: Int) -> Double { AIMPSkinAnalyzer.centreHz(ofBand: band) }

    /// The band whose edges contain `hz`.
    private func band(containing hz: Double) -> Int {
        (0..<AIMPSkinAnalyzer.bandCount).first { AIMPSkinAnalyzer.edgeHz($0 + 1) > hz }!
    }

    func testSineLightsTheBandContainingItAndNotDistantOnes() {
        let levels = levels(for: sine(hz: 1_000, amplitude: 0.5))
        XCTAssertEqual(levels.count, AIMPSkinAnalyzer.bandCount)
        let lit = (0..<levels.count).min { abs(log2(bandCentre($0) / 1_000)) < abs(log2(bandCentre($1) / 1_000)) }!
        XCTAssertGreaterThan(levels[lit], 0.5, "the band holding 1 kHz should be lit")
        for band in levels.indices where abs(log2(bandCentre(band) / 1_000)) >= 1 {
            XCTAssertLessThan(levels[band], 0.25, "band \(band) at \(Int(bandCentre(band))) Hz is an octave away")
        }
    }

    /// The reference: a full-scale sine on a bin centre is 0 dBFS, which is the ceiling of the window.
    /// Bin 46 is 990.5 Hz at 44.1 kHz.
    func testAFullScaleSineOnABinCentreReadsTheCeiling() {
        let binHz = sampleRate / Double(PCMSpectrum.fftSize)
        let levels = levels(for: sine(hz: 46 * binHz, amplitude: 1))
        XCTAssertEqual(levels[band(containing: 46 * binHz)], 1.0, accuracy: 0.005)
    }

    /// No clamp before the dB window: a sine at -15 dBFS and one at -39 dBFS keep their 24 dB
    /// difference in the bands, where the old 0...1 square-rooted bins flattened everything loud.
    func testTwoSinesKeepTheirLevelDifference() {
        let loud = sine(hz: 1_000, amplitude: pow(10, -15.0 / 20))
        let quiet = sine(hz: 1_500, amplitude: pow(10, -39.0 / 20))
        let mixed = zip(loud, quiet).map { $0 + $1 }
        let levels = levels(for: mixed)
        let loudDB = AIMPSkinAnalyzer.floorDB + levels[band(containing: 1_000)] * (AIMPSkinAnalyzer.ceilingDB - AIMPSkinAnalyzer.floorDB)
        let quietDB = AIMPSkinAnalyzer.floorDB + levels[band(containing: 1_500)] * (AIMPSkinAnalyzer.ceilingDB - AIMPSkinAnalyzer.floorDB)
        XCTAssertEqual(loudDB, -15, accuracy: 1.5, "the 1 kHz band should read about -15 dB")
        XCTAssertEqual(quietDB, -39, accuracy: 1.5, "the 1.5 kHz band should read about -39 dB")
        XCTAssertEqual(loudDB - quietDB, 24, accuracy: 3, "the two tones should be about 24 dB apart")
    }

    /// Broadband full-scale noise gives each mid-range band its own level, not one shared plateau.
    /// A plateau (every band clamped to the same top value, as the square-rooted bins gave) has a
    /// spread near 0. Measured here: 0.057 (about 4 dB) across 59 mid bands. 0.02 of the 72 dB window
    /// (1.4 dB) is a third of that, so it fails a plateau and passes the natural per-bin spread.
    func testBroadbandNoiseDoesNotFlattenTheMidRange() {
        let levels = levels(for: fullScaleNoise())
        let mid = levels.indices.filter { (200...5_000).contains(Int(bandCentre($0))) }.map { levels[$0] }
        let mean = mid.reduce(0, +) / Double(mid.count)
        let spread = (mid.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(mid.count)).squareRoot()
        XCTAssertGreaterThan(spread, 0.02, "mid-range bands are a plateau (std \(spread))")
    }

    /// The measured constants (AIMP 5.40, 7themes, 2026-12-19): a fit correlating 0.965 with them.
    func testMeasuredConstants() {
        XCTAssertEqual(AIMPSkinAnalyzer.lowestHz, 60)
        XCTAssertEqual(AIMPSkinAnalyzer.highestHz, 16_000)
        XCTAssertEqual(AIMPSkinAnalyzer.floorDB, -60)
        XCTAssertEqual(AIMPSkinAnalyzer.ceilingDB, -12)
        XCTAssertEqual(AIMPSkinAnalyzer.attackPerSecond, 60)
        XCTAssertEqual(AIMPSkinAnalyzer.decayPerSecond, 3.0)
    }

    /// A left-only sine lights the left set and the mix, and leaves the right set dark.
    func testALeftOnlySineLightsTheLeftSetNotTheRight() {
        let silence = [Float](repeating: 0, count: PCMSpectrum.fftSize)
        let bands = AIMPSkinAnalyzer.bands(left: sine(hz: 1_000, amplitude: 0.5), right: silence,
                                           sampleRate: sampleRate, fft: PCMSpectrum(), channels: true)
        let lit = band(containing: 1_000)
        XCTAssertGreaterThan(bands.left[lit], 0.5, "the left set holds the 1 kHz band")
        XCTAssertGreaterThan(bands.mix[lit], 0.5, "the mix holds it too")
        XCTAssertLessThan(bands.right.max() ?? 0, 0.01, "the right set stays dark")
    }

    func testSilenceGivesZeros() {
        let levels = levels(for: [Float](repeating: 0, count: PCMSpectrum.fftSize))
        XCTAssertTrue(levels.allSatisfy { $0 == 0 })
    }

    func testFullScaleSignalDoesNotPinEveryBandAtOne() {
        let levels = levels(for: fullScaleNoise())
        let pinned = levels.filter { $0 >= 0.999 }.count
        XCTAssertLessThan(pinned, levels.count / 10, "\(pinned) of \(levels.count) bands pinned at 1")
        XCTAssertLessThan(levels.reduce(0, +) / Double(levels.count), 0.9, "the mean band should sit well below full")
    }

    /// Easing is per second, not per tick: 30 and 60 ticks a second fall to the same level.
    func testDecayAfterAStepIsTheSameAtAnyTickRate() {
        func fallen(ticksPerSecond: Int, seconds: Double) -> Double {
            var levels = [1.0]
            let ticks = Int((seconds * Double(ticksPerSecond)).rounded())
            for _ in 0..<ticks {
                AIMPSkinAnalyzer.advance(&levels, toward: [0], by: 1.0 / Double(ticksPerSecond))
            }
            return levels[0]
        }
        XCTAssertEqual(fallen(ticksPerSecond: 30, seconds: 0.2), fallen(ticksPerSecond: 60, seconds: 0.2), accuracy: 1e-9)
        XCTAssertEqual(fallen(ticksPerSecond: 30, seconds: 0.2), 1 - 0.2 * AIMPSkinAnalyzer.decayPerSecond, accuracy: 1e-9)
        XCTAssertEqual(fallen(ticksPerSecond: 30, seconds: 1), fallen(ticksPerSecond: 60, seconds: 1), accuracy: 1e-9)
    }
}
