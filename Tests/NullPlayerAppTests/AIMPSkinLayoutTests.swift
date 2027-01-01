import Foundation
import XCTest
@testable import NullPlayer

/// Dock sites and the layout: docking, clients, tabbed groups and the sizes they add up to.
final class AIMPSkinLayoutTests: XCTestCase {
    // MARK: - Dock sites

    func testDockSitesMountTheFormsTheyName() throws {
        let main = try AIMPTestProject.node("""
        <layout><items>
          <item class="LayoutDockSite" name="PlaylistSite">
            <properties>
              <property name="ControlName" value="PlaylistFrame"/>
              <property name="ContentExtends" value="6,6,6,6"/>
            </properties>
          </item>
          <item class="LayoutDockSite" name="LibrarySite">
            <properties>
              <property name="AllowedForms" default="MusicLibraryFrame"/>
              <property name="InitialDocked" value="False"/>
            </properties>
          </item>
          <item class="LayoutDockSite" name="Spare">
            <properties><property name="AllowedForms" default="Visuals"/></properties>
          </item>
        </items></layout>
        """)
        let playlist = try AIMPTestProject.node("<layout><items><item name=\"PlaylistClient\"/></items></layout>")
        let library = try AIMPTestProject.node("<layout><items><item name=\"LibraryClient\"/></items></layout>")
        let sites = AIMPSkinDockSites.sites(in: main) { name in ["PlaylistFrame": playlist, "MusicLibraryFrame": library][name].map { (name, $0) } }

        XCTAssertEqual(Set(sites.keys), ["PlaylistSite", "LibrarySite"], "a site whose form the skin lacks holds nothing")
        XCTAssertEqual(sites["LibrarySite"]?.site.form, "MusicLibraryFrame")
        XCTAssertEqual(sites["PlaylistSite"]?.site.initiallyDocked, true)
        XCTAssertEqual(sites["LibrarySite"]?.site.initiallyDocked, false, "InitialDocked False starts it as a window")
        let holder = sites["PlaylistSite"]?.holder
        XCTAssertEqual(holder?["name"], "PlaylistFrame", "the form's keys show and hide it by its name")
        XCTAssertEqual(holder?.properties["AlignmentMargins"]?["value"], "-6,-6,-6,-6", "ContentExtends lays it out past the site")
        XCTAssertEqual(holder?.child("items")?.children("item").first?["name"], "PlaylistClient")

        let forms = ["PlaylistFrame": playlist, "MusicLibraryFrame": library]
        let companions = ["PlaylistFrame", "MusicLibraryFrame"].map {
            AIMPSkin.Companion(name: $0, title: $0, initiallyVisible: true, role: .other)
        }
        let index = AIMPSkinIndex(main: main, companions: companions, forms: forms, schema: nil, sites: sites)
        XCTAssertEqual(index.siteOf["PlaylistFrame"], "PlaylistSite")
        XCTAssertEqual(index.parentOf["PlaylistSite"], nil, "a top-level item sits in the form")
        XCTAssertNotNil(index.byName["PlaylistClient"])
    }

