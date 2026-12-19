import XCTest
@testable import NullPlayer

/// Golden output of the `.wal` analyzer's pure path, pinned byte-for-byte.
///
/// The FFT and the band mapping are moved into a family-neutral helper (`PCMSpectrum`) so that
/// `AIMPSkinAnalyzer` can share them. This test is the proof that `.wal` did not change: the same
/// deterministic stereo signal, through `WinampModernAnalyzerTap.analyzeForTesting` and the static
/// `bands(count:spectrum:sampleRate:)`, must give exactly the same Float bits before and after.
/// The expected values were recorded from the tap before the move.
final class WinampModernAnalyzerGoldenTests: XCTestCase {

    /// A fixed two-channel signal: a sum of sines plus seeded noise, distinct on each channel so
    /// the mono sum is exercised. Computed in `Double` and narrowed to `Float` once.
    private func signal(rate: Double) -> (left: [Float], right: [Float]) {
        var state: UInt32 = 0xC0FF_EE42
        func noise() -> Double {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Double(state) / Double(UInt32.max) * 2 - 1
        }
        var left: [Float] = []
        var right: [Float] = []
        for i in 0..<WinampModernAnalyzerTap.fftSize {
            let t = Double(i) / rate
            let l = 0.30 * sin(2 * .pi * 110 * t) + 0.20 * sin(2 * .pi * 1_000 * t)
                + 0.08 * sin(2 * .pi * 5_000 * t) + 0.05 * noise()
            let r = 0.25 * sin(2 * .pi * 110 * t) + 0.20 * sin(2 * .pi * 1_000 * t + 0.3)
                + 0.06 * sin(2 * .pi * 7_000 * t) + 0.05 * noise()
            left.append(Float(l))
            right.append(Float(r))
        }
        return (left, right)
    }

    /// FNV-1a over the exact bit patterns, so one 64-bit number pins every Float in an array.
    private func checksum(_ values: [Float]) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for value in values {
            hash ^= UInt64(value.bitPattern)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }

    private func checksum(_ values: [CGFloat]) -> UInt64 {
        checksum(values.map { Float($0) })
    }

    private struct Golden {
        let spectrum: UInt64
        let bands19: [CGFloat]
        let bands75: UInt64
    }

    private func analyse(rate: Double) throws -> Golden {
        let tap = WinampModernAnalyzerTap(consumerId: "golden.\(Int(rate))")
        let (left, right) = signal(rate: rate)
        let spectrum = try XCTUnwrap(tap.analyzeForTesting(left: left, right: right))
        return Golden(
            spectrum: checksum(spectrum),
            bands19: WinampModernAnalyzerTap.bands(count: 19, spectrum: spectrum, sampleRate: rate),
            bands75: checksum(WinampModernAnalyzerTap.bands(count: 75, spectrum: spectrum, sampleRate: rate))
        )
    }

    // Recorded from the pre-move `.wal` tap. Do not regenerate these to make a failure go away.
    private static let expected44100 = Golden(
        spectrum: 67_127_963_575_457_492,
        bands19: [0.0, 0.04485592246055603, 0.2974378764629364, 0.9900462031364441, 1.0, 1.0,
                  0.32066142559051514, 0.31394168734550476, 0.23723094165325165, 0.3657563030719757,
                  1.0, 0.5095242857933044, 0.568770706653595, 0.527309775352478, 0.6611059308052063,
                  1.0, 1.0, 0.7604141235351562, 0.8009418845176697],
        bands75: 931_175_536_703_146_066)
    private static let expected48000 = Golden(
        spectrum: 14_082_213_831_246_825_426,
        bands19: [0.16438107192516327, 0.2378438264131546, 0.5530020594596863, 1.0, 1.0, 1.0,
                  0.4704549014568329, 0.28506943583488464, 0.2376120686531067, 0.3668135702610016,
                  1.0, 0.5094301700592041, 0.5688787698745728, 0.5473624467849731, 0.5969928503036499,
                  1.0, 1.0, 0.7604324221611023, 0.8009418845176697],
        bands75: 18_106_397_745_295_036_337)

    func testWalPureAnalysisAt44100IsByteIdentical() throws {
        let got = try analyse(rate: 44_100)
        XCTAssertEqual(got.spectrum, Self.expected44100.spectrum)
        XCTAssertEqual(got.bands19, Self.expected44100.bands19)
        XCTAssertEqual(got.bands75, Self.expected44100.bands75)
    }

    func testWalPureAnalysisAt48000IsByteIdentical() throws {
        let got = try analyse(rate: 48_000)
        XCTAssertEqual(got.spectrum, Self.expected48000.spectrum)
        XCTAssertEqual(got.bands19, Self.expected48000.bands19)
        XCTAssertEqual(got.bands75, Self.expected48000.bands75)
    }
}
