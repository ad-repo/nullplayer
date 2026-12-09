import XCTest
import simd
@testable import NullPlayer

final class FluidDirectorTests: XCTestCase {
    private let frame = 1.0 / 60
    private let quiet = SIMD8<Float>(repeating: 0.2)

    func testSilenceStillPoursEveryFewSeconds() {
        var director = FluidDirector(seed: 1)
        var poured = 0, wasPouring = false
        for _ in 0..<Int(10 / frame) {
            let pouring = !director.advance(dt: frame, beat: false, spectrum: .zero, intensity: .normal).isEmpty
            if pouring && !wasPouring { poured += 1 }
            wasPouring = pouring
        }
        XCTAssertGreaterThanOrEqual(poured, 2)
        XCTAssertLessThanOrEqual(poured, 3)
    }

    private func pourCount(seconds: Double, beat: Bool, spectrum: SIMD8<Float>) -> Int {
        var director = FluidDirector(seed: 2)
        var poured = 0, wasPouring = false
        for _ in 0..<Int(seconds / frame) {
            let pouring = !director.advance(dt: frame, beat: beat, spectrum: spectrum, intensity: .normal).isEmpty
            if pouring && !wasPouring { poured += 1 }
            wasPouring = pouring
        }
        return poured
    }

    func testMusicPoursNoMoreOftenThanSilenceAllowsBeatsTo() {
        // A beat every frame still waits out the beat gap: pours at 0, 3, 6 and 9 s.
        XCTAssertLessThanOrEqual(pourCount(seconds: 10, beat: true, spectrum: .one), 4)
    }

    func testABeatBringsTheNextPourEarly() {
        var director = FluidDirector(seed: 3)
        XCTAssertEqual(director.advance(dt: frame, beat: true, spectrum: quiet, intensity: .normal).count, 1)
        for _ in 0..<Int(2.5 / frame) { _ = director.advance(dt: frame, beat: true, spectrum: quiet, intensity: .normal) }
        XCTAssertEqual(director.activePours, 0, "beats inside the gap pour nothing")
        for _ in 0..<Int(0.6 / frame) { _ = director.advance(dt: frame, beat: false, spectrum: quiet, intensity: .normal) }
        XCTAssertEqual(director.advance(dt: frame, beat: true, spectrum: quiet, intensity: .normal).count, 1, "before the idle clock")
    }

    func testABassKickBringsTheNextPourEarlyWithoutADetectedBeat() {
        var director = FluidDirector(seed: 4)
        for _ in 0..<Int(3.2 / frame) { _ = director.advance(dt: frame, beat: false, spectrum: quiet, intensity: .normal) }
        XCTAssertEqual(director.activePours, 0)
        var kick = quiet
        kick[0] = 1; kick[1] = 1; kick[2] = 1
        XCTAssertFalse(director.advance(dt: frame, beat: false, spectrum: kick, intensity: .normal).isEmpty)
    }

    func testAPourStepsThroughTheColoursInRings() {
        var director = FluidDirector(seed: 5)
        var layers: [Int] = []
        let first = director.advance(dt: frame, beat: true, spectrum: quiet, intensity: .normal)
        XCTAssertEqual(first.count, 1)
        for _ in 0..<30 { layers.append(director.advance(dt: frame, beat: false, spectrum: quiet, intensity: .normal)[0].layer) }
        let distinct = Set(layers)
        XCTAssertGreaterThanOrEqual(distinct.count, 3)
        XCTAssertEqual(layers, layers.sorted(), "rings step forward")
    }

    func testIntensityScalesThePourAndTheTilt() {
        var calm = FluidDirector(seed: 6), wild = FluidDirector(seed: 6)
        var a: [FluidPourSplat] = [], b: [FluidPourSplat] = []
        for i in 0..<20 {
            a = calm.advance(dt: frame, beat: i == 0, spectrum: quiet, intensity: .subtle)
            b = wild.advance(dt: frame, beat: i == 0, spectrum: quiet, intensity: .wild)
        }
        XCTAssertEqual(b[0].source / a[0].source, 4, accuracy: 0.01)
        XCTAssertEqual(simd_length(wild.tilt) / simd_length(calm.tilt), 4, accuracy: 0.01)
    }

    func testTheSlopeTurnsBothWays() {
        var director = FluidDirector(seed: 7)
        var previous = SIMD2<Float>(1, 0), clockwise = 0, anticlockwise = 0
        for _ in 0..<Int(60 / frame) {
            _ = director.advance(dt: frame, beat: false, spectrum: quiet, intensity: .normal)
            let cross = previous.x * director.tilt.y - previous.y * director.tilt.x
            if cross > 1e-3 { anticlockwise += 1 } else if cross < -1e-3 { clockwise += 1 }
            previous = director.tilt
        }
        XCTAssertGreaterThan(clockwise, 0)
        XCTAssertGreaterThan(anticlockwise, 0)
    }

    func testPalettesHaveValidColours() {
        for palette in FluidPalette.all {
            XCTAssertTrue((3...8).contains(palette.colors.count), palette.name)
            for c in palette.colors { XCTAssertTrue(c.min() >= 0 && c.max() <= 1, "\(palette.name) \(c)") }
        }
    }

    func testCustomPaletteIsTheUsersColours() {
        let mine: [SIMD3<Float>] = [[1, 1, 1], [1, 0, 0], [0, 1, 0]]
        XCTAssertEqual(FluidPalette.colors(at: FluidPalette.customIndex, custom: mine), mine)
        XCTAssertEqual(FluidPalette.colors(at: 0, custom: mine), FluidPalette.all[0].colors)
    }
}
