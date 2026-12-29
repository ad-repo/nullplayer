import XCTest
@testable import NullPlayer

/// A fixed window grows to hold an item that starts hidden once it is shown (Cassette-3D's VU meter
/// panel over its bottom-docked cassette), as AIMP fits such a window to what it holds.
@MainActor
final class AIMPSkinShownItemFitTests: XCTestCase {
    /// The same fit on a small skin of its own, needing no installed corpus: a 60-px panel that
    /// starts hidden over a 100-px bottom-docked item, overlapping it by 10 px.
    @MainActor func testAShownPanelGrowsTheWindowAndKeepsTheBottomItem() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,0"/><property name="Texture" value="Main"/></properties>
          <items>
            <item class="LayoutContainer" name="Meters"><properties><property name="AlignmentMargins" value="0,0,0,-10"/>
              <property name="Texture" value="Meters"/><property name="InitialVisible" value="False"/></properties></item>
            <item class="LayoutContainer" name="Cassette"><properties><property name="SizeMaximal" value="200,100"/>
              <property name="SizeMinimal" value="200,100"/><property name="Alignment" value="laBottom"/>
              <property name="Texture" value="Cassette"/></properties></item>
          </items>
        </item></items></layout>
        """, files: [("Main.img", AIMPTestProject.picture(200, 100)), ("Meters.img", AIMPTestProject.picture(200, 60)),
                     ("Cassette.img", AIMPTestProject.picture(200, 100))])
        let natural = CGSize(width: 200, height: 100)
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: AIMPSkinState()), natural,
                       "a hidden panel takes no room")

        var state = AIMPSkinState()
        state.script["Meters"].visible = true
        let fitted = AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state)
        XCTAssertEqual(fitted, CGSize(width: 200, height: 150), "60-px panel less its 10-px overlap over the 100-px item")

        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        let tree = try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: fitted))
        let cassette = try XCTUnwrap(tree.offers.namedRects["Cassette"])
        let meters = try XCTUnwrap(tree.offers.namedRects["Meters"])
        XCTAssertEqual(cassette.height, 100, "the bottom item is not shrunk")
        XCTAssertEqual(cassette.maxY, fitted.height)
        XCTAssertEqual(meters.maxY - 10, cassette.minY, "the panel overlaps it by its -10 margin")
    }

    /// A frame texture that is no picture stretches around the parts it holds as shown too, not only as a window opens:
    /// GrooveM2's 26-px one cut its Mini Player's 160-px cover and keys to a strip (#1303).
    @MainActor func testAFrameTextureStretchesAroundItsParts() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutTabbedGroup" name="Group"><items>
          <item class="LayoutContainer" name="Shell"><properties><property name="Alignment" value="laClient"/>
            <property name="Texture" value="Shell"/></properties>
            <items><item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/>
              <property name="AlignmentMargins" value="0,5,0,5"/><property name="SizeMinimal" value="280,160"/></properties></item></items></item>
        </items></item></items></layout>
        """, files: [("Shell.img", AIMPTestProject.picture(26, 26))])
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        let rects = try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: CGSize(width: 280, height: 170))).offers.namedRects
        XCTAssertEqual(rects["Group"]?.height, 170)
        XCTAssertEqual(rects["Body"]?.height, 160)
    }

    /// A Mini Player opens at the size of the page it shows, not of a wider one: AIMP 5.40 opens GrooveM2's 450 wide,
    /// where its bar page is 512 (#1303). Another window is as wide as its widest page.
    @MainActor func testAMiniPlayerOpensAtThePageItShows() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
        let page = { (name: String, size: String) in
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="\#(size)"/></properties><controls><control class="Button" name="\#(name)Key"/></controls></item>"#
        }
        let form = #"<layout><items><item class="LayoutTabbedGroup" name="Pages"><items>\#(page("Player", "450,170") + page("Bar", "512,60"))</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"/><form name="Other" master="AIMPMainForm"/></forms></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("TrayControl.xml", form), ("Other.xml", form)]))
        XCTAssertEqual(skin.naturalSize(form: "TrayControl"), CGSize(width: 450, height: 170))
        XCTAssertEqual(skin.naturalSize(form: "Other"), CGSize(width: 512, height: 170))
    }

    /// A Mini Player's page is the one its group shows, though the page's own skin-state gate is
    /// closed: the page is drawn then, so it is the one measured.
    @MainActor func testAMiniPlayerOpensAtAPageTheGroupShowsThroughAClosedGate() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
        let page = { (name: String, size: String, gate: Bool) in
            let bindings = gate ? #"<property name="Bindings"><link Source="Gate" SourcePin="Visibility" TargetPin="Visibility"/></property>"# : ""
            return #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="\#(size)"/>\#(bindings)</properties></item>"#
        }
        let form = #"<layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Bindings"><link Source="Gate" SourcePin="Visibility" TargetPin="ActivePage"/></property></properties><items>\#(page("Player", "450,170", true) + page("Bar", "512,60", false))</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"/></forms><providers><provider name="Gate" class="LogicalOperatorCounter"/></providers></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("TrayControl.xml", form)]))
        XCTAssertEqual(skin.naturalSize(form: "TrayControl"), CGSize(width: 450, height: 170))
    }

    /// A Mini Player's key that hangs under its shown page's bottom edge gets the room it needs, though the page is
    /// clipped to its least size: a key wholly under the edge is no less cut than one half under it.
    @MainActor func testAMiniPlayerOpensTallEnoughForAKeyWhollyUnderItsPage() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
        let page = { (name: String, size: String, top: Int) in
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="\#(size)"/></properties>"#
                + #"<controls><control class="Button" name="\#(name)Key"><properties><property name="Bindings"><link Source="acPlayerPlay" TargetPin="Action"/></property><property name="PlaceInfo" anchors="1,1,0,0" margins="10,\#(top),0,13" Size="50,30"/></properties></control></controls></item>"#
        }
        let form = #"<layout><items><item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties><items>\#(page("Player", "200,100", 110) + page("Tall", "200,200", 0))</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"/></forms></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("TrayControl.xml", form)]))
        XCTAssertEqual(skin.naturalSize(form: "TrayControl"), CGSize(width: 200, height: 153), "the key ends at 140, 13 px under it")
    }

    /// A window that keeps its size opens tall enough for the keys on its page, with the room saved under them: GrooveM2's
    /// settings lost its last check box (#1303). One the user can size opens as the skin says.
    @MainActor func testAFixedWindowOpensWithRoomForTheKeysOnItsPage() throws {
        func height(sizable: Bool = false, fills: Bool = true) throws -> CGFloat? {
            let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
            let options = """
            <layout><items><item class="LayoutContainer" name="Page"><properties><property name="SizeMinimal" value="200,100"/>
              \(sizable ? #"<property name="SizeMaximal" value="400,400"/>"# : "")
              \(fills ? #"<property name="Alignment" value="laClient"/>"# : "")</properties>
              <controls><control class="Button" name="Last"><properties><property name="Bindings"><link Source="acPlayerPlay" TargetPin="Action"/></property>
                <property name="PlaceInfo" anchors="1,1,0,0" margins="10,90,0,13" Size="50,30"/></properties></control></controls></item></items></layout>
            """
            let schema = #"<schema><forms><form name="Options" master="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#
            return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("Options.xml", options)]))
                .naturalSize(form: "Options")?.height
        }
        XCTAssertEqual(try height(), 133, "the key ends at 120, 13 px of room under it")
        XCTAssertEqual(try height(sizable: true), 100)
        XCTAssertEqual(try height(fills: false), 100, "a page that keeps its height gains nothing by a taller window")
    }

    /// The window refits however the panel is shown: not only by a click in that window, but by a
    /// key in another window, a script or a menu (LX-tix's main-window keys show the panels of its
    /// settings and equalizer windows), and gives the room back when it is hidden.
    @MainActor func testAPanelShownFromElsewhereRefitsItsWindow() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,0"/><property name="Texture" value="Main"/></properties>
          <items>
            <item class="LayoutContainer" name="Meters"><properties><property name="AlignmentMargins" value="0,0,0,-10"/>
              <property name="Texture" value="Meters"/><property name="InitialVisible" value="False"/></properties></item>
            <item class="LayoutContainer" name="Cassette"><properties><property name="SizeMaximal" value="200,100"/>
              <property name="SizeMinimal" value="200,100"/><property name="Alignment" value="laBottom"/>
              <property name="Texture" value="Cassette"/></properties></item>
          </items>
        </item></items></layout>
        """, files: [("Main.img", AIMPTestProject.picture(200, 100)), ("Meters.img", AIMPTestProject.picture(200, 60)),
                     ("Cassette.img", AIMPTestProject.picture(200, 100))])
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 100))
        runtime.setVisible("Meters", true)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 150), "grown to hold the panel")
        runtime.setVisible("Meters", false)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 100), "and back")
    }

    /// In a window (not the probe) the refit is measured on the AIMP queue, never on the main thread:
    /// the size is unchanged as the panel is shown, a frame asked for meanwhile waits for the measure,
    /// and the form then draws at the grown size.
    @MainActor func testARefitIsMeasuredOffTheMainThreadAndItsFrameWaitsForIt() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,0"/><property name="Texture" value="Main"/></properties>
          <items>
            <item class="LayoutContainer" name="Meters"><properties><property name="AlignmentMargins" value="0,0,0,-10"/>
              <property name="Texture" value="Meters"/><property name="InitialVisible" value="False"/></properties></item>
            <item class="LayoutContainer" name="Cassette"><properties><property name="SizeMaximal" value="200,100"/>
              <property name="SizeMinimal" value="200,100"/><property name="Alignment" value="laBottom"/>
              <property name="Texture" value="Cassette"/></properties></item>
          </items>
        </item></items></layout>
        """, files: [("Main.img", AIMPTestProject.picture(200, 100)), ("Meters.img", AIMPTestProject.picture(200, 60)),
                     ("Cassette.img", AIMPTestProject.picture(200, 100))])
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        runMainLoop(until: { view.drawnFrame != nil && !view.refits.measuring })

        runtime.setVisible("Meters", true)
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 100), "not measured on the main thread")
        XCTAssertTrue(view.refits.measuring)
        view.renderNow()
        XCTAssertTrue(view.refits.renderWaits, "the frame waits for the size it shows at")
        runMainLoop(until: { view.drawnFrame?.image.height == 150 })
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 150), "grown to hold the panel")
    }

    /// A script's size set while a refit is measured waits for it, and is then set on top of the fit:
    /// the panel's height stays (150), not the script's size of the form (100), as a fixed form whose
    /// panel is shown keeps its grown height.
    @MainActor func testAScriptSizeSetDuringARefitKeepsTheFittedHeight() throws {
        try XCTSkipUnless(NSScreen.main != nil, "no screen to place the form on")
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,0"/><property name="Texture" value="Main"/></properties>
          <items>
            <item class="LayoutContainer" name="Meters"><properties><property name="AlignmentMargins" value="0,0,0,-10"/>
              <property name="Texture" value="Meters"/><property name="InitialVisible" value="False"/></properties></item>
            <item class="LayoutContainer" name="Cassette"><properties><property name="SizeMaximal" value="200,100"/>
              <property name="SizeMinimal" value="200,100"/><property name="Alignment" value="laBottom"/>
              <property name="Texture" value="Cassette"/></properties></item>
          </items>
        </item></items></layout>
        """, files: [("Main.img", AIMPTestProject.picture(200, 100)), ("Meters.img", AIMPTestProject.picture(200, 60)),
                     ("Cassette.img", AIMPTestProject.picture(200, 100))])
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        runMainLoop(until: { view.drawnFrame != nil && !view.refits.measuring })

        runtime.setVisible("Meters", true)
        XCTAssertTrue(view.refits.measuring)
        view.place(.height, 1)
        runMainLoop(until: { !view.refits.measuring && view.sizing.canvas.height == 150 })
        XCTAssertEqual(view.sizing.canvas, CGSize(width: 200, height: 150), "the script's height does not undo the panel's")
    }

    /// A Mini Player measures the page its group shows even when that page was saved hidden: the page is drawn, so
    /// its sibling (512 wide) is not the one the window is held to (450 for a page of 450, the comment's example).
    @MainActor func testAMiniPlayerMeasuresASavedHiddenPageItShows() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
        let page = { (name: String, size: String, hidden: Bool) in
            let saved = hidden ? #"<property name="InitialVisible" value="False"/>"# : ""
            return #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/>\#(saved)<property name="SizeMinimal" value="\#(size)"/></properties><controls><control class="Button" name="\#(name)Key"/></controls></item>"#
        }
        let form = #"<layout><items><item class="LayoutTabbedGroup" name="Pages"><items>\#(page("Player", "450,170", true) + page("Bar", "512,60", false))</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"/></forms></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("TrayControl.xml", form)]))
        var state = AIMPSkinState()
        state.script["Pages"].activePage = 0
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        let root = try XCTUnwrap(skin.index.form("TrayControl"))
        XCTAssertEqual(AIMPSkinLayout(flow: flow, leastPages: .shown).leastWindowSize(root), CGSize(width: 450, height: 170),
                       "the saved-hidden page the group shows is drawn, so it is measured")
    }

    /// A Mini Player places its clients by the page policy it is measured by: a tabbed group's 300-px alternate page
    /// does not push the 100-px client after it out of the 200-px window it is measured at (the comment's example).
    @MainActor func testAMiniPlayerPlacesItsClientsAtThePagesItMeasures() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
        let page = { (name: String, size: String) in
            #"<item class="LayoutContainer" name="\#(name)"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="\#(size)"/></properties><controls><control class="Button" name="\#(name)Key"/></controls></item>"#
        }
        let row = #"<layout><items><item class="LayoutContainer" name="Row"><properties><property name="LayoutDirection" value="ldHorizontal"/></properties><items>"#
            + #"<item class="LayoutTabbedGroup" name="Pages"><properties><property name="Alignment" value="laClient"/></properties><items>\#(page("Player", "100,100") + page("Alt", "300,100"))</items></item>"#
            + #"<item class="LayoutContainer" name="Second"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,100"/></properties></item>"#
            + #"</items></item></items></layout>"#
        let schema = #"<schema><forms><form name="TrayControl"/></forms></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("TrayControl.xml", row)]))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: "TrayControl"))
        let second = try XCTUnwrap(frame.namedRects["Second"])
        XCTAssertLessThanOrEqual(second.maxX, 200, "the client stays inside the window the page it shows measures")
    }

    func testCassette3DGrowsForItsVUMeters() throws {
        let skin = try AIMPCorpusSkin.load("Cassette-3D.acs4")
        let natural = try XCTUnwrap(skin.naturalSize(form: nil))
        XCTAssertEqual(AIMPSkinRenderer.fittedSize(skin, natural: natural, state: AIMPSkinState()), natural,
                       "hidden meters take no room")

        var state = AIMPSkinState()
        state.script["VU_Container"].visible = true
        let fitted = AIMPSkinRenderer.fittedSize(skin, natural: natural, state: state)
        XCTAssertEqual(fitted.width, natural.width)
        XCTAssertEqual(fitted.height, 610, "206-px meters less their 36-px overlap over the 440-px cassette")

        // Laid out at the fitted size, the cassette keeps its whole 440 px below the meters' slot.
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        let tree = try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: fitted))
        let cassette = try XCTUnwrap(tree.offers.namedRects["Cassette_Container"])
        let meters = try XCTUnwrap(tree.offers.namedRects["VU_Container"])
        XCTAssertEqual(cassette.height, 440)
        XCTAssertEqual(cassette.maxY, fitted.height)
        XCTAssertEqual(meters.minY, 0)
        XCTAssertEqual(meters.maxY - 36, cassette.minY, "the meters overlap the cassette by their -36 margin")
    }
}
