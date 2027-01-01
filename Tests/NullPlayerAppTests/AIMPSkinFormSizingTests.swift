import XCTest
@testable import NullPlayer

/// Which of a deck's own windows the user sizes, and how far, decided per form from what the skin
/// declares (`AIMPSkinIndex.sizing(main:companions:forms:schema:)`).
final class AIMPSkinFormSizingTests: XCTestCase {
    /// A skin whose every form carries a 4-px band (as Gilly's schema does), and a companion `name`
    /// whose root item has `root` properties.
    private func skin(_ name: String, root: String, content: String = "", size: String = "Size") throws -> AIMPSkin {
        let main = """
        <layout><items><item name="Deck"><properties><property name="Size" value="100,40"/>
          <property name="Color" value="-1"/></properties></item></items></layout>
        """
        let form = """
        <layout><items><item name="Root"><properties><property name="\(size)" value="100,50"/>
          <property name="Color" value="-1"/>\(root)</properties>\(content)</item></items></layout>
        """
        let band = #"<property name="SizingHitTestAreaWidth" value="4"/>"#
        let schema = """
        <schema><forms><form name="AIMPMainForm"><properties>\(band)</properties></form>
          <form name="\(name)" master="AIMPMainForm"><properties>\(band)<property name="InitialVisible" value="False"/></properties></form>
        </forms></schema>
        """
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("\(name).xml", form)]))
    }

    private func loaded(_ skin: AIMPSkin, _ form: String?) -> AIMPSkinSizing {
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: form)
        return sizing
    }

    /// Gilly Matt&Glossy's `VIS`: a band and `SizeMaximal=600,500` on its root item. AIMP 5.40 sizes
    /// it both ways and stops its width at 600.
    func testAVisualizationWithAMaximumSizesUpToIt() throws {
        let skin = try skin("VIS", root: #"<property name="SizeMaximal" value="600,500"/>"#)
        XCTAssertEqual(skin.index.sizing["VIS"]?.maximum, CGSize(width: 600, height: 500))
        var sizing = loaded(skin, "VIS")
        XCTAssertNotNil(sizing.edge, "it shows a resize band")
        XCTAssertEqual(sizing.canvas, sizing.minimum, "it opens at its natural size")
        XCTAssertEqual(sizing.maximum, CGSize(width: 600, height: 500))
        XCTAssertEqual(sizing.clamped(CGSize(width: 900, height: 900)), CGSize(width: 600, height: 500), "the skin's maximum, not four times")
        sizing.drag = (NSPoint(x: 0, y: 0), sizing.canvas, true, true)
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 2000, y: -2000), scale: 1), CGSize(width: 600, height: 500))
        let natural = sizing.minimum
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 150, y: -100), scale: 1), CGSize(width: natural.width + 150, height: natural.height + 100))
    }

    /// A maximum of 0 on a side leaves that side to NullPlayer's usual four times the natural size (its
    /// policy, not AIMP's, which is not measured here).
    func testAZeroSideOfTheMaximumIsUnbounded() throws {
        let sizing = loaded(try skin("VIS", root: #"<property name="SizeMaximal" value="600,0"/>"#), "VIS")
        XCTAssertEqual(sizing.maximum, CGSize(width: 600, height: sizing.minimum.height * 4))
    }

    /// ZiX v3.6's equalizer window: a band, no maximum on its root, one page that locks both sides and one
    /// that locks neither. AIMP 5.40 sizes it on the second only, to what that page holds, and takes it back
    /// to its natural size on the first.
    func testAWindowIsSizedOnThePagesThatDoNotLockIt() throws {
        func page(_ name: String, _ more: String, controls: String = "") -> String {
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/>"#
                + #"<property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/>\#(more)</properties>\#(controls)</item>"#
        }
        let screen = #"<controls><control class="VisualDisplay" name="Vis"><properties><property name="PlaceInfo" margins="0,0,0,0" Size="100,50"/></properties></control></controls>"#
        let locks = #"<property name="AllowResizeByWidth" value="False"/><property name="AllowResizeByHeight" value="False"/>"#
        func group(_ controls: String) -> String {
            #"<items><item class="LayoutTabbedGroup" name="Tabs"><properties><property name="Alignment" value="laClient"/></properties><items>"#
                + page("Bands", locks) + page("Screen", #"<property name="SizeMaximal" value="300,200"/>"#, controls: controls) + "</items></item></items>"
        }
        let fills = #"<property name="Alignment" value="laClient"/>"#
        XCTAssertNil(try skin("Equalizer", root: fills, content: group(""), size: "SizeMinimal").index.sizing["Equalizer"], "no visualization screen: fixed")
        let skin = try skin("Equalizer", root: fills, content: group(screen), size: "SizeMinimal")
        var sizing = loaded(skin, "Equalizer")
        let natural = sizing.canvas
        func turn(to page: Int) {
            var state = AIMPSkinState()
            state.script["Tabs"].activePage = page
            guard let refit = sizing.refit(skin, form: "Equalizer", state: state, pages: true, shown: false) else { return XCTFail("no refit") }
            _ = sizing.apply(AIMPSkinSizing.measure(refit))
        }
        func edges() -> (right: Bool, bottom: Bool)? {
            sizing.edges(at: NSPoint(x: sizing.canvas.width - 1, y: sizing.canvas.height - 1), visible: NSRect(origin: .zero, size: sizing.canvas), scale: 1)
        }
        XCTAssertNil(edges(), "the page it opens on locks it")
        turn(to: 1)
        XCTAssertEqual(sizing.canvas, natural)
        XCTAssertEqual(edges()?.right, true)
        XCTAssertEqual(edges()?.bottom, true)
        sizing.canvas = sizing.clamped(CGSize(width: 900, height: 900))
        XCTAssertEqual(sizing.canvas, CGSize(width: 300, height: 200), "the page's own maximum")
        turn(to: 0)
        XCTAssertEqual(sizing.canvas, natural)
        XCTAssertNil(edges())
        turn(to: 1)
        XCTAssertEqual(sizing.canvas, natural)
        XCTAssertEqual(edges()?.right, true)
    }

    /// One page of a tabbed window (`tabbedWindow`) of `size`, locking the sides `locks` names, holding a display when
    /// `screen`.
    private func tabPage(_ name: String, size: String = "100,50", locks: String = "", more: String = "", screen: Bool = false) -> String {
        let display = screen ? #"<controls><control class="VisualDisplay" name="Vis"><properties><property name="PlaceInfo" margins="0,0,0,0" Size="100,50"/></properties></control></controls>"# : ""
        return #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/>"#
            + #"<property name="SizeMinimal" value="\#(size)"/><property name="Color" value="-1"/>\#(locks)\#(more)</properties>\#(display)</item>"#
    }

    /// A tabbed window, as ZiX v3.6's equalizer: its `pages` in order, the first opened.
    private func tabbedWindow(_ pages: [String]) throws -> AIMPSkin {
        let group = #"<items><item class="LayoutTabbedGroup" name="Tabs"><properties><property name="Alignment" value="laClient"/></properties><items>"#
            + pages.joined() + "</items></item></items>"
        return try skin("Equalizer", root: #"<property name="Alignment" value="laClient"/>"#, content: group, size: "SizeMinimal")
    }

    private static let bothLocked = #"<property name="AllowResizeByHeight" value="False"/><property name="AllowResizeByWidth" value="False"/>"#
    private static let neitherLocked = ""

    /// A window opened on a page that does not lock it, but restored to one: its first refit measures the page
    /// restored, so the window takes that page's maximum at once (`refit`'s first look at a pages-locked form).
    func testAFirstRefitMeasuresTheRestoredPageOfAPagesLockedWindow() throws {
        let skin = try tabbedWindow([tabPage("Bands", locks: Self.bothLocked), tabPage("Screen", more: #"<property name="SizeMaximal" value="300,200"/>"#, screen: true)])
        var sizing = loaded(skin, "Equalizer")
        var state = AIMPSkinState()
        state.script["Tabs"].activePage = 1
        let refit = try XCTUnwrap(sizing.refit(skin, form: "Equalizer", state: state, pages: false, shown: true))
        _ = sizing.apply(AIMPSkinSizing.measure(refit))
        XCTAssertEqual(sizing.clamped(CGSize(width: 900, height: 900)), CGSize(width: 300, height: 200), "the restored page's own maximum")
    }

    /// Two pages that do not lock the window, with equal natural sizes and different maxima: the canvas is clamped to
    /// the page shown, though the turn moves no size.
    func testAPageTurnToAPageWithASmallerMaximumClampsTheCanvas() throws {
        let skin = try tabbedWindow([
            tabPage("Bands", locks: Self.bothLocked),
            tabPage("Screen", more: #"<property name="SizeMaximal" value="300,200"/>"#, screen: true),
            tabPage("Scope", more: #"<property name="SizeMaximal" value="200,150"/>"#, screen: true),
        ])
        var sizing = loaded(skin, "Equalizer")
        func turn(to page: Int) {
            var state = AIMPSkinState()
            state.script["Tabs"].activePage = page
            guard let refit = sizing.refit(skin, form: "Equalizer", state: state, pages: true, shown: false) else { return XCTFail("no refit") }
            _ = sizing.apply(AIMPSkinSizing.measure(refit))
        }
        turn(to: 1)
        sizing.canvas = sizing.clamped(CGSize(width: 900, height: 900))
        XCTAssertEqual(sizing.canvas, CGSize(width: 300, height: 200))
        turn(to: 2)
        XCTAssertEqual(sizing.canvas, CGSize(width: 200, height: 150), "the page shown's maximum")
    }

    /// A maximized form is held to the page shown's maximum too: maximized on a larger screen, a turn to a page with a
    /// smaller maximum clamps the canvas to it, and the restore state is kept.
    func testAPageTurnWhileMaximizedClampsTheCanvasToTheMaximum() throws {
        let skin = try tabbedWindow([
            tabPage("Bands", locks: Self.bothLocked),
            tabPage("Screen", more: #"<property name="SizeMaximal" value="300,200"/>"#, screen: true),
            tabPage("Scope", more: #"<property name="SizeMaximal" value="200,150"/>"#, screen: true),
        ])
        var sizing = loaded(skin, "Equalizer")
        func turn(to page: Int) {
            var state = AIMPSkinState()
            state.script["Tabs"].activePage = page
            guard let refit = sizing.refit(skin, form: "Equalizer", state: state, pages: true, shown: false) else { return XCTFail("no refit") }
            _ = sizing.apply(AIMPSkinSizing.measure(refit))
        }
        turn(to: 1)
        _ = sizing.toggleMaximized(screen: CGRect(x: 0, y: 0, width: 1000, height: 1000), scale: 1, from: .zero)
        XCTAssertEqual(sizing.canvas, CGSize(width: 300, height: 200), "maximized, the page's maximum")
        turn(to: 2)
        XCTAssertEqual(sizing.canvas, CGSize(width: 200, height: 150), "the page shown's maximum, while maximized")
        XCTAssertTrue(sizing.isMaximized, "the restore state is kept")
    }

    /// A held height that a page turn releases: the canvas takes the page's natural height, not the held one it was
    /// clamped to before the release.
    func testReleasingAHeldHeightOnATurnGrowsTheCanvasToTheNaturalHeight() throws {
        let skin = try tabbedWindow([
            tabPage("Bands", locks: Self.bothLocked),
            tabPage("Screen", size: "100,80", more: #"<property name="SizeMaximal" value="300,200"/>"#, screen: true),
        ])
        var sizing = loaded(skin, "Equalizer")
        XCTAssertEqual(sizing.canvas, CGSize(width: 100, height: 50), "the locked page holds its height")
        var state = AIMPSkinState()
        state.script["Tabs"].activePage = 1
        let refit = try XCTUnwrap(sizing.refit(skin, form: "Equalizer", state: state, pages: true, shown: false))
        _ = sizing.apply(AIMPSkinSizing.measure(refit))
        XCTAssertEqual(sizing.canvas.height, 80, "the unheld page's natural height")
    }

    /// A photo-real deck's speaker: the schema's default band, no maximum: it keeps its size.
    func testASpeakerWithOnlyTheBandStaysFixed() throws {
        let skin = try skin("Speaker", root: "")
        XCTAssertNil(skin.index.sizing["Speaker"])
        let sizing = loaded(skin, "Speaker")
        XCTAssertNil(sizing.edge)
        XCTAssertNil(sizing.edges(at: NSPoint(x: sizing.canvas.width - 1, y: sizing.canvas.height - 1), visible: NSRect(origin: .zero, size: sizing.canvas), scale: 1))
    }

    /// The Mini Player is sized by its band alone, less the side its start page locks (Analogue's and
    /// AimpModern's, across only in AIMP 5.40; #1161); one locking both sides is fixed.
    func testTheMiniPlayerSizesByItsBandAlongTheSidesItsStartPageLeavesFree() throws {
        let page = { (locks: String) in
            #"<items><item class="LayoutContainer" name="Page"><properties><property name="Alignment" value="laClient"/>\#(locks)</properties></item></items>"#
        }
        func tray(_ locks: String) throws -> AIMPSkinSizing {
            let form = #"<layout><items><item class="LayoutTabbedGroup" name="Views"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/></properties>\#(page(locks))</item></items></layout>"#
            let schema = #"<schema><forms><form name="TrayControl"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#
            return loaded(try AIMPSkinLoader.load(data: AIMPTestProject.data([
                ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#), ("Schema.xml", schema), ("TrayControl.xml", form)])), "TrayControl")
        }
        let height = #"<property name="AllowResizeByHeight" value="False"/>"#, width = #"<property name="AllowResizeByWidth" value="False"/>"#
        let across = try tray(height)
        XCTAssertEqual(across.edge, 5)
        XCTAssertFalse(across.sizesHeight)
        XCTAssertEqual(across.clamped(CGSize(width: 300, height: 300)), CGSize(width: 300, height: across.minimum.height))
        XCTAssertNil(try tray(width + height).edge)
    }

    /// A lock on an item inside the start page holds the Mini Player too, down each item one client fills (M5's bar is
    /// three levels under its page, #1384); one of two clients sharing the row does not.
    func testALockInsideTheMiniPlayersStartPageHoldsIt() throws {
        let lock = #"<property name="AllowResizeByHeight" value="False"/>"#
        func client(_ name: String, _ properties: String = "", _ items: String = "") -> String {
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/>\#(properties)</properties><items>\#(items)</items></item>"#
        }
        func tray(_ inside: String) throws -> AIMPSkinSizing {
            let form = #"<layout><items>\#(client("Root", #"<property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/>"#, inside))</items></layout>"#
            let schema = #"<schema><forms><form name="TrayControl"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#
            return loaded(try AIMPSkinLoader.load(data: AIMPTestProject.data([
                ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#), ("Schema.xml", schema), ("TrayControl.xml", form)])), "TrayControl")
        }
        XCTAssertFalse(try tray(client("Item", "", client("Bar", lock))).sizesHeight)
        XCTAssertTrue(try tray(client("One", lock) + client("Two")).sizesHeight)
    }

    /// A deck of side panels, one locking its height, sizes only across (LP, #1382); with a client that
    /// can take the height, both ways.
    func testASidePanelLockingItsHeightHoldsADeckOfPanels() throws {
        func deck(_ playlist: String) throws -> AIMPSkinSizing {
            let form = #"<layout><items><item class="LayoutItem" name="Deck"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties><items>"#
                + #"<item class="LayoutContainer" name="Playlist"><properties><property name="Alignment" value="\#(playlist)"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/></properties></item>"#
                + #"<item class="LayoutContainer" name="Cover"><properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/><property name="AllowResizeByHeight" value="False"/></properties></item>"#
                + #"</items></item></items></layout>"#
            return loaded(try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", form)])), nil)
        }
        let panels = try deck("laRight")
        XCTAssertEqual(panels.edge, 5)
        XCTAssertFalse(panels.sizesHeight)
        XCTAssertTrue(try deck("laClient").sizesHeight)
    }

    /// One item filling the deck and locking both sides holds the window (CYBERWAVE, Nexus; AIMP 5.40);
    /// locking one side does not.
    func testAClientLockingBothSidesHoldsTheDeck() throws {
        func deck(_ locks: [String]) throws -> AIMPSkinSizing {
            let locked = locks.map { #"<property name="AllowResizeBy\#($0)" value="False"/>"# }.joined()
            let form = #"<layout><items><item class="LayoutContainer" name="Deck"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties><items>"#
                + #"<item class="LayoutItem" name="Main"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/>\#(locked)</properties></item>"#
                + #"</items></item></items></layout>"#
            return loaded(try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", form)])), nil)
        }
        let visible = NSRect(x: 0, y: 0, width: 100, height: 50), corner = NSPoint(x: 99, y: 49)
        XCTAssertNil(try deck(["Width", "Height"]).edges(at: corner, visible: visible, scale: 1))
        XCTAssertNotNil(try deck(["Width"]).edges(at: corner, visible: visible, scale: 1))
    }

    /// The start page's first named page decides the lock: an unnamed page that locks both sides, ahead
    /// of a named one that locks neither, leaves the Mini Player sizable (the tab index's filter, #1161).
    func testAnUnnamedPageDoesNotChooseTheMiniPlayersStartPage() throws {
        let both = #"<property name="AllowResizeByHeight" value="False"/><property name="AllowResizeByWidth" value="False"/>"#
        let form = #"<layout><items><item class="LayoutTabbedGroup" name="Views"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/></properties><items>"#
            + #"<item class="LayoutContainer"><properties><property name="Alignment" value="laClient"/>\#(both)</properties></item>"#
            + #"<item class="LayoutContainer" name="Page"><properties><property name="Alignment" value="laClient"/></properties></item>"#
            + #"</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#
        let sizing = loaded(try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#), ("Schema.xml", schema), ("TrayControl.xml", form)])), "TrayControl")
        XCTAssertEqual(sizing.edge, 5, "the named page leaves both sides free")
    }

    /// An unnamed tabbed group shows every shown page, so it has no start page: a lock on the first of two
    /// named clients sharing it does not hold the Mini Player, as no one client fills the group.
    func testAnUnnamedTabbedGroupHasNoStartPage() throws {
        let lock = #"<property name="AllowResizeByHeight" value="False"/>"#
        func client(_ name: String, _ properties: String = "") -> String {
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/>\#(properties)</properties></item>"#
        }
        let form = #"<layout><items><item class="LayoutTabbedGroup"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/></properties><items>"#
            + client("One", lock) + client("Two") + #"</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#
        let sizing = loaded(try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#), ("Schema.xml", schema), ("TrayControl.xml", form)])), "TrayControl")
        XCTAssertTrue(sizing.sizesHeight)
    }

    /// A Mini Player whose skin locks its height, with no maximum: Maximize fills the width and keeps the
    /// natural height, as a locked side does everywhere else.
    func testMaximizeKeepsTheLockedHeightOfAMiniPlayer() throws {
        let form = #"<layout><items><item class="LayoutContainer" name="Bar"><properties><property name="Alignment" value="laClient"/><property name="AllowResizeByHeight" value="False"/><property name="SizeMinimal" value="100,50"/><property name="Color" value="-1"/></properties></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#
        var sizing = loaded(try AIMPSkinLoader.load(data: AIMPTestProject.data([
            ("AIMPMainForm.xml", #"<form name="AIMPMainForm"/>"#), ("Schema.xml", schema), ("TrayControl.xml", form)])), "TrayControl")
        let natural = sizing.minimum
        _ = sizing.toggleMaximized(screen: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1, from: .zero)
        XCTAssertEqual(sizing.canvas, CGSize(width: 1000, height: natural.height))
    }

    /// A form font's `Color` of 0 is clear, as AIMP 5.40 draws it (Analogue's About links); another
    /// with no alpha is a Delphi colour, opaque.
    func testAFormFontsZeroColourIsClear() {
        func colour(_ value: String) -> UInt32 {
            AIMPSkinFont(declared: .init(values: ["Color": value], colorID: nil), over: .standard, clearIsDelphi: true).color
        }
        XCTAssertEqual(colour("0"), 0)
        XCTAssertEqual(colour("66051") >> 24, 0xFF)
    }

    /// A script sizes a fixed form (Flo 4K's bar, widened to the screen): at least its natural size,
    /// at most the screen with no `SizeMaximal`; a refit grows from that size, never below it, and the
    /// next load starts at the size kept.
    func testAScriptSizesAFixedFormWithinTheScreenAndARefitKeepsIt() throws {
        let skin = try skin("Speaker", root: "")
        var sizing = loaded(skin, "Speaker")
        let natural = sizing.minimum, screen = CGSize(width: 1800, height: 1100)
        XCTAssertTrue(sizing.scripted(.width, 1200, screen: screen))
        XCTAssertEqual(sizing.canvas, CGSize(width: 1200, height: natural.height))
        XCTAssertTrue(sizing.scripted(.width, 99_999, screen: screen))
        XCTAssertEqual(sizing.canvas.width, 1800, "no wider than the screen")
        XCTAssertFalse(sizing.scripted(.height, 1, screen: screen), "no smaller than its natural size, so nothing changed")
        XCTAssertEqual(sizing.canvas.height, natural.height)
        XCTAssertFalse(sizing.apply(.shown(fitted: natural)), "a refit to its natural size keeps the script's")
        XCTAssertTrue(sizing.apply(.shown(fitted: CGSize(width: natural.width, height: natural.height + 30))))
        XCTAssertEqual(sizing.canvas, CGSize(width: 1800, height: natural.height + 30))
        XCTAssertEqual(sizing.scriptedSize, CGSize(width: 1800, height: natural.height),
                       "the height a refit grew is not the script's: kept is the width it set")
        XCTAssertTrue(sizing.scripted(.height, natural.height + 30, screen: screen) == false
                      && sizing.scriptedSize?.height == natural.height + 30, "a side set to the size shown is still kept")
        var next = AIMPSkinSizing()
        next.load(skin, form: "Speaker", saved: CGSize(width: 1800, height: natural.height))
        XCTAssertEqual(next.canvas, CGSize(width: 1800, height: natural.height))
    }

    /// A page turn that moves the pages' width takes the shown width as the least, and a repeat of the
    /// same measure changes nothing: the least width stays the shown one, the deck keeps its width.
    func testARepeatedPageTurnKeepsTheDeckWidth() {
        var sizing = AIMPSkinSizing(minimum: CGSize(width: 100, height: 50), edge: 8)
        _ = sizing.apply(.pages(natural: CGSize(width: 100, height: 50), shownWidth: 150, startWidth: 100, fixedWidth: nil, collapsed: nil))
        XCTAssertEqual(sizing.minimum.width, 150)
        sizing.canvas = CGSize(width: 500, height: 50)
        XCTAssertFalse(sizing.apply(.pages(natural: CGSize(width: 100, height: 50), shownWidth: 150, startWidth: nil, fixedWidth: nil, collapsed: nil)),
                       "the same pages again")
        XCTAssertEqual(sizing.minimum.width, 150)
        XCTAssertEqual(sizing.maximum.width, 600)
        XCTAssertEqual(sizing.canvas.width, 500)
    }

    /// A page follows the window's width through an `AutoHide` client only while its threshold can hide it: a client
    /// its own `Visibility` binding decides is not hidden by it (`decidesOwnVisibility`), so it does not pick the page.
    func testABoundClientsThresholdDoesNotPickAPage() throws {
        func skin(bound: Bool) throws -> AIMPSkin {
            let gate = bound ? #"<property name="Bindings"><link Source="Gate" SourcePin="Visibility" TargetPin="Visibility"/></property>"# : ""
            return try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main"><items>
              <item class="LayoutContainer" name="Side"><properties><property name="Alignment" value="laClient"/>
                <property name="AutoHide" value="True"/><property name="AutoHideParentSizeThreshold" value="200"/>\(gate)</properties></item>
              <item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/>
                <property name="Bindings"><link Source="Side" SourcePin="Visibility" TargetPin="ActivePage"/></property></properties>
                <items><item class="LayoutContainer" name="One"/><item class="LayoutContainer" name="Two"/></items></item>
            </items></item></items></layout>
            """, schema: #"<providers><provider name="Gate" class="LogicalOperatorCounter"/></providers>"#)
        }
        let unbound = try skin(bound: false)
        XCTAssertTrue(unbound.index.pageFollowsWindowSize("Pages"), "an unbound client's threshold hides it: Soot's triggers")
        let bound = try skin(bound: true)
        guard case .item(let side)? = bound.index.byName["Side"] else { return XCTFail("no Side item") }
        XCTAssertFalse(side.gates.isEmpty, "the client is bound")
        XCTAssertFalse(bound.index.pageFollowsWindowSize("Pages"))
    }

    /// A page the window's own width picks (Soot's wide view, shown from 550 px) never sizes the window: the deck
    /// stays as wide as the user made it, and can be made narrow again.
    func testAPageTheWindowsWidthPicksNeverBecomesItsLeastWidth() throws {
        let skin = try AIMPCorpusSkin.load("Soot.acs5")
        XCTAssertTrue(skin.index.pageFollowsWindowSize("MainTabbed"))
        XCTAssertFalse(skin.index.pageFollowsWindowSize("liAioContent"), "the Now Playing keys' page")
        // A4's volume groups read such an item only through another item's gate: its page turns must still size its window.
        let a4 = try AIMPCorpusSkin.load("A4.acs5")
        XCTAssertFalse(a4.index.pageLinks.keys.contains(where: a4.index.pageFollowsWindowSize))
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: nil, saved: CGSize(width: 800, height: 900))
        let least = sizing.minimum
        XCTAssertLessThan(least.width, 550)
        _ = sizing.apply(.pages(natural: least, shownWidth: 752, startWidth: 410, fixedWidth: nil, collapsed: nil))
        XCTAssertEqual(sizing.canvas, CGSize(width: 800, height: 900))
        XCTAssertEqual(sizing.minimum, least)
        // The backlog's done-when, 752 to 410 to 752 to 410 by the edge: the window's own turns never move it.
        for drag in [CGFloat(752), 0, 752, 0] {
            sizing.canvas = sizing.clamped(CGSize(width: drag == 0 ? least.width : drag, height: 900))
            let width = sizing.canvas.width
            _ = sizing.apply(.pages(natural: least, shownWidth: width == 752 ? 410 : 752, startWidth: nil, fixedWidth: nil,
                                    collapsed: nil))
            XCTAssertEqual(sizing.canvas.width, width)
            XCTAssertEqual(sizing.minimum, least)
        }
        // The user turns another page while it is wide, its pages settling from 745 px to 752 once drawn: marking only
        // the window's own turns took that for the user's, and a relaunched Soot could not be made narrow.
        sizing.canvas = sizing.clamped(CGSize(width: 752, height: 900))
        for shown in [CGFloat(745), 752] {
            _ = sizing.apply(.pages(natural: least, shownWidth: shown, startWidth: nil, fixedWidth: nil, collapsed: nil))
        }
        XCTAssertEqual(sizing.clamped(CGSize(width: 460, height: 900)).width, 460)
    }

    /// A maximized form whose least width changes (a layout key widened the pages, nothing shown moved)
    /// keeps its screen-sized canvas and the size to restore.
    func testAMaximizedFormKeepsItsCanvasThroughALeastWidthChange() {
        var sizing = AIMPSkinSizing(minimum: CGSize(width: 100, height: 50), edge: 8)
        _ = sizing.apply(.pages(natural: CGSize(width: 100, height: 50), shownWidth: 100, startWidth: nil, fixedWidth: nil, collapsed: nil))
        _ = sizing.toggleMaximized(screen: CGRect(x: 0, y: 0, width: 1920, height: 1080), scale: 1, from: .zero)
        let maximized = sizing.canvas
        XCTAssertTrue(sizing.isMaximized)
        _ = sizing.apply(.pages(natural: CGSize(width: 200, height: 50), shownWidth: 100, startWidth: nil, fixedWidth: nil, collapsed: nil))
        XCTAssertTrue(sizing.isMaximized, "still maximized")
        XCTAssertEqual(sizing.canvas, maximized)
        XCTAssertEqual(sizing.minimum.width, 200)
    }

    /// A maximum but both sides locked: fixed, as AIMP keeps Glass Elegant.
    func testAFormLockingBothSidesStaysFixed() throws {
        let locks = #"<property name="SizeMaximal" value="600,500"/><property name="AllowResizeByWidth" value="False"/>"#
            + #"<property name="AllowResizeByHeight" value="False"/>"#
        XCTAssertNil(try skin("VIS", root: locks).index.sizing["VIS"])
    }

    /// Black Glass v3.1's 5-px band (#1296): inside its visible edge, and out over the 5-px shadow around it,
    /// where a press moved the window.
    func testTheBandReachesOverTheShadow() {
        let window = NSRect(x: 0, y: 0, width: 300, height: 400), visible = NSRect(x: 0, y: 0, width: 280, height: 395)
        let sizing = AIMPSkinSizing(minimum: CGSize(width: 100, height: 100), edge: 5)
        func bottom(_ depth: CGFloat) -> Bool? { sizing.edges(at: NSPoint(x: 100, y: window.maxY - depth), visible: visible, scale: 1)?.bottom }
        XCTAssertEqual([1, 4, 6, 9].map(bottom), [true, true, true, true])
        XCTAssertNil(bottom(11), "above the band")
        XCTAssertNil(sizing.edges(at: NSPoint(x: 290, y: 100), visible: visible, scale: 1), "no further out than the band is deep")
    }

    /// One side locked: the other sizes, the locked one keeps its natural size and has no band.
    func testAFormLockingOneSideSizesTheOther() throws {
        let locks = #"<property name="SizeMaximal" value="600,500"/><property name="AllowResizeByHeight" value="False"/>"#
        var sizing = loaded(try skin("VIS", root: locks), "VIS")
        XCTAssertEqual(sizing.maximum, CGSize(width: 600, height: sizing.minimum.height))
        let bounds = NSRect(origin: .zero, size: sizing.canvas)
        XCTAssertNil(sizing.edges(at: NSPoint(x: 50, y: bounds.maxY - 1), visible: bounds, scale: 1), "no band along the locked side")
        XCTAssertEqual(sizing.edges(at: NSPoint(x: bounds.maxX - 1, y: 20), visible: bounds, scale: 1)?.right, true)
        sizing.drag = (NSPoint(x: 0, y: 0), sizing.canvas, true, true)
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 100, y: -100), scale: 1), CGSize(width: bounds.width + 100, height: bounds.height))
    }

    /// A playlist form sizes from its band as before, capped at four times its natural size.
    func testAPlaylistFormStaysSizable() throws {
        let list = #"<controls><control class="Playlist" name="List"><properties><property name="Items" link="Playlist"/></properties></control></controls>"#
        let skin = try skin("PlaylistFrame", root: "", content: list)
        XCTAssertEqual(skin.companions.first?.role, .playlist)
        let sizing = loaded(skin, "PlaylistFrame")
        XCTAssertNotNil(sizing.edge)
        XCTAssertNil(skin.index.sizing["PlaylistFrame"]?.maximum)
        XCTAssertEqual(sizing.maximum, CGSize(width: sizing.minimum.width * 4, height: sizing.minimum.height * 4))
    }

    /// A `VIS` form laid out as Gilly Matt&Glossy's is: a 176×121 screen picture between 15-px side
    /// strips, under a 15-px top strip with no `Alignment`, over a 49-px bottom bar. `top` replaces
    /// the top strip's XML, `left` and `bottom` are those strips' extra properties, `extra` goes beside
    /// the side strips, before the screen, and `after` after it.
    private func visualization(top: String? = nil, left: String = "", bottom: String = "", extra: String = "",
                               after: String = "") throws -> AIMPSkin {
        func strip(_ name: String, _ dock: String?, _ more: String = "") -> String {
            let alignment = dock.map { #"<property name="Alignment" value="\#($0)"/>"# } ?? ""
            return #"<item class="LayoutTexture" name="\#(name)"><properties>\#(alignment)<property name="Texture" value="\#(name)"/>\#(more)</properties></item>"#
        }
        let form = """
        <layout><items><item class="LayoutContainer" name="Window"><properties><property name="Alignment" value="laClient"/>
          <property name="SizeMaximal" value="600,500"/></properties><items>
          \(top ?? strip("Top", nil))
          <item class="LayoutContainer" name="Center"><properties><property name="Alignment" value="laClient"/></properties><items>
            \(strip("Left", "laLeft", left))\(strip("Right", "laRight"))\(extra)
            <item class="LayoutContainer" name="Screen"><properties><property name="Alignment" value="laClient"/>
              <property name="Texture" value="Screen"/></properties></item>\(after)
          </items></item>
          \(strip("Bottom", "laBottom", bottom))
        </items></item></items></layout>
        """
        let main = #"<layout><items><item name="Deck"><properties><property name="Texture" value="Deck"/></properties></item></items></layout>"#
        let band = #"<property name="SizingHitTestAreaWidth" value="4"/>"#
        let schema = """
        <schema><forms><form name="AIMPMainForm"><properties>\(band)</properties></form>
          <form name="VIS" master="AIMPMainForm"><properties>\(band)</properties></form></forms></schema>
        """
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)), ("Schema.xml", Data(schema.utf8)), ("VIS.xml", Data(form.utf8)),
                                         ("Deck.img", AIMPTestProject.picture(200, 100)), ("Top.img", AIMPTestProject.picture(206, 15)),
                                         ("Left.img", AIMPTestProject.picture(15, 121)), ("Right.img", AIMPTestProject.picture(15, 121)),
                                         ("Screen.img", AIMPTestProject.picture(176, 121)), ("Bottom.img", AIMPTestProject.picture(206, 49)),
                                         ("Tile.img", AIMPTestProject.picture(20, 20)), ("Logo.img", AIMPTestProject.picture(100, 80))])
    }

    /// Gilly Matt&Glossy's `VIS`: AIMP 5.40 opens it at 206×185, its soft shadow drawn in the strips
    /// around the screen, and sizes it to 600×500 with that shadow.
    func testAVisualizationOpensWithTheStripsAroundItsScreen() throws {
        let skin = try visualization()
        XCTAssertEqual(skin.naturalSize(form: "VIS"), CGSize(width: 206, height: 185))
        let sizing = loaded(skin, "VIS")
        XCTAssertEqual(sizing.canvas, CGSize(width: 206, height: 185), "it opens at its natural size")
        XCTAssertEqual(sizing.clamped(CGSize(width: 900, height: 900)), CGSize(width: 600, height: 500), "the maximum counts the shadow strips")
    }

    /// A strip is as thick as the layout makes it (`AIMPSkinLayout.size`): its `Size`, a side given
    /// as 0 its texture's; with `AutoSize` False, its `SizeMinimal` whatever its texture; else its
    /// texture, no thinner than its `SizeMinimal`.
    func testAStripIsAsThickAsItIsLaidOut() throws {
        func width(left: String) throws -> CGFloat? { try visualization(left: left).naturalSize(form: "VIS")?.width }
        XCTAssertEqual(try width(left: #"<property name="Size" value="40,121"/>"#), 176 + 40 + 15)
        XCTAssertEqual(try width(left: #"<property name="SizeMinimal" value="30,0"/>"#), 176 + 30 + 15)
        XCTAssertEqual(try width(left: #"<property name="AutoSize" value="False"/><property name="SizeMinimal" value="10,0"/>"#), 176 + 10 + 15)
        let bottom = try visualization(bottom: #"<property name="Size" value="0,30"/>"#)
        XCTAssertEqual(bottom.naturalSize(form: "VIS"), CGSize(width: 206, height: 15 + 121 + 30))
    }

    /// A strip's `AlignmentMargins` are part of its room, as the layout docks it.
    func testAStripTakesItsMargins() throws {
        let skin = try visualization(left: #"<property name="AlignmentMargins" value="2,0,3,0"/>"#)
        XCTAssertEqual(skin.naturalSize(form: "VIS")?.width, 176 + 2 + 15 + 3 + 15)
    }

    /// Only tiles that hold no picture are strips. A bar docked under the screen whose tile holds a
    /// picture adds no strip: the form measures as it does with no bar at all. (That its picture does
    /// not stack is the first-picture rule, unchanged here and not checked against AIMP.) A `laNone`
    /// tile over the screen takes no room.
    func testOnlyEmptyDockedTilesAreStrips() throws {
        let bare = try visualization().naturalSize(form: "VIS")
        let pictured = #"<item class="LayoutContainer" name="Bar"><properties><property name="Alignment" value="laBottom"/>"#
            + #"<property name="Texture" value="Tile"/></properties><items><item class="LayoutTexture" name="Logo"><properties>"#
            + #"<property name="Texture" value="Logo"/></properties></item></items></item>"#
        XCTAssertEqual(try visualization(after: pictured).naturalSize(form: "VIS"), bare)
        let overlay = #"<item class="LayoutTexture" name="Glare"><properties><property name="Alignment" value="laNone"/><property name="Texture" value="Tile"/></properties></item>"#
        XCTAssertEqual(try visualization(extra: overlay).naturalSize(form: "VIS"), bare)
    }

    /// A tabbed group's pages are alternatives, not strips: in a group with no name, whose pages all
    /// take part in the measure, a tiled page beside the one holding the screen adds nothing. The form
    /// measures as it does with that page left out.
    func testATabbedGroupsPagesAreNotStrips() throws {
        func group(_ pages: String) -> String {
            #"<item class="LayoutTabbedGroup"><items>"#
                + #"<item class="LayoutContainer" name="Shown"><properties><property name="Alignment" value="laClient"/><property name="Texture" value="Screen"/></properties></item>"#
                + pages + #"</items></item>"#
        }
        let other = #"<item class="LayoutTexture" name="Other"><properties><property name="Alignment" value="laTop"/><property name="Texture" value="Tile"/></properties></item>"#
        XCTAssertEqual(try visualization(top: group(other)).naturalSize(form: "VIS"), try visualization(top: group("")).naturalSize(form: "VIS"))
    }
}
