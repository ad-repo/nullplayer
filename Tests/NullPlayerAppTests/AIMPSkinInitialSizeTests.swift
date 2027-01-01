import XCTest
@testable import NullPlayer

/// The size a window opens at, and the way an item's clients share it, as AIMP 5.40 was measured on
/// synthetic forms under Wine (`AIMPOracle/pairs/2026-12-22-shot-list/132`): what Soot's settings
/// window is made of.
final class AIMPSkinInitialSizeTests: XCTestCase {
    private func item(_ name: String, _ properties: [String: String] = [:], class kind: String = "LayoutContainer", _ items: String = "") -> String {
        let written = properties.map { #"<property name="\#($0.key)" value="\#($0.value)"/>"# }.joined()
        return #"<item class="\#(kind)" name="\#(name)"><properties>\#(written)</properties><items>\#(items)</items></item>"#
    }

    private func skin(_ content: String, initial: String? = nil, pictures: [(String, Data)] = []) throws -> AIMPSkin {
        func form(_ content: String) -> String { "<layout><items>\(item("Root", ["Alignment": "laClient"], content))</items></layout>" }
        let size = initial.map { #"<property name="InitialSize" value="\#($0)"/>"# } ?? ""
        let schema = """
        <schema><forms><form name="AIMPMainForm"/><form name="Window" master="AIMPMainForm"><properties>
          <property name="SizingHitTestAreaWidth" value="5"/>\(size)</properties></form></forms></schema>
        """
        let text: [(String, String)] = [
            ("AIMPMainForm.xml", form(item("Deck", ["SizeMinimal": "330,170"]))), ("Schema.xml", schema), ("Window.xml", form(content)),
        ]
        return try AIMPSkinLoader.load(data: AIMPTestProject.data(text.map { ($0.0, Data($0.1.utf8)) } + pictures))
    }

    private func opened(_ content: String, initial: String? = nil) throws -> CGSize {
        var sizing = AIMPSkinSizing()
        sizing.load(try skin(content, initial: initial), form: "Window")
        return sizing.canvas
    }

    /// A 300-px caption bar 45 tall, over `rest`.
    private func captioned(_ rest: String) -> String { item("Caption", ["SizeMinimal": "300,45"]) + rest }
    private var rows: String { (0..<4).map { item("Row\($0)", ["SizeMinimal": "0,100", "AlignmentLevel": "\($0)"]) }.joined() }
    private func scrolled(_ minimal: String? = nil) -> String {
        var properties = ["Alignment": "laClient"]
        properties["SizeMinimal"] = minimal
        return captioned(item("Scroll", properties, class: "LayoutScrollView", rows))
    }

    func testAScrollViewAsksForItsMinimumAndTakesNoMoreThanItScrolls() throws {
        XCTAssertEqual(try opened(scrolled("0,60")).height, 105, "no InitialSize: its own minimum, not its 400 px of rows")
        XCTAssertEqual(try opened(scrolled(), initial: "0,250"), CGSize(width: 300, height: 250))
        XCTAssertEqual(try opened(scrolled(), initial: "0,710"), CGSize(width: 300, height: 445), "all it scrolls")
        XCTAssertEqual(try opened(scrolled("0,60"), initial: "0,710").height, 445)
        XCTAssertEqual(try opened(scrolled("0,500"), initial: "0,710").height, 545, "a minimum taller than its rows")
        XCTAssertEqual(try opened(captioned(item("Scroll", ["Alignment": "laClient"], class: "LayoutScrollView")), initial: "0,710").height,
                       45, "an empty scroll view holds nothing to scroll")
    }

    func testAnInitialSizeTheRendererCannotDrawOpensAtNatural() throws {
        let loaded = try skin(captioned(item("Fill", ["Alignment": "laClient"])), initial: "500,40000")
        XCTAssertNil(AIMPSkinRenderer.initialSize(loaded, form: "Window", natural: CGSize(width: 300, height: 45)))
    }

    func testAnInitialSizeIsHeldToWhatTheWindowCanFill() throws {
        XCTAssertEqual(try opened(captioned(rows), initial: "0,710").height, 445, "bars alone")
        XCTAssertEqual(try opened(captioned(item("Fill", ["Alignment": "laClient"])), initial: "500,300"), CGSize(width: 500, height: 300))
        XCTAssertEqual(try opened(captioned(item("Fill", ["Alignment": "laClient", "SizeMaximal": "0,130"])), initial: "0,710").height, 175)
    }

    /// Which way an item with no `LayoutDirection` sets its clients: down in a left or right panel,
    /// across in any other, and in a client its parent's way, whatever shape it has.
    func testClientsShareAnItemByHowItDocks() throws {
        let clients = item("A", ["Alignment": "laClient"]) + item("B", ["Alignment": "laClient", "AlignmentLevel": "1"])
        func stacked(_ content: String) throws -> Bool {
            let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(content), size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
            let (a, b) = (try XCTUnwrap(rects["A"]), try XCTUnwrap(rects["B"]))
            XCTAssertNotEqual(a, b)
            return a.minX == b.minX
        }
        let client = item("Inner", ["Alignment": "laClient"], clients)
        XCTAssertTrue(try stacked(item("Pane", ["Alignment": "laLeft", "SizeMinimal": "300,0"], clients)), "a left panel, wide as it is")
        XCTAssertTrue(try stacked(item("Pane", ["Alignment": "laRight", "SizeMinimal": "300,0"], clients)))
        XCTAssertTrue(try stacked(item("Pane", ["Alignment": "laLeft", "SizeMinimal": "300,0"], client)), "a client in one")
        XCTAssertTrue(try stacked(item("Pane", ["LayoutDirection": "ldVertical", "SizeMinimal": "0,100"], client)), "a client in one that says so")
        XCTAssertFalse(try stacked(item("Pane", ["Alignment": "laLeft", "SizeMinimal": "300,0", "LayoutDirection": "ldHorizontal"], clients)))
        for dock in ["laTop", "laBottom"] {
            XCTAssertFalse(try stacked(item("Pane", ["Alignment": dock, "SizeMinimal": "0,390"], clients)), dock)
        }
        XCTAssertFalse(try stacked(item("Pane", ["SizeMinimal": "0,390"], client)), "none, tall as it is")
        XCTAssertFalse(try stacked(clients), "a form's root")
    }

    /// Clients share a row in `AlignmentLevel` order (Soot's Prev, PlayPause and Next, written Next
    /// first); a split view's panes go as written (AndroEvolution's playlist pane, level 1, left of its
    /// file-info pane, level 0).
    func testASplitViewsPanesGoAsWrittenOthersByLevel() throws {
        let panes = item("First", ["Alignment": "laClient", "AlignmentLevel": "1"]) + item("Second", ["Alignment": "laClient"])
        func firstIsLeft(_ kind: String) throws -> Bool {
            let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(item("Pane", ["Alignment": "laClient"], class: kind, panes)),
                                                             size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
            return try XCTUnwrap(rects["First"]).minX < XCTUnwrap(rects["Second"]).minX
        }
        XCTAssertTrue(try firstIsLeft("LayoutSplitView"))
        XCTAssertFalse(try firstIsLeft("LayoutContainer"))
    }

    /// A pane that hides itself follows the others in the order a widening window shows it, and one left no
    /// room is not drawn: M5's Mini Player writes its seek bar (from 500 px) before its title (from 300), with a
    /// second title of no minimum beside them (#1384).
    func testASplitViewSetsItsHidingPanesByWhenTheyShow() throws {
        func pane(_ name: String, from threshold: Int, _ minimal: String) -> String {
            item(name, ["Alignment": "laClient", "AutoHide": "True", "AutoHideParentSizeThreshold": "\(threshold)", "SizeMinimal": minimal])
        }
        let split = item("Pane", ["Alignment": "laClient"], class: "LayoutSplitView",
                         pane("Seek", from: 300, "200,0") + pane("Title", from: 200, "100,0") + item("Spare", ["Alignment": "laClient"]))
        let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(split), size: CGSize(width: 600, height: 400), form: "Window",
                                                         host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
        XCTAssertEqual(rects["Title"], CGRect(x: 0, y: 0, width: 200, height: 400))
        XCTAssertEqual(rects["Seek"], CGRect(x: 200, y: 0, width: 400, height: 400))
        XCTAssertNil(rects["Spare"])
    }

    /// iTunes10 (#1377): a deck the user can make taller, with no room for a row of its playlist, opens with
    /// room for 10; a size they set wins, and a deck that shows a row or gives an
    /// `InitialSize` opens as before.
    func testADeckWithNoRoomForItsPlaylistOpensTaller() throws {
        func opened(_ site: Int, initial: String = "", saved: CGSize? = nil, autoHide: Int? = nil) throws -> CGSize {
            var siteProperties = ["Alignment": "laClient", "SizeMinimal": "300,\(site)", "ControlName": "PlaylistFrame"]
            var rootProperties = ["Alignment": "laClient"]
            // An AutoHide threshold is read across a row and down a column: a column's playlist hides by height.
            if let autoHide {
                siteProperties.merge(["AutoHide": "True", "AutoHideParentSizeThreshold": "\(autoHide)"]) { $1 }
                rootProperties["LayoutDirection"] = "ldVertical"
            }
            let main = "<layout><items>\(item("Root", rootProperties, item("Bar", ["SizeMinimal": "300,150"]) + item("Site", siteProperties, class: "LayoutDockSite")))</items></layout>"
            let schema = #"<schema><forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/>\#(initial)</properties></form><form name="PlaylistFrame" master="AIMPMainForm"/></forms></schema>"#
            let list = #"<items></items><controls><control class="Playlist" name="Rows" link="Playlist"><properties><property name="PlaceInfo" anchors="1,1,1,1" margins="0,0,0,0" Size="300,10"/></properties></control></controls></item>"#
            var sizing = AIMPSkinSizing()
            sizing.load(try AIMPSkinLoader.load(data: AIMPTestProject.data([
                ("AIMPMainForm.xml", main), ("Schema.xml", schema),
                ("PlaylistFrame.xml", "<layout><items>\(item("List", ["Alignment": "laClient"]).replacingOccurrences(of: "<items></items></item>", with: list))</items></layout>"),
            ])), form: nil, saved: saved)
            return sizing.canvas
        }
        XCTAssertEqual(try opened(10), CGSize(width: 300, height: 470), "10 rows of 32 px")
        XCTAssertEqual(try opened(10, saved: CGSize(width: 300, height: 190)).height, 190, "the user's size")
        XCTAssertEqual(try opened(60).height, 210, "it shows a row")
        XCTAssertEqual(try opened(10, initial: #"<property name="InitialSize" value="0,220"/>"#).height, 220)
        // An AutoHide playlist shows none below its threshold (560 here): 470, the formula's height, leaves it
        // hidden, so the deck opens at the first row step at which it shows its 10 rows, 566 (within 4x natural).
        XCTAssertEqual(try opened(10, autoHide: 560).height, 566, "470 leaves it hidden; 566 shows 10 rows")
        // Steps of 32 from 470 stop at 598; the window's maximum, 600 (4x natural), is the only height that shows them.
        XCTAssertEqual(try opened(10, autoHide: 599).height, 600, "the maximum is tested after the last step")
    }

    /// A split view's splitter is drawn only between panes it draws: a pane given no room (no minimum, beside
    /// one that takes the row) reserves no splitter, so the pane drawn takes the whole row.
    func testASplitViewReservesNoSplitterForAPaneGivenNoRoom() throws {
        let split = item("Pane", ["Alignment": "laClient", "TextureSplitter": "Splitter"], class: "LayoutSplitView",
                         item("Wide", ["Alignment": "laClient", "SizeMinimal": "200,0", "Color": "-1"]) + item("Narrow", ["Alignment": "laClient", "Color": "-1"]))
        let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(split, pictures: [("Splitter.img", AIMPTestProject.picture(4, 4))]),
                                                         size: CGSize(width: 560, height: 46), form: "Window",
                                                         host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
        XCTAssertEqual(rects["Wide"], CGRect(x: 0, y: 0, width: 560, height: 46))
        XCTAssertNil(rects["Narrow"])
    }

    /// A pane given a zero slot that its negative `AlignmentMargins` widen keeps its content: beside a growing
    /// pane it is inset back to 100 px at x 300, not dropped.
    func testAZeroSlotPaneWidenedByItsMarginsIsStillDrawn() throws {
        let split = item("Pane", ["Alignment": "laClient"], class: "LayoutSplitView",
                         item("Grow", ["Alignment": "laClient", "SizeMinimal": "100,50", "Color": "-1"])
                         + item("Fixed", ["Alignment": "laClient", "Size": "100,50", "AlignmentMargins": "-100,0,0,0", "Color": "-1"]))
        let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(split), size: CGSize(width: 400, height: 50), form: "Window",
                                                         host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
        XCTAssertEqual(rects["Fixed"], CGRect(x: 300, y: 0, width: 100, height: 50))
    }

    /// M5's top row: beside its full title (`Full`, which grows), a fallback panel 100 px tall at least
    /// whose one control shows only while the full title does not takes no room, as AIMP 5.40 lays it
    /// out; shown, it takes its share.
    func testAClientShowingNoControlTakesNoRoom() throws {
        func fallbackWidth(shown: Bool) throws -> CGFloat {
            let control = #"<controls><control class="TextDisplay" name="Text"><properties><property name="Bindings"><link Source="Given" SourcePin="Value" TargetPin="Visibility" Expression="\#(shown ? 1 : 0)"/></property><property name="Caption" value="x"/></properties></control></controls>"#
            let fallback = item("Fallback", ["Alignment": "laClient", "SizeMinimal": "0,100"])
                .replacingOccurrences(of: "<items></items></item>", with: "<items></items>\(control)</item>")
            let row = item("Row", ["Alignment": "laClient"], item("Full", ["Alignment": "laClient", "AlignmentLevel": "1", "SizeMinimal": "100,0"]) + fallback)
            let rects = try XCTUnwrap(AIMPSkinRenderer.frame(skin(row), size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
            return try XCTUnwrap(rects["Fallback"]).width
        }
        XCTAssertEqual(try fallbackWidth(shown: false), 0)
        XCTAssertGreaterThan(try fallbackWidth(shown: true), 0)
    }

    /// Soot's side pane: an empty client over its version and credits, each held to a size of its own,
    /// takes the room they leave, so they sit at its foot; beside one that can grow it takes none.
    func testAnEmptyClientTakesWhatSizedOnesLeave() throws {
        func top(of name: String, _ last: [String: String]) throws -> CGFloat {
            let label = #"<controls><control class="TextDisplay" name="Text"><properties><property name="Caption" value="x"/></properties></control></controls>"#
            let filled = { (item: String) in item.replacingOccurrences(of: "<items></items></item>", with: "<items></items>\(label)</item>") }
            let pane = item("Pane", ["Alignment": "laLeft", "SizeMinimal": "200,0"], item("Filler", ["Alignment": "laClient"])
                + filled(item("Version", ["Alignment": "laClient", "AlignmentLevel": "1", "SizeMinimal": "0,19", "SizeMaximal": "0,19"]))
                + filled(item("About", ["Alignment": "laClient", "AlignmentLevel": "2"].merging(last) { $1 })))
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin(pane), size: CGSize(width: 400, height: 400), form: "Window",
                                                             host: AIMPSkinHostState(), state: AIMPSkinState()))
            return try XCTUnwrap(frame.namedRects[name]).minY
        }
        XCTAssertEqual(try top(of: "Version", ["SizeMaximal": "0,130"]), 251)
        XCTAssertEqual(try top(of: "About", ["SizeMaximal": "0,130"]), 270)
        XCTAssertEqual(try top(of: "Version", [:]), 0, "the last one can grow")
    }

    /// In a form the user sizes, a client that can fill only so much leaves the rest to one that can
    /// fill any: a tabbed group whose page docks at the left (Groover's sidebar), and one whose parts are all
    /// capped (Red Bias's track info, at the right in AIMP 5.40). One that only holds a docked key
    /// still shares (Unfavourable's title bar), as every client does in a form of one size.
    func testAClientGrowsNoFurtherThanWhatItHoldsCanFill() throws {
        func side(_ side: String, sizable: Bool = true, page: [String: String] = [:]) throws -> CGFloat {
            let row = item("Root", ["Alignment": "laClient"].merging(sizable ? ["SizingHitTestAreaWidth": "5"] : [:]) { $1 },
                           side + item("Page", ["Alignment": "laClient", "AlignmentLevel": "1", "SizeMinimal": "100,0"].merging(page) { $1 }))
            let loaded = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", "<layout><items>\(row)</items></layout>")]))
            let rects = try XCTUnwrap(AIMPSkinRenderer.frame(loaded, size: CGSize(width: 1000, height: 400),
                                                             host: AIMPSkinHostState(), state: AIMPSkinState())).namedRects
            let width = try XCTUnwrap(rects["Side"]).width
            XCTAssertEqual(try XCTUnwrap(rects["Page"]).width, 1000 - width, "the page fills the rest")
            return width
        }
        let docked = item("Menu", ["Alignment": "laLeft", "SizeMinimal": "320,0"])
        let group = item("Side", ["Alignment": "laClient"], class: "LayoutTabbedGroup", docked)
        XCTAssertEqual(try side(group), 320)
        XCTAssertGreaterThan(try side(group, sizable: false), 320)
        // Sized by its `Size` alone, which its least leaves out, the page keeps its slot, margins and all.
        let own = item("Menu", ["Alignment": "laLeft", "Size": "320,0", "AlignmentMargins": "10,0,5,0"])
        XCTAssertEqual(try side(item("Side", ["Alignment": "laClient"], class: "LayoutTabbedGroup", own)), 335)
        let info = item("Info", ["Alignment": "laClient", "SizeMinimal": "200,0", "SizeMaximal": "200,0"])
        XCTAssertEqual(try side(item("Side", ["Alignment": "laClient"], info)), 200)
        let uncapped = item("Info", ["Alignment": "laClient", "SizeMaximal": "200,0"]) + docked.replacingOccurrences(of: "Menu", with: "Key")
        XCTAssertGreaterThan(try side(item("Side", ["Alignment": "laClient"], uncapped)), 320, "one part has no cap")
        let growing = item("Info", ["Alignment": "laClient", "SizeMinimal": "50,0", "SizeMaximal": "200,0"])
        XCTAssertEqual(try side(item("Side", ["Alignment": "laClient"], growing)), 200, "it grows to its cap")
        XCTAssertGreaterThan(try side(item("Side", ["Alignment": "laClient"], docked)), 320)
        // A panel docked along the row takes the room it is laid in, whatever the parts in it stop at.
        let key = item("Key", ["Alignment": "laLeft", "Size": "320,0", "AlignmentMargins": "10,0,5,0"],
                       item("Ink", ["Alignment": "laRight", "SizeMinimal": "100,20", "SizeMaximal": "100,0", "Color": "-1"]))
        XCTAssertEqual(try side(item("Side", ["Alignment": "laClient"], key)), 335)
        // What it holds counts as it is docked: down a column, clients take the widest one's; along a row, they add up.
        func capped(_ name: String, _ width: Int) -> String { item(name, ["Alignment": "laClient", "SizeMinimal": "50,20", "SizeMaximal": "\(width),0"]) }
        let two = capped("One", 200) + capped("Two", 150)
        XCTAssertEqual(try side(item("Side", ["Alignment": "laClient", "LayoutDirection": "ldVertical"], two)), 200)
        XCTAssertEqual(try side(item("Side", ["Alignment": "laClient", "LayoutDirection": "ldHorizontal"], two)), 350)
        // A client's own `Size` stops it as its `SizeMaximal` does.
        let sized = item("One", ["Alignment": "laClient", "Size": "200,0"])
        XCTAssertEqual(try side(item("Side", ["Alignment": "laClient"], sized)), 200)
        // A docked page with no size of its own fills its group, so it bounds nothing.
        let filling = item("Menu", ["Alignment": "laLeft"], item("Key", ["Alignment": "laClient", "SizeMinimal": "320,0"]))
        XCTAssertGreaterThan(try side(item("Side", ["Alignment": "laClient"], class: "LayoutTabbedGroup", filling)), 320)
        // With no client left to fill any room, each grows as before: beside a page that stops at 500, none is left blank.
        XCTAssertEqual(try side(group, page: ["Color": "-1", "SizeMaximal": "500,0"]), 610)
    }

    /// A client whose docked form holds an item named like the site that holds it is asked once how much it can fill.
    func testAClientThatHoldsItselfIsMeasuredOnce() throws {
        let site = item("Site", ["Alignment": "laClient", "ControlName": "PlaylistFrame", "SizeMinimal": "50,0"], class: "LayoutDockSite")
        let row = item("Root", ["Alignment": "laClient", "SizingHitTestAreaWidth": "5"], site + item("Page", ["Alignment": "laClient", "SizeMinimal": "100,0"]))
        let docked = item("Site", ["Alignment": "laClient", "SizeMinimal": "50,0"], class: "LayoutDockSite")
        let loaded = try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", "<layout><items>\(row)</items></layout>"), ("PlaylistFrame.xml", "<layout><items>\(docked)</items></layout>"),
        ]))
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: loaded, host: AIMPSkinHostState(), state: AIMPSkinState()))
        XCTAssertNotNil(layout.tree(size: CGSize(width: 1000, height: 400)))
        let holder = try XCTUnwrap(loaded.index.form(nil)?.item(named: "Site"))
        XCTAssertNil(layout.usableRoom(holder, horizontal: true))
    }

    /// A side panel `AutoHide` shows only in a wider deck than its `SizeMaximal` allows takes no height:
    /// Red House's cover had 240 blank px under it for two of them (AIMP 5.40: none, at 1000 and 1700 px).
    func testAPanelTooWideADeckEverShowsTakesNoHeight() throws {
        func height(_ most: String) throws -> CGFloat {
            let side = item("Info", ["Alignment": "laLeft", "AutoHide": "True", "AutoHideParentSizeThreshold": "460", "SizeMinimal": "230,240"])
            let deck = item("Deck", ["SizeMaximal": most, "SizeMinimal": "200,230"], item("Cover", ["SizeMinimal": "200,230"]) + side)
            let loaded = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", "<layout><items>\(deck)</items></layout>")]))
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: loaded, host: AIMPSkinHostState(), state: AIMPSkinState()))
            let made = try XCTUnwrap(loaded.index.byName["Deck"].flatMap { if case .item(let item) = $0 { item } else { nil } })
            // Drawn in a wider window by the same rule as it is measured.
            let shown = layout.layout(made, in: CGRect(x: 0, y: 0, width: 1000, height: 500)).contains { $0.0.name == "Info" }
            XCTAssertEqual(shown, most == "500,0")
            return layout.size(made).height
        }
        XCTAssertEqual(try height("400,0"), 230)
        XCTAssertEqual(try height("500,0"), 470, "a deck that can reach it keeps their room")
    }

    /// AIMP 5.40 ends a fixed label's long text in "..." in the box the skin gave it (Groover's row of
    /// frequencies, which ran over the preamp's); only one with `AutoSize` is as wide as its text.
    func testAFixedLabelKeepsItsBox() throws {
        func width(_ properties: String) throws -> CGFloat {
            let label = #"<controls><control class="TextDisplay" name="Text"><properties><property name="Template" value="31   63   87   128   175   250"/>\#(properties)</properties></control></controls>"#
            let loaded = try skin(item("Pane", ["Alignment": "laClient"]).replacingOccurrences(of: "<items></items></item>", with: "<items></items>\(label)</item>"))
            let control = try XCTUnwrap(loaded.index.byName["Text"].flatMap { if case .control(let control) = $0 { control } else { nil } })
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: loaded, host: AIMPSkinHostState(), state: AIMPSkinState()))
            return layout.autoSized(CGRect(x: 0, y: 0, width: 40, height: 20), control).width
        }
        XCTAssertEqual(try width(""), 40)
        XCTAssertGreaterThan(try width(#"<property name="AutoSize" value="csWidth"/>"#), 40)
    }

    /// A wrapping text sized to its lines is measured in the box it is painted in: its picture's
    /// content margins narrow it, and their top and bottom add to its height.
    func testWrappedTextIsMeasuredInsideItsContentMargins() throws {
        let text = "one two three four five six seven eight nine ten"
        let label = #"<controls><control class="TextDisplayEx" name="Text"><properties><property name="Layout" value="MultiLine"/><property name="AutoSize" value="csHeight"/><property name="Caption" value="\#(text)"/></properties></control></controls>"#
        let loaded = try skin(item("Pane", ["Alignment": "laClient"]).replacingOccurrences(of: "<items></items></item>", with: "<items></items>\(label)</item>"))
        let control = try XCTUnwrap(loaded.index.byName["Text"].flatMap { if case .control(let control) = $0 { control } else { nil } })
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: loaded, host: AIMPSkinHostState(), state: AIMPSkinState()))
        func height(_ width: CGFloat, _ margins: AIMPSkinImage.Margins? = nil) -> CGFloat {
            layout.autoSized(CGRect(x: 0, y: 0, width: width, height: 10), control, margins: margins).height
        }
        XCTAssertGreaterThan(height(100), height(1000))
        XCTAssertEqual(height(200, .init(left: 60, top: 3, right: 40, bottom: 4)), height(100) + 7)
    }
}
