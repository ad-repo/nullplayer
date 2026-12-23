import Foundation
import XCTest
@testable import NullPlayer

/// The index a skin's forms and `Schema.xml` build: forms, pages, sizing and companions.
final class AIMPSkinIndexTests: XCTestCase {
    // MARK: - The index

    func testIndexReadsFormsAndSchema() throws {
        let form = try AIMPTestProject.node("""
        <layout><items>
          <item name="Pages" class="LayoutTabbedGroup">
            <items><item name="PageA"/><item name="PageB"/></items>
          </item>
          <item name="Meters"><properties><property name="InitialVisible" value="False"/></properties></item>
        </items><controls>
          <control name="Reel" class="Animator"/>
          <control name="Selector" class="SliderMasked">
            <properties><property name="Bindings">
              <link Source="Mode" SourcePin="Position" TargetPin="Action" Expression="value+1"/>
            </property></properties>
          </control>
        </controls></layout>
        """)
        let schema = try AIMPTestProject.node("""
        <schema><providers>
          <provider name="Mode" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider>
          <provider name="Blink" class="LogicalOperatorTimer"/>
          <provider name="Scale" class="Calculator"><properties><property name="Expression" value="value*2"/></properties></provider>
        </providers></schema>
        """)
        let speakers = AIMPSkin.Companion(name: "Speakers", title: "Speakers", initiallyVisible: false, role: .other)
        let index = AIMPSkinIndex(main: form, companions: [speakers], forms: ["Speakers": try AIMPTestProject.node("<form name=\"Speakers\"/>")],
                                  schema: schema)

        XCTAssertEqual(index.groups["Pages"], ["PageA", "PageB"])
        XCTAssertEqual(index.tabOf["PageB"]?.group, "Pages")
        XCTAssertEqual(index.tabOf["PageB"]?.index, 1)
        XCTAssertTrue(index.names.items.isSuperset(of: ["Pages", "PageA", "Meters", "Speakers"]))
        XCTAssertEqual(index.hiddenItems, ["Meters", "Speakers"])
        XCTAssertEqual(index.animatorList.compactMap(\.name), ["Reel"])
        XCTAssertEqual(index.timers.map(\.name), ["Blink"])
        XCTAssertEqual(index.selectorCounters, ["Mode"])
        XCTAssertEqual(index.counterModule("Mode"), 3)
        XCTAssertNil(index.counterModule("Blink"), "not a counter")
        XCTAssertEqual(Set(index.names.expressions.keys), ["value+1", "value*2"])
        XCTAssertEqual(index.expression("value*2")?.evaluate(value: 4), 8)
        XCTAssertEqual(index.expression("value-1")?.evaluate(value: 4), 3, "one the skin does not hold compiles now")
    }

    func testKeysBoundToPinsNothingAnswersAreDimmed() throws {
        let schema = try AIMPTestProject.node("""
        <schema><providers><provider name="Blink" class="LogicalOperatorTimer"/></providers></schema>
        """)
        let index = AIMPSkinIndex(main: try AIMPTestProject.node("<layout/>"), companions: [], schema: schema)
        func dimmed(_ source: String, _ pin: String) throws -> Bool {
            let key = AIMPSkinControl(try AIMPTestProject.node("""
            <control name="Key" class="Button"><properties><property name="Bindings">
              <link Source="\(source)" SourcePin="\(pin)" TargetPin="Action"/>
            </property></properties></control>
            """), id: .init(value: 1), index: index, controls: [])
            return AIMPSkinLayout.unavailable(key, index: index)
        }
        XCTAssertTrue(try dimmed("MLTable", "GroupMode"), "the WMP skins' library view switch")
        XCTAssertTrue(try dimmed("PlaylistTabs", "ScrollUp"), "their playlist tab arrows")
        XCTAssertFalse(try dimmed("AIMPMainForm", "Maximize"), "the main window maximizes")
        XCTAssertFalse(try dimmed("Blink", "Enabled"), "the skin's own provider: a script's to drive")
    }

