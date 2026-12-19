import XCTest
@testable import NullPlayer

/// A spectrum's peak lines (row 150): drawn over each bar in `PeakColor`, falling as AIMP 5.40's do,
/// and none where `DisablePeaks` is 1.
@MainActor
final class AIMPSkinSpectrumPeakTests: XCTestCase {
    /// One AIMP 3.0 skin whose `Spectrum` object carries `settings`.
    private func spectrum(settings: String) throws -> AIMPControlClass.Spectrum {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Spectrum", nil)], objectSettings: settings)
        guard case .control(let control)? = skin.index.byName["Spectrum"], case .spectrum(let spectrum) = control.kind else {
            throw AIMPSkinTestFixtures.Missing(name: "Spectrum")
        }
        return spectrum
    }

    func testPeakLinesAreDrawnInPeakColorUnlessDisabled() throws {
        let drawn = try spectrum(settings: "Peaks=27\r\nColor=255\r\nPeakColor=16777215\r\n")
        XCTAssertEqual(drawn.peakColor, .argb(AIMPSkinColor.argb(delphi: 16_777_215)))
        let off = try spectrum(settings: "Peaks=27\r\nColor=255\r\nPeakColor=16777215\r\nDisablePeaks=1\r\n")
        XCTAssertNil(off.peakColor, "DisablePeaks=1 draws no peak line")
        let unnamed = try spectrum(settings: "Peaks=27\r\nColor=255\r\n")
        XCTAssertEqual(unnamed.peakColor, .argb(0xFFFF_FFFF), "without PeakColor the lines are white")
    }

    /// The peak line over a bar rises with it at once and falls at `peakFall` skin pixels a second: on a
    /// 45-px display, a gauge whose value drops from full eases down by that share a thirtieth of a second.
    func testAPeakFallsAtThePainterSpeedAfterItsBarDrops() {
        let id = AIMPSkinControl.ID(value: 3).peak(5)
        var gauges = AIMPSkinGauges()
        let fall = AIMPSkinPainter.peakFallStep(height: 45)
        gauges.ease([id: .init(value: 1, up: 1, down: fall)], playing: true, clock: 0)
        gauges.ease([id: .init(value: 0, up: 1, down: fall)], playing: true, clock: 1.0 / 30)
        XCTAssertEqual(gauges.levels[id] ?? -1, 1 - fall, accuracy: 1e-9)
        gauges.ease([id: .init(value: 0, up: 1, down: fall)], playing: true, clock: 2.0 / 30)
        XCTAssertEqual(gauges.levels[id] ?? -1, 1 - 2 * fall, accuracy: 1e-9)
    }

    /// A peak holds where its bar dropped for `peakHold` seconds, then falls a thirtieth at a time: a bar
    /// that drops at 0 s is still at 1 at 0.1 s, and has fallen four falls by 0.3 s (the hold ends at 0.2 s).
    func testAPeakHoldsBeforeItFalls() {
        let id = AIMPSkinControl.ID(value: 3).peak(5)
        var gauges = AIMPSkinGauges()
        let fall = AIMPSkinPainter.peakFallStep(height: 45)
        let hold = AIMPSkinPainter.peakHold
        gauges.ease([id: .init(value: 1, up: 1, down: fall, holdSeconds: hold)], playing: true, clock: 0)
        for frame in 1...9 {
            gauges.ease([id: .init(value: 0, up: 1, down: fall, holdSeconds: hold)], playing: true, clock: Double(frame) / 30)
            if frame == 3 { XCTAssertEqual(gauges.levels[id] ?? -1, 1, accuracy: 1e-9, "held at 0.1 s") }
        }
        XCTAssertEqual(gauges.levels[id] ?? -1, 1 - 4 * fall, accuracy: 1e-9, "four falls from the hold's end at 0.2 s")
    }

    /// Peak ids are no meter's and no other column's.
    func testPeakIdsAreDistinct() {
        let control = AIMPSkinControl.ID(value: 0)
        let ids = [control.meter(0), control.meter(1), control.peak(0), control.peak(1), control.peak(27),
                   AIMPSkinControl.ID(value: 1).peak(0)]
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    /// A peak line sits on its bar's top, one pixel tall; hanging, under the bar's bottom.
    func testThePeakLineLiesOnTheBarTop() {
        let spec = AIMPControlClass.Spectrum(columns: 4, indent: 1, color: nil, peakColumns: nil, peakSegment: 1, peakColor: .argb(0xFFFF_FFFF))
        let rect = CGRect(x: 0, y: 0, width: 19, height: 10)
        let bar = AIMPSkinPainter.columnRect(1, of: spec, level: 0.5, in: rect, width: 4, lit: false)
        XCTAssertEqual(AIMPSkinPainter.peakLine(over: bar, hangs: false, within: rect), CGRect(x: 5, y: 4, width: 4, height: 1))
        let hanging = AIMPControlClass.Spectrum(columns: 4, indent: 1, color: nil, peakColumns: nil, peakSegment: 1, hangs: true,
                                                peakColor: .argb(0xFFFF_FFFF))
        let hangingBar = AIMPSkinPainter.columnRect(1, of: hanging, level: 0.5, in: rect, width: 4, lit: false)
        XCTAssertEqual(AIMPSkinPainter.peakLine(over: hangingBar, hangs: true, within: rect), CGRect(x: 5, y: 5, width: 4, height: 1))
    }

    /// A full-height peak lies on the spectrum's own edge, never outside it: over the top of a full bar it
    /// sits on the rect's top row, and hanging from the top it sits on the rect's bottom row.
    func testAFullHeightPeakStaysInsideTheSpectrum() {
        let spec = AIMPControlClass.Spectrum(columns: 4, indent: 1, color: nil, peakColumns: nil, peakSegment: 1, peakColor: .argb(0xFFFF_FFFF))
        let rect = CGRect(x: 0, y: 10, width: 19, height: 10)
        let bar = AIMPSkinPainter.columnRect(1, of: spec, level: 1, in: rect, width: 4, lit: false)
        XCTAssertEqual(AIMPSkinPainter.peakLine(over: bar, hangs: false, within: rect), CGRect(x: 5, y: 10, width: 4, height: 1))
        let hanging = AIMPControlClass.Spectrum(columns: 4, indent: 1, color: nil, peakColumns: nil, peakSegment: 1, hangs: true,
                                                peakColor: .argb(0xFFFF_FFFF))
        let hangingBar = AIMPSkinPainter.columnRect(1, of: hanging, level: 1, in: rect, width: 4, lit: false)
        XCTAssertEqual(AIMPSkinPainter.peakLine(over: hangingBar, hangs: true, within: rect), CGRect(x: 5, y: 19, width: 4, height: 1))
    }
}
