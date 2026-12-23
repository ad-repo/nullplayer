import XCTest
@testable import NullPlayer

/// An AIMP skin's library form never opens a window of its own: NullPlayer's library window serves
/// (the skin's frame often carries file and transport keys). Docked in the deck now, it stays the skin's.
final class AIMPSkinLibraryFormTests: XCTestCase {
    private static func skin(site: String?, controlName: String = "MusicLibraryFrame") throws -> AIMPSkin {
        let siteItem = site.map { #"<item class="LayoutDockSite" name="LibrarySite"><properties><property name="ControlName" value="\#(controlName)"/>\#($0)</properties></item>"# } ?? ""
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item>\#(siteItem)</items></layout>"#
        let library = #"<layout><items><item name="Lists"/><item name="Deck"><properties><property name="Size" value="100,80"/></properties></item></items><controls><control class="Button" name="Open"/><control name="Table" link="MLTable"/></controls></layout>"#
        let schema = #"<schema><forms><form name="MusicLibraryFrame" master="AIMPMainForm"/></forms></schema>"#
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("MusicLibraryFrame.xml", library)]))
    }

    /// The skin's state after a script's `Execute` runs `statements`.
    private static func flow(_ skin: AIMPSkin, after statements: String = "") throws -> AIMPSkinDataflow {
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(
            AIMPScriptFixtures.execute(statements))))
        return AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: engine.state)
    }

    /// A script's `FindObject('MusicLibraryFrame').Dock` or `.Undock`.
    private static func dock(_ verb: String) -> String {
        "<callstmt><dsgn><node text=\"FindObject\"/><expr><string text=\"'MusicLibraryFrame'\"/></expr><node text=\"\(verb)\"/></dsgn></callstmt>"
    }

    func testStandaloneLibraryFormOpensNoWindow() throws {
        let skin = try Self.skin(site: nil)
        XCTAssertTrue(skin.companions(.library).isEmpty)
        guard case .none = AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin)) else { return XCTFail("NullPlayer's library window serves") }
    }

    func testStandaloneLibraryFormIsInertAndDoesNotShadowTheMainForm() throws {
        let skin = try Self.skin(site: nil)
        XCTAssertTrue(skin.index.elsewhere.contains("MusicLibraryFrame"))
        XCTAssertTrue(skin.index.elsewhere.contains("Open"))
        XCTAssertFalse(skin.index.elsewhere.contains("Deck"), "the main form's name is not shadowed by the unopened form")
    }

    func testDockedLibraryFormStaysInTheDeck() throws {
        let skin = try Self.skin(site: "")
        XCTAssertEqual(skin.companions(.library).map(\.ownWindow), [false])
        XCTAssertEqual(AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin)).forms.map(\.name), ["MusicLibraryFrame"])
    }

    func testLibrarySiteStartingUndockedLeavesNullPlayersWindow() throws {
        let skin = try Self.skin(site: #"<property name="InitialDocked" value="False"/>"#)
        guard case .none = AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin)) else { return XCTFail("NullPlayer's library window serves") }
    }

    /// A library form docked at the start, undocked by a script, is NullPlayer's to show: the deck no
    /// longer draws it, and nothing else could open it, as it has no window of its own.
    func testLibraryFormUndockedByAScriptLeavesNullPlayersWindow() throws {
        let skin = try Self.skin(site: "")
        guard case .forms = AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin)) else { return XCTFail("docked: the deck's") }
        guard case .none = AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin, after: Self.dock("Undock"))) else {
            return XCTFail("undocked by a script: NullPlayer's library window serves")
        }
    }

    /// A library site that starts undocked and a script docks it.
    func testLibraryFormDockedByAScriptIsTheDecksAgain() throws {
        let skin = try Self.skin(site: #"<property name="InitialDocked" value="False"/>"#)
        guard case .none = AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin)) else { return XCTFail("starts undocked") }
        let docked = try Self.flow(skin, after: Self.dock("Dock"))
        XCTAssertTrue(docked.isDocked("MusicLibraryFrame"))
        XCTAssertEqual(AIMPSkinSurfaceSource(.library, flow: docked).forms.map(\.name), ["MusicLibraryFrame"])
    }

    /// Undocked, nothing draws the form, so a key bound to its `Visible` opens NullPlayer's library
    /// window and reads that window's being open (A4's visualization key did nothing, lit).
    @MainActor
    func testUndockedLibraryFormsKeyOpensNullPlayersWindow() throws {
        let skin = try Self.skin(site: #"<property name="InitialDocked" value="False"/>"#)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        var asked: [AIMPSkinCommand] = []
        runtime.onAction = { asked.append($0) }
        runtime.toggle("MusicLibraryFrame")
        XCTAssertEqual(asked, [.action(.mainShowMusicLibrary)])
        var host = AIMPSkinHostState(player: .probe)
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: runtime.state).value("MusicLibraryFrame", "Visible"), 0)
        host.player.libraryVisible = true
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: runtime.state).value("MusicLibraryFrame", "Visible"), 1)

        let docked = try Self.skin(site: "")
        XCTAssertNil(try Self.flow(docked).standIn(for: "MusicLibraryFrame"), "docked: the deck's to show and hide")
    }

    /// A dock-only form spelt in the site other than in `Schema.xml` keeps the schema's name, which the
    /// dock lookups are exact about (`FindObject('MusicLibraryFrame').Dock`).
    func testDockOnlyLibraryFormKeepsTheSchemasSpelling() throws {
        let skin = try Self.skin(site: #"<property name="InitialDocked" value="False"/>"#, controlName: "musiclibraryframe")
        XCTAssertEqual(skin.companions(.library).map(\.name), ["MusicLibraryFrame"])
        XCTAssertNotNil(skin.index.siteOf["MusicLibraryFrame"])
        XCTAssertTrue(try Self.flow(skin, after: Self.dock("Dock")).isDocked("MusicLibraryFrame"))
    }

    /// FUi's library: lists in the deck itself, on a tabbed group's `Library` page beside `Playlists`.
    /// The skin draws it there, on screen while that page shows: NullPlayer's window must not open
    /// beside it, nor report it closed.
    private static func deckPageSkin(thirdPage: Bool = false) throws -> AIMPSkin {
        let page = { (name: String, controls: String) in
            #"<item class="LayoutContainer" name="\#(name)"><controls>\#(controls)</controls></item>"#
        }
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Size" value="200,100"/></properties>
          <items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
            <items>\(page("Playlists", ""))\(page("Library", #"<control name="Table" link="MLTable"/>"#))\(thirdPage ? page("Other", "") : "")</items></item></items>
        </item></items></layout>
        """
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)]))
    }

    func testLibraryListsOnADeckPageAreTheDecks() throws {
        let skin = try Self.deckPageSkin()
        let flow = try Self.flow(skin)
        guard case .deck(let site, let pages) = AIMPSkinSurfaceSource(.library, flow: flow) else { return XCTFail("the deck's library") }
        XCTAssertEqual(site, "Library")
        XCTAssertEqual(pages, [])
    }

    /// Showing the deck's library turns `Pages` to `Library`, and its `Visibility` follows; hiding it turns
    /// the group to `Playlists`, never to none (the `% count` wrap).
    @MainActor
    func testDeckLibraryPageShowsAndHidesByTurningItsGroup() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.deckPageSkin(), player: .probe)
        runtime.setVisible([], decks: [(site: "Library", pages: [], visible: true)])
        XCTAssertEqual(runtime.flow.activePage("Pages"), 1)
        XCTAssertNotEqual(runtime.flow.value("Library", "Visibility"), 0, "the surface reads as shown")
        runtime.setVisible([], decks: [(site: "Library", pages: [], visible: false)])
        XCTAssertEqual(runtime.flow.activePage("Pages"), 0)
        XCTAssertEqual(runtime.flow.value("Playlists", "Visibility"), 1, "hidden, the group turns to Playlists")
    }

    /// A skin switch's deck page and forms are one state change, so what watches the state never sees
    /// the page turned without them.
    @MainActor
    func testDeckLibraryPageCarriesAsOneStateChange() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.deckPageSkin(), player: .probe)
        var changes = 0
        runtime.onStateChange = { changes += 1 }
        runtime.setVisible([], decks: [(site: "Library", pages: [], visible: true)])
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(runtime.flow.activePage("Pages"), 1)
    }

    /// The deck's library as the shown page, by what the state reads (not the controller's window).
    @MainActor
    private static func deckLibraryShown(_ runtime: AIMPSkinRuntime) -> Bool {
        AIMPSkinSurfaceSource.deck(site: "Library", pages: []).isShown(runtime.flow)
    }

    /// A script's `Visible` on the deck's page, which no binding turns, must not outlive a hide: the page
    /// read shown over the override, so the next toggle hid it again instead of reopening the library.
    @MainActor
    func testDeckLibraryPageReopensAfterAScriptSetItVisible() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.deckPageSkin(), player: .probe)
        runtime.setVisible("Library", true)
        XCTAssertFalse(Self.deckLibraryShown(runtime), "on Playlists, the script's Visible does not show it")
        runtime.setVisible([], decks: [(site: "Library", pages: [], visible: true)])
        XCTAssertTrue(Self.deckLibraryShown(runtime))
        runtime.setVisible([], decks: [(site: "Library", pages: [], visible: false)])
        XCTAssertFalse(Self.deckLibraryShown(runtime), "hidden: the override does not hold it shown")
        XCTAssertEqual(runtime.flow.activePage("Pages"), 0)
        runtime.setVisible([], decks: [(site: "Library", pages: [], visible: true)])
        XCTAssertTrue(Self.deckLibraryShown(runtime), "the next show reopens it")
        XCTAssertEqual(runtime.flow.activePage("Pages"), 1)
    }

    /// Hiding the deck's library while another page is on turns nothing: the group's next page after
    /// `Library` is `Other`, which the toggle must not select.
    @MainActor
    func testHidingAnInactiveDeckLibraryPageTurnsNothing() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.deckPageSkin(thirdPage: true), player: .probe)
        runtime.showPage("Pages", 2)
        runtime.setVisible([], decks: [(site: "Library", pages: [], visible: false)])
        XCTAssertEqual(runtime.flow.activePage("Pages"), 2, "Other stays on")
        XCTAssertFalse(Self.deckLibraryShown(runtime))
    }

    /// A library on a page nested in another tabbed group's page: showing it turns the outer page too
    /// (`Outer`'s `Browse`), and hiding it leaves the outer page on.
    @MainActor
    func testNestedDeckLibraryPageTurnsItsAncestorPages() throws {
        let main = """
        <layout><items><item class="LayoutTabbedGroup" name="Outer"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playlists"><controls></controls></item>
            <item class="LayoutContainer" name="Browse"><items>
              <item class="LayoutTabbedGroup" name="Inner"><properties><property name="Alignment" value="laClient"/></properties>
                <items><item class="LayoutContainer" name="Tracks"><controls></controls></item>
                  <item class="LayoutContainer" name="Library"><controls><control name="Table" link="MLTable"/></controls></item></items>
              </item></items></item></items>
        </item></items></layout>
        """
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)]))
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        guard case .deck(let site, let pages) = AIMPSkinSurfaceSource(.library, flow: runtime.flow) else { return XCTFail("the deck's library") }
        XCTAssertEqual(site, "Library")
        XCTAssertEqual(pages, ["Browse"])
        XCTAssertFalse(Self.deckLibraryShown(runtime), "Outer is on Playlists")
        runtime.setVisible([], decks: [(site: "Library", pages: ["Browse"], visible: true)])
        XCTAssertEqual(runtime.flow.activePage("Outer"), 1, "the outer page turns to Browse")
        XCTAssertEqual(runtime.flow.activePage("Inner"), 1)
        XCTAssertTrue(AIMPSkinSurfaceSource.deck(site: "Library", pages: ["Browse"]).isShown(runtime.flow))
        runtime.setVisible([], decks: [(site: "Library", pages: ["Browse"], visible: false)])
        XCTAssertEqual(runtime.flow.activePage("Inner"), 0)
        XCTAssertEqual(runtime.flow.activePage("Outer"), 1, "hiding leaves the outer page")
        XCTAssertFalse(AIMPSkinSurfaceSource.deck(site: "Library", pages: ["Browse"]).isShown(runtime.flow))
    }

    /// A deck playlist on a tabbed page (Hitachi DA-1000's `PlaylistFrame` on `PL_Container`, the second
    /// of its pages) carries no pages to turn: AIMP 5.40 opens Hitachi on its CD page with a playlist
    /// playing, so showing the playlist must not turn the group to it.
    func testADeckPlaylistOnATabbedPageTurnsNoPages() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="Size" value="200,100"/></properties>
          <items><item class="LayoutTabbedGroup" name="Multi"><properties><property name="Alignment" value="laClient"/></properties>
            <items><item class="LayoutContainer" name="CD"/><item class="LayoutContainer" name="PL"><items>
              <item class="LayoutContainer" name="PlaylistFrame"><controls><control name="List" link="Playlist"/></controls></item>
            </items></item></items></item></items>
        </item></items></layout>
        """
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)]))
        guard case .deck(let site, let pages) = AIMPSkinSurfaceSource(.playlist, flow: try Self.flow(skin)) else {
            return XCTFail("the deck's playlist")
        }
        XCTAssertEqual(site, "PlaylistFrame")
        XCTAssertEqual(pages, [])
    }

    // MARK: - Lists a script moves into the deck

    /// Soot's wide deck in small: `Lists`, written in the library form, goes to `Host` on the `Browse` page
    /// of `Screens`, which follows the counter `Playing` (`not Value`), inside `Mode`, which follows the
    /// counter `Wide` that `Trigger` drives.
    static func movedListsSkin() throws -> AIMPSkin {
        let group = { (name: String, link: String, pages: String) in
            #"<item class="LayoutTabbedGroup" name="\#(name)"><properties><property name="Alignment" value="laClient"/><property name="Bindings">\#(link)</property></properties><items>\#(pages)</items></item>"#
        }
        let screens = group("Screens", #"<link Source="Playing" SourcePin="Position" TargetPin="ActivePage" Expression=" not Value"/>"#,
                            #"<item class="LayoutContainer" name="NowPlaying"/><item class="LayoutContainer" name="Browse"><items><item class="LayoutContainer" name="Host"/></items></item>"#)
        let mode = group("Mode", #"<link Source="Wide" SourcePin="Position" TargetPin="ActivePage"/>"#,
                         #"<item class="LayoutContainer" name="Small"/><item class="LayoutContainer" name="Big"><items>\#(screens)</items></item>"#)
        let main = #"<layout><items><item class="LayoutContainer" name="Trigger"/>\#(mode)</items></layout>"#
        let library = #"<layout><items><item class="LayoutContainer" name="Home"><items><item class="LayoutContainer" name="Lists"><controls><control name="Table" link="MLTable"/></controls></item></items></item></items></layout>"#
        let schema = """
        <schema><forms><form name="MusicLibraryFrame" master="AIMPMainForm"/></forms><providers>
          <provider name="Playing" class="LogicalOperatorCounter"><properties><property name="Module" value="2"/></properties></provider>
          <provider name="Wide" class="LogicalOperatorCounter"><properties><property name="Module" value="2"/>
            <property name="Bindings"><link Source="Trigger" SourcePin="Visibility" TargetPin="Position"/></property></properties></provider>
        </providers></schema>
        """
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("MusicLibraryFrame.xml", library)]))
    }

    /// A script's `FindObject('Lists').Parent := FindObject(holder)`.
    private static func moveLists(to holder: String) -> String {
        "<assignstmt><dsgn><node text=\"FindObject\"/><expr><string text=\"'Lists'\"/></expr><node text=\"Parent\"/></dsgn>"
            + "<expr><dsgn><node text=\"FindObject\"/><expr><string text=\"'\(holder)'\"/></expr></dsgn></expr></assignstmt>"
    }

    /// Lists a script moved into the deck are the deck's, on the page the user turns to (`Mode` follows the
    /// window, so it is not one); moved back, NullPlayer's window serves again.
    func testListsAScriptMovesIntoTheDeckAreTheDecks() throws {
        let skin = try Self.movedListsSkin()
        guard case .none = AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin)) else { return XCTFail("in the unopened form") }
        guard case .deck(let site, let pages) = AIMPSkinSurfaceSource(.library, flow: try Self.flow(skin, after: Self.moveLists(to: "Host"))) else {
            return XCTFail("the deck's library")
        }
        XCTAssertEqual(site, "Browse")
        XCTAssertEqual(pages, [])
        let back = try Self.flow(skin, after: Self.moveLists(to: "Host") + Self.moveLists(to: "Home"))
        guard case .none = AIMPSkinSurfaceSource(.library, flow: back) else { return XCTFail("back in the unopened form") }
    }

    /// A page that follows a counter is turned by the counter, so what else reads it follows too.
    @MainActor
    func testAPageOnACounterIsTurnedByItsCounter() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.movedListsSkin(), player: .probe)
        runtime.scripts.timing = .inline
        func turn(_ visible: Bool, counter: Double) {
            runtime.setVisible([], decks: [(site: "Browse", pages: [], visible: visible)])
            XCTAssertEqual(runtime.flow.value("Playing", "Position"), counter)
            XCTAssertNil(runtime.state.script["Screens"].activePage, "no turn over the binding")
            XCTAssertEqual(AIMPSkinSurfaceSource.deck(site: "Browse", pages: []).isShown(runtime.flow), visible)
        }
        XCTAssertTrue(AIMPSkinSurfaceSource.deck(site: "Browse", pages: []).isShown(runtime.flow))
        turn(false, counter: 1)
        turn(true, counter: 0)
    }

    /// Lists in an untabbed item that starts hidden (Office2016's `Library_TAB`, Toloka's
    /// `FonotekaContainer`) read hidden until shown.
    @MainActor
    func testADeckLibraryThatStartsHiddenShowsAndHides() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="LibraryTab"><properties><property name="Alignment" value="laClient"/>
          <property name="InitialVisible" value="False"/></properties><controls><control name="Table" link="MLTable"/></controls></item></items></layout>
        """
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)])), player: .probe)
        guard case .deck(let site, let pages) = AIMPSkinSurfaceSource(.library, flow: runtime.flow) else { return XCTFail("the deck's library") }
        XCTAssertEqual(site, "LibraryTab")
        let source = AIMPSkinSurfaceSource.deck(site: site, pages: pages)
        XCTAssertFalse(source.isShown(runtime.flow))
        for visible in [true, false] {
            runtime.setVisible([], decks: [(site: "LibraryTab", pages: pages, visible: visible)])
            XCTAssertEqual(source.isShown(runtime.flow), visible)
        }
    }

    /// A library tree in a side panel that follows the page the table is on (Luminescence AIO v2.9's `Library_Tab`,
    /// written before its `LIBRARY`): the page is what the menu turns, not nothing.
    @MainActor
    func testAListInAPanelThatFollowsThePageGivesWayToThePage() throws {
        let main = """
        <layout><items>
          <item class="LayoutContainer" name="Side"><properties><property name="Alignment" value="laLeft"/>
            <property name="Bindings"><link Source="Library" SourcePin="Visibility" TargetPin="Visibility"/></property></properties>
            <controls><control name="Tree" link="MLGroupingTree"/></controls></item>
          <item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
            <items><item class="LayoutContainer" name="Playlists"><controls></controls></item>
              <item class="LayoutContainer" name="Library"><controls><control name="Table" link="MLTable"/></controls></item></items></item>
        </items></layout>
        """
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)])), player: .probe)
        guard case .deck("Library"?, let pages) = AIMPSkinSurfaceSource(.library, flow: runtime.flow) else { return XCTFail("the page") }
        for visible in [true, false] {
            runtime.setVisible([], decks: [(site: "Library", pages: pages, visible: visible)])
            XCTAssertEqual(AIMPSkinSurfaceSource(.library, flow: runtime.flow).isShown(runtime.flow), visible)
            XCTAssertEqual(runtime.flow.value("Side", "Visibility") != 0, visible, "the panel follows")
        }
    }

    /// A site that is no tabbed page, under a tabbed page (Office2016's `Library_TAB` on `Library`): showing it
    /// turns that page to it. Hiding it hides only the site: it has no group of its own to turn, so the page stays on.
    @MainActor
    func testAPageAroundAnUntabbedDeckSiteTurnsToIt() throws {
        let main = """
        <layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties>
          <items><item class="LayoutContainer" name="Playlists"><controls></controls></item>
            <item class="LayoutContainer" name="Library"><items>
              <item class="LayoutContainer" name="LibraryTab"><properties><property name="Alignment" value="laClient"/>
                <property name="InitialVisible" value="False"/></properties><controls><control name="Table" link="MLTable"/></controls></item>
            </items></item></items></item></items></layout>
        """
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)])), player: .probe)
        guard case .deck(let site?, let pages) = AIMPSkinSurfaceSource(.library, flow: runtime.flow) else { return XCTFail("the deck's library") }
        XCTAssertEqual(site, "LibraryTab")
        XCTAssertEqual(pages, ["Library"])
        let source = AIMPSkinSurfaceSource.deck(site: site, pages: pages)
        XCTAssertEqual(runtime.flow.activePage("Pages"), 0)
        runtime.setVisible([], decks: [(site: site, pages: pages, visible: true)])
        XCTAssertEqual(runtime.flow.activePage("Pages"), 1, "the page turns to Library")
        XCTAssertTrue(source.isShown(runtime.flow))
        runtime.setVisible([], decks: [(site: site, pages: pages, visible: false)])
        XCTAssertFalse(source.isShown(runtime.flow))
        XCTAssertEqual(runtime.flow.activePage("Pages"), 1, "hidden, the page stays on")
    }

    /// A deck playlist with no site (a `Playlist` in `Plain`, the first holder) stays as it was: the first holder
    /// wins, though a `PlaylistFrame` site with a playlist sits further on. Only the library's lookup prefers a site.
    @MainActor
    func testADeckPlaylistWithNoSiteKeepsTheFirstHolder() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Plain"><controls><control name="List" link="Playlist"/></controls></item>
          <item class="LayoutContainer" name="PlaylistFrame"><controls><control name="Other" link="Playlist"/></controls></item></items></layout>
        """
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)])), player: .probe)
        guard case .deck(let site, let pages) = AIMPSkinSurfaceSource(.playlist, flow: runtime.flow) else { return XCTFail("the deck's playlist") }
        XCTAssertNil(site)
        XCTAssertEqual(pages, [])
    }

    /// Two holders named `C`, one inside `B`, and a script moving `B` under the outer `C`: the moved item reaches
    /// both, so the walk ran `C → B → C → B` with no control to stop it. It ends where the item comes round again.
    @MainActor
    func testAnItemMovedUnderASameNamedHolderEndsTheWalk() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><items>
          <item class="LayoutContainer" name="C"/>
          <item class="LayoutContainer" name="B"><items><item class="LayoutContainer" name="C"/></items></item>
        </items></item></items></layout>
        """
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main)]))
        var state = AIMPSkinState()
        state.script["B"].parent = "C"
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state)
        guard case .none = AIMPSkinSurfaceSource(.library, flow: flow) else { return XCTFail("no library in the skin") }
    }
}
