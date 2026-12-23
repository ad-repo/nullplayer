import XCTest
@testable import NullPlayer

/// A fixed form whose page turns: it keeps its size within the limits of the pages it then shows
/// (`AIMPSkinSizing.apply(.turned)`), the least their natural size, the most their `SizeMaximal`
/// (`AIMPSkinRenderer.mostSize`). AIMP 5.40 turns Flo 4K's screen-wide bar (3840x21) to its Mode 2
/// page at 272x100, its top-left kept, and back on the bar's page keeps the 272 px until the bar's
/// hover script widens it to the screen again. The fixture is Flo 4K's layout, made up.
final class AIMPSkinPageTurnSizeTests: XCTestCase {
    /// A fixed deck, a tabbed group `Main`: page 0 a 24x22 bar (`Stub`, at most 22 tall, beside an
    /// empty `Slip` panel); page 1 a 272x100 picture at most that big. `mini` replaces page 1's
    /// properties; `extra` adds a page.
    private func deck(mini: String = #"<property name="SizeMaximal" value="272,100"/><property name="Texture" value="Face"/>"#,
                      extra: String = "", sizable: Bool = false) throws -> AIMPSkin {
        let form = """
        <layout><items><item class="LayoutTabbedGroup" name="Main"><items>
          <item class="LayoutContainer" name="Bar"><properties><property name="AlignmentMargins" value="0,0,0,-1"/></properties><items>
            <item class="LayoutTexture" name="Slip"><properties><property name="Alignment" value="laLeft"/></properties></item>
            <item class="LayoutContainer" name="Stub"><properties><property name="Alignment" value="laClient"/>
              <property name="SizeMinimal" value="24,22"/><property name="SizeMaximal" value="0,22"/>
              <property name="AllowResizeByHeight" value="False"/><property name="Color" value="-1"/></properties></item>
          </items></item>
          <item class="LayoutContainer" name="Mini"><items>
            <item class="LayoutContainer" name="Face"><properties>\(mini)</properties></item>
          </items></item>\(extra)
        </items></item></items></layout>
        """
        let band = sizable ? #"<property name="SizingHitTestAreaWidth" value="4"/>"# : ""
        let schema = #"<schema><forms><form name="AIMPMainForm"><properties>\#(band)</properties></form></forms></schema>"#
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(form.utf8)), ("Schema.xml", Data(schema.utf8)),
                                         ("Face.img", AIMPTestProject.picture(272, 100)), ("Big.img", AIMPTestProject.picture(300, 120))])
    }

    private let screen = CGSize(width: 1920, height: 1080)

    private func page(_ page: Int) -> AIMPSkinState {
        var state = AIMPSkinState()
        state.script["Main"].activePage = page
        return state
    }

    /// The deck as the window opens it, its first fit made, widened by a script to the screen.
    private func opened(_ skin: AIMPSkin) -> AIMPSkinSizing {
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: nil)
        refit(&sizing, skin, AIMPSkinState(), pages: false, shown: true)
        _ = sizing.scripted(.width, 1920, screen: screen)
        return sizing
    }

    @discardableResult
    private func refit(_ sizing: inout AIMPSkinSizing, _ skin: AIMPSkin, _ state: AIMPSkinState, pages: Bool, shown: Bool) -> AIMPSkinSizing.Measure? {
        guard let refit = sizing.refit(skin, form: nil, state: state, pages: pages, shown: shown) else { return nil }
        let measure = AIMPSkinSizing.measure(refit)
        _ = sizing.apply(measure)
        return measure
    }

    func testTheMostAFormTakesIsWhatItsShownPagesLetIt() throws {
        let skin = try deck()
        XCTAssertEqual(AIMPSkinRenderer.mostSize(skin, state: page(1)), CGSize(width: 272, height: 100), "the picture's SizeMaximal")
        XCTAssertEqual(AIMPSkinRenderer.mostSize(skin, state: page(0)), CGSize(width: CGFloat.infinity, height: 21),
                       "beside an unbounded panel, the bar's 22 px, less the page's -1 margin; its width unbounded")
        XCTAssertEqual(AIMPSkinRenderer.naturalSize(skin, state: page(1)), CGSize(width: 272, height: 100), "measured on the page shown")
    }

    func testDockedRoomAddsUpAsMosts() {
        let open = CGFloat.infinity
        XCTAssertEqual(AIMPSkinAlignment.most([], row: true), CGSize(width: open, height: open))
        XCTAssertEqual(AIMPSkinAlignment.most([(.left, CGSize(width: open, height: open)), (.client, CGSize(width: open, height: 22))], row: true),
                       CGSize(width: open, height: 22), "a row is as low as its lowest part")
        XCTAssertEqual(AIMPSkinAlignment.most([(.top, CGSize(width: 300, height: 20)), (nil, CGSize(width: 272, height: 100))], row: true),
                       CGSize(width: 272, height: 120), "bars span the item and stack")
        XCTAssertEqual(AIMPSkinAlignment.most([(.left, CGSize(width: 10, height: 50)), (.client, CGSize(width: 100, height: 40)),
                                               (.top, CGSize(width: 500, height: 5))], row: true),
                       CGSize(width: 110, height: 45), "panels and a client side by side, under a bar")
        XCTAssertEqual(AIMPSkinAlignment.most([(.client, CGSize(width: 100, height: 40)), (.client, CGSize(width: 50, height: 60))], row: false),
                       CGSize(width: 50, height: 100), "clients shared down a vertical item")
        XCTAssertEqual(AIMPSkinAlignment.most([(AIMPSkinDock.floating, CGSize(width: 10, height: 10))], row: true), CGSize(width: open, height: open),
                       "a laNone item bounds nothing")
    }

    /// Flo 4K's Mode 2 key and back: 272x100 whatever width the script gave the bar, a script's width
    /// held to that page's most; back on the bar's page, 272x22 until the script widens it again.
    func testAFixedFormTurnedKeepsItsSizeWithinThePagesLimits() throws {
        let skin = try deck()
        var sizing = opened(skin)
        XCTAssertEqual(sizing.canvas, CGSize(width: 1920, height: 22))
        guard case .turned? = refit(&sizing, skin, page(1), pages: true, shown: false) else { return XCTFail("a turn is measured as one") }
        XCTAssertEqual(sizing.canvas, CGSize(width: 272, height: 100))
        XCTAssertFalse(sizing.scripted(.width, 1920, screen: screen), "no wider than the page lets it")
        XCTAssertEqual(sizing.canvas, CGSize(width: 272, height: 100))
        refit(&sizing, skin, page(1), pages: false, shown: true)
        XCTAssertEqual(sizing.canvas, CGSize(width: 272, height: 100), "an item shown on the page refits within its limits")
        refit(&sizing, skin, page(0), pages: true, shown: false)
        XCTAssertEqual(sizing.canvas, CGSize(width: 272, height: 22), "the width kept; the height its least, over the page's 21-px most")
        XCTAssertTrue(sizing.scripted(.width, 1920, screen: screen))
        XCTAssertEqual(sizing.canvas, CGSize(width: 1920, height: 22))
    }

    /// A page bigger than the form, with no `SizeMaximal`, takes its natural size; one smaller, with
    /// none, leaves the form as it is.
    func testAPageWithNoMostGrowsTheFormAndNeverShrinksIt() throws {
        let skin = try deck(mini: #"<property name="Texture" value="Face"/>"#,
                            extra: #"<item class="LayoutContainer" name="Small"><properties><property name="Size" value="0,0"/></properties></item>"#)
        var sizing = opened(skin)
        refit(&sizing, skin, page(1), pages: true, shown: false)
        XCTAssertEqual(sizing.canvas, CGSize(width: 1920, height: 100), "as wide as the script set it, as tall as the page")
        refit(&sizing, skin, page(2), pages: true, shown: false)
        XCTAssertEqual(sizing.canvas, CGSize(width: 1920, height: 100), "an empty page bounds nothing")
    }

    /// What `refit` asks for with `pages` set but no page turned (a dock site's form shown, a counter
    /// moving the layout) is the fit it always was; and a form the user sizes measures a turn as before.
    func testOnlyATurnOfAFixedFormTakesThePagesLimits() throws {
        let skin = try deck()
        var sizing = opened(skin)
        guard case .shown? = refit(&sizing, skin, AIMPSkinState(), pages: true, shown: true) else { return XCTFail("no page turned") }
        XCTAssertEqual(sizing.canvas, CGSize(width: 1920, height: 22))
        let sizable = try deck(sizable: true)
        var user = AIMPSkinSizing()
        user.load(sizable, form: nil)
        guard case .pages? = refit(&user, sizable, page(1), pages: true, shown: false) else { return XCTFail("a sizable form's turn") }
    }

    /// A tabbed group in another window (a settings page, an info group a script rotates) turns no
    /// page of this one: it refits as an item shown does, and takes no page's limits.
    func testATurnInAnotherWindowTurnsNothingHere() throws {
        let skin = try deck()
        var sizing = opened(skin)
        var state = AIMPSkinState()
        state.script["Elsewhere"].activePage = 1
        guard case .shown? = refit(&sizing, skin, state, pages: true, shown: true) else { return XCTFail("no page of its own turned") }
        XCTAssertEqual(sizing.canvas, CGSize(width: 1920, height: 22))
        XCTAssertTrue(sizing.scripted(.width, 1000, screen: screen), "a script still sizes it freely")
        XCTAssertEqual(sizing.canvas, CGSize(width: 1000, height: 22))
    }

    /// One measure is out at a time, so a refit asked for an item shown may be the first to see a
    /// turn (Flo 4K's Mode 2 key, its script showing an item as it turns): it measures the turn, and
    /// the turn's own refit, after it, finds nothing new; the turn back is one again.
    func testATurnSeenFirstByARefitForAnItemShownIsStillATurn() throws {
        let skin = try deck()
        var sizing = opened(skin)
        guard case .turned? = refit(&sizing, skin, page(1), pages: false, shown: true) else { return XCTFail("the turn measured") }
        XCTAssertEqual(sizing.canvas, CGSize(width: 272, height: 100))
        refit(&sizing, skin, page(1), pages: true, shown: false)
        XCTAssertEqual(sizing.canvas, CGSize(width: 272, height: 100))
        guard case .turned? = refit(&sizing, skin, page(0), pages: true, shown: false) else { return XCTFail("the turn back") }
        XCTAssertEqual(sizing.canvas, CGSize(width: 272, height: 22))
    }

    /// The first refit after a load with no page set only notes the pages shown: the form opens at
    /// what it measures. A page already set then is one the skin's kept pages left (#1130), measured
    /// as a turn (`AIMPSkinStoreTests.testAFixedWindowOpensAtARestoredPagesSize`).
    func testTheFirstRefitAfterALoadTurnsNothing() throws {
        let skin = try deck()
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: nil)
        guard case .shown? = refit(&sizing, skin, AIMPSkinState(), pages: true, shown: true) else { return XCTFail("nothing turned yet") }
        guard case .turned? = refit(&sizing, skin, page(1), pages: true, shown: false) else { return XCTFail("a turn after it is one") }
        sizing.load(skin, form: nil)
        guard case .turned? = refit(&sizing, skin, page(1), pages: false, shown: true) else { return XCTFail("a kept page is a turn") }
    }

    /// The next load starts from what the store kept, not the page's limits: they are measured again
    /// on the next turn.
    func testALoadForgetsThePagesLimits() throws {
        let skin = try deck()
        var sizing = opened(skin)
        refit(&sizing, skin, page(1), pages: true, shown: false)
        sizing.load(skin, form: nil, saved: CGSize(width: 1920, height: 22))
        XCTAssertEqual(sizing.canvas, CGSize(width: 1920, height: 22))
        XCTAssertTrue(sizing.scripted(.width, 1000, screen: screen))
        XCTAssertEqual(sizing.canvas.width, 1000)
    }
}
