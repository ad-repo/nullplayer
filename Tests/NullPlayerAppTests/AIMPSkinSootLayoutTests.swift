import XCTest
@testable import NullPlayer

/// What Soot's wide deck needs of the engine, each on a made-up skin: a library form's lists moved
/// into the deck (`Parent :=`), a control sized by a script (`PlaceInfo.Size`), a 0-px item that does
/// not clip, a file's text read as a value, and AIMP 6's album-art colours found as none. Then Soot
/// itself, laid out at 817x700 as AIMP 5.40 shows it.
@MainActor
final class AIMPSkinSootLayoutTests: XCTestCase {
    private static func layout(_ items: String) -> String {
        #"<layout><items><item class="LayoutContainer" name="Root"><properties><property name="SizeMinimal" value="300,200"/></properties><items>"#
            + items + "</items></item></items></layout>"
    }

    private static func find(_ name: String, from: String = "FindObject") -> String {
        #"<dsgn><node text="\#(from)"/><expr><string text="'\#(name)'"/></expr></dsgn>"#
    }

    private static func program(_ body: String) throws -> AIMPSkinScript.Program {
        try AIMPSkinScript.compile(AIMPTestProject.node("<program><procedure><name text=\"Execute\"/><compoundstmt>\(body)</compoundstmt></procedure></program>"))
    }

