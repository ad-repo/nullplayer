import AppKit
import XCTest
@testable import NullPlayer

/// The Classic spectrum's background and colours. Expected rows measured in Winamp 5.9.2 on Windows, with a skin whose
/// 24 `viscolor.txt` lines all differ.
final class ClassicSpectrumTests: XCTestCase {
    private typealias Main = SkinElements.Visualization
    private typealias Strip = SkinElements.Windowshade.Main

    private static let lines: [[Int]] = (0..<24).map { [10 * $0 + 10, 255 - 10 * $0, 40 + $0 % 5 * 40] }

    private func skin(_ lines: [[Int]] = lines) -> Skin {
        Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
             shufrep: nil, text: nil, titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil,
             pledit: nil, gen: nil, genFont: nil, libraryWindow: nil, nullPlayerLogo: nil, playlistColors: .default,
             visColors: lines.map { NSColor(red: CGFloat($0[0]) / 255, green: CGFloat($0[1]) / 255, blue: CGFloat($0[2]) / 255, alpha: 1) },
             regions: nil, cursors: [:])
    }

    /// The `viscolor.txt` line at each device pixel of `area`, row by row from the top, -1 for any other colour.
    private func drawn(_ area: NSRect, scale: CGFloat = 1, _ draw: (SkinRenderer, CGContext) -> Void) throws -> [[Int]] {
        let width = Int(275 * scale), height = Int(116 * scale)
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw(SkinRenderer(skin: skin()), context)
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // Whole device pixels inside the area: its own edge may fall within one.
        let inner = CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
        return (Int(inner.minY.rounded(.up))..<Int(inner.maxY.rounded(.down))).map { y in
            (Int(inner.minX.rounded(.up))..<Int(inner.maxX.rounded(.down))).map { x in
                let pixel = (0..<3).map { Int(bytes[(y * width + x) * 4 + $0]) }
                return Self.lines.firstIndex(of: pixel) ?? -1
            }
        }
    }

    func testTheBackgroundHidesTheArtwork() throws {
        let rows = try drawn(Main.displayArea) { $0.drawSpectrumAnalyzer(levels: [], in: $1) }
        XCTAssertEqual(rows, (0..<16).map { y in (0..<76).map { x in y % 2 == 1 && x % 2 == 0 ? 1 : 0 } })
    }

    func testEachRowOfABarHasItsOwnLine() throws {
        let rows = try drawn(Main.displayArea) { $0.drawSpectrumAnalyzer(levels: Array(repeating: 1, count: 75), in: $1) }
        XCTAssertEqual(rows.map { $0[0] }, [2, 2, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15])
        for row in rows {
            XCTAssertEqual(row.prefix(4), [row[0], row[0], row[0], 0], "three pixels wide, and the background between")
        }
    }

    func testALevelBelowZeroIsAnEmptyBar() throws {
        let empty = try drawn(Main.displayArea) { $0.drawSpectrumAnalyzer(levels: [], in: $1) }
        XCTAssertEqual(try drawn(Main.displayArea) { $0.drawSpectrumAnalyzer(levels: Array(repeating: -1, count: 75), in: $1) }, empty)
    }

    /// #1397: dark lines between the rows of a bar wherever the UI Size put them inside a device pixel.
    func testNothingShowsBetweenTheRowsOfABar() throws {
        for scale in [1.25, 1.24, 1.5625, 1.875, 2.5, 3] as [CGFloat] {
            let rows = try drawn(Main.displayArea, scale: scale) { $0.drawSpectrumAnalyzer(levels: Array(repeating: 1, count: 75), in: $1) }
            XCTAssertFalse(rows.joined().contains(-1), "a blended colour at \(scale)")
            XCTAssertEqual(rows.map { $0[1] }, rows.map { $0[1] }.sorted(), "at \(scale)")
            // The last line may be only in the device pixel the area ends in.
            XCTAssertTrue(Set(rows.map { $0[1] }).isSuperset(of: 2...14), "at \(scale)")
        }
    }

    func testTheStripHasABackgroundWithoutDots() throws {
        func strip(_ levels: [Float]?) throws -> [[Int]] {
            try drawn(Strip.visualization) { $0.drawWindowshade(.main, state: .init(levels: levels), width: 275, in: $1) }
        }
        XCTAssertEqual(try strip([]), Array(repeating: Array(repeating: 0, count: 38), count: 5))
        XCTAssertEqual(try strip(Array(repeating: 1, count: 75)).map { Array($0.prefix(3)) },
                       [5, 8, 11, 14, 17].map { [$0, 0, $0] })
        XCTAssertEqual(try strip(nil), Array(repeating: Array(repeating: -1, count: 38), count: 5), "stopped, the art shows")
    }

    // MARK: - viscolor.txt

    private func loaded(_ viscolor: Data?) throws -> [[Int]] {
        var entries = [WMPTestArchiveEntry("readme.txt", data: Data("skin".utf8))]
        if let viscolor { entries.append(WMPTestArchiveEntry("viscolor.txt", data: viscolor)) }
        let url = try WMPSkinTestSupport.makeArchive(entries, filename: "Spectrum.wsz")
        return try SkinLoader.shared.load(from: url).visColors.map {
            [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Int(($0 * 255).rounded()) }
        }
    }

    /// MooAmp's lines have a tab before the comment: the blue was lost, and a number in the comment took its place.
    func testACommentIsNoPartOfTheColour() throws {
        let ends = ["\t// 0 = Background 1", "  // 1", ",", "// 3", "", "\t\t// 22 = Dark"]
        let text = "// 24 colours\r\n\r\n" + Self.lines.enumerated().map { "\($1[0]),\($1[1]), \($1[2])" + ends[$0 % ends.count] }.joined(separator: "\r\n")
        XCTAssertEqual(try loaded(Data(text.utf8)), Self.lines)
        XCTAssertEqual(try loaded(XCTUnwrap(("// Größe\r\n" + text).data(using: .isoLatin1))), Self.lines, "not UTF-8")
    }

    func testMissingLinesAreWinamps() throws {
        let winamps = try loaded(nil)
        XCTAssertEqual(winamps.count, 24)
        XCTAssertEqual([winamps[1], winamps[3], winamps[15], winamps[23]], [[24, 24, 41], [206, 41, 16], [49, 156, 8], [150, 150, 150]])
        XCTAssertEqual(try loaded(Data("1,2,3\n4,5,6".utf8)), [[1, 2, 3], [4, 5, 6]] + winamps.dropFirst(2))
    }

    /// The peaks' colour is the 24th line, also in the skins whose file goes on after it.
    func testLinesAfterThe24thAreIgnored() throws {
        let text = (Self.lines + [[1, 2, 3]]).map { "\($0[0]),\($0[1]),\($0[2])" }.joined(separator: "\n")
        XCTAssertEqual(try loaded(Data(text.utf8)), Self.lines)
    }

    // MARK: - Window

    @MainActor
    func testStoppedOrOffTheArtworkShows() throws {
        let engine = WindowManager.shared.audioEngine, defaults = UserDefaults.standard, key = MainWindowVisMode.classicDefaultsKey
        try XCTSkipIf(engine.state != .stopped, "another test plays")
        let saved = defaults.object(forKey: key)
        defer {
            engine.state = .stopped
            defaults.set(saved, forKey: key)
        }
        func shown(_ mode: MainWindowVisMode, _ state: PlaybackState) -> [Float]? {
            defaults.set(mode.rawValue, forKey: key)
            let view = MainWindowView(frame: NSRect(x: 0, y: 0, width: 275, height: 116))
            engine.state = state
            // After the state: a last frame can come in once it has stopped.
            view.holdSpectrum(Array(repeating: 0.5, count: 75))
            return view.shownSpectrumLevels
        }
        XCTAssertNil(shown(.spectrum, .stopped))
        XCTAssertNotNil(shown(.spectrum, .paused))
        XCTAssertNotNil(shown(.cava, .paused))
        XCTAssertNil(shown(.none, .paused))
    }

    // MARK: - The Spectrum Analyzer and Cava

    func testTheBarColoursRunFromTheBottomUp() {
        func rgb(_ color: NSColor) -> [Int] { [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) } }
        XCTAssertEqual(skin().spectrumBarColors.map(rgb), Self.lines[2...17].reversed())
        XCTAssertEqual(skin([]).spectrumBarColors, [])
        XCTAssertEqual(skin().spectrumPeakColor.map(rgb), Self.lines[23])

        let palette = SpectrumAnalyzerView.shaderPalette([.black, .white], peak: NSColor(red: 1, green: 0, blue: 0, alpha: 1))
        for (step, green) in palette.map(\.y).dropLast().enumerated() { XCTAssertEqual(green, Float(step) / 23, accuracy: 0.001) }
        XCTAssertEqual(palette.last, SIMD4(1, 0, 0, 1))
        let ramp = (0..<24).map { NSColor(red: CGFloat($0) / 23, green: 0, blue: 0, alpha: 1) }
        XCTAssertEqual(SpectrumAnalyzerView.shaderPalette(ramp, peak: nil).dropLast().map(\.x), (0..<24).map { Float(CGFloat($0) / 23) }, "24 stay as they are")
        XCTAssertEqual(SpectrumAnalyzerView.shaderPalette([.black, .white], peak: nil).last, SIMD4(1, 1, 1, 1))
        XCTAssertEqual(SpectrumAnalyzerView.shaderPalette([], peak: nil).count, 25)
    }

    /// Its file ran the other way: navy at the top of a loud bar, nearly lost on the black.
    func testTheBundledSkinsBarsBrightenUpwards() throws {
        let url = try XCTUnwrap(BundleHelper.url(forResource: "NullPlayer-Silver", withExtension: "wsz", subdirectory: "Resources/Skins"))
        let brightness = try SkinLoader.shared.load(from: url).spectrumBarColors.map { $0.redComponent + $0.greenComponent + $0.blueComponent }
        XCTAssertEqual(brightness.count, 16)
        XCTAssertEqual(brightness, brightness.sorted())
    }
}
