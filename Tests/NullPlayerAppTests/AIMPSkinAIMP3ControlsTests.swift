import XCTest
@testable import NullPlayer

/// AIMP 3.0 controls drawn as AIMP draws them: the playlist scroll bar's arrow keys (aero_style,
/// ad-repo/nullplayer#1051), a running line's second frame over its text (220V AIO, #1049), and a
/// masked spectrum whose own picture draws nothing (aero_style's foot, #1051).
final class AIMPSkinAIMP3ControlsTests: XCTestCase {
    /// The laid-out control `name` of `skin` at the fixture deck's size.
    private static func placed(_ name: String, in skin: AIMPSkin, host: AIMPSkinHostState = .init()) throws -> AIMPSkinLayout.Control {
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 40, height: 80)))
        func find(_ item: AIMPSkinLayout.Item) -> AIMPSkinLayout.Control? {
            item.controls.first { $0.control.name == name } ?? item.items.lazy.compactMap(find).first
        }
        return try XCTUnwrap(find(tree.root), "no \(name)")
    }

    private static func scrollSkin(sectioned: Bool = false) throws -> AIMPSkin {
        try AIMPSkinTestFixtures.skin(pictureSizes: ["PlaylistScroll": (8, 30), "PlaylistScroll_up": (32, 8), "PlaylistScroll_down": (32, 8)],
                                      pictureSettings: sectioned ? "[PlaylistScroll_up]\r\nSkinFrames=1\r\n" : "")
    }

    /// The arrow keys stand at the bar's ends, the `_down` picture (aero_style's ▲) at the top, as
    /// AIMP 5.40 draws them; the thumb's target runs between them, and each key scrolls a row.
    func testTheScrollBarsArrowKeysStandAtItsEnds() throws {
        let skin = try Self.scrollSkin()
        guard case .control(let bar)? = skin.index.byName["PlaylistScroll"],
              case .playlistScrollBar(_, let arrows) = bar.kind else { return XCTFail("no playlist scroll bar") }
        XCTAssertEqual(arrows, .aimp3)
        XCTAssertEqual(arrows?.top, "PlaylistScroll_down", "the `_down` picture stands at the top")
        let placed = try Self.placed("PlaylistScroll", in: skin)
        let rect = placed.rect
        let kinds = placed.targets.map { ($0.kind, $0.rect) }
        guard kinds.count == 3, case .playlistScroll = kinds[0].0, case .playlistStep(-1, _) = kinds[1].0,
              case .playlistStep(1, _) = kinds[2].0 else { return XCTFail("targets \(kinds)") }
        XCTAssertEqual(kinds[1].1, CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 8), "the top key, its picture's height")
        XCTAssertEqual(kinds[2].1, CGRect(x: rect.minX, y: rect.maxY - 8, width: rect.width, height: 8))
        XCTAssertEqual(kinds[0].1, rect.insetBy(dx: 0, dy: 8), "the thumb's track between them")
    }

    /// A scroll arrow's picture is four states across where its section does not say (aero_style's
    /// 70x17 strip shows one 17-px arrow in AIMP 5.40); a section's own `SkinFrames` stands.
    func testAScrollArrowIsFourFramesUnlessItsSectionSays() throws {
        XCTAssertEqual(try Self.scrollSkin().images["playlistscroll_up.img"]?.frameCount, 4)
        XCTAssertEqual(try Self.scrollSkin(sectioned: true).images["playlistscroll_up.img"]?.frameCount, 1)
    }

    /// A running line's second frame lies over its text (220V AIO's `Infobar` fades the line out
    /// before its lamp); one with a single frame has no cover (CMD's), or its background would hide the text.
    func testARunningLinesSecondFrameCoversItsText() throws {
        func cover(frames: Int) throws -> Int? {
            let skin = try AIMPSkinTestFixtures.skin(objects: [("Infobar", nil)], objectSettings: "SkinFrames=\(frames)\r\nSkinLayout=1\r\n",
                                                     pictureSizes: ["Infobar": (8, 8 * frames)])
            return try Self.placed("Infobar", in: skin).cover
        }
        XCTAssertEqual(try cover(frames: 2), 1)
        XCTAssertNil(try cover(frames: 1))
    }

    /// A running line is hit over its whole rect, whatever its picture's frames: a fifth frame is
    /// not a button's hit mask (the click opens File Info wherever it lands on the line).
    func testARunningLineWithFiveFramesIsHitWholly() throws {
        let skin = try AIMPSkinTestFixtures.skin(objects: [("Infobar", nil)], objectSettings: "SkinFrames=5\r\nSkinLayout=1\r\n",
                                                 pictureSizes: ["Infobar": (8, 8 * 5)])
        let target = try XCTUnwrap(Self.placed("Infobar", in: skin).targets.first)
        XCTAssertNil(target.mask, "the running line's fifth frame is no hit mask")
    }

    /// A masked spectrum (`SkinHitTestMask=1`) whose picture is all key colour draws its bars from
    /// `<name>Peaks`, as AIMP draws aero_style's; one whose picture draws is its own bars (GREEX). The
    /// picture is judged as the bars are drawn, not as the skin loads.
    func testAMaskedSpectrumWhosePictureDrawsNothingLightsItsPeaksPicture() throws {
        /// The picture the bars reveal, by name, with `keyed` pictures all key colour. `lit` ends on the
        /// last picture it returns, so that is the one selected.
        func selected(keyed: Set<String>) throws -> String? {
            let skin = try AIMPSkinTestFixtures.skin(objects: [("Bars", "ClassSpectrum")], objectSettings: "Peaks=8\r\nSkinHitTestMask=1\r\n",
                                                     pictures: ["BarsPeaks"], keyColoured: keyed)
            guard case .control(let control)? = skin.index.byName["Bars"], case .spectrum(let spectrum) = control.kind else {
                throw AIMPSkinTestFixtures.Missing(name: "Bars")
            }
            XCTAssertEqual(spectrum.peakColumns, "Bars")
            XCTAssertEqual(spectrum.blankFallback, "BarsPeaks")
            var selected: String?
            _ = spectrum.lit { name in
                guard let name, let image = skin.images[name.lowercased() + ".img"] else { return nil }
                selected = name
                return image
            }
            return selected
        }
        XCTAssertEqual(try selected(keyed: ["Bars"]), "BarsPeaks", "its own picture draws nothing: `BarsPeaks`")
        XCTAssertEqual(try selected(keyed: ["BarsPeaks"]), "Bars", "its own picture draws: itself, not the blank `BarsPeaks`")
        XCTAssertEqual(try selected(keyed: ["Bars", "BarsPeaks"]), "BarsPeaks",
                       "both blank: the fallback, as the rule says; both draw nothing, so nothing shows either way")
    }
}