    /// A dock site naming a schema form in another case (`playlistframe`) holds that form, under the
    /// companion's name: one companion, docked, not a second one of the same form.
    func testADockSiteSpellingAFormOtherwiseHoldsThatForm() throws {
        let skin = try AIMPTestProject.skin([
            ("AIMPMainForm.xml", Data(#"<layout><items><item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laClient"/><property name="ControlName" value="playlistframe"/></properties></item></items></layout>"#.utf8)),
            ("Schema.xml", Data(#"<schema><forms><form name="PlaylistFrame" master="AIMPMainForm"/></forms></schema>"#.utf8)),
            ("PlaylistFrame.xml", Data(#"<form name="PlaylistFrame"><control name="List" class="Playlist" link="Playlist"/></form>"#.utf8)),
        ])
        XCTAssertEqual(skin.companions.map(\.name), ["PlaylistFrame"])
        XCTAssertEqual(skin.index.sites["Site"]?.form, "PlaylistFrame")
        XCTAssertEqual(skin.index.siteOf["PlaylistFrame"], "Site")
    }

    /// A form only a dock site names stands for what its lists are, as a schema-listed one does: a
    /// docked playlist is the skin's playlist, though it opens no window of its own.
    func testADockOnlyFormWithAPlaylistIsThePlaylist() throws {
        let skin = try AIMPTestProject.skin([
            ("AIMPMainForm.xml", Data(#"<layout><items><item class="LayoutDockSite" name="Site"><properties><property name="Alignment" value="laClient"/><property name="ControlName" value="DockedList"/></properties></item></items></layout>"#.utf8)),
            ("DockedList.xml", Data(#"<form name="DockedList"><control name="List" class="Playlist" link="Playlist"/></form>"#.utf8)),
        ])
        let docked = try XCTUnwrap(skin.companions(.playlist).first)
        XCTAssertEqual(docked.name, "DockedList")
        XCTAssertFalse(docked.ownWindow)
    }

    // MARK: - Layout

    func testClientItemsShareTheirParentSideBySide() throws {
        func item(_ xml: String) throws -> AIMPNode { try AIMPTestProject.node("<item><properties>\(xml)</properties></item>") }
        let fixed = try item("<property name=\"SizeMinimal\" value=\"100,0\"/><property name=\"SizeMaximal\" value=\"100,0\"/>")
        let late = try item("<property name=\"AlignmentLevel\" value=\"2\"/><property name=\"AlignmentMargins\" value=\"10,0,0,0\"/>")
        let grows = try item("<property name=\"AlignmentLevel\" value=\"1\"/>")
        let slots = AIMPSkinAlignment.share(CGRect(x: 0, y: 0, width: 300, height: 50), among: [fixed, grows, late].map { AIMPSkinItem.Layout($0, parentIsRow: true) },
                                       vertical: false, gap: 0)

        XCTAssertEqual(slots[0], CGRect(x: 0, y: 0, width: 100, height: 50), "a fixed group keeps its width (Office 2016's ribbon)")
        XCTAssertEqual(slots[1], CGRect(x: 100, y: 0, width: 95, height: 50), "the growing ones split the rest, laid out in the order given")
        XCTAssertEqual(slots[2], CGRect(x: 195, y: 0, width: 105, height: 50), "margins included in the slot")
        let stacked = AIMPSkinAlignment.share(CGRect(x: 0, y: 0, width: 50, height: 200), among: [grows, grows].map { AIMPSkinItem.Layout($0, parentIsRow: true) },
                                         vertical: true, gap: 0)
        XCTAssertEqual(stacked.map(\.minY), [0, 100], "under ldVertical one above another")
    }

    /// A split view's panes share the rest by their minimums, one with none taking none (M5's Mini Player: its
    /// seek bar 200, its title 80 and a second title 0; AIMP 5.40 at 780 and 1,410 px, #1384); with none at all, evenly.
    func testASplitViewsPanesShareByTheirMinimums() throws {
        func pane(_ width: Int, maximum: Int? = nil) throws -> AIMPSkinItem.Layout {
            let cap = maximum.map { #"<property name="SizeMaximal" value="\#($0),0"/>"# } ?? ""
            return AIMPSkinItem.Layout(try AIMPTestProject.node(#"<item><properties><property name="SizeMinimal" value="\#(width),0"/>\#(cap)</properties></item>"#), parentIsRow: true)
        }
        func widths(_ panes: [(Int, Int?)]) throws -> [CGFloat] {
            AIMPSkinAlignment.share(CGRect(x: 0, y: 0, width: 560, height: 46), among: try panes.map { try pane($0.0, maximum: $0.1) }, vertical: false,
                                    byMinimum: true, gap: 0).map(\.width)
        }
        XCTAssertEqual(try widths([(200, nil), (80, nil), (0, nil)]), [400, 160, 0])
        XCTAssertEqual(try widths([(0, nil), (0, nil)]), [280, 280])
        // A capped pane's surplus goes to the rest, but not to one with no minimum: it takes none.
        XCTAssertEqual(try widths([(200, 300), (0, nil)]), [300, 0])
    }

    func testClientsHoldWhatTheyNeed() throws {
        let free = try AIMPTestProject.node(#"<item><properties><property name="Alignment" value="laClient"/></properties></item>"#)
        // LX-tix: a cover and info panel needing 400 px of a 420-px row, beside an empty client.
        let slots = AIMPSkinAlignment.share(CGRect(x: 0, y: 0, width: 420, height: 50), among: [free, free].map { AIMPSkinItem.Layout($0, parentIsRow: true) }, vertical: false,
                                          minimums: [400, 0], gap: 0)
        XCTAssertEqual(slots.map(\.width), [410, 10], "the content minimum, then the rest evenly")
    }

    func testDockedChildrenAddUp() {
        let bar = CGSize(width: 300, height: 20), panel = CGSize(width: 50, height: 100), list = CGSize(width: 200, height: 80)
        let docked: [(dock: AIMPSkinDock?, size: CGSize)] = [(.top, bar), (.left, panel), (.client, list), (nil, bar)]
        XCTAssertEqual(AIMPSkinAlignment.aggregate(docked, clients: .share(row: true, gap: 0)), CGSize(width: 300, height: 140),
                       "bars and undocked items stack over the panels beside the client")
        let clients: [(dock: AIMPSkinDock?, size: CGSize)] = [(.client, panel), (.client, list)]
        XCTAssertEqual(AIMPSkinAlignment.aggregate(clients, clients: .share(row: true, gap: 0)), CGSize(width: 250, height: 100), "along the row")
        XCTAssertEqual(AIMPSkinAlignment.aggregate(clients, clients: .share(row: false, gap: 0)), CGSize(width: 200, height: 180), "down it")
        XCTAssertEqual(AIMPSkinAlignment.aggregate(clients, clients: .overlap), CGSize(width: 200, height: 100), "as alternatives")
    }

    func testTabbedGroupsTakePartByTheirPages() throws {
        let group = """
        <item name="Pages" class="LayoutTabbedGroup"><items>
          <item name="First"><properties><property name="Visible" value="False"/></properties></item>
          <item name="Second"/>
          <item name="Third"><properties><property name="AutoHide" value="True"/><property name="Visible" value="False"/></properties></item>
        </items></item>
        """
        let index = AIMPSkinIndex(main: try AIMPTestProject.node("<layout><items>\(group)</items></layout>"), companions: [], schema: nil)
        let read = try XCTUnwrap(index.form(nil)?.item(named: "Pages"))
        func names(_ choice: AIMPSkinAlignment.Pages, _ shown: (AIMPSkinItem) -> Bool) -> [String] {
            AIMPSkinAlignment.participants(read.items, of: read, pages: choice, index: index, isShown: shown).compactMap(\.name)
        }
        XCTAssertEqual(names(.everyElseFirst) { _ in false }, ["First"], "none shown: the first still measures")
        XCTAssertEqual(names(.active { _ in 2 }) { AIMPSkinAlignment.startsShown($0, in: index) }, ["Third"], "the active page alone")
        XCTAssertEqual(index.initialPages["Pages"], 1, "a group starts on its first page saved shown")
        XCTAssertFalse(index.hiddenItems.contains("Third"))
    }

    /// An unopened form's tabbed group follows its own `ActivePage` link, unless a shown group of
    /// the name came first; and a name a shown form holds is not elsewhere, though an unopened one
    /// repeats it.
    func testUnopenedFormsGroupsKeepTheirPageLinksAndShownNamesStayHere() throws {
        func group(_ name: String, link: String?) -> String {
            let bindings = link.map { #"<properties><property name="Bindings"><link Source="\#($0)" SourcePin="Position" TargetPin="ActivePage"/></property></properties>"# } ?? ""
            return #"<item name="\#(name)" class="LayoutTabbedGroup">\#(bindings)<items><item name="\#(name)A"/><item name="\#(name)B"/></items></item>"#
        }
        let main = try AIMPTestProject.node("<layout><items>\(group("Shared", link: nil))<item name=\"Here\"/></items></layout>")
        let hidden = try AIMPTestProject.node("<layout><items>\(group("Hidden", link: "Mode"))\(group("Shared", link: "Mode"))<item name=\"Here\"/></items></layout>")
        let index = AIMPSkinIndex(main: main, companions: [], schema: nil, unopened: [(name: "Tray", form: hidden)])
        XCTAssertNotNil(index.pageLinks["Hidden"], "the unopened form's group's link")
        XCTAssertNil(index.pageLinks["Shared"], "the shown namesake keeps its own, none")
        XCTAssertTrue(index.elsewhere.contains("Tray"))
        XCTAssertTrue(index.elsewhere.contains("Hidden"))
        XCTAssertFalse(index.elsewhere.contains("Here"), "held by a shown form too")
    }

    /// A control a dock site cuts shows its tooltip and hears the pointer only where it is in
    /// sight; its pointer handlers still measure `X` and `Y` from its whole rect.
    func testADockSitesCutReachesTheTooltipsAndPointerHandlersItHolds() throws {
        let main = try AIMPTestProject.node(#"<layout><items><item name="Site" class="LayoutDockSite"><controls><control name="Lamp" class="Button"><properties><property name="OnMouseEnter" value="LampEnter"/></properties></control></controls></item></items></layout>"#)
        let index = AIMPSkinIndex(main: main, companions: [], schema: nil)
        let form = try XCTUnwrap(index.form(nil))
        let site = try XCTUnwrap(form.item(named: "Site")), lamp = try XCTUnwrap(site.controls.first)
        let whole = CGRect(x: 0, y: 0, width: 100, height: 100), inSight = CGRect(x: 0, y: 0, width: 100, height: 50)
        let control = AIMPSkinLayout.Control(control: lamp, image: nil, placed: whole, rect: whole, cut: nil, look: .picture, targets: [],
                                             hint: "Tip", gauges: [:], controls: [])
        let held = AIMPSkinLayout.Item(item: site, rect: inSight, controls: [control], items: [])
        let tree = AIMPSkinLayout.Tree(root: .init(item: form, rect: whole, controls: [], items: [held]), rootIsItem: false, autoHidden: [])
        let offers = tree.offers
        XCTAssertEqual(offers.hints.map(\.rect), [inSight], "no tooltip over the hidden half")
        let handlers = try XCTUnwrap(offers.mouseHandlers.first)
        XCTAssertEqual(handlers.rect, whole, "X and Y from the whole control")
        XCTAssertTrue(handlers.contains(CGPoint(x: 50, y: 25)))
        XCTAssertFalse(handlers.contains(CGPoint(x: 50, y: 75)), "not heard over the hidden half")
    }

    /// A counter a key fires is a command only while nothing reads it: an unopened form's tabbed
    /// group reading it through its `ActivePage` makes it no command.
    func testAnUnopenedGroupsPageLinkReadsItsCounter() throws {
        func key(_ counter: String) -> String {
            #"<control name="Key\#(counter)" class="Button"><properties><property name="Bindings"><link Source="\#(counter)" SourcePin="Position" TargetPin="Action"/></property></properties></control>"#
        }
        let main = try AIMPTestProject.node("<layout><items><item name=\"Deck\"><controls>\(key("Mode"))\(key("Other"))</controls></item></items></layout>")
        let hidden = try AIMPTestProject.node(#"<layout><items><item name="Modes" class="LayoutTabbedGroup"><properties><property name="Bindings"><link Source="Mode" SourcePin="Position" TargetPin="ActivePage"/></property></properties><items><item name="ModeA"/><item name="ModeB"/></items></item></items></layout>"#)
        let index = AIMPSkinIndex(main: main, companions: [], schema: nil, unopened: [(name: "Tray", form: hidden)])
        XCTAssertFalse(index.commandCounters.contains("Mode"), "read by the unopened group's page")
        XCTAssertTrue(index.commandCounters.contains("Other"), "fired and read by nothing")
    }

    /// A frame's size and the least size measure an item alike: what it holds docked, each child in
    /// its slot with its `AlignmentMargins`, as the layout then places it. (The frame's measure used
    /// to leave the margins out of a pictureless holder, so its bar was inset to half its height.)
    @MainActor func testFrameAndLeastSizesCountChildMargins() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item name="Holder"><properties><property name="Alignment" value="laTop"/></properties><items>
            <item name="Bar"><properties><property name="Alignment" value="laTop"/><property name="Size" value="100,20"/>
              <property name="SizeMinimal" value="100,20"/><property name="AlignmentMargins" value="5,5,5,5"/></properties></item>
          </items></item>
        </items></layout>
        """)
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
        let holder = try XCTUnwrap(skin.index.form(nil)?.item(named: "Holder"))
        XCTAssertEqual(layout.size(holder), CGSize(width: 110, height: 30))
        XCTAssertEqual(layout.leastSize(holder), layout.size(holder))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 200, height: 100)))
        let bar = try XCTUnwrap(tree.root.items.first?.items.first)
        XCTAssertEqual(bar.rect, CGRect(x: 5, y: 5, width: 190, height: 20), "the bar keeps its 20 px inside its margins")
    }

    /// An item that keeps its size (`AutoSize` False) but gives no height stands as tall as what it holds over
    /// the client beside it, as AIMP 5.40 draws Mizizi Twiga V3's deck over its playlist, which covered it.
    @MainActor func testAnItemWithNoHeightOfItsOwnStandsOverTheClient() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item name="Deck"><properties><property name="AutoSize" value="False"/><property name="SizeMinimal" value="200,0"/></properties><items>
            <item name="Face"><properties><property name="Alignment" value="laTop"/><property name="Size" value="200,60"/></properties></item>
          </items></item>
          <item name="List"><properties><property name="Alignment" value="laClient"/></properties></item>
        </items></layout>
        """)
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
        let items = try XCTUnwrap(layout.tree(size: CGSize(width: 200, height: 150))).root.items
        XCTAssertEqual(items.map(\.rect), [CGRect(x: 0, y: 0, width: 200, height: 60), CGRect(x: 0, y: 60, width: 200, height: 90)])
    }

    /// An item whose negative margins leave it a slot of 0 or less still sits at its margins at its
    /// own size, and the run moves on by the slot: hm Touch's 30-px title-bar fill, 227 px above its
    /// display, stood 424 px tall over the display instead. Seen in AIMP 5.40 on `laTop` and with no
    /// `Alignment`; the other edges follow the same rule. What is left once docked items overrun
    /// their holder is no room: a client there has none, under the deck at its margins, not the
    /// overrun read flipped (ad-repo/nullplayer#896).
    @MainActor func testAnItemPulledBackByItsMarginsKeepsItsSize() throws {
        func rects(_ children: String) throws -> [String: CGRect] {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items>
              <item name="Holder"><properties><property name="Alignment" value="laTop"/><property name="Size" value="200,100"/></properties>
                <items>\(children)</items></item>
            </items></layout>
            """)
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
            let holder = try XCTUnwrap(layout.tree(size: CGSize(width: 200, height: 100))?.root.items.first)
            return Dictionary(uniqueKeysWithValues: holder.items.map { ($0.item.name ?? "", $0.rect) })
        }
        func item(_ name: String, _ alignment: String?, margins: String, level: Int = 0, size: String = "30,30") -> String {
            let docked = alignment.map { #"<property name="Alignment" value="\#($0)"/>"# } ?? ""
            return """
            <item name="\(name)"><properties>\(docked)<property name="Size" value="\(size)"/>
              <property name="AlignmentLevel" value="\(level)"/><property name="AlignmentMargins" value="\(margins)"/></properties></item>
            """
        }
        let top = try rects(item("Strip", "laTop", margins: "10,-50,10,0") + item("Bar", "laTop", margins: "0,0,0,0", level: 1, size: "200,20"))
        XCTAssertEqual(top["Strip"], CGRect(x: 10, y: -50, width: 180, height: 30), "30 px tall, 50 px above the run")
        XCTAssertEqual(top["Bar"], CGRect(x: 0, y: -20, width: 200, height: 20), "the run moved on by the strip's -20-px slot")
        XCTAssertEqual(try rects(item("Foot", "laBottom", margins: "10,0,10,-50"))["Foot"], CGRect(x: 10, y: 120, width: 180, height: 30))
        XCTAssertEqual(try rects(item("Side", "laLeft", margins: "-50,0,10,0"))["Side"], CGRect(x: -50, y: 0, width: 30, height: 100))
        XCTAssertEqual(try rects(item("Side", "laRight", margins: "10,0,-50,0"))["Side"], CGRect(x: 220, y: 0, width: 30, height: 100))
        XCTAssertEqual(try rects(item("Loose", nil, margins: "10,-50,10,0"))["Loose"], CGRect(x: 10, y: -50, width: 180, height: 30),
                       "an item with no `Alignment` alike")
        let over = try rects(item("Deck", "laTop", margins: "0,0,0,0", size: "200,130") + item("Fill", "laClient", margins: "5,5,5,5"))
        XCTAssertEqual(over["Fill"], CGRect(x: 5, y: 135, width: 190, height: 0), "no room: under the 130-px deck, at its margins")
    }

    /// A main form gives the form docked in it at least its site's `SizeMinimal`: the deck docked
    /// over the site keeps its size and the window grows, rather than cutting the docked playlist
    /// to a strip (Trident 3).
    @MainActor func testAMainFormHoldsItsDockedFormAtItsSiteMinimum() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutDockSite" name="PlaylistFrameSite"><properties><property name="Alignment" value="laClient"/>
            <property name="ControlName" value="PlaylistFrame"/><property name="SizeMinimal" value="100,120"/></properties></item>
          <item name="Main"><items>
            <item name="Deck"><properties><property name="Size" value="100,100"/></properties></item>
          </items></item>
        </items></layout>
        """, entries: [("PlaylistFrame.xml", #"<layout><items><item name="PlaylistClient"/></items></layout>"#)])
        XCTAssertEqual(skin.index.siteOf["PlaylistFrame"], "PlaylistFrameSite")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        XCTAssertEqual(size.height, 220, "the 100-px deck over the site's 120")
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
        XCTAssertEqual(layout.tree(size: size)?.offers.namedRects["PlaylistFrameSite"]?.height, 120)
    }

    /// A docked form holding an item named like the site that holds it, a site of its own or not,
    /// is laid out once: the site does not hold the form again inside itself.
    @MainActor func testADockedFormNamingItsOwnSiteIsLaidOutOnce() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items>
          <item class="LayoutDockSite" name="PlaylistFrameSite"><properties><property name="Alignment" value="laClient"/>
            <property name="ControlName" value="PlaylistFrame"/></properties></item>
        </items></layout>
        """, entries: [("PlaylistFrame.xml", """
        <layout><items>
          <item class="LayoutDockSite" name="PlaylistFrameSite"><properties><property name="ControlName" value="PlaylistFrame"/></properties></item>
          <item name="PlaylistFrameSite"/>
          <item name="PlaylistClient"><properties><property name="Size" value="50,50"/></properties></item>
        </items></layout>
        """)])
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 200, height: 200)))
        func count(_ name: String, in item: AIMPSkinLayout.Item) -> Int {
            (item.item.name == name ? 1 : 0) + item.items.reduce(0) { $0 + count(name, in: $1) }
        }
        XCTAssertEqual(count("PlaylistFrame", in: tree.root), 1)
        XCTAssertEqual(count("PlaylistClient", in: tree.root), 1)
        XCTAssertEqual(layout.size(tree.root.item), CGSize(width: 50, height: 50), "measured once too")
        XCTAssertFalse(layout.isHollow(tree.root.item, horizontal: true))
    }

    /// An eight-frame key (four frames off, four on) its `Accessibility` turns off shows the disabled
    /// frame of the run its `State` shows: on, the fourth of the lit run (7), not the off run's (3).
    @MainActor func testADisabledEightFrameKeyKeepsItsStatesRun() throws {
        func frame(state: Int) throws -> Int? {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,50"/></properties>
              <controls><control class="Button" name="Key"><properties><property name="Bindings">
                <link Source="acPlayerPlay" SourcePin="Action" TargetPin="Action"/>
                <link Source="Given" SourcePin="Value" TargetPin="State" Expression="\(state)"/>
                <link Source="Given" SourcePin="Value" TargetPin="Accessibility" Expression="0"/></property>
                <property name="Skin" value="Key"/><property name="PlaceInfo" margins="0,0,0,0" Size="20,10"/></properties></control></controls>
            </item></items></layout>
            """, files: [("Key.img", AIMPTestProject.picture(20, 80, frames: 8))])
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
            guard case .key(_, let frame, _)? = layoutControl(named: "Key", in: tree.root)?.look else { return nil }
            return frame
        }
        XCTAssertEqual(try frame(state: 0), 3, "off: the off run's disabled frame")
        XCTAssertEqual(try frame(state: 1), 7, "on: the lit run's disabled frame")
    }

    func testCounterRunLengthDoesNotOverflowOnAHugeModule() {
        XCTAssertEqual(AIMPSkinLayout.counterRunLength(count: 12, module: 3), 4)
        XCTAssertNil(AIMPSkinLayout.counterRunLength(count: 12, module: 2305843009213693952))
        XCTAssertNil(AIMPSkinLayout.counterRunLength(count: 12, module: 1))
        XCTAssertNil(AIMPSkinLayout.counterRunLength(count: 13, module: 3))
    }

    /// A key whose `State` is a counter's position, its picture four frames a position, shows that
    /// position's run: AIMP 5.40 draws AIMPshield's `colormain` (28 frames, a 7-position counter at
    /// 3) at frame 12, the white shield, not frame 0 (row 114).
    @MainActor func testAKeyWithFourFramesAPositionShowsItsCountersRun() throws {
        func frame(frames: Int, module: Int = 3) throws -> Int? {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,50"/></properties>
              <controls><control class="Button" name="Key"><properties><property name="Bindings">
                <link Source="Look" SourcePin="Position" TargetPin="Action" Expression="Value+ScrollDelta"/>
                <link Source="Look" SourcePin="Position" TargetPin="State"/></property>
                <property name="Skin" value="Key"/><property name="PlaceInfo" margins="0,0,0,0" Size="20,10"/></properties></control></controls>
            </item></items></layout>
            """, files: [("Key.img", AIMPTestProject.picture(20, 10 * frames, frames: frames))], schema: """
            <providers><provider name="Look" class="LogicalOperatorCounter"><properties>
              <property name="Module" value="\(module)"/><property name="PositionDefault" value="2"/></properties></provider></providers>
            """)
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
            guard case .key(_, let frame, _)? = layoutControl(named: "Key", in: tree.root)?.look else { return nil }
            return frame
        }
        XCTAssertEqual(try frame(frames: 12), 8, "position 2's run of four")
        XCTAssertEqual(try frame(frames: 5), 0, "five frames over three positions are no runs of four")
    }

    /// Stopped, a seek bar draws no thumb, as AIMP 5.40's Golden Lady, AIMP Bento and Himera 1.1
    /// show none; playing or paused it does, and a volume slider has one either way.
    @MainActor func testAStoppedSeekBarDrawsNoThumb() throws {
        func thumb(_ name: String, _ state: AIMPSkinPlayerSnapshot.PlayState) throws -> Bool? {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,50"/></properties>
              <controls>
                <control class="SeekBar" name="Seek"><properties><property name="Skin" value="Track"/><property name="SkinThumb" value="Thumb"/>
                  <property name="PlaceInfo" margins="0,0,0,0" Size="60,10"/></properties></control>
                <control class="SliderHorizontal" name="Volume"><properties><property name="Bindings"><link Source="prvVolume" SourcePin="Action" TargetPin="Action"/></property>
                  <property name="Skin" value="Track"/><property name="SkinThumb" value="Thumb"/><property name="PlaceInfo" margins="0,20,0,0" Size="60,10"/></properties></control>
                <control class="SliderHorizontal" name="Position"><properties><property name="Bindings"><link Source="prvPlayerState" SourcePin="Action" TargetPin="Action"/></property>
                  <property name="Skin" value="Track"/><property name="SkinThumb" value="Thumb"/><property name="PlaceInfo" margins="0,40,0,0" Size="60,10"/></properties></control>
              </controls>
            </item></items></layout>
            """, files: [("Track.img", AIMPTestProject.picture(60, 10)), ("Thumb.img", AIMPTestProject.picture(6, 10))])
            var host = AIMPSkinHostState()
            host.player.playState = state
            let tree = try XCTUnwrap(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init())).tree(size: CGSize(width: 100, height: 50)))
            guard case .slider(_, _, let thumb)? = layoutControl(named: name, in: tree.root)?.look else { return nil }
            return thumb != nil
        }
        XCTAssertEqual(try thumb("Seek", .stopped), false)
        XCTAssertEqual(try thumb("Seek", .playing), true)
        XCTAssertEqual(try thumb("Seek", .paused), true)
        XCTAssertEqual(try thumb("Volume", .stopped), true)
        XCTAssertEqual(try thumb("Position", .stopped), false, "a slider moving the position is a seek bar too")
        XCTAssertEqual(try thumb("Position", .playing), true)
    }

    /// A key with a fixed `Frame` and no click shows that frame, and its disabled frame once its
    /// `Accessibility` turns it off (`turnedOff` is checked before the fixed frame).
    @MainActor func testAFixedFrameKeyShowsItsDisabledFrameWhenTurnedOff() throws {
        func frame(accessibility: String?) throws -> Int? {
            let link = accessibility.map { #"<link Source="Given" SourcePin="Value" TargetPin="Accessibility" Expression="\#($0)"/>"# } ?? ""
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,50"/></properties>
              <controls><control class="Button" name="Key"><properties><property name="Bindings">\(link)</property>
                <property name="Skin" value="Key"/><property name="Frame" value="2"/>
                <property name="PlaceInfo" margins="0,0,0,0" Size="20,10"/></properties></control></controls>
            </item></items></layout>
            """, files: [("Key.img", AIMPTestProject.picture(20, 80, frames: 4))])
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
            guard case .key(_, let frame, _)? = layoutControl(named: "Key", in: tree.root)?.look else { return nil }
            return frame
        }
        XCTAssertEqual(try frame(accessibility: nil), 2, "on: the fixed frame")
        XCTAssertEqual(try frame(accessibility: "1"), 2, "on, given 1: the fixed frame")
        XCTAssertEqual(try frame(accessibility: "0"), 3, "off: the disabled frame, over the fixed one")
    }

    /// A key's caption is drawn in its state's font: AndroEvolution's sidebar glyphs light blue in
    /// their `Disabled` font while their page shows, and are grey in `Normal` otherwise; a state the
    /// skin leaves empty draws as `Normal`.
    @MainActor func testAKeysCaptionTakesItsStatesFont() throws {
        func color(accessibility: String, hot: String = #"<property name="Color" value="4278255360"/>"#,
                   hovered: Bool = false) throws -> UInt32? {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,50"/></properties>
              <controls><control class="Button" name="Key"><properties><property name="Bindings">
                <link Source="acPlayerPlay" SourcePin="Action" TargetPin="Action"/>
                <link Source="Given" SourcePin="Value" TargetPin="Accessibility" Expression="\(accessibility)"/></property>
                <property name="Caption" value="x"/><property name="PlaceInfo" margins="0,0,0,0" Size="20,10"/>
                <property name="Fonts"><property name="Normal"><property name="Color" value="4286611584"/></property>
                  <property name="Hot">\(hot)</property>
                  <property name="Disabled"><property name="Color" value="4282488563"/></property></property>
              </properties></control></controls>
            </item></items></layout>
            """)
            var interaction = AIMPSkinInteraction()
            if hovered, case .control(let control)? = skin.index.byName["Key"] { interaction.hovered = control.id }
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()), interaction: interaction)
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
            guard case .key(_, _, let caption)? = layoutControl(named: "Key", in: tree.root)?.look else { return nil }
            return caption.font.color
        }
        let normal = try color(accessibility: "1")
        let disabled = AIMPSkinFont(try AIMPTestProject.node(#"<property><property name="Color" value="4282488563"/></property>"#), resources: [:])
        XCTAssertEqual(try color(accessibility: "0"), disabled.color, "turned off: Disabled")
        XCTAssertNotEqual(try color(accessibility: "0"), normal)
        XCTAssertNotEqual(try color(accessibility: "1", hovered: true), normal, "under the pointer: Hot")
        XCTAssertEqual(try color(accessibility: "1", hot: "", hovered: true), normal, "an empty Hot: Normal")
    }

    /// Lux & Nox's tab strip (#1118), its bindings as the skin writes them, a trailing `NOT`
    /// included. A tab key is enabled while its page is hidden (`Accessibility` = page
    /// `Visibility` `Value NOT`). A mirrored pair shows one key: one at the group's page
    /// `Value NOT`, the other at the page itself. In AIMP 5.40 the strip opens on the first page,
    /// its key shown and disabled, the other page's key enabled, and a turn swaps them.
    @MainActor func testTabKeysGatedByATrailingNotFollowTheGroupsPage() throws {
        /// When a key shows: always, or bound to the group's `ActivePage` as the mirrored pair is.
        enum Shown { case always, onFirstPage, offFirstPage }
        func key(_ name: String, page: String, shown: Shown = .always) -> String {
            let gate = switch shown {
            case .always: ""
            case .onFirstPage: #"<link Source="Pages" SourcePin="ActivePage" TargetPin="Visibility" Expression="Value NOT "/>"#
            case .offFirstPage: #"<link Source="Pages" SourcePin="ActivePage" TargetPin="Visibility"/>"#
            }
            return """
            <control class="Button" name="\(name)"><properties><property name="Bindings">
              <link Source="\(page)" SourcePin="Visibility" TargetPin="Accessibility" Expression="Value NOT "/>
              <link Source="\(page)" SourcePin="Visibility" TargetPin="Action"/>\(gate)</property>
              <property name="Skin" value="Key"/><property name="PlaceInfo" margins="0,0,0,0" Size="20,10"/></properties></control>
            """
        }
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <items><item class="LayoutContainer" name="Tabs"><properties><property name="SizeMinimal" value="100,10"/>
              <property name="Alignment" value="laTop"/></properties>
            <controls>\(key("TabL", page: "Playlist", shown: .onFirstPage))\(key("TabR", page: "Playlist", shown: .offFirstPage))\(key("TabPlayer", page: "Player"))</controls></item>
            <item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
              <items><item class="LayoutContainer" name="Playlist"/><item class="LayoutContainer" name="Player"/></items></item></items>
        </item></items></layout>
        """, files: [("Key.img", AIMPTestProject.picture(20, 40, frames: 4))])
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        runtime.start()
        defer { runtime.stop() }
        runtime.tick()
        /// Each shown key, by name, and whether it is disabled.
        func keys() throws -> [String: Bool] {
            let tree = try XCTUnwrap(AIMPSkinLayout(flow: runtime.flow).tree(size: CGSize(width: 100, height: 50)))
            return Dictionary(uniqueKeysWithValues: tree.root.allControls.compactMap { c in c.control.name.map { ($0, c.disabled) } })
        }
        XCTAssertEqual(try keys(), ["TabL": true, "TabPlayer": false], "first page: its key disabled, the player's enabled")
        runtime.turnPage("Pages", by: AIMPSkinStep("1"))
        runtime.tick()
        XCTAssertEqual(runtime.flow.activePage("Pages"), 1)
        XCTAssertEqual(try keys(), ["TabR": false, "TabPlayer": true], "player page: the mirror key, enabled; the player's disabled")
        runtime.turnPage("Pages", by: AIMPSkinStep("0"))
        runtime.tick()
        XCTAssertEqual(try keys(), ["TabL": true, "TabPlayer": false], "and back")
    }

    /// A one-digit display bound to the equalizer switch is its key (Sony TC-RX80's EQUALIZER: out,
    /// latched, held): it shows frame 0 with the EQ off and 1 with it on, and a click on it switches it.
    @MainActor func testAnEqualizerKeyDrawnAsADigitFollowsTheSwitch() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="DigitsDisplay" name="Switch_EQ"><properties><property name="Bindings">
            <link Source="acEqualizerSwitch" SourcePin="State" TargetPin="DisplayValue"/>
            <link Source="acEqualizerSwitch" SourcePin="Action" TargetPin="Action"/></property>
            <property name="Digits" value="1"/>
            <property name="Skin" value="Switch_EQ"/><property name="PlaceInfo" margins="0,0,0,0" Size="34,22"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Switch_EQ.img", AIMPTestProject.picture(34, 66, frames: 3))])
        func look(eqEnabled: Bool) throws -> (value: Double, target: AIMPSkinTarget.Kind?) {
            var host = AIMPSkinHostState()
            host.player.eqEnabled = eqEnabled
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init()))
            let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
            let control = try XCTUnwrap(layoutControl(named: "Switch_EQ", in: tree.root))
            guard case .digits(let value, _) = control.look else {
                XCTFail("drawn as \(control.look), not a digit")
                return (-1, nil)
            }
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 50), host: host))
            return (value, frame.target(at: CGPoint(x: 10, y: 10))?.kind)
        }
        XCTAssertEqual(try look(eqEnabled: false).value, 0, "off: the key out")
        XCTAssertEqual(try look(eqEnabled: true).value, 1, "on: the key latched")
        XCTAssertEqual(try look(eqEnabled: false).target, .action(.equalizerSwitch))
    }

    /// A time display whose `Size` is narrower than its digits is as wide as them, the side it is
    /// anchored to staying put (Luminescence's `Time_2`, one digit wide and anchored right, #1383).
    @MainActor func testATimeDisplayGrowsAwayFromItsAnchors() throws {
        func rect(_ anchors: String, _ margins: String, width: Int = 10) throws -> CGRect? {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="200,20"/></properties>
              <controls><control class="TimeDisplay" name="Clock"><properties>
                <property name="Skin" value="Digits"/><property name="Digits" value="6"/>
                <property name="PlaceInfo" anchors="\(anchors)" margins="\(margins)" Size="\(width),12"/></properties></control></controls>
            </item></items></layout>
            """, files: [("Digits.img", AIMPTestProject.picture(10, 12, frames: 13))])
            return AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
                .tree(size: CGSize(width: 200, height: 20))?.offers.namedRects["Clock"]
        }
        XCTAssertEqual(try rect("0,1,1,0", "150,0,40,0"), CGRect(x: 100, y: 0, width: 60, height: 12), "its right margin kept")
        XCTAssertEqual(try rect("1,1,0,0", "20,0,0,0"), CGRect(x: 20, y: 0, width: 60, height: 12))
        XCTAssertEqual(try rect("1,1,0,0", "20,0,0,0", width: 90), CGRect(x: 20, y: 0, width: 90, height: 12), "wider: as written")
    }

    /// A `FileInfo` display with neither a `Template` nor a `TextFormat` shows nothing (Pandemic AIO
    /// Simple's header, #1385).
    @MainActor func testAFileDisplayWithNoTemplateShowsNothing() throws {
        func text(_ template: String) throws -> String {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main"><controls><control class="TextDisplay" name="Title"><properties>
              <property name="Bindings"><link Source="prvPlayingFileInfo" SourcePin="FileInfo" TargetPin="DisplayValue"/></property>\(template)
              <property name="PlaceInfo" margins="0,0,0,0" Size="90,12"/></properties></control></controls></item></items></layout>
            """)
            var host = AIMPSkinHostState(player: .probe)
            host.player.playState = .playing
            let flow = AIMPSkinDataflow(skin: skin, host: host, state: .init())
            return flow.displayText(try XCTUnwrap(skin.index.form(nil)?.items.first?.controls.first))
        }
        XCTAssertEqual(try text(""), "")
        XCTAssertEqual(try text(#"<property name="Template" value="%T"/>"#), AIMPSkinPlayerSnapshot.probe.title)
    }

    /// A time counted down gives up its hours, then its minus, to fit its places (AIMP 5.40: AimpPotPlayer's
    /// eight, Andro AIO's six, RealPlayer 10's five).
    func testATimeLeftFitsItsPlaces() {
        XCTAssertEqual([9, 8, 6, 5].map { AIMPSkinPainter.timeText(-50, places: $0) }, ["-00:00:50", "-00:50", "-00:50", "00:50"])
        XCTAssertEqual([8, 6].map { AIMPSkinPainter.timeText(60, places: $0) }, ["00:01:00", "01:00"])
        XCTAssertEqual(AIMPSkinPainter.timeText(0, places: 6), "00:00", "nothing playing")
    }

    /// A digit display with no `Digits` bound to the time left keeps its countdown's magnitude: the layout
    /// carries the minus (-150 of 200 - 50), and the strip writes 150 as it does with declared places.
    @MainActor func testADigitDisplayWithNoDigitsShowsTheTimeLeft() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="DigitsDisplay" name="Left"><properties><property name="Bindings">
            <link Source="prvPlayerState" SourcePin="TrackPositionRemaining" TargetPin="DisplayValue"/></property>
            <property name="Skin" value="Left"/><property name="PlaceInfo" margins="0,0,0,0" Size="60,22"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Left.img", AIMPTestProject.picture(10, 22, frames: 13))])
        var host = AIMPSkinHostState()
        (host.player.durationSeconds, host.player.elapsedSeconds) = (200, 50)
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init()))
        let tree = try XCTUnwrap(layout.tree(size: CGSize(width: 100, height: 50)))
        let control = try XCTUnwrap(layoutControl(named: "Left", in: tree.root))
        guard case .digits(let value, let digits) = control.look else { return XCTFail("not a digit display") }
        XCTAssertNil(digits.places)
        XCTAssertEqual(value, -150)
        XCTAssertEqual(AIMPSkinPainter.digitsNumber(value), 150)
    }

    /// A time display hides its colons while its `Flashing` reads non-zero, the blink phase of what it
    /// is bound to, as AIMP 5.40 blinks them: 8-bit v21's `SleepTime` on the odd seconds of a sleep
    /// timer's countdown (`02:59:57`, `02 59 56`), steady with none; Glass_AIMP's clock twice a second.
    @MainActor func testATimeDisplaysColonsBlinkWhileItsFlashingIsOn() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,20"/></properties>
          <controls><control class="TimeDisplay" name="SleepTime"><properties><property name="Bindings">
            <link Source="prvSleepTime" SourcePin="Time" TargetPin="DisplayValue"/>
            <link Source="prvSleepTime" SourcePin="Flashing" TargetPin="Flashing"/></property>
            <property name="Digits" value="8"/><property name="PlaceInfo" margins="0,0,0,0" Size="48,7"/></properties></control>
            <control class="TimeDisplay" name="Clock"><properties><property name="Bindings">
            <link Source="prvSystemTime" SourcePin="Time" TargetPin="DisplayValue"/>
            <link Source="prvSystemTime" SourcePin="Flashing" TargetPin="Flashing"/></property>
            <property name="Digits" value="8"/><property name="PlaceInfo" margins="0,10,0,0" Size="48,7"/></properties></control></controls>
        </item></items></layout>
        """)
        func colons(on: Bool, seconds: Int, of name: String = "SleepTime", clock: Double = 0) throws -> Bool? {
            var host = AIMPSkinHostState()
            (host.player.sleepTimerOn, host.player.sleepTimerSeconds) = (on, seconds)
            host.feedback.clock = clock
            let tree = try XCTUnwrap(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init())).tree(size: CGSize(width: 100, height: 20)))
            guard case .time(_, _, let colons)? = layoutControl(named: name, in: tree.root)?.look else { return nil }
            return colons
        }
        XCTAssertEqual(try colons(on: true, seconds: 10_797), true, "02:59:57")
        XCTAssertEqual(try colons(on: true, seconds: 10_796), false, "02 59 56")
        XCTAssertEqual(try colons(on: false, seconds: 0), true, "no timer: 00:00:00, steady")
        XCTAssertEqual(try colons(on: false, seconds: 0, of: "Clock", clock: 10.2), true, "the first half of a second")
        XCTAssertEqual(try colons(on: false, seconds: 0, of: "Clock", clock: 10.7), false, "the second half")
    }
}

private extension AIMPSkinLayout.Item {
    /// Every control under this item, in its own and its items' controls and theirs, in tree order.
    var allControls: [AIMPSkinLayout.Control] {
        func flattened(_ controls: [AIMPSkinLayout.Control]) -> [AIMPSkinLayout.Control] {
            controls.flatMap { [$0] + flattened($0.controls) }
        }
        return flattened(controls) + items.flatMap(\.allControls)
    }
}
