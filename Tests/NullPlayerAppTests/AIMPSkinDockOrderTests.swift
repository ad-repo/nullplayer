import XCTest
@testable import NullPlayer

/// AIMP 5.40 docks top and bottom bars, and items with no `Alignment`, before left and right panels,
/// whatever the document order or `AlignmentLevel` (ad-repo/nullplayer#896, BLACK ONIX: its title
/// row, no `Alignment`, first in its screen, spans both side panels; NullPlayer laid it between them).
/// Black-boxed in AIMP 5.40 with BLACK ONIX's screen reordered and re-aligned.
final class AIMPSkinDockOrderTests: XCTestCase {
    private func order(_ xml: String) throws -> [String?] {
        let form = try AIMPTestProject.node("<layout><items>\(xml)</items></layout>")
        let items = form.child("items")?.children("item") ?? []
        return AIMPSkinAlignment.dockOrder(items.map { AIMPSkinItem.Layout($0, parentIsRow: true) }).map { items[$0]["name"] }
    }

    private func item(_ name: String, _ alignment: String? = nil, level: Int? = nil) -> String {
        let props = [alignment.map { #"<property name="Alignment" value="\#($0)"/>"# },
                     level.map { #"<property name="AlignmentLevel" value="\#($0)"/>"# }].compactMap { $0 }.joined()
        return #"<item name="\#(name)"><properties>\#(props)</properties></item>"#
    }

    /// Top and bottom bars first, then the panels; clients and `laNone` items, laid in what is left, last.
    func testBarsDockBeforeTheSidePanels() throws {
        let xml = item("Left", "laLeft") + item("Over", "laNone") + item("Right", "laRight") + item("Client", "laClient")
            + item("Bottom", "laBottom") + item("Title")
        let order = try order(xml)
        XCTAssertEqual(order.prefix(4), ["Title", "Bottom", "Left", "Right"])
        XCTAssertEqual(Set(order.dropFirst(4)), ["Client", "Over"])
    }

    /// An item with no `Alignment` queues with the top bars: by level, then in document order.
    func testAnItemWithNoAlignmentQueuesWithTheTopBars() throws {
        XCTAssertEqual(try order(item("Head", "laTop", level: 1) + item("Title")), ["Title", "Head"], "level 0 first")
        XCTAssertEqual(try order(item("Title") + item("Head", "laTop")), ["Title", "Head"], "then document order")
        XCTAssertEqual(try order(item("Head", "laTop") + item("Title")), ["Head", "Title"], "then document order")
    }

    /// Left and right panels keep their own level queues, taking turns where they stand.
    /// Each edge docks its items by level, level 0 first, so against the edge (Denon Classic Style's
    /// amplifier under its equalizer under its deck); tops before bottoms (unmeasured: it tells only
    /// where bars overflow).
    func testEachEdgeDocksItsItemsByLevel() throws {
        let xml = item("Boxes", "laBottom", level: 2) + item("Caption", "laTop") + item("Deck", "laBottom", level: 1)
            + item("Amplifier", "laBottom")
        XCTAssertEqual(try order(xml), ["Caption", "Amplifier", "Deck", "Boxes"])
        let sides = try order(item("Outer", "laLeft", level: 1) + item("Far", "laRight") + item("Inner", "laLeft"))
        XCTAssertEqual(sides.filter { $0 != "Far" }, ["Inner", "Outer"], "the left edge by level")
    }

    private func rects(_ items: String, size: CGSize) throws -> [String: CGRect] {
        let main = #"<layout><items><item name="Base"><properties><property name="Alignment" value="laClient"/></properties><items>\#(items)</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="AIMPMainForm"/></forms></schema>"#
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)),
                                             ("Horizontal.img", AIMPTestProject.picture(40, 10)),
                                             ("Vertical.img", AIMPTestProject.picture(20, 40))])
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init())
        return try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: size, form: nil)).offers.namedRects
    }

    private func strip(_ name: String, _ alignment: String?, texture: String) -> String {
        let align = alignment.map { #"<property name="Alignment" value="\#($0)"/>"# } ?? ""
        return #"<item class="LayoutContainer" name="\#(name)"><properties>\#(align)<property name="Texture" value="\#(texture)"/></properties></item>"#
    }

    /// BLACK ONIX's screen: a title row with no `Alignment` first, then side panels, a client and a
    /// bottom bar. Both bars span the window and the panels stand between them, as in AIMP; the title
    /// row used to dock after the panels, between them, and squeeze the display under it.
    func testBarsSpanTheSidePanelsWhateverTheDocumentOrder() throws {
        let title = strip("Title", nil, texture: "Horizontal"), bottom = strip("Bottom", "laBottom", texture: "Horizontal")
        let sides = strip("Left", "laLeft", texture: "Vertical") + strip("Right", "laRight", texture: "Vertical")
        let client = #"<item name="Client"><properties><property name="Alignment" value="laClient"/></properties></item>"#
        for xml in [title + sides + client + bottom, sides + client + bottom + title, bottom + sides + title + client] {
            let rects = try rects(xml, size: CGSize(width: 200, height: 100))
            XCTAssertEqual(rects["Title"], CGRect(x: 0, y: 0, width: 200, height: 10), xml)
            XCTAssertEqual(rects["Bottom"], CGRect(x: 0, y: 90, width: 200, height: 10), xml)
            XCTAssertEqual(rects["Left"], CGRect(x: 0, y: 10, width: 20, height: 80), xml)
            XCTAssertEqual(rects["Right"], CGRect(x: 180, y: 10, width: 20, height: 80), xml)
            XCTAssertEqual(rects["Client"], CGRect(x: 20, y: 10, width: 160, height: 80), xml)
        }
    }

    /// Bars that overflow the item dock from its edges as they are, each after the last: the second
    /// of two top bars under the first, not from the overrun read flipped (at 94, the item's height),
    /// and what is left is none, under them.
    func testOverflowingBarsStackFromTheirEdge() throws {
        func bar(_ name: String, _ alignment: String, height: Int) -> String {
            #"<item name="\#(name)"><properties><property name="Alignment" value="\#(alignment)"/><property name="Size" value="200,\#(height)"/></properties></item>"#
        }
        let client = #"<item name="Client"><properties><property name="Alignment" value="laClient"/></properties></item>"#
        let rects = try rects(bar("First", "laTop", height: 100) + bar("Second", "laTop", height: 90) + client,
                              size: CGSize(width: 200, height: 94))
        XCTAssertEqual(rects["First"], CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertEqual(rects["Second"], CGRect(x: 0, y: 100, width: 200, height: 90))
        let rest = try XCTUnwrap(rects["Client"])
        XCTAssertEqual(rest.origin.y, 190)
        XCTAssertEqual(rest.size.height, 0)
    }

    /// An item with no `Alignment` and no height of its own docks nowhere in its turn: it fills what
    /// is left once every edge has docked, between the side panels (unmeasured in AIMP).
    func testAnItemWithNoHeightFillsBetweenTheSidePanels() throws {
        let sides = strip("Left", "laLeft", texture: "Vertical") + strip("Right", "laRight", texture: "Vertical")
        let rects = try rects(#"<item name="Fill"><properties/></item>"# + sides, size: CGSize(width: 200, height: 100))
        XCTAssertEqual(rects["Fill"], CGRect(x: 20, y: 0, width: 160, height: 100))
    }

    /// Where the bars overflow the item, a client has no room: not a negative height, which a
    /// `CGRect` reads flipped, over the bars (Gilly AIO's playlist read 190 px tall in a 94-px window
    /// while its size was searched, and the search stopped there).
    func testAClientHasNoRoomWhereTheBarsOverflow() throws {
        let xml = strip("Title", nil, texture: "Horizontal") + strip("Bottom", "laBottom", texture: "Horizontal")
            + #"<item name="Client"><properties><property name="Alignment" value="laClient"/></properties></item>"#
        let client = try XCTUnwrap(rects(xml, size: CGSize(width: 200, height: 15))["Client"])
        XCTAssertEqual(client.size.height, 0)
        XCTAssertEqual(client.origin.y, 10, "under the top bar")
    }
}
