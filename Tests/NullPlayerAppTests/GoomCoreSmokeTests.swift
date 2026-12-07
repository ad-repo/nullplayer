import XCTest
import CGoomCore

/// The Goom C core through its shim: frames come out lit, a forced effect lands on the next
/// update, a second core starts after the first is gone (the font is process-wide), and 2k4
/// runs the 2004 core.
final class GoomCoreSmokeTests: XCTestCase {
    /// Goom's own effect indices (`goom_filters.h`), for the tests that force one by number.
    private static let crystalBallEffect: Int32 = 2
    private static let waterEffect: Int32 = 5
    private static let oohUghEffect: Int32 = 15
    /// The held-frame and hold tests drive loud bursts: the first `burstLength` cycles of every
    /// `burstPeriod`.
    private static let burstPeriod = 15
    private static let burstLength = 2

    func testCoreRendersAndTakesAForcedEffect() throws {
        let (width, height) = (320, 200)
        let pcm = (0..<1024).map { Int16(12000 * sin(Double($0) * 0.07)) }
        for _ in 0..<2 {
            let core = try XCTUnwrap(GoomCore_create(Int32(width), Int32(height)))
            defer { GoomCore_destroy(core) }
            var frame: UnsafePointer<UInt32>?
            for _ in 0..<60 { frame = pcm.withUnsafeBufferPointer { GoomCore_update(core, $0.baseAddress) } }
            let pixels = UnsafeBufferPointer(start: try XCTUnwrap(frame), count: width * height)
            XCTAssertGreaterThan(pixels.filter { $0 & 0xFF_FFFF != 0 }.count, width * height / 10)

            // An upstream effect and the last of the port's own.
            for (index, name) in [(Int(Self.waterEffect), "Water"), (Int(GOOM_CORE_INKBLOT_EFFECT), "Inkblot")] {
                GoomCore_forceEffect(core, Int32(index))
                _ = pcm.withUnsafeBufferPointer { GoomCore_update(core, $0.baseAddress) }
                XCTAssertEqual(Int(GoomCore_currentEffect(core)), index)
                XCTAssertEqual(String(cString: GoomCore_effectName(Int32(index))), name)
            }
        }
    }

    /// Ooh/Ugh paints only red, black and white: green always equals blue and never exceeds red.
    func testOohUghStaysRedBlackAndWhite() throws {
        let (width, height) = (320, 200)
        let core = try XCTUnwrap(GoomCore_create(Int32(width), Int32(height)))
        defer { GoomCore_destroy(core) }
        let pixels = try heldFrame(of: core, effect: Self.oohUghEffect, width: width, height: height)
        XCTAssertGreaterThan(pixels.filter { $0 & 0xFF != 0 }.count, width * height / 20, "the frame is dark")
        let offHue = pixels.filter { let r = $0 & 0xFF, g = ($0 >> 8) & 0xFF, b = ($0 >> 16) & 0xFF; return g != b || g > r }
        XCTAssertEqual(offHue.count, 0)
    }

    /// Inkblot paints only grey levels with both ink and paper showing, mirrored across a line
    /// through the middle that turns, so the test finds the angle the frame matches best at.
    func testInkblotStaysBlackAndWhiteAndMirrored() throws {
        let (width, height) = (321, 200)
        let core = try XCTUnwrap(GoomCore_create(Int32(width), Int32(height)))
        defer { GoomCore_destroy(core) }
        let pixels = try heldFrame(of: core, effect: GOOM_CORE_INKBLOT_EFFECT, width: width, height: height)
        let grey = pixels.map { Int($0 & 0xFF) }
        XCTAssertEqual(pixels.filter { $0 & 0xFF != ($0 >> 8) & 0xFF || $0 & 0xFF != ($0 >> 16) & 0xFF }.count, 0, "a pixel off grey")
        XCTAssertGreaterThan(grey.filter { $0 < 64 }.count, width * height / 20, "no black")
        XCTAssertGreaterThan(grey.filter { $0 > 192 }.count, width * height / 20, "no white")

        // inkblot.c's reflection, at pixel centres, over every ninth pixel: angles 0.25° apart,
        // then 0.005° apart round the best of those
        let samples = Array(stride(from: 0, to: width * height, by: 9))
        func match(_ angle: Double) -> Double {
            let (c, s) = (cos(2 * angle), sin(2 * angle))
            var (same, seen) = (0, 0)
            for i in samples {
                let dx = Double(i % width) + 0.5 - Double(width) / 2, dy = Double(i / width) + 0.5 - Double(height) / 2
                let mx = Int((Double(width) / 2 + c * dx + s * dy).rounded(.down))
                let my = Int((Double(height) / 2 + s * dx - c * dy).rounded(.down))
                guard mx >= 0, my >= 0, mx < width, my < height else { continue }
                seen += 1
                if grey[my * width + mx] == grey[i] { same += 1 }
            }
            return Double(same) / Double(max(seen, 1))
        }
        let step = Double.pi / 720
        let coarse = (0..<720).map { Double($0) * step }.max { match($0) < match($1) } ?? 0
        let best = (-50...50).map { match(coarse + Double($0) * step / 50) }.max() ?? 0
        XCTAssertGreaterThan(best, 0.97, "no mirror line")
    }

