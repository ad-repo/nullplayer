import AppKit
import XCTest
@testable import NullPlayer

/// Web Player v1.00 (#932): its window's width, its mode lamps, and its cover art, as AIMP 5.40
/// shows them under Wine.
final class AIMPSkinWebPlayerTests: XCTestCase {
    // MARK: - Width

    /// Pictures side by side under the one item that only wraps the window are as wide as all of
    /// them: Web Player's `liMain` holds a 304-px volume panel, a 1017-px face and a 310-px menu
    /// panel, which AIMP 5.40 opens at 1631. The face alone, grown to the panels' minimums, was 1321.
    func testPicturesSideBySideUnderAWrapperOpenAsWideAsAllOfThem() throws {
        let skin = try Self.wrapped(wrapperTexture: nil)
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 350, height: 100))
    }

    /// A wrapper with a picture of its own is sized by that picture, as before.
    func testAWrapperWithAPictureKeepsIt() throws {
        let skin = try Self.wrapped(wrapperTexture: "Back")
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 400, height: 120))
    }

    /// An item holding the row beside a bottom panel adds them up as docked: the row's pictures side
    /// by side over the panel's 40-px minimum (ad-repo/nullplayer#948, AIMP 5.40 on W8 Light's
    /// variants).
    func testPicturesSideBySideBesideAnotherPartAddUp() throws {
        let skin = try Self.wrapped(wrapperTexture: nil, besidePanel: true)
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 350, height: 140))
    }

    /// A wrapper inside a wrapper still only wraps the window.
    func testAWrapperInAWrapperIsStillTheTop() throws {
        let skin = try Self.wrapped(wrapperTexture: nil, extraLevel: true)
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 350, height: 100))
    }

    // MARK: - Lamps

    /// A switch bound only to an action's `State` (Web Player's SHUFFLE lamp) shows its lit run while
    /// the action is on, and takes no click: AIMP 5.40 lights it as the Shuffle key turns shuffle
    /// on, and a click on the lamp does nothing.
    @MainActor func testASwitchBoundOnlyToAnActionsStateShowsItAndTakesNoClick() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="Switch" name="Lamp"><properties><property name="Bindings">
            <link Source="acPlayerShuffle" SourcePin="State" TargetPin="State"/></property>
            <property name="Skin" value="Lamp"/><property name="PlaceInfo" margins="0,0,0,0" Size="20,10"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Lamp.img", AIMPTestProject.picture(20, 60, frames: 6))])
        func look(shuffle: Bool) throws -> (frame: Int?, targets: Int) {
            var host = AIMPSkinHostState()
            host.player.shuffle = shuffle
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init()))
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
            let control = try XCTUnwrap(tree.root.items.lazy.compactMap { $0.controls.first { $0.control.name == "Lamp" } }.first
                ?? tree.root.controls.first { $0.control.name == "Lamp" })
            guard case .key(_, let frame, _, _, _) = control.look else { return (nil, control.targets.count) }
            return (frame, control.targets.count)
        }
        XCTAssertEqual(try look(shuffle: false).frame, 0, "off: the off run")
        XCTAssertEqual(try look(shuffle: true).frame, 3, "on: the lit run")
        XCTAssertEqual(try look(shuffle: true).targets, 0, "a lamp takes no click")
    }

    /// A click-less switch whose `State` is past its picture's runs (a 7-frame strip: two runs of
    /// three and a hit mask, state 2) stays on its first frame rather than drawing its mask.
    @MainActor func testAClicklessSwitchPastItsRunsStaysOff() throws {
        XCTAssertEqual(try Self.lampFrame(frames: 7, state: 2), 0)
        XCTAssertEqual(try Self.lampFrame(frames: 7, state: 1), 3)
    }

    /// A click-less switch with a fixed `Frame` keeps it, whatever its `State`.
    @MainActor func testAClicklessSwitchWithAFixedFrameKeepsIt() throws {
        XCTAssertEqual(try Self.lampFrame(frames: 6, state: 1, fixed: 2), 2)
    }

    /// A companion window's on-top key, bound to its form's `StayOnTop`, is off: NullPlayer keeps
    /// no companion on top and AIMP starts with none (it read as the form's `Visibility`, lit).
    @MainActor func testACompanionsStayOnTopReadsOff() throws {
        let skin = try AIMPCorpusSkin.load("Web Player v1.00.acs4")
        let flow = AIMPSkinDataflow(skin: skin, host: .init(), state: .init())
        XCTAssertEqual(flow.value("PlaylistWin", "StayOnTop"), 0)
        var host = AIMPSkinHostState()
        host.player.stayOnTop = true
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: .init()).value(AIMPFormRole.mainForm, "StayOnTop"), 1)
    }

    // MARK: - Cover art

    /// `MaskMode` 1 makes the mask frame only shape the art (Web Player's CD case is gone once a
    /// cover shows); without it frame 0 is drawn over the art (SL-1200's label ring).
    @MainActor func testMaskModeOneMarksTheCoverMaskOnly() throws {
        func cover(_ skinAttributes: String, resource: String = "") throws -> AIMPControlClass.Cover? {
            let skin = try AIMPSkinScriptTests.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,100"/></properties>
              <controls><control class="CoverArtDisplay" name="Cover"><properties>
                <property name="Skin" \(skinAttributes) value="CoverSkin"/><property name="PlaceInfo" margins="0,0,0,0" Size="50,50"/></properties></control></controls>
            </item></items></layout>
            """, files: [("CoverSkin.img", AIMPTestProject.picture(100, 50, frames: 2))], schema: resource.isEmpty ? "" : """
            <properties><resources><item><property name="ID" value="CoverSkin"/>
              <property name="Resource" \(resource)/></item></resources></properties>
            """)
            let control = skin.index.form(nil)?.items.first?.controls.first
            guard case .coverArt(let cover)? = control?.kind else { return nil }
            return cover
        }
        XCTAssertEqual(try cover(#"MaskFrame="1" MaskMode="1""#)?.maskOnly, true)
        XCTAssertEqual(try cover(#"MaskFrame="1""#)?.maskOnly, false)
        XCTAssertEqual(try cover(#"MaskFrame="1" MaskMode="0""#)?.maskOnly, false)
        XCTAssertEqual(try cover(#"MaskFrame="1" MaskMode="tmmApplyToContent""#)?.maskOnly, true, "by name")
        XCTAssertEqual(try cover(#"MaskFrame="1" MaskMode="TMMAPPLYTOCONTENT""#)?.maskOnly, true, "a name in any case")
        XCTAssertEqual(try cover(#"MaskFrame="1" MaskMode="tmmApplyToAll""#)?.maskOnly, false)
        // Given by the texture's resource, as `MaskFrame` may be (`AIMPSkinResource.Entry.maskMode`).
        XCTAssertEqual(try cover(#"MaskFrame="1""#, resource: #"MaskMode="1""#)?.maskOnly, true, "from its resource")
        XCTAssertEqual(try cover(#"MaskFrame="1" MaskMode="0""#, resource: #"MaskMode="1""#)?.maskOnly, false, "its own first")
    }

    // MARK: - Running line

    /// A running line with no `Template` shows AIMP 5.40's own running-line template, as Web
    /// Player's title line does in AIMP: ".:: 2:38 :: Sample Artist - Sample Track 1 :: MP3 ::
    /// 22 kHz, 32 kbps, 614.13 KB ::.", the sample track's own.
    func testARunningLineShowsAIMPsOwnTemplate() {
        var host = AIMPSkinHostState()
        host.player.artist = "Sample Artist"
        host.player.title = "Sample Track 1"
        host.player.durationSeconds = 158
        host.player.fileType = "MP3"
        host.player.sampleRate = 22_050
        host.player.bitrate = 32
        host.player.fileSize = 628_869
        XCTAssertEqual(AIMPSkinTemplate.format(AIMPSkinControl.Text.defaultRunning, host: host),
                       ".:: 2:38 :: Sample Artist - Sample Track 1 :: MP3 :: 22 kHz, 32 kbps, 614.13 KB ::.")
    }

    /// `%Case`: its first argument that is not empty (no chapter, so the title).
    func testCaseTakesItsFirstArgumentNotEmpty() {
        let host = AIMPSkinHostState()
        XCTAssertEqual(AIMPSkinTemplate.format("%Case(,b,c)", host: host), "b")
        XCTAssertEqual(AIMPSkinTemplate.format("%Case(a,b)", host: host), "a")
        XCTAssertEqual(AIMPSkinTemplate.format("%Case(, ,)", host: host), "")
        XCTAssertEqual(AIMPSkinTemplate.format("%Case(%Chapter,x)", host: host), "x", "NullPlayer plays no chapters")
    }

    /// A running line's passes are a box apart where it fits (AIMP loops Web Player's line through
    /// its box), its width and a gap apart where it does not.
    func testARunningLineLoopsWhetherItFitsOrNot() {
        XCTAssertEqual(AIMPSkinCanvas.lap(width: 630, room: 1_017), 1_017)
        XCTAssertEqual(AIMPSkinCanvas.lap(width: 1_200, room: 1_017), 1_240)
        XCTAssertNil(AIMPSkinCanvas.lap(width: 0, room: 1_017), "nothing to scroll")
        XCTAssertNil(AIMPSkinCanvas.lap(width: 630, room: 0))
    }

    /// AIMP's own template shows nothing while stopped, a track loaded or not, and runs on while
    /// paused (AIMP 5.40, Web Player's title line); one given its own `Template` keeps it.
    @MainActor func testAIMPsRunningLineIsEmptyWhileStopped() throws {
        func line(_ template: String?, _ state: AIMPSkinPlayerSnapshot.PlayState) throws -> String {
            let given = template.map { #"<property name="Template" value="\#($0)"/>"# } ?? ""
            let skin = try AIMPSkinScriptTests.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="300,30"/></properties>
              <controls><control class="RunningLine" name="Line"><properties>\(given)
                <property name="PlaceInfo" margins="0,0,0,0" Size="300,30"/></properties></control></controls>
            </item></items></layout>
            """)
            var host = AIMPSkinHostState()
            host.player.title = "Song"
            host.player.artist = "Band"
            host.player.playState = state
            let control = try XCTUnwrap(skin.index.form(nil)?.items.first?.controls.first)
            return AIMPSkinDataflow(skin: skin, host: host, state: .init()).runningText(control)
        }
        XCTAssertEqual(try line(nil, .stopped), "")
        XCTAssertEqual(try line(nil, .paused), ".::  :: Band - Song ::  :: , ,  ::.")
        XCTAssertEqual(try line("%T", .stopped), "Song", "its own template")
    }

    @MainActor func testWebPlayersTitleLineIsAIMPsRunningLine() throws {
        let skin = try AIMPCorpusSkin.load("Web Player v1.00.acs4")
        let line = skin.index.form(nil).flatMap { Self.control(named: "RunningLine", in: $0.items) }
        XCTAssertEqual(try XCTUnwrap(line).text.running, AIMPSkinControl.Text.defaultRunning)
    }

    private static func control(named name: String, in items: [AIMPSkinItem]) -> AIMPSkinControl? {
        for item in items {
            if let found = item.controls.first(where: { $0.name == name }) ?? control(named: name, in: item.items) { return found }
        }
        return nil
    }

    // MARK: - The skin itself

    /// Web Player v1.00 opens at 1631x331, as AIMP 5.40 does.
    func testWebPlayerOpensAtAIMPsSize() throws {
        let skin = try AIMPCorpusSkin.load("Web Player v1.00.acs4")
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), CGSize(width: 1631, height: 331))
    }

    /// Its artwork replaces the CD case: the middle of the cover box is the art's colour.
    func testWebPlayersCoverArtIsNotUnderItsNoCoverPicture() throws {
        let skin = try AIMPCorpusSkin.load("Web Player v1.00.acs4")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        var host = AIMPSkinHostState(player: .probe)
        host.player.coverArt = Self.solidRed
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: host))
        // The cover box is 177 px at 335,35; its middle is the CD case's hub without art.
        let rgba = try XCTUnwrap(Self.pixel(frame.image, x: 335 + 88, y: 35 + 88))
        XCTAssertGreaterThan(rgba[0], 200, "red art")
        XCTAssertLessThan(rgba[1], 60, "red art")
    }

    /// Over the art: frame 0 without `MaskMode` (SL-1200's label ring in AIMP 5.40), nothing with
    /// `MaskMode` 1 (Web Player's CD case is gone). Frame 0 here is solid, the mask (frame 1) whole.
    @MainActor func testFrameZeroGoesOverTheArtUnlessTheMaskOnlyShapesIt() throws {
        func middle(_ skinAttributes: String) throws -> [UInt8]? {
            let skin = try AIMPSkinScriptTests.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,100"/></properties>
              <controls><control class="CoverArtDisplay" name="Cover"><properties>
                <property name="Skin" \(skinAttributes) value="CoverSkin"/><property name="PlaceInfo" margins="0,0,0,0" Size="100,100"/></properties></control></controls>
            </item></items></layout>
            """, files: [("CoverSkin.img", AIMPTestProject.picture(100, 200, frames: 2))])
            var host = AIMPSkinHostState(player: .probe)
            host.player.coverArt = Self.solidRed
            let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 100), host: host)).image
            return Self.pixel(image, x: 50, y: 50)
        }
        let over = try XCTUnwrap(middle(#"MaskFrame="1""#))
        XCTAssertFalse(over[0] > 200 && over[1] < 60, "frame 0 over the art")
        let shaped = try XCTUnwrap(middle(#"MaskFrame="1" MaskMode="1""#))
        XCTAssertTrue(shaped[0] > 200 && shaped[1] < 60, "the art alone")
    }

    /// Without artwork, frame 0 is the "no cover" picture even where it is also the mask (Unminable's
    /// glyph in AIMP 5.40), and the `CoverFrame` goes over it (WMP9's gloss over its note). Frame 0
    /// is white on its left half, frame 1 on its right.
    @MainActor func testWithoutArtFrameZeroShowsUnderTheCoverFrame() throws {
        func halves(_ skinAttributes: String) throws -> [UInt8?] {
            let skin = try AIMPSkinScriptTests.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,100"/></properties>
              <controls><control class="CoverArtDisplay" name="Cover"><properties>
                <property name="Skin" \(skinAttributes) value="CoverSkin"/><property name="PlaceInfo" margins="0,0,0,0" Size="100,100"/></properties></control></controls>
            </item></items></layout>
            """, files: [("CoverSkin.img", AIMPTestProject.picture(100, 200, frames: 2) { frame, x, _ in (x < 50) == (frame == 0) })])
            let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 100), host: AIMPSkinHostState(player: .probe))).image
            return [Self.pixel(image, x: 25, y: 50)?[3], Self.pixel(image, x: 75, y: 50)?[3]]
        }
        XCTAssertEqual(try halves(#"MaskFrame="0""#), [255, 0], "frame 0 alone")
        XCTAssertEqual(try halves(#"MaskFrame="0" CoverFrame="1""#), [255, 255], "frame 1 over it")
    }

    // MARK: - Helpers
    /// The frame a click-less `Switch` lamp, bound only to `acPlayerShuffle`'s `State` (a script
    /// variable here, for any value), shows with `frames` frames and `State` `state`.
    @MainActor private static func lampFrame(frames: Int, state: Int, fixed: Int? = nil) throws -> Int? {
        let frame = fixed.map { #"<property name="Frame" value="\#($0)"/>"# } ?? ""
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="Switch" name="Lamp"><properties><property name="Bindings">
            <link Source="Given" SourcePin="Value" TargetPin="State" Expression="\(state)"/></property>\(frame)
            <property name="Skin" value="Lamp"/><property name="PlaceInfo" margins="0,0,0,0" Size="20,10"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Lamp.img", AIMPTestProject.picture(20, 10 * frames, frames: frames))])
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
        let control = try XCTUnwrap(tree.root.items.lazy.compactMap { $0.controls.first { $0.control.name == "Lamp" } }.first
            ?? tree.root.controls.first { $0.control.name == "Lamp" })
        guard case .key(_, let shown, _, _, _) = control.look else { return nil }
        return shown
    }


    /// A window whose root holds one item, `Wrap` (`laClient`), around a 70-px left picture, a
    /// 200-px client picture and an 80-px right picture, each 100 px tall. `extraLevel` puts another
    /// picture-less item between `Wrap` and the row; `besidePanel` does too, with a 40-px bottom panel
    /// (a `SizeMinimal` only) beside it in `Wrap`.
    private static func wrapped(wrapperTexture: String?, extraLevel: Bool = false, besidePanel: Bool = false) throws -> AIMPSkin {
        let texture = wrapperTexture.map { #"<property name="Texture" value="\#($0)"/>"# } ?? ""
        let row = """
          <item class="LayoutContainer" name="Left"><properties><property name="Alignment" value="laLeft"/><property name="Texture" value="L"/></properties></item>
          <item class="LayoutContainer" name="Face"><properties><property name="Alignment" value="laClient"/><property name="Texture" value="F"/></properties></item>
          <item class="LayoutContainer" name="Right"><properties><property name="Alignment" value="laRight"/><property name="Texture" value="R"/></properties></item>
        """
        let nested = #"<item class="LayoutContainer" name="Inner"><properties><property name="Alignment" value="laClient"/></properties><items>\#(row)</items></item>"#
        let panel = #"<item class="LayoutContainer" name="Panel"><properties><property name="Alignment" value="laBottom"/><property name="SizeMinimal" value="100,40"/></properties></item>"#
        let inner = besidePanel ? nested + panel : extraLevel ? nested : row
        let main = """
        <layout><items>
          <item class="LayoutContainer" name="Wrap"><properties><property name="Alignment" value="laClient"/>\(texture)</properties><items>\(inner)</items></item>
        </items></layout>
        """
        let schema = #"<schema><forms><form name="AIMPMainForm"/></forms></schema>"#
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                         ("L.img", AIMPTestProject.picture(70, 100)), ("F.img", AIMPTestProject.picture(200, 100)),
                                         ("R.img", AIMPTestProject.picture(80, 100)), ("Back.img", AIMPTestProject.picture(400, 120))])
    }

    private static let solidRed: CGImage = {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }()

    private static func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8]? {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let color = rep.colorAt(x: x * rep.pixelsWide / image.width, y: y * rep.pixelsHigh / image.height)?
            .usingColorSpace(.sRGB) else { return nil }
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map { UInt8(($0 * 255).rounded()) }
    }
}
