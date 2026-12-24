import XCTest
@testable import NullPlayer

/// A spectrum's peak lines (A133): drawn over each bar in `PeakColor`, falling as AIMP 5.40's do,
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
        let xmlOff = try spectrum(settings: "Peaks=27\r\nColor=255\r\nPeakColor=16777215\r\nDisablePeaks=True\r\n")
        XCTAssertNil(xmlOff.peakColor, "an XML layout's DisablePeaks=True draws no peak line either (Albedo, A133)")
        let unnamed = try spectrum(settings: "Peaks=27\r\nColor=255\r\n")
        XCTAssertEqual(unnamed.peakColor, .argb(0xFFFF_FFFF), "without PeakColor the lines are white")
    }

    /// A `SpectrumDisplay`'s `Source` as the markup reader takes it (7themes: `ssLeft` and `ssRight`).
    private func source(_ properties: String) throws -> AIMPControlClass.Spectrum.Source { try display(properties).source }

    private func display(_ properties: String) throws -> AIMPControlClass.Spectrum {
        let node = try AIMPTestProject.node(#"<control class="SpectrumDisplay" name="S"><properties>\#(properties)</properties></control>"#)
        let kind = AIMPControlClass(node, bindings: AIMPSkinBindings(node, names: .init()), resources: [:],
                                    dialect: AIMPSkinDialect(delphiColors: false, delphiFlatColors: true))
        guard case .spectrum(let spectrum) = kind else { throw AIMPSkinTestFixtures.Missing(name: "SpectrumDisplay") }
        return spectrum
    }

    /// `Orientation="asoBottom"` hangs the bars from the top of the display (ZiX v3.6's reflection); absent, they stand.
    func testABottomOrientationHangsTheBars() throws {
        XCTAssertTrue(try display(#"<property name="Orientation" value="asoBottom"/>"#).hangs)
        XCTAssertFalse(try display("").hangs)
    }

    func testSourceNamesOneChannelAndAbsentIsTheMix() throws {
        XCTAssertEqual(try source(#"<property name="Source" value="ssLeft"/>"#), .left)
        XCTAssertEqual(try source(#"<property name="Source" value="ssRight"/>"#), .right)
        XCTAssertEqual(try source(#"<property name="Source" value="ssBoth"/>"#), .mix, "any other value is the mix")
        XCTAssertEqual(try source(""), .mix, "absent is the mix")
    }

    /// Gauges ease per second, not per tick: after 1 s at 30 ticks or at 60 they stand at the same level.
    func testGaugeEasingAfterASecondIsTheSameAt30And60Ticks() {
        let id = AIMPSkinControl.ID(value: 3).peak(5)
        let fall = AIMPSkinPainter.peakFallStep(height: 45)
        func after(ticks: Int) -> Double {
            var gauges = AIMPSkinGauges()
            gauges.ease([id: .init(value: 1, up: 1, down: fall)], playing: true, clock: 0)
            for tick in 1...ticks {
                gauges.ease([id: .init(value: 0, up: 1, down: fall)], playing: true, clock: Double(tick) / Double(ticks))
            }
            return gauges.levels[id] ?? -1
        }
        XCTAssertEqual(after(ticks: 30), after(ticks: 60), accuracy: 1e-9)
        XCTAssertEqual(after(ticks: 60), 1 - 30 * fall, accuracy: 1e-9, "a second's fall, whatever the tick rate")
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

    /// A peak holds where its bar dropped for its hold, then falls a thirtieth at a time: with a 0.1 s hold, a
    /// bar that drops at 0 s is still at 1 at 0.033 s and falls a thirtieth at a time from 0.1 s, the hold's end.
    func testAPeakHoldsBeforeItFalls() {
        let id = AIMPSkinControl.ID(value: 3).peak(5)
        var gauges = AIMPSkinGauges()
        let fall = AIMPSkinPainter.peakFallStep(height: 45)
        gauges.ease([id: .init(value: 1, up: 1, down: fall, holdSeconds: 0.1)], playing: true, clock: 0)
        for frame in 1...4 {
            gauges.ease([id: .init(value: 0, up: 1, down: fall, holdSeconds: 0.1)], playing: true, clock: Double(frame) / 30)
            if frame == 1 { XCTAssertEqual(gauges.levels[id] ?? -1, 1, accuracy: 1e-9, "held at 0.033 s") }
        }
        XCTAssertEqual(gauges.levels[id] ?? -1, 1 - 2 * fall, accuracy: 1e-9, "two falls by 0.133 s, from the hold's end at 0.1 s")
    }

    /// The measured hold (A133) is under one thirtieth: a peak's first fall comes on the next tick.
    func testThePeakHoldIsUnderAThirtieth() {
        XCTAssertLessThan(AIMPSkinPainter.peakHold, 1.0 / 30)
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

    /// A `PeakLimits` picture's marker is its first lit run of rows (7themes: a clear row, two lit, a clear one),
    /// drawn over the bar's top at its height: 2 px thick, its bottom on the bar's top.
    func testThePeakMarkerIsTheFirstLitCell() throws {
        let width = 5, height = 7
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 1, blue: 1, alpha: 1))
        // Rows from the top: clear, lit, lit, clear, lit, lit, clear.
        for row in [1, 2, 4, 5] { context.fill(CGRect(x: 0, y: height - 1 - row, width: width, height: 1)) }
        let cell = try XCTUnwrap(AIMPSkinPainter.peakCell(try XCTUnwrap(context.makeImage())))
        XCTAssertEqual(cell.width, width)
        XCTAssertEqual(cell.height, 2)
        let rect = CGRect(x: 0, y: 0, width: 19, height: 10)
        let spec = AIMPControlClass.Spectrum(columns: 4, indent: 1, color: nil, peakColumns: nil, peakSegment: 1, peakColor: .argb(0xFFFF_FFFF))
        let bar = AIMPSkinPainter.columnRect(1, of: spec, level: 0.5, in: rect, width: 4, lit: false)
        XCTAssertEqual(AIMPSkinPainter.peakLine(over: bar, hangs: false, within: rect, thickness: 2), CGRect(x: 5, y: 3, width: 4, height: 2))
    }

    /// A `PeakLimits` picture lit from top to bottom is the whole display, not a marker (ZiX v3.6: 300 x 40): taken
    /// for one, its peak line was the display's height and every bar stood full.
    func testASolidPeakPictureIsNoMarker() throws {
        func cell(lit rows: Range<Int>) throws -> CGImage? {
            let context = try XCTUnwrap(CGContext(data: nil, width: 5, height: 40, bitsPerComponent: 8, bytesPerRow: 20,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 40 - rows.upperBound, width: 5, height: rows.count))
            return AIMPSkinPainter.peakCell(try XCTUnwrap(context.makeImage()))
        }
        XCTAssertNil(try cell(lit: 0..<40))
        XCTAssertNil(try cell(lit: 0..<39), "a clear last row does not make it a ladder (Tristania_AIO)")
    }

    /// ZiX v3.6's deck, every band a quarter up its 40-px display: the display's upper half stays unlit, as in AIMP 5.40.
    func testZiXBarsStandAtTheirLevel() throws {
        let skin = try AIMPCorpusSkin.load("ZiX v3.6.acs3")
        func upperHalf(level: Double) throws -> Data {
            var host = AIMPSkinHostState()
            host.player.playState = .playing
            let bands = [Double](repeating: level, count: AIMPSkinAnalyzer.bandCount)
            host.feedback.spectra = .init(mix: bands, left: bands, right: bands)
            let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 441, height: 465), host: host)?.image)
            let scale = image.width / 441
            // `Spectrum1_1` is at 149,117, 300 x 40.
            let part = try XCTUnwrap(image.cropping(to: CGRect(x: 149 * scale, y: 117 * scale, width: 280 * scale, height: 20 * scale)))
            return try XCTUnwrap(NSBitmapImageRep(cgImage: part).representation(using: .png, properties: [:]))
        }
        XCTAssertEqual(try upperHalf(level: 0.25), try upperHalf(level: 0))
        XCTAssertNotEqual(try upperHalf(level: 1), try upperHalf(level: 0), "a full bar does reach it")
    }
}