    /// An Inkblot colour scheme paints its own colours: Rorschach Red's contour lines are red.
    func testInkblotSchemeColoursTheFrame() throws {
        let (width, height) = (320, 200)
        let core = try XCTUnwrap(GoomCore_create(Int32(width), Int32(height)))
        defer { GoomCore_destroy(core) }
        XCTAssertEqual(String(cString: GoomCore_inkSchemeName(2)), "Rorschach Red")
        GoomCore_setInkScheme(core, 2)
        let pixels = try heldFrame(of: core, effect: GOOM_CORE_INKBLOT_EFFECT, width: width, height: height)
        let red = pixels.filter { Int($0 & 0xFF) > Int(($0 >> 8) & 0xFF) + 60 }.count
        XCTAssertGreaterThan(red, width * height / 200, "no red lines")
    }

    /// 2k4 hands the frame to the 2004 core, which draws lit, moving frames of its own; forcing
    /// another effect hands it back to Goom2k26.
    func test2k4RunsTheOriginalCoreAndHandsBack() throws {
        let (width, height) = (320, 200)
        let core = try XCTUnwrap(GoomCore_create(Int32(width), Int32(height)))
        defer { GoomCore_destroy(core) }
        XCTAssertEqual(GOOM_CORE_2K4_EFFECT, GOOM_CORE_EFFECT_COUNT - 1)
        XCTAssertEqual(String(cString: GoomCore_effectName(GOOM_CORE_2K4_EFFECT)), "2k4")
        let first = try heldFrame(of: core, effect: GOOM_CORE_2K4_EFFECT, width: width, height: height)
        XCTAssertEqual(GoomCore_currentEffect(core), GOOM_CORE_2K4_EFFECT)
        XCTAssertGreaterThan(first.filter { $0 & 0xFF_FFFF != 0 }.count, width * height / 10, "the frame is dark")
        let later = try heldFrame(of: core, effect: GOOM_CORE_2K4_EFFECT, width: width, height: height)
        XCTAssertGreaterThan(zip(first, later).filter { $0 != $1 }.count, width * height / 10, "the frame is still")

        GoomCore_forceEffect(core, Self.waterEffect)
        _ = [Int16](repeating: 0, count: 1024).withUnsafeBufferPointer { GoomCore_update(core, $0.baseAddress) }
        XCTAssertEqual(GoomCore_currentEffect(core), Self.waterEffect)
    }

    /// A copy of the last of 300 cycles of an effect held, with loud bursts. The core's buffer
    /// is only valid until its next update, so it is copied out here.
    private func heldFrame(of core: OpaquePointer, effect: Int32, width: Int, height: Int) throws -> [UInt32] {
        GoomCore_forceEffect(core, effect)
        GoomCore_setHold(core, 1)
        var frame: UnsafePointer<UInt32>?
        for n in 0..<300 {
            let loud = n % Self.burstPeriod < Self.burstLength
            let pcm = (0..<1024).map { Int16((loud ? 30000 : 6000) * sin(Double($0) * 0.07 + Double(n))) }
            frame = pcm.withUnsafeBufferPointer { GoomCore_update(core, $0.baseAddress) }
        }
        return Array(UnsafeBufferPointer(start: try XCTUnwrap(frame), count: width * height))
    }

    /// Held, Goom keeps the chosen effect through the beats that, unheld, make it change.
    func testHeldEffectSurvivesGoomsOwnChanges() throws {
        XCTAssertGreaterThan(try effectChanges(holding: false), 0, "the input never made Goom change effect")
        XCTAssertEqual(try effectChanges(holding: true), 0)
    }

    /// How often the effect changes over 1,500 cycles with loud bursts, starting forced to Crystal
    /// Ball.
    private func effectChanges(holding: Bool) throws -> Int {
        let core = try XCTUnwrap(GoomCore_create(160, 120))
        defer { GoomCore_destroy(core) }
        // Upstream seeds from the pixel buffer's address, and an unlucky seed went 1,500 cycles
        // without a switch (M104).
        GoomCore_seed(core, 1)
        GoomCore_forceEffect(core, Self.crystalBallEffect)
        GoomCore_setHold(core, holding ? 1 : 0)
        var changes = 0
        var previous: Int32?
        for n in 0..<1500 {
            let loud = n % Self.burstPeriod < Self.burstLength
            let pcm = (0..<1024).map { Int16((loud ? 30000 : 3000) * sin(Double($0) * 0.3 + Double(n))) }
            _ = pcm.withUnsafeBufferPointer { GoomCore_update(core, $0.baseAddress) }
            let effect = GoomCore_currentEffect(core)
            if let previous, previous != effect { changes += 1 }
            previous = effect
        }
        return changes
    }
}
