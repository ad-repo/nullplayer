import XCTest
@testable import NullPlayer

/// A fixed main form whose playlist is docked beside its deck (ad-repo/nullplayer#879, Himera v1.1):
/// AIMP 5.40 opens it as wide as the deck's picture, the site's `SizeMinimal` and its edge strip
/// together (1261x700), gives the site's room back when the playlist hides (907x700), and draws the
/// deck whole in either.
@MainActor
final class AIMPSkinDockSiteWidthTests: XCTestCase {
    /// Himera's main form at a smaller scale: `Content` (laClient) wraps a `Caption` holding a
    /// 200x100 picture, `Site` (laClient, level 1) holds the playlist form `PL` with a minimum of
    /// 80x60, and `Edge` (laRight) is a 6-px tile. `caption` is the caption's extra properties.
    private func skin(caption: String = #"<property name="SizeMaximal" value="200,100"/>"#, sizable: Bool = false,
                      startsHidden: Bool = false) throws -> AIMPSkin {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><items>
          <item name="Content"><properties><property name="Alignment" value="laClient"/></properties><items>
            <item class="LayoutContainer" name="Caption"><properties>\(caption)<property name="Texture" value="Caption"/></properties></item>
          </items></item>
          <item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laClient"/>
            <property name="AlignmentLevel" value="1"/><property name="ControlName" value="PL"/><property name="SizeMinimal" value="80,60"/></properties></item>
          <item class="LayoutTexture" name="Edge"><properties><property name="Alignment" value="laRight"/><property name="Texture" value="Edge"/></properties></item>
        </items></item></items></layout>
        """
        let playlist = #"<layout><items><item name="PLRoot"><properties><property name="Alignment" value="laClient"/></properties></item></items></layout>"#
        let band = sizable ? #"<properties><property name="SizingHitTestAreaWidth" value="4"/></properties>"# : ""
        let hidden = #"<form name="PL" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/></properties></form>"#
        let pl = startsHidden ? hidden : #"<form name="PL" master="AIMPMainForm"/>"#
        let schema = #"<schema><forms><form name="AIMPMainForm">\#(band)</form>\#(pl)</forms></schema>"#
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("PL.xml", Data(playlist.utf8)), ("Schema.xml", Data(schema.utf8)),
                                         ("Caption.img", AIMPTestProject.picture(200, 100)), ("Edge.img", AIMPTestProject.picture(6, 100))])
    }

    private func state(playlist visible: Bool? = nil, docked: Bool? = nil) -> AIMPSkinState {
        var state = AIMPSkinState()
        state.script["PL"].visible = visible
        state.script["PL"].docked = docked
        return state
    }

    /// It opens as wide as the deck, the site's minimum and the edge, and lays them out at that.
    func testItOpensWithRoomForTheDeckTheSiteAndTheEdge() throws {
        let skin = try skin()
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 286, height: 100))
        let rects = try layoutRects(skin, CGSize(width: 286, height: 100))
        XCTAssertEqual(rects["Content"], CGRect(x: 0, y: 0, width: 200, height: 100), "the deck whole")
        XCTAssertEqual(rects["Site"], CGRect(x: 200, y: 0, width: 80, height: 100))
        XCTAssertEqual(rects["Edge"], CGRect(x: 280, y: 0, width: 6, height: 100))
    }

    /// The deck's picture sizes it, not a `SizeMaximal` under it: AIMP 5.40 still draws Himera's
    /// 885-px deck whole in its 1261-px window with the caption's maximum set to 600.
    func testTheDecksPictureSizesItWhateverItsMaximum() throws {
        let skin = try skin(caption: #"<property name="SizeMaximal" value="120,100"/>"#)
        XCTAssertEqual(skin.naturalSize(form: nil), CGSize(width: 286, height: 100))
        XCTAssertEqual(try layoutRects(skin, CGSize(width: 286, height: 100))["Content"]?.width, 200)
    }

    /// Hiding or undocking the playlist gives the site's room back; showing it takes it again.
    func testTheWindowGivesBackAndTakesTheSitesRoom() throws {
        let skin = try skin()
        let natural = CGSize(width: 286, height: 100)
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state(playlist: false)), CGSize(width: 206, height: 100))
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state(docked: false)), CGSize(width: 206, height: 100))
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state(playlist: true)), natural)
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: .init()), natural)
        let hidden = try layoutRects(skin, CGSize(width: 206, height: 100), state(playlist: false))
        XCTAssertEqual(hidden["Content"]?.width, 200, "the deck not cut by the edge")
        XCTAssertNil(hidden["Site"])
    }

    /// Too narrow for every client at its picture's size, they share the room as before: each its
    /// least, the rest split evenly.
    func testTooNarrowForThePicturesTheClientsShareEvenly() throws {
        let rects = try layoutRects(try skin(), CGSize(width: 250, height: 100))
        XCTAssertEqual(rects["Content"]?.width, 82)
        XCTAssertEqual(rects["Site"]?.width, 162)
    }

    /// In a form the user sizes, the clients split the room evenly from their least, even where
    /// their pictures would fit: AIMP has not been seen to do otherwise there.
    func testAFormTheUserSizesSplitsItsClientsEvenly() throws {
        let rects = try layoutRects(try skin(sizable: true), CGSize(width: 286, height: 100))
        XCTAssertEqual(rects["Content"]?.width, 100)
        XCTAssertEqual(rects["Site"]?.width, 180)
    }

    /// Two pictured clients beside a strip sit side by side and add up, the strip beside them: AIMP
    /// 5.40 opened Loreen with both its 650-px panels shown at 1300 (ad-repo/nullplayer#948).
    func testAStripBesideTwoPicturesInAnItemAddsThemUp() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><items>
          <item name="A"><properties><property name="Alignment" value="laClient"/><property name="Texture" value="Caption"/></properties></item>
          <item name="B"><properties><property name="Alignment" value="laClient"/><property name="Texture" value="Caption"/></properties></item>
          <item class="LayoutTexture" name="Edge"><properties><property name="Alignment" value="laRight"/><property name="Texture" value="Edge"/></properties></item>
        </items></item></items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Caption.img", AIMPTestProject.picture(200, 100)),
                                             ("Edge.img", AIMPTestProject.picture(6, 100))])
        XCTAssertEqual(skin.naturalSize(form: nil)?.width, 406)
    }

    /// The window follows the playlist however it changes: hidden and shown by the runtime, and
    /// undocked into a window of its own.
    @MainActor func testTheWindowFollowsThePlaylistLive() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 286, height: 100))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try skin(), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 286, height: 100))
        runtime.setVisible("PL", false)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 206, height: 100), "the site's 80 px given back")
        runtime.setVisible("PL", true)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 286, height: 100), "and taken again")
        runtime.state.script["PL"].docked = false
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 206, height: 100), "undocked, the room given back")
    }

    /// A window the user sizes follows its docked playlist too: a page turned keeps the user's size
    /// (`AIMPSkinPageTurnSizeTests`), a docked form hidden gives its room back.
    @MainActor func testAWindowTheUserSizesGivesBackTheSitesRoom() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 400, height: 100))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try skin(sizable: true), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        let opened = view.sizing.canvas.width
        runtime.setVisible("PL", false)
        let hidden = view.sizing.canvas.width
        XCTAssertLessThan(hidden, opened)
        runtime.setVisible("PL", true)
        XCTAssertGreaterThan(view.sizing.canvas.width, hidden)
    }

    /// Maximized, the window still fills the screen as its docked playlist goes and comes; the size it restores to
    /// gives the site's room back and takes it again.
    func testAMaximizedWindowStaysMaximizedAsItsPlaylistIsHidden() throws {
        let skin = try skin(sizable: true), area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        func restored(_ shown: [Bool]) throws -> CGSize {
            var sizing = AIMPSkinSizing()
            sizing.load(skin, form: nil)
            _ = sizing.toggleMaximized(screen: area, scale: 1, from: .zero)
            for playlist in shown {
                let refit = try XCTUnwrap(sizing.refit(skin, form: nil, state: state(playlist: playlist), pages: true, shown: true))
                _ = sizing.apply(AIMPSkinSizing.measure(refit))
                XCTAssertTrue(sizing.isMaximized)
                XCTAssertEqual(sizing.canvas, area.size)
            }
            _ = sizing.toggleMaximized(screen: area, scale: 1, from: .zero)
            return sizing.canvas
        }
        let hidden = try restored([false]), shown = try restored([false, true])
        XCTAssertLessThan(hidden.width, shown.width)
        XCTAssertLessThan(shown.width, 400, "not the screen's")
    }

    /// A playlist that starts hidden leaves the site out of the opening width, and takes its room
    /// when shown.
    func testAPlaylistThatStartsHiddenTakesItsRoomWhenShown() throws {
        let skin = try skin(startsHidden: true)
        let natural = try XCTUnwrap(skin.naturalSize(form: nil))
        XCTAssertEqual(natural, CGSize(width: 206, height: 100))
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: .init()), natural)
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state(playlist: true)), CGSize(width: 286, height: 100))
    }

    /// A fixed form docked in a site is laid out as a fixed form there too: the item the site holds
    /// it in counts as one, a sizable form's does not.
    func testTheItemASiteHoldsAFixedFormInIsFixed() throws {
        let fixed = try skin()
        let holder = try XCTUnwrap(fixed.index.holders["Site"])
        XCTAssertTrue(fixed.index.fixedItems.contains(ObjectIdentifier(holder)))
        let schema = #"<schema><forms><form name="AIMPMainForm"/><form name="PL" master="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="4"/></properties></form></forms></schema>"#
        let main = #"<layout><items><item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laClient"/><property name="ControlName" value="PL"/></properties></item></items></layout>"#
        let sizable = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                                ("PL.xml", Data(#"<layout><items><item name="PLRoot"><properties><property name="SizeMaximal" value="300,300"/></properties></item></items></layout>"#.utf8))])
        let other = try XCTUnwrap(sizable.index.holders["Site"])
        XCTAssertFalse(sizable.index.fixedItems.contains(ObjectIdentifier(other)))
    }

    /// A window the user sizes keeps its own size: only a fixed form follows its sites here.
    func testAWindowTheUserSizesIsLeftAlone() throws {
        let main = #"<layout><items><item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laClient"/><property name="ControlName" value="PL"/><property name="SizeMinimal" value="80,60"/></properties></item></items></layout>"#
        let schema = #"<schema><forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="4"/></properties></form><form name="PL" master="AIMPMainForm"/></forms></schema>"#
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                             ("PL.xml", Data(#"<layout><items><item name="PLRoot"/></items></layout>"#.utf8))])
        let size = CGSize(width: 300, height: 200)
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: size, state: state(playlist: false)), size)
    }

    /// Himera v1.1 opens at AIMP 5.40's 1261x700 and narrows to its 907x700 with the playlist hidden.
    func testHimeraOpensAndNarrowsAsAIMPDoes() throws {
        let skin = try AIMPCorpusSkin.load("Himera v1.1.acs4")
        let natural = try XCTUnwrap(skin.naturalSize(form: nil))
        XCTAssertEqual(natural, CGSize(width: 1261, height: 700))
        XCTAssertEqual(try layoutRects(skin, natural)["liMainContent"]?.width, 885)
        var hidden = AIMPSkinState()
        hidden.script["Fonoteka"].visible = false
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: CGSize(width: 1261, height: 700), state: hidden), CGSize(width: 907, height: 700))
    }
}
