import XCTest
@testable import NullPlayer

/// The main window opens at what its items add up to as docked (ad-repo/nullplayer#948), as AIMP
/// 5.40 opened W8 Light's variants under Wine: each item its declared size, else its picture's, else
/// what it holds, clients included; an `AutoHide` item takes no room across its dock. UrbanStyle
/// opened at its 210-px first picture, not AIMP's 628×665.
final class AIMPSkinOpeningSizeTests: XCTestCase {
    private func item(_ name: String, align: String?, texture: String? = nil, hide: Bool = false, saved: Bool = true,
                      items: String = "") -> String {
        let alignment = align.map { #"<property name="Alignment" value="\#($0)"/>"# } ?? ""
        let picture = texture.map { #"<property name="Texture" value="\#($0)"/>"# } ?? ""
        let autoHide = hide ? #"<property name="AutoHide" value="True"/>"# : ""
        let initial = saved ? "" : #"<property name="InitialVisible" value="False"/>"#
        return #"<item class="LayoutContainer" name="\#(name)"><properties>\#(alignment)\#(picture)\#(autoHide)\#(initial)</properties><items>\#(items)</items></item>"#
    }

    private func skin(_ items: String, pictures: [(String, Int, Int)]) throws -> AIMPSkin {
        let main = "<layout><items>\(item("Main", align: nil, items: items))</items></layout>"
        let schema = #"<schema><forms><form name="AIMPMainForm"/></forms></schema>"#
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8))]
                                        + pictures.map { ("\($0.0).img", AIMPTestProject.picture($0.1, $0.2)) })
    }

    private func size(_ items: String, pictures: [(String, Int, Int)]) throws -> CGSize? {
        AIMPSkinRenderer.naturalSize(try skin(items, pictures: pictures))
    }

    /// What the parts add up to, before the window's other floors (`leastSize` stacks a `laNone`
    /// tile's margins itself, as it did).
    private func opening(_ items: String, pictures: [(String, Int, Int)]) throws -> CGSize? {
        let skin = try skin(items, pictures: pictures)
        let form = try XCTUnwrap(skin.index.form(nil))
        return AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())).openingSize(form)
    }

    private let bars = [("Top", 300, 120), ("Bottom", 300, 80), ("Body", 300, 200), ("Strip", 40, 400), ("Tall", 300, 60)]

    /// A client counts with the bars around it (W9: 90 + 581): the first picture alone opened short.
    func testAClientCountsWithItsBars() throws {
        let items = item("Top", align: "laTop", texture: "Top") + item("Body", align: "laClient", texture: "Body")
            + item("Bottom", align: "laBottom", texture: "Bottom")
        XCTAssertEqual(try size(items, pictures: bars), CGSize(width: 300, height: 400))
    }

    /// An `AutoHide` item takes no room across its dock: a client none (W2–W5), a top bar or one with
    /// no `Alignment` no height (W6's `InfoContainerLevel2`), a side strip no width but its height (W8).
    func testAnAutoHideItemTakesNoRoomAcrossItsDock() throws {
        let around = item("Top", align: "laTop", texture: "Top") + item("Bottom", align: "laBottom", texture: "Bottom")
        let cases: [(String, String, CGSize)] = [
            ("a client", item("Body", align: "laClient", texture: "Body", hide: true), CGSize(width: 300, height: 200)),
            ("a top bar", item("Extra", align: "laTop", texture: "Tall", hide: true), CGSize(width: 300, height: 200)),
            ("no Alignment", item("Extra", align: nil, texture: "Tall", hide: true), CGSize(width: 300, height: 200)),
            ("a side strip", item("Side", align: "laLeft", texture: "Strip", hide: true), CGSize(width: 300, height: 600)),
        ]
        for (note, extra, expected) in cases {
            XCTAssertEqual(try size(around + extra, pictures: bars), expected, note)
        }
    }

    /// Clients both shown sit side by side and their widths add up: AIMP 5.40 opened Loreen with both
    /// its 650-px panels shown at 1300×490.
    func testClientsSideBySideAddUp() throws {
        let items = item("Top", align: "laTop", texture: "Top") + item("A", align: "laClient", texture: "Body")
            + item("B", align: "laClient", texture: "Body")
        XCTAssertEqual(try size(items, pictures: bars), CGSize(width: 600, height: 320))
    }

    /// A client hidden as the window opens takes no room: Loreen shows one of its two panels
    /// (ad-repo/nullplayer#949) and opens at 650×490, not 1300.
    func testAHiddenClientTakesNoRoom() throws {
        let items = item("Top", align: "laTop", texture: "Top") + item("A", align: "laClient", texture: "Body")
            + item("B", align: "laClient", texture: "Body", saved: false) + item("Bottom", align: "laBottom", texture: "Bottom")
        XCTAssertEqual(try size(items, pictures: bars), CGSize(width: 300, height: 400))
    }

    /// A part that keeps its `SizeMinimal` (`AutoSize` `False`) still opens round its parts where
    /// they are larger: AIMP 5.40 opens Dual C 846's 1194-px container (at most 1194) at the 1196 of
    /// the two decks docked in it.
    func testAFixedPartOpensRoundItsLargerParts() throws {
        let bars = item("Top", align: "laTop", texture: "Top") + item("Bottom", align: "laBottom", texture: "Bottom")
        let main = #"<layout><items><item class="LayoutContainer" name="Main"><properties><property name="AutoSize" value="False"/><property name="SizeMinimal" value="294,150"/><property name="SizeMaximal" value="294,0"/></properties><items>\#(bars)</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="AIMPMainForm"/></forms></schema>"#
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                             ("Top.img", AIMPTestProject.picture(300, 120)), ("Bottom.img", AIMPTestProject.picture(300, 80))])
        let form = try XCTUnwrap(skin.index.form(nil))
        XCTAssertEqual(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init())).openingSize(form),
                       CGSize(width: 300, height: 200))
    }

    /// A `laNone` tile lies over the room and takes none, margins and all.
    func testALaNoneTileTakesNoRoom() throws {
        let over = #"<item class="LayoutContainer" name="Over"><properties><property name="Alignment" value="laNone"/><property name="Texture" value="Body"/><property name="AlignmentMargins" value="0,150,0,150"/></properties></item>"#
        XCTAssertEqual(try opening(item("Top", align: "laTop", texture: "Top") + over, pictures: bars), CGSize(width: 300, height: 120))
    }

    /// An `AutoHide` bar's margins across its dock go with it.
    func testAnAutoHideBarsMarginsGoWithIt() throws {
        let bar = #"<item class="LayoutContainer" name="Extra"><properties><property name="Alignment" value="laTop"/><property name="Texture" value="Tall"/><property name="AutoHide" value="True"/><property name="AlignmentMargins" value="0,30,0,30"/></properties></item>"#
        let items = item("Top", align: "laTop", texture: "Top") + bar + item("Bottom", align: "laBottom", texture: "Bottom")
        XCTAssertEqual(try size(items, pictures: bars), CGSize(width: 300, height: 200))
    }

    /// Items that add up to less than a window (only `laNone` tiles) open by the first picture, as before.
    func testItemsAddingUpToNothingOpenByTheFirstPicture() throws {
        let items = item("Over", align: "laNone", texture: "Body")
        XCTAssertEqual(try size(items, pictures: bars), CGSize(width: 300, height: 200))
    }

    /// A slider's lit frame runs to its thumb's middle, so AndroEvolution's 18-px end-cap thumb meets
    /// the fill at any position (its 680-px seek bar 6 % in: to 40 + 9, not 41); with no thumb, or one
    /// held still, to the value.
    func testAFillRunsToTheThumbsMiddle() {
        let track = CGRect(x: 60, y: 0, width: 680, height: 20)
        let thumb = AIMPSkinPainter.thumbRect(in: track, thumb: CGSize(width: 18, height: 20), fraction: 0.06, vertical: false)
        XCTAssertEqual(AIMPSkinPainter.filledRect(in: track, thumb: thumb, fraction: 0.06, vertical: false).maxX, thumb.midX)
        XCTAssertEqual(AIMPSkinPainter.filledRect(in: track, thumb: nil, fraction: 0.06, vertical: false).width, 41)
        let upright = CGRect(x: 0, y: 100, width: 7, height: 104)
        let knob = AIMPSkinPainter.thumbRect(in: upright, thumb: CGSize(width: 7, height: 30), fraction: 0.25, vertical: true)
        let filled = AIMPSkinPainter.filledRect(in: upright, thumb: knob, fraction: 0.25, vertical: true)
        XCTAssertEqual(filled.minY, knob.midY, "upright, from the bottom to the knob's middle")
        XCTAssertEqual(filled.maxY, upright.maxY)
        let short = CGRect(x: 50, y: 0, width: 20, height: 7)
        let held = AIMPSkinPainter.thumbRect(in: short, thumb: CGSize(width: 30, height: 7), fraction: 1, vertical: false)
        XCTAssertEqual(AIMPSkinPainter.filledRect(in: short, thumb: held, fraction: 1, vertical: false).width, 20, "a thumb held still: to the value")
    }

    /// A horizontal slider shorter than its thumb holds it still too.
    func testAThumbWiderThanItsTrackStaysPut() {
        let track = CGRect(x: 50, y: 0, width: 20, height: 7), thumb = CGSize(width: 30, height: 7)
        XCTAssertEqual(AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 0, vertical: false),
                       AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 1, vertical: false))
        XCTAssertEqual(AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 1, vertical: false).midX, track.midX)
    }

    /// A vertical slider shorter than its thumb holds the thumb still, centred on it: its travel,
    /// negative, ran it backwards (Loreen's EQ bands, squeezed in a window opened too short, rose
    /// as their band fell).
    func testAThumbTallerThanItsTrackStaysPut() {
        let track = CGRect(x: 0, y: 100, width: 7, height: 20), thumb = CGSize(width: 7, height: 30)
        let low = AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 0, vertical: true)
        let high = AIMPSkinPainter.thumbRect(in: track, thumb: thumb, fraction: 1, vertical: true)
        XCTAssertEqual(low, high)
        XCTAssertEqual(low.midY, track.midY)
        // With room, high is up (Cocoa-flipped canvas: smaller y), low down.
        let room = CGRect(x: 0, y: 100, width: 7, height: 104)
        XCTAssertLessThan(AIMPSkinPainter.thumbRect(in: room, thumb: thumb, fraction: 1, vertical: true).minY,
                          AIMPSkinPainter.thumbRect(in: room, thumb: thumb, fraction: 0, vertical: true).minY)
    }

    /// A frame texture that is no picture (Euphoria Lux Compact's 206-px nine-slice shadow) is only a
    /// floor around what it holds, and a main form the user sizes with no picture, too thin for its
    /// least to decide it, opens at what its parts add up to: AIMP 5.40 opens Euphoria Lux Compact
    /// 1096x47, Vkontakte 800x632 and drawn on paper 333x265 (row 104).
    func testAThinSizableBarOpensAtWhatItsPartsAddUpTo() throws {
        for (file, expected) in [("Euphoria_Lux_Compact.acs4", CGSize(width: 1096, height: 47)),
                                 ("Vkontakte.acs4", CGSize(width: 800, height: 632)),
                                 ("drawn on paper.acs3", CGSize(width: 333, height: 265))] {
            let skin = try AIMPCorpusSkin.load(file)
            XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin), expected, file)
        }
    }
}
