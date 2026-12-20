import XCTest
@testable import NullPlayer

/// NullPlayer's own windows beside an AIMP skin wear the skin's list colours (`AIMPSkinPalette`), as
/// Sonique's and Audion's wear theirs: the playlist's first, the library's where it names none, AIMP
/// mode's neutral grey where neither does.
final class AIMPSkinPaletteTests: XCTestCase {
    private func skin(_ controls: String) throws -> AIMPSkin {
        try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", Data("""
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="200,200"/></properties>
              <controls>\(controls)</controls>
            </item></items></layout>
            """.utf8)),
            ("ListPicture.img", AIMPTestProject.picture(8, 8)),
        ]))
    }

    private func playlist(background: String, picture: Bool = false) -> String {
        """
        <control class="Playlist" name="List" link="Playlist"><properties>
          <property name="PlaceInfo" margins="0,0,0,0" Size="200,200"/>
          <property name="Resources">
            <property name="BackgroundColor" value="\(background)"/>\(picture ? #"<property name="Background" value="ListPicture"/>"# : "")
            <property name="ItemBackgroundColors"><property name="Selected" value="-65536"/></property>
            <property name="ItemLine1Fonts">
              <property name="Normal" value="Tahoma,-1,13,0"/>
              <property name="Playing" value="Tahoma,-16711936,13,0"/>
              <property name="Selected" value="Tahoma,-256,13,0"/>
            </property>
          </property>
        </properties></control>
        """
    }

    private static let table = """
        <control name="Table" link="MLTable"><properties><property name="StyleContent">
          <property name="RowColor1" value="-16776961"/><property name="RowColorText" value="-1"/>
        </property></properties></control>
        """

    /// The style, from the skin's frame drawn at `drawnAt` when given, as the window reads it off the frame on screen.
    private func style(_ skin: AIMPSkin, drawnAt size: CGSize? = nil) throws -> SkinnedSurfaceStyle {
        let drawn = try size.map { try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: $0)) }
        return AIMPSkinPalette.surfaceStyle(for: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()), drawn: drawn)
    }

    private func hex(_ color: NSColor) -> UInt32 {
        let c = color.usingColorSpace(.sRGB)!
        return [c.redComponent, c.greenComponent, c.blueComponent].reduce(0xFF) { $0 << 8 | UInt32(($1 * 255).rounded()) }
    }

    func testThePlaylistsColoursAreTheRoles() throws {
        let style = try style(try skin(playlist(background: "-16777216")))
        XCTAssertEqual(hex(style.background), 0xFF00_0000, "its background, black")
        XCTAssertEqual(hex(style.text), 0xFFFF_FFFF, "the normal row's text, white")
        XCTAssertEqual(hex(style.currentText), 0xFF00_FF00, "the playing row's, green")
        XCTAssertEqual(hex(style.selectionBackground), 0xFFFF_0000, "the selected row's fill, red")
        XCTAssertEqual(hex(style.selectionText), 0xFFFF_FF00, "and its text, yellow")
    }

    /// A clear playlist (over a wallpaper) gives no ground: the library's lists do.
    func testAClearPlaylistTakesItsGroundFromTheLibrary() throws {
        let style = try style(try skin(playlist(background: "0") + Self.table))
        XCTAssertEqual(hex(style.background), 0xFF00_00FF, "the library's rows, blue")
        XCTAssertEqual(hex(style.selectionBackground), 0xFFFF_0000, "the playlist's selection still")
    }

    func testASkinWithNoListsWearsTheNeutralStyle() throws {
        XCTAssertEqual(try style(try skin("")), AIMPSkinPalette.neutral)
        XCTAssertEqual(AIMPSkinMainWindowController.unskinnedSurfaceStyle, AIMPSkinPalette.neutral)
    }

    /// The ground is what the skin drew over its playlist: a picture over its colour shows the picture.
    func testTheDrawnPlaylistIsTheGround() throws {
        let skin = try skin(playlist(background: "-16777216", picture: true))
        XCTAssertEqual(hex(try style(skin).background), 0xFF00_0000, "no frame: the list's colour")
        XCTAssertEqual(hex(try style(skin, drawnAt: CGSize(width: 200, height: 200)).background), 0xFFFF_FFFF,
                       "drawn: the white picture over the black colour")
    }

    /// Glass_AIMP: a clear list with an empty picture over its blue panel, no library lists. Its
    /// windows wore AIMP mode's grey with only the selection blue; the ground is the panel's blue.
    func testGlassAIMPsWindowsAreItsBlue() throws {
        let skin = try AIMPCorpusSkin.load("Glass_AIMP.acs4")
        let colour = try XCTUnwrap(try style(skin, drawnAt: XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))).background.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(colour.blueComponent, colour.redComponent + 0.2, "blue, not grey: \(colour)")
        XCTAssertGreaterThan(colour.blueComponent, colour.greenComponent + 0.1, "blue, not grey: \(colour)")
    }
}
