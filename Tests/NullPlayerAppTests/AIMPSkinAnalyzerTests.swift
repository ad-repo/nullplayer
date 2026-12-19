import XCTest
import Foundation
@testable import NullPlayer

/// `AIMPSkinAnalyzer`'s mapping and easing, pinned without audio: the bins come from the shared
/// `HostSpectrum` over synthetic PCM, and the easing is driven tick by tick (AIMP 5.40 row 150).
final class AIMPSkinAnalyzerTests: XCTestCase {
    private let sampleRate = 44_100.0

    private func bins(for samples: [Float]) -> [Float] {
        var bins: [Float] = []
        HostSpectrum().compute(from: samples, gain: 1) { bins = $0 }
        return bins
    }

    private func sine(hz: Double, amplitude: Double) -> [Float] {
        (0..<AIMPSkinAnalyzer.fftSize).map { Float(amplitude * sin(2 * .pi * hz * Double($0) / sampleRate)) }
    }

    /// Deterministic full-scale noise, so the test is the same on every run.
    private func fullScaleNoise() -> [Float] {
        var state: UInt32 = 0x1234_5678
        return (0..<AIMPSkinAnalyzer.fftSize).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(state) / Float(UInt32.max) * 2 - 1
        }
    }

    private func bandCentre(_ band: Int) -> Double { AIMPSkinAnalyzer.centreHz(ofBand: band) }

    func testSineLightsTheBandContainingItAndNotDistantOnes() {
        let levels = AIMPSkinAnalyzer.levels(fromBins: bins(for: sine(hz: 1_000, amplitude: 0.5)), sampleRate: sampleRate)
        XCTAssertEqual(levels.count, AIMPSkinAnalyzer.bandCount)
        let lit = (0..<levels.count).min { abs(log2(bandCentre($0) / 1_000)) < abs(log2(bandCentre($1) / 1_000)) }!
        XCTAssertGreaterThan(levels[lit], 0.5, "the band holding 1 kHz should be lit")
        for band in levels.indices where abs(log2(bandCentre(band) / 1_000)) >= 1 {
            XCTAssertLessThan(levels[band], 0.25, "band \(band) at \(Int(bandCentre(band))) Hz is an octave away")
        }
    }

    func testSilenceGivesZeros() {
        let levels = AIMPSkinAnalyzer.levels(fromBins: bins(for: [Float](repeating: 0, count: AIMPSkinAnalyzer.fftSize)),
                                             sampleRate: sampleRate)
        XCTAssertTrue(levels.allSatisfy { $0 == 0 })
    }

    func testFullScaleSignalDoesNotPinEveryBandAtOne() {
        let levels = AIMPSkinAnalyzer.levels(fromBins: bins(for: fullScaleNoise()), sampleRate: sampleRate)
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