    func testTabbedGroupsStartOnTheirFirstPageNotSavedHidden() throws {
        let hidden = "<properties><property name=\"InitialVisible\" value=\"False\"/></properties>"
        let form = try AIMPTestProject.node("""
        <form name="AIMPMainForm">
          <item name="Views" class="LayoutTabbedGroup">
            <items><item name="Compact">\(hidden)</item><item name="Full"/></items>
          </item>
          <item name="Lone" class="LayoutTabbedGroup"><items><item name="Only">\(hidden)</item></items></item>
          <item name="Plain" class="LayoutTabbedGroup"><items><item name="First"/><item name="Second">\(hidden)</item></items></item>
        </form>
        """)
        let index = AIMPSkinIndex(main: form, companions: [], schema: nil)

        XCTAssertEqual(index.initialPages["Views"], 1, "Unsquareable starts on its second page, the one saved shown")
        XCTAssertEqual(index.initialPages["Lone"], 0, "every page saved hidden: the group still shows its first")
        XCTAssertEqual(index.initialPages["Plain"], 0)
        XCTAssertTrue(index.hiddenItems.isDisjoint(with: ["Compact", "Only", "Second"]),
                      "a page shows by being its group's active one, not by what it was saved as")
    }

    @MainActor
    func testMirroredPagesTurnTogetherAndShowAsTheActiveOne() throws {
        func shownWith(_ other: String) -> String {
            "<properties><property name=\"Bindings\"><link Source=\"\(other)\" SourcePin=\"Visibility\" TargetPin=\"Visibility\"/></property></properties>"
        }
        // Bento: the side panel's pages and the playlist's, each bound to show with the other.
        let form = """
        <layout><items>
          <item name="Panel" class="LayoutTabbedGroup"><items>
            <item name="Eko1">\(shownWith("ArtList"))</item><item name="Eko2">\(shownWith("ArtList2"))</item>
          </items></item>
          <item name="Side" class="LayoutTabbedGroup"><items>
            <item name="ArtList">\(shownWith("Eko1"))</item><item name="ArtList2">\(shownWith("Eko2"))</item>
          </items></item>
        </items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8))])
        XCTAssertEqual(skin.index.mirrors, ["Eko1": "ArtList", "ArtList": "Eko1", "Eko2": "ArtList2", "ArtList2": "Eko2"])

        let runtime = AIMPSkinRuntime(skin: skin, player: .probe)
        XCTAssertEqual(["Eko1", "ArtList", "Eko2", "ArtList2"].map { runtime.flow.value($0, "Visibility") }, [1, 1, 0, 0],
                       "the first pages show: the pair no longer waits on itself")
        let side = try XCTUnwrap(skin.index.form(nil)?.item(named: "ArtList2"))
        XCTAssertFalse(runtime.flow.isShown(side), "a mirrored page off its group's active one takes no room")

        // What watches the state (the windows shown, the pages refitted) sees both groups turn at once.
        var seen: [[Int]] = []
        runtime.onStateChange = { [unowned runtime] in seen.append(["Panel", "Side"].map { runtime.flow.activePage($0) }) }
        runtime.turnPage("Panel", by: AIMPSkinStep("1"))
        XCTAssertEqual(seen, [[1, 1]], "one change, never the panel turned and the playlist not")
        XCTAssertEqual(runtime.flow.activePage("Side"), 1, "the playlist's group turns with the panel's")
        XCTAssertEqual(["Eko1", "ArtList", "Eko2", "ArtList2"].map { runtime.flow.value($0, "Visibility") }, [0, 0, 1, 1])
        XCTAssertTrue(runtime.flow.isShown(side))
    }

    func testAViewSwitchSizesTheWindowAndAModeSwitchLeavesIt() throws {
        // Bento: a 100-px basic view of fixed width and a 300-px advanced one.
        func page(_ name: String, _ width: Int, fixed: Bool = false) -> String {
            "<item class=\"LayoutContainer\" name=\"\(name)\"><properties><property name=\"SizeMinimal\" value=\"\(width),50\"/>"
                + (fixed ? "<property name=\"AllowResizeByWidth\" value=\"False\"/>" : "") + "</properties></item>"
        }
        let form = """
        <layout><items>
          <item class="LayoutTabbedGroup" name="Views"><items>\(page("Basic", 100, fixed: true))\(page("Advanced", 300))</items></item>
        </items></layout>
        """
        let schema = #"<schema><forms><form name="AIMPMainForm"><properties><property name="SizingHitTestAreaWidth" value="5"/></properties></form></forms></schema>"#
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8)), ("Schema.xml", Data(schema.utf8))])
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: nil)
        XCTAssertEqual(sizing.fixedWidth, 100, "the basic view holds the window to its width")
        XCTAssertEqual(sizing.canvas.width, 100)
        sizing.drag = (NSPoint(x: 0, y: 0), sizing.canvas, true, true)
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 80, y: -20), scale: 1)?.width, 100, "dragged across, it keeps its width")

        var state = AIMPSkinState()
        state.script["Views"].activePage = 1
        XCTAssertTrue(sizing.refitPagesNow(skin, state: state))
        XCTAssertEqual(sizing.canvas.width, 300, "the advanced view's width")
        XCTAssertNil(sizing.fixedWidth)
        sizing.canvas.width = 420
        XCTAssertFalse(sizing.refitPagesNow(skin, state: state), "nothing turned: the user's 420 px stay")
        XCTAssertEqual(sizing.canvas.width, 420)

        state.script["Views"].activePage = 0
        XCTAssertTrue(sizing.refitPagesNow(skin, state: state))
        XCTAssertEqual(sizing.canvas.width, 100)
    }

    /// A deck under a plain wrapper with side margins takes the wrapper's margins too, as the page
    /// path does.
    func testAWrappedFixedDecksWidthTakesItsWrappersSideMargins() throws {
        let form = """
        <layout><items>
          <item class="LayoutContainer" name="Wrap"><properties><property name="AlignmentMargins" value="5,0,5,0"/></properties><items>
            <item class="LayoutContainer" name="Main"><properties><property name="SizeMinimal" value="320,140"/>
              <property name="AllowResizeByWidth" value="False"/></properties></item>
            <item class="LayoutDockSite" name="PlaylistFrameSite"><properties><property name="SizeMinimal" value="200,100"/>
              <property name="Alignment" value="laClient"/></properties></item>
          </items></item>
        </items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8))])
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(skin, state: AIMPSkinState()), 330)
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(skin, state: AIMPSkinState()), try XCTUnwrap(skin.naturalSize(form: nil)?.width))
    }

    /// A fixed page's lock takes its side margins and its group's, as its slot in the window does.
    func testAFixedPagesWidthTakesItsSideMargins() throws {
        let form = """
        <layout><items>
          <item class="LayoutTabbedGroup" name="Views"><properties><property name="AlignmentMargins" value="2,0,2,0"/></properties><items>
            <item class="LayoutContainer" name="Basic"><properties><property name="SizeMinimal" value="100,50"/>
              <property name="AllowResizeByWidth" value="False"/><property name="AlignmentMargins" value="8,0,8,0"/></properties></item>
          </items></item>
        </items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8))])
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(skin, state: AIMPSkinState()), 120)
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(skin, state: AIMPSkinState()), try XCTUnwrap(skin.naturalSize(form: nil)?.width))
    }

    /// A side panel saved hidden that a script shows makes the fixed page beside it the middle of
    /// the window, not its width, as one saved shown does.
    func testASidePanelAScriptShowsLeavesTheWindowWidthFree() throws {
        let form = """
        <layout><items>
          <item class="LayoutTabbedGroup" name="Views"><items><item class="LayoutContainer" name="Basic"><properties>
            <property name="SizeMinimal" value="100,50"/><property name="AllowResizeByWidth" value="False"/></properties></item></items></item>
          <item name="Side"><properties><property name="Alignment" value="laLeft"/><property name="Size" value="40,50"/>
            <property name="Visible" value="False"/></properties></item>
        </items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8))])
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(skin, state: AIMPSkinState()), 100, "the side panel hidden: the page is the window")
        var state = AIMPSkinState()
        state.script["Side"].visible = true
        XCTAssertNil(AIMPSkinRenderer.fixedWidth(skin, state: state), "shown by a script: the page is beside it")
    }

    /// A fixed deck with no `Alignment` runs down from the top across the window, so it holds the
    /// window to its width though the form lays out as a row (Dark v1.7, #865).
    func testAnUnalignedFixedDeckOverAClientHoldsTheWidth() throws {
        let form = """
        <layout><items>
          <item class="LayoutContainer" name="Main"><properties><property name="SizeMinimal" value="320,140"/>
            <property name="AllowResizeByWidth" value="False"/><property name="AllowResizeByHeight" value="False"/></properties></item>
          <item class="LayoutDockSite" name="PlaylistFrameSite"><properties><property name="SizeMinimal" value="200,100"/>
            <property name="Alignment" value="laClient"/></properties></item>
        </items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8))])
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(skin, state: AIMPSkinState()), 320)
        let inset = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.replacingOccurrences(
            of: #"<property name="AllowResizeByHeight" value="False"/>"#,
            with: #"<property name="AllowResizeByHeight" value="False"/><property name="AlignmentMargins" value="10,0,10,0"/>"#).utf8))])
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(inset, state: AIMPSkinState()), 340, "with its side margins")
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(inset, state: AIMPSkinState()), inset.naturalSize(form: nil)?.width)
    }

    /// A fixed bar spans the side panels, which dock after it, so it holds the window to its width
    /// beside them too: AIMP 5.40 keeps Olimp 004's playlist at its 398-px top deck, between its
    /// side bars, however its edge is dragged. A fixed client between the panels is only the middle.
    func testAFixedBarHoldsTheWidthBesideSidePanels() throws {
        func skin(_ alignment: String?) throws -> AIMPSkin {
            let align = alignment.map { #"<property name="Alignment" value="\#($0)"/>"# } ?? ""
            let form = """
            <layout><items>
              <item name="Left"><properties><property name="Alignment" value="laLeft"/><property name="Size" value="20,50"/></properties></item>
              <item class="LayoutContainer" name="Deck"><properties><property name="SizeMinimal" value="398,60"/>
                <property name="AllowResizeByWidth" value="False"/>\(align)</properties></item>
              <item name="Right"><properties><property name="Alignment" value="laRight"/><property name="Size" value="20,50"/></properties></item>
            </items></layout>
            """
            return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8))])
        }
        let unaligned = try skin(nil)
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(unaligned, state: AIMPSkinState()), 398, "no Alignment, as Olimp's deck")
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(unaligned, state: AIMPSkinState()), unaligned.naturalSize(form: nil)?.width)
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(try skin("laTop"), state: AIMPSkinState()), 398)
        XCTAssertEqual(AIMPSkinRenderer.fixedWidth(try skin("laBottom"), state: AIMPSkinState()), 398)
        XCTAssertNil(AIMPSkinRenderer.fixedWidth(try skin("laClient"), state: AIMPSkinState()), "a client: the middle")
    }

    func testDeclaredPlacementReadsSideAndOffset() throws {
        func placement(_ value: String, _ margins: String) throws -> AIMPSkin.Companion.DeclaredPlacement? {
            .init(try AIMPTestProject.node("<property name=\"Placement\" value=\"\(value)\" margins=\"\(margins)\"/>"))
        }
        XCTAssertEqual(try placement("1", "0,0,0,0")?.side, .above, "K-2's open glass lid stands on the deck")
        XCTAssertEqual(try placement("2", "0,-626,12,0").map { [$0.side == .right, $0.offset == -626] }, [true, true],
                       "Vilma M-212C's right speaker, its bottom level with the deck's")
        XCTAssertEqual(try placement("0", "0,0,0,0")?.side, .left)
        XCTAssertEqual(try placement("3", "0,10,0,10")?.offset, 10)
        XCTAssertNil(try placement("7", "0,0,0,0"))
        XCTAssertNil(AIMPSkin.Companion.DeclaredPlacement(nil))
    }

    func testCompanionsOpenBesideTheDeck() throws {
        let deck = CGRect(x: 100, y: 500, width: 400, height: 200)
        func origin(_ name: String, _ size: CGSize) -> CGPoint {
            AIMPSkin.Companion(name: name, title: name, initiallyVisible: true, role: .other)
                .origin(size: size, beside: deck, scale: 2)
        }
        XCTAssertEqual(origin("LSpeaker", CGSize(width: 80, height: 100)), CGPoint(x: 20, y: 600), "left, tops level")
        XCTAssertEqual(origin("SpeakerRightWindow", CGSize(width: 80, height: 300)), CGPoint(x: 500, y: 500),
                       "a speaker taller than the deck stands level with its bottom")
        XCTAssertEqual(origin("Amplifier", CGSize(width: 300, height: 50)), CGPoint(x: 100, y: 450), "below, at its left edge")
        XCTAssertEqual(origin("SpeakerWindow", CGSize(width: 80, height: 300)), CGPoint(x: 100, y: 200),
                       "a tall speaker below stays below, clear of the deck")
        let lid = try AIMPTestProject.node(#"<property name="Placement" value="1" margins="0,0,0,7"/>"#)
        var k2 = AIMPSkin.Companion(name: "Lid", title: "Lid", initiallyVisible: true, role: .other)
        k2.declaredPlacement = .init(lid)
        XCTAssertEqual(k2.origin(size: CGSize(width: 200, height: 40), beside: deck, scale: 2), CGPoint(x: 200, y: 714),
                       "declared above: centred, its offset scaled")
    }

    /// Beside the deck with margins, canvas on canvas, overlapping the deck's canvas by the margin on
    /// its side, as AIMP 5.40 opens them: right of it by `l` (an AIMP 3 equalizer, 14,11,14,0), left
    /// of it by `r` (Phantom DJ 1000's 236-px platter, 3,0,3,0, 233 px left of the deck). Above or
    /// below, or with no margins written, by visible edges instead.
    func testFormsBesideTheDeckWithMarginsOpenCanvasOnCanvas() throws {
        func companion(_ value: String, _ margins: String?) throws -> AIMPSkin.Companion {
            var form = AIMPSkin.Companion(name: "Form", title: "Form", initiallyVisible: true, role: .other)
            let written = margins.map { #" margins="\#($0)""# } ?? ""
            form.declaredPlacement = .init(try AIMPTestProject.node(#"<property name="Placement" value="\#(value)"\#(written)/>"#))
            return form
        }
        let deck = CGPoint(x: 100, y: 900)
        func corner(_ form: AIMPSkin.Companion) -> CGPoint? {
            form.canvasTopLeft(besideCanvasAt: deck, deckWidth: 800, width: 472, scale: 2)
        }
        XCTAssertEqual(corner(try companion("2", "14,11,14,0")), CGPoint(x: 872, y: 878), "right: over the deck by l, t down")
        XCTAssertEqual(corner(try companion("0", "3,0,3,0")), CGPoint(x: -366, y: 900), "left: over the deck by r")
        XCTAssertEqual(corner(try companion("2", "0,0,0,0")), CGPoint(x: 900, y: 900), "zero margins: canvas edge on canvas edge")
        XCTAssertNil(corner(try companion("2", nil)), "no margins written")
        XCTAssertNil(corner(try companion("1", "0,0,0,7")), "above")
        XCTAssertNil(corner(try companion("3", "0,7,0,0")), "below")
    }

    /// A form opened beside the deck takes the deck's height less its placement's top and bottom
    /// margins where its layout takes height, as AIMP 5.40 opens synthetic ones beside Arctur's
    /// 281-px deck (270 at a top margin of 11, 241 at 40) and MMD3 Rainbow's colour themes (194).
    /// A client that keeps its height or gives a `SizeMaximal` height (AIMP 5.40: 169 capped at 400
    /// or at 250, 270 capped only across), or a form placed below, keeps the form's own.
    func testAFormBesideTheDeckTakesTheDecksHeightLessItsMargins() throws {
        func side(placement: String, clientLocks: Bool = false, clientMaximum: String? = nil) throws -> CGSize? {
            let lock = (clientLocks ? #"<property name="AllowResizeByHeight" value="False"/>"# : "")
                + (clientMaximum.map { #"<property name="SizeMaximal" value="\#($0)"/>"# } ?? "")
            let skin = try AIMPTestProject.skin([
                ("AIMPMainForm.xml", Data(#"<layout><items><item class="LayoutContainer" name="Deck"><properties><property name="Texture" value="Deck"/></properties></item></items></layout>"#.utf8)),
                ("Side.xml", Data("""
                <layout><items>
                  <item class="LayoutContainer" name="Back"><properties><property name="Texture" value="Back"/></properties></item>
                  <item class="LayoutContainer" name="Client"><properties><property name="Alignment" value="laClient"/>
                    <property name="AlignmentMargins" value="14,-169,0,25"/>\(lock)</properties></item>
                </items></layout>
                """.utf8)),
                ("Schema.xml", Data("""
                <schema><forms><form name="Side" master="AIMPMainForm"><properties>\(placement)</properties></form></forms></schema>
                """.utf8)),
                ("Deck.img", AIMPTestProject.picture(874, 281)), ("Back.img", AIMPTestProject.picture(215, 169)),
            ])
            return skin.naturalSize(form: "Side")
        }
        XCTAssertEqual(try side(placement: #"<property name="Placement" value="2" margins="14,40,14,0"/>"#), CGSize(width: 215, height: 241))
        XCTAssertEqual(try side(placement: #"<property name="Placement" value="0" margins="0,11,0,20"/>"#), CGSize(width: 215, height: 250))
        XCTAssertEqual(try side(placement: #"<property name="Placement" value="2" margins="14,40,14,0"/>"#, clientLocks: true),
                       CGSize(width: 215, height: 169), "nothing takes the height")
        for (maximum, height) in [("400,400", 169), ("0,250", 169), ("100,0", 241)] as [(String, CGFloat)] {
            XCTAssertEqual(try side(placement: #"<property name="Placement" value="2" margins="14,40,14,0"/>"#, clientMaximum: maximum)?.height,
                           height, "client capped at \(maximum)")
        }
        XCTAssertEqual(try side(placement: #"<property name="Placement" value="3" margins="14,11,14,0"/>"#), CGSize(width: 215, height: 169),
                       "below: its own height")
        XCTAssertEqual(try side(placement: ""), CGSize(width: 215, height: 169), "no placement")
    }
}

private extension AIMPSkinSizing {
    /// A page turn's refit, measured here rather than on the AIMP queue.
    mutating func refitPagesNow(_ skin: AIMPSkin, state: AIMPSkinState) -> Bool {
        guard let refit = refit(skin, form: nil, state: state, pages: true, shown: false) else { return false }
        return apply(Self.measure(refit))
    }
}

// MARK: - Names, clones, sizing bands and lengths

extension AIMPSkinIndexTests {
    /// A key bound to the `Visibility` of the skin's own item named as an action (`acPlayerPlay`)
    /// shows and hides that item: the skin's name comes first, though its controls compile before
    /// the index finds items by name. Without such an item, the action is AIMP's.
    func testAKeyOnAnItemNamedAsAnActionTogglesTheItem() throws {
        func press(items: String) throws -> AIMPSkinTarget.Kind? {
            let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data("""
            <layout><items>\(items)</items><controls><control name="Key" class="Button"><properties><property name="Bindings">
              <link Source="acPlayerPlay" SourcePin="Visibility" TargetPin="Action"/></property></properties></control></controls></layout>
            """.utf8))])
            guard case .control(let key)? = skin.index.byName["Key"] else { return nil }
            return key.input.press
        }
        XCTAssertEqual(try press(items: #"<item name="acPlayerPlay"/>"#), .toggle(item: "acPlayerPlay"))
        XCTAssertEqual(try press(items: ""), .action(.playerPlay))
    }

    /// A key named after the action it runs (`acPlayerPlay`) runs it as it loaded and once a script
    /// has restyled it: its own name is no item of the skin's.
    func testAKeyNamedAsItsActionRunsItAfterARestyle() throws {
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data("""
        <layout><controls><control name="acPlayerPlay" class="Button"><properties><property name="Bindings">
          <link Source="acPlayerPlay" SourcePin="Visibility" TargetPin="Action"/></property></properties></control></controls></layout>
        """.utf8))])
        guard case .control(let key)? = skin.index.byName["acPlayerPlay"] else { return XCTFail() }
        XCTAssertEqual(key.input.press, .action(.playerPlay))
        XCTAssertEqual(key.restyled(["Hint": "Play"], index: skin.index).input.press, .action(.playerPlay))
    }

    /// Many objects cloning into one long chain each end at its last object, as one walk; a loop
    /// ends where it would come round, whichever name it is entered by.
    func testClonesResolveThroughChainsAndLoops() {
        var clones = ["a": "b", "b": "c", "c": "PlayButton", "x": "y", "y": "z", "z": "x", "t": "x"]
        for i in 0..<2_000 { clones["n\(i)"] = "n\(i + 1)" }
        var memo: [String: String] = [:]
        XCTAssertEqual(AIMPSkinAIMP3.original(of: "A", clones: clones, memo: &memo), "playbutton")
        XCTAssertEqual(AIMPSkinAIMP3.original(of: "b", clones: clones, memo: &memo), "playbutton")
        XCTAssertEqual(AIMPSkinAIMP3.original(of: "x", clones: clones, memo: &memo), "z", "the one before it comes round")
        XCTAssertEqual(AIMPSkinAIMP3.original(of: "y", clones: clones, memo: &memo), "x")
        XCTAssertEqual(AIMPSkinAIMP3.original(of: "t", clones: clones, memo: &memo), "z", "entering the loop at x")
        XCTAssertEqual(AIMPSkinAIMP3.original(of: "solo", clones: clones, memo: &memo), "solo")
        for i in stride(from: 0, to: 2_000, by: 100) {
            XCTAssertEqual(AIMPSkinAIMP3.original(of: "n\(i)", clones: clones, memo: &memo), "n2000")
        }
        // Fresh, without the memo of the others: the same answers.
        for name in ["y", "t", "z"] {
            var fresh: [String: String] = [:]
            XCTAssertEqual(AIMPSkinAIMP3.original(of: name, clones: clones, memo: &fresh), memo[name], name)
        }
    }

    /// A sizing band of `inf` or `nan` is none: an endless band sized the window from every press.
    func testANonFiniteSizingBandIsNone() {
        XCTAssertNil(AIMPSkinIndex.sizingEdge(.infinity))
        XCTAssertNil(AIMPSkinIndex.sizingEdge(.nan))
        XCTAssertNil(AIMPSkinIndex.sizingEdge(0))
        XCTAssertEqual(AIMPSkinIndex.sizingEdge(400), 400, "a finite band is the skin's, as written")
    }

    /// Minutes and hours are written whole: a count past `Int32` is not cut to its low bits.
    func testLongLengthsKeepTheirLeadingCount() {
        XCTAssertEqual(AIMPSkinFormat.minutes(128_849_018_880), "2147483648:00")
        XCTAssertEqual(AIMPSkinFormat.hours(Int(Int32.max) * 3_600 + 3_600 + 61), "2147483648:01:01")
        XCTAssertEqual(AIMPSkinFormat.minutes(75), "1:15")
        XCTAssertEqual(AIMPSkinFormat.hours(3_725), "1:02:05")
    }

    /// A playlist's length as AIMP 5.40 writes it: the read-out always with days, the group header
    /// with days from a day (one minute; thirteen tracks, 97,505 s).
    func testPlaylistLengthsCountDays() {
        XCTAssertEqual(AIMPSkinFormat.days(60), "00:00:01:00")
        XCTAssertEqual(AIMPSkinFormat.days(97_505), "01:03:05:05")
        XCTAssertEqual(AIMPSkinFormat.days(100 * 86_400), "100:00:00:00")
        XCTAssertEqual(AIMPSkinFormat.length(60), "1:00")
        XCTAssertEqual(AIMPSkinFormat.length(7_500), "2:05:00")
        XCTAssertEqual(AIMPSkinFormat.length(97_505), "1:03:05:05")
    }
}
