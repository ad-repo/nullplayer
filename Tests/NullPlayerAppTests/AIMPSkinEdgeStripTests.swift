import XCTest
@testable import NullPlayer

/// Tile strips docked at a form's edges take their tile's room when it opens (ad-repo/nullplayer#896,
/// BLACK ONIX): AIMP 5.40 opens its 899-px middle between 51-px `BaseLeft` and `BaseRight` at
/// 1001 px. A client framed by strips holds them as it shares a row, as it holds them when the
/// window opens.
final class AIMPSkinEdgeStripTests: XCTestCase {
    /// BLACK ONIX's shape: a `Middle` holding a 70-px `Panel` beside a 130-px `Screen` (pictures, each
    /// its `SizeMinimal` too), framed by 5-px tile strips: left and right docked, the top with no
    /// `Alignment`, the bottom docked. `extra` adds items beside them.
    private func skin(extra: String = "") throws -> AIMPSkin {
        let main = """
        <layout><items><item name="Base"><items>
          <item class="LayoutContainer" name="Top"><properties><property name="Texture" value="Horizontal"/></properties></item>
          <item class="LayoutContainer" name="Bottom"><properties><property name="Alignment" value="laBottom"/><property name="Texture" value="Horizontal"/></properties></item>
          <item class="LayoutContainer" name="Left"><properties><property name="Alignment" value="laLeft"/><property name="Texture" value="Vertical"/></properties></item>
          <item class="LayoutContainer" name="Right"><properties><property name="Alignment" value="laRight"/><property name="Texture" value="Vertical"/></properties></item>
          \(extra)
          <item name="Middle"><properties><property name="Alignment" value="laClient"/></properties><items>
            <item class="LayoutContainer" name="Panel"><properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="70,100"/><property name="Texture" value="Panel"/></properties></item>
            <item class="LayoutContainer" name="Screen"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="130,100"/><property name="Texture" value="Screen"/></properties></item>
          </items></item>
        </items></item></items></layout>
        """
        let schema = #"<schema><forms><form name="AIMPMainForm"/></forms></schema>"#
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                         ("Horizontal.img", AIMPTestProject.picture(40, 5)),
                                         ("Vertical.img", AIMPTestProject.picture(5, 40)),
                                         ("Panel.img", AIMPTestProject.picture(70, 100)), ("Screen.img", AIMPTestProject.picture(130, 100))])
    }

    private func rects(_ skin: AIMPSkin, _ size: CGSize) throws -> [String: CGRect] {
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init())
        return try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: size, form: nil)).offers.namedRects
    }

    /// It opens with room for the middle and every strip around it, and lays the middle out whole.
    /// Without the strips it opened 200×100 and squeezed the screen by 10 px, as BLACK ONIX's by 102.
    func testItOpensWithRoomForTheStripsAroundTheMiddle() throws {
        let skin = try skin()
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 210, height: 110))
        let rects = try rects(skin, CGSize(width: 210, height: 110))
        XCTAssertEqual(rects["Middle"], CGRect(x: 5, y: 5, width: 200, height: 100))
        XCTAssertEqual(rects["Screen"]?.width, 130)
        XCTAssertEqual(rects["Left"]?.minX, 0)
        XCTAssertEqual(rects["Left"]?.width, 5)
        XCTAssertEqual(rects["Right"]?.minX, 205)
        XCTAssertEqual(rects["Right"]?.width, 5)
    }

    /// A `laNone` tile lies over the room and takes none.
    func testAnItemWithLaNoneTakesNoRoom() throws {
        let skin = try skin(extra: #"<item class="LayoutContainer" name="Over"><properties><property name="Alignment" value="laNone"/><property name="Texture" value="Vertical"/></properties></item>"#)
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 210, height: 110))
    }

    /// A `laNone` tile with a `SizeMinimal` counts that minimum as any item's, and no strip room
    /// besides: the least size is what it is with no tile at all.
    func testALaNoneTileWithASizeMinimalTakesNoStripRoom() throws {
        func least(_ texture: String) throws -> CGSize {
            let skin = try skin(extra: #"<item class="LayoutContainer" name="Over"><properties><property name="Alignment" value="laNone"/><property name="SizeMinimal" value="3,3"/>"# + texture + "</properties></item>")
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()))
            return layout.leastSize(try XCTUnwrap(skin.index.form(nil)))
        }
        XCTAssertEqual(try least(#"<property name="Texture" value="Vertical"/>"#), try least(""))
    }

    /// A strip's `AlignmentMargins` take room beside it, as they do in the layout.
    func testAStripsMarginsTakeRoomToo() throws {
        let skin = try skin(extra: #"<item class="LayoutContainer" name="Edge"><properties><property name="Alignment" value="laLeft"/><property name="AlignmentMargins" value="2,0,3,0"/><property name="Texture" value="Vertical"/></properties></item>"#)
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 220, height: 110))
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()))
        XCTAssertEqual(layout.leastSize(try XCTUnwrap(skin.index.form(nil))).width, 220)
    }

    /// A strip that starts hidden takes no room until it shows.
    func testAHiddenStripTakesNoRoom() throws {
        let skin = try skin(extra: #"<item class="LayoutContainer" name="Gone"><properties><property name="Alignment" value="laLeft"/><property name="Texture" value="Vertical"/><property name="Visible" value="False"/></properties></item>"#)
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 210, height: 110))
    }

    /// In a window the user sizes, two clients share a row; `A` holds a 50-px client between 5-px
    /// strips and `B` asks 100 px. At 160 px each gets its least, strips included: `A`'s client stays
    /// 50 px wide.
    func testAClientSharingARowKeepsRoomForItsStrips() throws {
        let main = """
        <layout><items><item name="Base"><items>
          <item name="A"><properties><property name="Alignment" value="laClient"/></properties><items>
            <item class="LayoutContainer" name="ALeft"><properties><property name="Alignment" value="laLeft"/><property name="Texture" value="Vertical"/></properties></item>
            <item class="LayoutContainer" name="ARight"><properties><property name="Alignment" value="laRight"/><property name="Texture" value="Vertical"/></properties></item>
            <item name="AInner"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="50,40"/></properties></item>
          </items></item>
          <item name="B"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,40"/></properties></item>
        </items></item></items></layout>
        """
        let schema = #"<schema><forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="4"/></properties></form></forms></schema>"#
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                             ("Vertical.img", AIMPTestProject.picture(5, 40))])
        let rects = try rects(skin, CGSize(width: 160, height: 40))
        XCTAssertEqual(rects["A"]?.width, 60)
        XCTAssertEqual(rects["AInner"]?.width, 50)
        XCTAssertEqual(rects["B"]?.width, 100)
    }

    /// A strip that hides itself when its window is too small (`AutoHide`) sets no floor: the window
    /// may shrink past it.
    func testAnAutoHidingStripSetsNoFloor() throws {
        let skin = try skin(extra: #"<item class="LayoutContainer" name="Fold"><properties><property name="Alignment" value="laLeft"/><property name="AutoHide" value="True"/><property name="Texture" value="Vertical"/></properties></item>"#)
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 210, height: 110))
    }

    /// Strips that lie in a picture of their parent's own take no room of it: the picture sizes the
    /// parent (Cloudy Dreams' bars in its 800×400 `MyMaster`, which AIMP 5.40 opens at 800×400).
    func testStripsInTheirParentsOwnPictureTakeNoRoom() throws {
        let main = """
        <layout><items><item name="Base"><items>
          <item class="LayoutContainer" name="Face"><properties><property name="Alignment" value="laClient"/><property name="Texture" value="Face"/></properties><items>
            <item class="LayoutContainer" name="Bar"><properties><property name="Texture" value="Horizontal"/></properties></item>
            <item name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="200,100"/></properties></item>
          </items></item>
        </items></item></items></layout>
        """
        let schema = #"<schema><forms><form name="AIMPMainForm"/></forms></schema>"#
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                             ("Horizontal.img", AIMPTestProject.picture(40, 5)), ("Face.img", AIMPTestProject.picture(200, 100))])
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 200, height: 100))
    }

    /// A strip shown only while a form is undocked counts in the least size only then (Retrix's 5-px
    /// `Basic_downpanel`: AIMP 5.40 opens Retrix, its playlist docked, at 629×480).
    func testAStripHiddenWhileAFormIsDockedTakesNoRoomThen() throws {
        let gone = #"<item class="LayoutContainer" name="Gone"><properties><property name="Alignment" value="laBottom"/><property name="Texture" value="Horizontal"/><property name="Bindings"><link Source="PL" SourcePin="Docked" TargetPin="Visibility" Expression="NOT Value"/></property></properties></item>"#
        let main = """
        <layout><items><item name="Base"><items>
          \(gone)
          <item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laTop"/><property name="ControlName" value="PL"/></properties></item>
          <item name="Middle"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="200,100"/></properties></item>
        </items></item></items></layout>
        """
        let playlist = #"<layout><items><item name="PLRoot"><properties><property name="Alignment" value="laClient"/></properties></item></items></layout>"#
        let schema = #"<schema><forms><form name="AIMPMainForm"/><form name="PL" master="AIMPMainForm"/></forms></schema>"#
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("PL.xml", Data(playlist.utf8)), ("Schema.xml", Data(schema.utf8)),
                                             ("Horizontal.img", AIMPTestProject.picture(40, 5))])
        var docked = AIMPSkinState(), undocked = AIMPSkinState()
        docked.script["PL"].docked = true
        undocked.script["PL"].docked = false
        func least(_ state: AIMPSkinState) throws -> CGSize {
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state))
            return layout.leastSize(try XCTUnwrap(skin.index.form(nil)))
        }
        XCTAssertEqual(try least(docked), CGSize(width: 200, height: 100))
        XCTAssertEqual(try least(undocked), CGSize(width: 200, height: 105))
    }
}