    /// The library form NullPlayer opens no window for keeps its items, and a script moving one into
    /// the deck lays it out there, its list (the library browser's area) with it.
    func testALibraryListMovedIntoTheDeckIsLaidOutThere() throws {
        let main = Self.layout(#"<item class="LayoutContainer" name="Host"><properties><property name="Alignment" value="laClient"/></properties></item>"#)
        let library = Self.layout(#"""
            <item class="LayoutContainer" name="Tree"><properties><property name="Alignment" value="laClient"/></properties>
              <controls><control link="MLTable"><properties><property name="PlaceInfo" anchors="1,1,1,1" margins="0,0,0,0" Size="10,10"/></properties></control></controls>
            </item>
            """#)
        let skin = try AIMPScriptFixtures.skin(form: main, entries: [("MusicLibraryFrame.xml", library)],
                                                schema: #"<forms><form name="MusicLibraryFrame" master="AIMPMainForm"/></forms>"#)
        let size = CGSize(width: 300, height: 200)
        XCTAssertNil(AIMPSkinRenderer.frame(skin, size: size, host: AIMPSkinHostState(), state: AIMPSkinState())?.namedRects["Tree"])
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(Self.program(#"<assignstmt><dsgn><node text="FindObject"/><expr><string text="'Tree'"/></expr><node text="Parent"/></dsgn>"#
                                    + "<expr>\(Self.find("Host"))</expr></assignstmt>"))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: AIMPSkinHostState(), state: engine.state))
        XCTAssertEqual(frame.namedRects["Tree"], frame.namedRects["Host"], "laid out where it was moved")
        XCTAssertTrue(frame.targets.contains { if case .libraryArea = $0.kind { true } else { false } }, "its list is the browser's area")
    }

    /// `PlaceInfo.Size` reads as written until a script sets it, and lays the control out as set;
    /// a 0-px item draws what it holds over its neighbours rather than clipping it away.
    func testAScriptSizesAControlInACollapsedItem() throws {
        let main = Self.layout(#"""
            <item class="LayoutContainer" name="Fill"><properties><property name="Alignment" value="laClient"/></properties></item>
            <item class="LayoutContainer" name="Foot"><properties><property name="Alignment" value="laBottom"/></properties>
              <controls><control class="Panel" name="Panel"><properties><property name="PlaceInfo" anchors="1,0,1,1" margins="0,0,0,-60" Size="0,110"/>
                <property name="Color" value="-1"/></properties></control></controls>
            </item>
            """#)
        let skin = try AIMPScriptFixtures.skin(form: main)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(Self.program(AIMPScriptFixtures.assign("Seen", #"<dsgn><node text="FindObject"/><expr><string text="'Panel'"/></expr><node text="Get"/><expr><string text="'PlaceInfo.Size.Height'"/></expr></dsgn>"#)
                                    + AIMPScriptFixtures.set("Panel", "PlaceInfo.Size.Height", "50")
                                    + AIMPScriptFixtures.set("Panel", "PlaceInfo.Margins.Bottom", "0")))
        XCTAssertEqual(engine.state.script.variables["seen"], "110", "as written")
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 300, height: 200), host: AIMPSkinHostState(), state: engine.state))
        XCTAssertEqual(frame.namedRects["Foot"]?.height, 0)
        XCTAssertEqual(frame.namedRects["Panel"], CGRect(x: 0, y: 150, width: 300, height: 50), "50 high, its foot on the 0-px item's")
    }

    /// The library browser covers the lists' union where they lie together (a narrow tree beside its
    /// table), and the largest list alone where they lie apart (Soot's tree down the left, its table
    /// top right over its playlist): the union would cover the playlist.
    func testTheLibraryBrowserCoversTheListsTogetherOrTheLargestApart() throws {
        func area(_ tree: String, _ table: String) throws -> CGRect? {
            let control = { (link: String, place: String) in
                #"<control link="\#(link)"><properties><property name="PlaceInfo" anchors="1,1,0,0" \#(place)/></properties></control>"#
            }
            let main = Self.layout(#"<item class="LayoutContainer" name="Lists"><properties><property name="Alignment" value="laClient"/></properties><controls>"#
                                   + control("MLGroupingTree", tree) + control("MLTable", table) + "</controls></item>")
            let skin = try AIMPScriptFixtures.skin(form: main)
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 300, height: 200), host: AIMPSkinHostState(), state: AIMPSkinState()))
            return AIMPSkinFrameScheduler.Feedback(frame, index: skin.index).libraryArea?.rect
        }
        XCTAssertEqual(try area(#"margins="0,0,0,0" Size="60,200""#, #"margins="60,0,0,0" Size="240,200""#),
                       CGRect(x: 0, y: 0, width: 300, height: 200), "side by side: both")
        XCTAssertEqual(try area(#"margins="0,0,0,0" Size="80,200""#, #"margins="80,0,0,0" Size="220,100""#),
                       CGRect(x: 80, y: 0, width: 220, height: 100), "apart, the playlist's corner between: the table alone")
    }

    /// An item's `OnResize` handler stops only for an item that flips back and forth under its own runs: each
    /// step of a one-way animation, the last included, counts no flip; a size going back to the one before does;
    /// a size a user or a script drew counts none, so repeated maximizes never stop it.
    func testOnlyAFlippingItemStopsRunningItsResizeHandler() {
        func run(_ sizes: [CGFloat], driven: Bool = true) -> [Int] {
            var last: (now: CGSize, before: CGSize?)?, count = 0, counts: [Int] = []
            for side in sizes {
                let size = CGSize(width: side, height: 10)
                count = AIMPSkinMainView.flips(after: count, from: last, to: size, driven: driven)
                last = (size, last?.now)
                counts.append(count)
            }
            return counts
        }
        let animation = run(Array(stride(from: 10, through: 200, by: 10)))
        XCTAssertTrue(animation.allSatisfy { $0 <= AIMPSkinMainView.resizeFlipLimit }, "an animation never stops it")
        let flipping = run([10, 20, 10, 20, 10, 20, 10])
        XCTAssertEqual(flipping, [0, 0, 1, 2, 3, 4, 5])
        XCTAssertGreaterThan(flipping.last ?? 0, AIMPSkinMainView.resizeFlipLimit, "a flip-flop stops it")
        XCTAssertEqual(run([10, 20, 10, 30]).last, 0, "moving on to a new size starts again")
        XCTAssertEqual(run([10, 20, 10, 20, 10, 20, 10], driven: false), [0, 0, 0, 0, 0, 0, 0], "a user's flips count none")
    }

    /// A file's text read as a value is the number it spells, else 1 while there is any: Soot's
    /// two-line title shows while the track has an artist, its one-line title on `Value = ''`.
    func testAFilesTextReadAsAValue() throws {
        let skin = try AIMPScriptFixtures.skin()
        var player = AIMPSkinPlayerSnapshot.probe
        let flow = { AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: player), state: AIMPSkinState()) }
        let names = AIMPSkinIndex.Names()
        let artist = AIMPSkinLink(source: "prvPlayingFileInfo", pin: "FileInfo", target: "Visibility", textFormat: "%UserTemplate2", names: names)
        let none = AIMPSkinLink(source: "prvPlayingFileInfo", pin: "FileInfo", target: "Visibility", expression: "Value = ''",
                                textFormat: "%UserTemplate2", names: names)
        XCTAssertEqual(flow().value(of: artist), 1)
        XCTAssertEqual(flow().value(of: none), 0)
        player.artist = ""
        XCTAssertEqual(flow().value(of: artist), 0)
        XCTAssertEqual(flow().value(of: none), 1)
    }

    /// AIMP's album-art colours are none to a script: AIMP 5.40 has no `AlbumArt.Colors`.
    func testFindResourceOfTheAlbumArtColoursIsNil() throws {
        let engine = AIMPSkinScript.Engine(skin: try AIMPScriptFixtures.skin(), host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(Self.program(#"""
            <ifstmt><expr>\#(Self.find("AlbumArt.Colors.Background", from: "FindResource"))<op text="="/><dsgn><node text="nil"/></dsgn></expr>
              <thenstmt>\#(AIMPScriptFixtures.assign("Seen", #"<number text="1"/>"#))</thenstmt></ifstmt>
            """#))
        XCTAssertEqual(engine.state.script.variables["seen"], "1")
    }

    /// Soot's lists are in its deck as it loads, and go back to its library form once a frame has
    /// measured a narrow window: NullPlayer's library window serves then.
    func testSootsNarrowDeckGivesTheLibraryBack() throws {
        let skin = try AIMPCorpusSkin.load("Soot.acs5")
        let host = AIMPSkinHostState(player: .probe)
        func library(_ state: AIMPSkinState) -> AIMPSkinSurfaceSource {
            AIMPSkinSurfaceSource(.library, flow: AIMPSkinDataflow(skin: skin, host: host, state: state))
        }
        var state = AIMPSkinScript.perform([.load], skin: skin, host: host, state: AIMPSkinState()).state
        XCTAssertTrue(library(state).drawsSurface, "before a frame, the wide deck's trigger shows")
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 420, height: 640), host: host, state: state))
        state.script.autoHidden = frame.autoHidden
        state = AIMPSkinScript.perform([.frame], skin: skin, host: host, state: state).state
        XCTAssertFalse(library(state).drawsSurface)
    }

    /// Soot at 817x700, playing, its load scripts run (`AIOMode`) and the items drawn sized (`OnResize`): its
    /// library tree and table in the deck's panes, its tree pane's footer over the tree's foot, its
    /// tab column on the right, as AIMP 5.40 draws the wide deck.
    func testSootsWideDeckFillsItsPanes() throws {
        let skin = try AIMPCorpusSkin.load("Soot.acs5")
        let size = CGSize(width: 817, height: 700)
        var host = AIMPSkinHostState(player: .probe)
        host.player.playState = .playing
        var state = AIMPSkinScript.perform([.load], skin: skin, host: host, state: AIMPSkinState()).state
        // A second of the window's frames, its timers and delayers run.
        func run(_ jobs: [AIMPSkinScript.Job]) {
            state = AIMPSkinScript.perform(jobs, skin: skin, host: host, state: state).state
            for _ in 1...30 {
                host.feedback.clock += 1.0 / 30
                state = AIMPSkinScript.perform([.frame], skin: skin, host: host, state: state).state
            }
        }
        run([])
        var frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: host, state: state))
        // What `AutoHide` hid, as the window's next frames read it (the all-in-one mode's trigger).
        state.script.autoHidden = frame.autoHidden
        run([])
        frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: host, state: state))
        let resized = frame.namedRects.keys.filter { skin.index.resizeHandlers[$0] != nil }.sorted()
        run(resized.map { .handle(skin.index.resizeHandlers[$0] ?? "", sender: $0, arguments: [:]) })
        frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, host: host, state: state))
        // The library is the deck's, on the page its Now Playing keys turn: the menu ticks it, and
        // NullPlayer's window stays shut.
        let flow = AIMPSkinDataflow(skin: skin, host: host, state: state)
        let library = AIMPSkinSurfaceSource(.library, flow: flow)
        guard case .deck(let site, let pages) = library else { return XCTFail("the wide deck's library") }
        XCTAssertEqual(site, "liAioLibrary")
        XCTAssertEqual(pages, [])
        XCTAssertTrue(library.isShown(flow))
        let rects = frame.namedRects
        XCTAssertEqual(try XCTUnwrap(rects["liMlTreeView"]), try XCTUnwrap(rects["liAioTreeViewHost"]), "the library's tree in the tree pane")
        XCTAssertEqual(try XCTUnwrap(rects["liMlTable"]), try XCTUnwrap(rects["liAioTableHost"]), "its table over the playlist")
        let footer = try XCTUnwrap(rects["pafTreeBottom"]), pane = try XCTUnwrap(rects["liAioTreePane"])
        XCTAssertEqual(footer.maxY, pane.maxY, "the toggles and track info at the tree pane's foot")
        XCTAssertEqual(footer.height, 110)
        let tabs = try XCTUnwrap(rects["liPlVerticalTabs"]), list = try XCTUnwrap(rects["liPlPlaylist"])
        XCTAssertGreaterThan(tabs.minX, list.minX, "the tab column right of the playlist")
    }
}
