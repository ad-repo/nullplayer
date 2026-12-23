import XCTest
@testable import NullPlayer

/// A skin's form windows (`AIMPSkinFormWindowMaterializer`): made only once a form is wanted, never
/// for a docked one, placed once (the user's place over the skin's, always reachable), torn down
/// without the deck, and their shown or hidden kept per skin. Skins are synthesized.
@MainActor
final class AIMPSkinFormWindowMaterializerTests: XCTestCase {
    /// The screen every form is kept on in these tests: fixed, so no test depends on the machine's displays.
    private static let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    private var deck: SkinnedBorderlessWindow!
    private var deckView: AIMPSkinMainView!
    /// The form views' delegate, refitting their windows as the controller does.
    private var forms: FormsDelegate!

    override func setUp() async throws {
        deck = SkinnedBorderlessWindow(contentRect: NSRect(x: 800, y: 400, width: 100, height: 40),
                                       styleMask: [.borderless], backing: .buffered, defer: false)
        deck.isReleasedWhenClosed = false
        deckView = AIMPSkinMainView()
        // As the controller hosts it: the form windows find the deck's view only there.
        deck.contentView = AIMPSkinWindowContent(skin: deckView)
        deck.orderInUnseen()
    }

    override func tearDown() async throws {
        deck.orderOut(nil)
        deck = nil
        deckView = nil
        forms = nil
    }

    func testAFormGetsAWindowOnlyOnceItIsWanted() throws {
        let (materializer, runtime) = try make(store())
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        update(materializer, runtime)
        XCTAssertTrue(materializer.materializedAuxiliaryWindows.isEmpty, "InitialVisible False: no window yet")
        XCTAssertEqual(materializer.menuItems(runtime.flow) { _, _ in }.map(\.title), ["Speaker"], "listed without a window")

        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Speaker"))
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.accessibilityIdentifier(), "AIMPSkinForm_Speaker")
        XCTAssertTrue(window.delegate === materializer)

        runtime.state.script["Speaker"].visible = false
        update(materializer, runtime)
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(materializer.materializedAuxiliaryWindows.count, 1, "kept for the next show")
    }

    /// A form the user minimized stays so while it is wanted; hidden meanwhile, it goes, minimized or not.
    /// Minimized is stubbed, not done: a minimized window reads not visible, so the stub orders it out too.
    func testAMinimizedFormGoesWhenItIsHidden() throws {
        let (materializer, runtime) = try make(store())
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Speaker"))
        XCTAssertTrue(window.isVisible)
        var hidden = 0
        materializer.onFormHidden = { _ in hidden += 1 }
        var minimized = false
        materializer.isMinimized = { $0 === window && minimized }
        minimized = true
        window.orderOut(nil)

        update(materializer, runtime)
        XCTAssertFalse(window.isVisible, "still wanted: left minimized, not shown")
        XCTAssertEqual(hidden, 0)
        runtime.state.script["Speaker"].visible = false
        update(materializer, runtime)
        XCTAssertEqual(hidden, 1, "hidden while minimized: it goes")
        update(materializer, runtime)
        XCTAssertEqual(hidden, 1, "once")
    }

    /// A form hidden and not minimized goes, and is not hidden again.
    func testAFormGoesWhenItIsHidden() throws {
        let (materializer, runtime) = try make(store())
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Speaker"))
        XCTAssertTrue(window.isVisible)
        var hidden = 0
        materializer.onFormHidden = { _ in hidden += 1 }
        runtime.state.script["Speaker"].visible = false
        update(materializer, runtime)
        XCTAssertEqual(hidden, 1, "hidden: it goes")
        update(materializer, runtime)
        XCTAssertEqual(hidden, 1, "once")
    }

    func testADockedFormNeverGetsAWindow() throws {
        let (materializer, runtime) = try make(store(), docked: true)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        XCTAssertNil(materializer.window(for: "Speaker"), "its site shows it")
    }

    func testTheSkinsPlacementThenTheUsersWinsAndAWindowIsAlwaysReachable() throws {
        let store = store()
        var (materializer, runtime) = try make(store)
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        var window = try XCTUnwrap(materializer.window(for: "Speaker"))
        XCTAssertEqual(window.frame.maxX, deck.frame.minX, "the skin's side: left of the deck")
        XCTAssertEqual(window.frame.maxY, deck.frame.maxY, "tops level")
        materializer.teardown()

        // Kept beside the deck: 40 right of its left edge, 60 below its top.
        store.setOffset(CGPoint(x: 40, y: -60), window: "Speaker")
        (materializer, runtime) = try make(store)
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        window = try XCTUnwrap(materializer.window(for: "Speaker"))
        XCTAssertEqual(NSPoint(x: window.frame.minX, y: window.frame.maxY), NSPoint(x: deck.frame.minX + 40, y: deck.frame.maxY - 60),
                       "where the user left it, beside the deck wherever the deck is now")
        materializer.teardown()

        store.setOffset(CGPoint(x: -100_000, y: -100_000), window: "Speaker")
        (materializer, runtime) = try make(store)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        window = try XCTUnwrap(materializer.window(for: "Speaker"))
        XCTAssertTrue(Self.screen.intersects(window.frame), "rescued onto the screen")
    }

    /// Two forms the skin opens below a deck at the foot of the screen (Tascam Fireone's playlist and
    /// library): each wholly on the screen, neither over the other nor over the deck.
    func testFormsOpenedBelowTheDeckStayOnScreenAndApart() throws {
        let screen = Self.screen
        deck.setFrameOrigin(NSPoint(x: screen.midX - 50, y: screen.minY + 10))
        let (materializer, runtime) = try make(store(), below: ["Playlist", "Library"])
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Playlist"].visible = true
        runtime.state.script["Library"].visible = true
        update(materializer, runtime)
        let playlist = try XCTUnwrap(materializer.window(for: "Playlist")), library = try XCTUnwrap(materializer.window(for: "Library"))
        for window in [playlist, library] {
            XCTAssertTrue(screen.contains(window.frame), "\(window.title) \(window.frame) wholly on \(screen)")
            XCTAssertFalse(window.frame.intersects(deck.frame), "moved up onto the screen, it stands beside the deck, not on it")
        }
        XCTAssertFalse(playlist.frame.intersects(library.frame), "\(playlist.frame) apart from \(library.frame)")
    }

    /// A sizable form's window shows the part of its canvas it draws; when that part moves inside the
    /// canvas, what it draws stays where it is, as AIMP's window is the canvas (held by its top-left,
    /// the window grew down over the deck as its top part showed). The place kept for it is the
    /// canvas's, so it reopens there whatever it draws then.
    func testASizableFormsCropMovingInsideItsCanvasLeavesItsDrawingInPlace() throws {
        let store = store()
        var (materializer, runtime) = try make(store, antenna: .sizable)
        runtime.state.script["Rod"].visible = false
        try waitForContent(materializer, runtime)
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        var window = try XCTUnwrap(materializer.window(for: "Antenna"))
        let view = try XCTUnwrap((window.contentView as? AIMPSkinWindowContent)?.skin)
        let scale = view.uiScale
        XCTAssertEqual(window.frame.height, 10 * scale, "the base alone is drawn")
        XCTAssertEqual(window.frame.minY, deck.frame.maxY, "standing on the deck")
        let base = window.frame.minY, left = window.frame.minX

        runtime.state.script["Rod"].visible = true
        view.renderNow()
        // Refitted through the view's delegate, as the controller refits it.
        try waitUntil { view.contentRect.height == 30 && window.frame.height == 30 * scale }
        XCTAssertEqual(window.frame.height, 30 * scale)
        XCTAssertEqual(window.frame.minY, base, "grown up from the deck, not down over it")
        XCTAssertEqual(window.frame.minX, left)
        let canvasTop = window.frame.maxY
        materializer.teardown()

        // Reopened drawing the base alone, it stands where its canvas was left.
        (materializer, runtime) = try make(store, antenna: .sizable)
        defer { materializer.teardown() }
        runtime.state.script["Rod"].visible = false
        try waitForContent(materializer, runtime)
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        window = try XCTUnwrap(materializer.window(for: "Antenna"))
        XCTAssertEqual(window.frame.maxY, canvasTop - 20 * scale)
        XCTAssertEqual(window.frame.minY, base)
    }

    /// A refit that moves the window with its crop is the app's own move, not the user's: it is not
    /// snapped. Within snapping reach of the screen's left edge, the window grown up from the deck
    /// was pulled onto that edge, its drawing moved with it, and the snapped place kept as the user's.
    func testARefitMovingTheWindowWithItsCropIsNotSnapped() throws {
        let screen = Self.screen
        // The 60-wide form is centred on the 100-wide deck: its left edge 8 pt in from the screen's.
        deck.setFrameOrigin(NSPoint(x: screen.minX - 12, y: screen.midY))
        let (materializer, runtime) = try make(store(), antenna: .sizable)
        defer { materializer.teardown() }
        runtime.state.script["Rod"].visible = false
        try waitForContent(materializer, runtime)
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Antenna"))
        let view = try XCTUnwrap((window.contentView as? AIMPSkinWindowContent)?.skin)
        let left = window.frame.minX
        XCTAssertEqual(left, deck.frame.midX - window.frame.width / 2, accuracy: 0.5, "placed by the skin, not snapped")
        XCTAssertLessThan(left - screen.minX, 15, "within snapping reach of the screen's edge")
        XCTAssertGreaterThan(left - screen.minX, 0)

        runtime.state.script["Rod"].visible = true
        view.renderNow()
        try waitUntil { view.contentRect.height == 30 && window.frame.height == 30 * view.uiScale }
        XCTAssertEqual(window.frame.minX, left, "held where the canvas stands, not snapped to the screen's edge")
        XCTAssertEqual(window.frame.minY, deck.frame.maxY)
    }

    /// A form declared beside the deck with margins opens canvas on canvas, as AIMP opens it: over
    /// the deck by the margin on its side, so what it draws meets the deck, and the top margin below
    /// the deck's top. By its visible edges instead, a canvas clear for more than the 40 px they are
    /// looked for in stood off the deck by the whole margin (an AIMP 3 skin's equalizer, 14 px off).
    func testAFormBesideTheDeckOpensCanvasOnCanvasByItsMargins() throws {
        let (materializer, runtime) = try make(store(), panel: true)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        // The deck's window fitted to what it draws, as the controller fits it.
        AIMPSkinFormWindowMaterializer.fit(deck, to: deckView)
        runtime.state.script["Panel"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Panel"))
        let scale = try XCTUnwrap((window.contentView as? AIMPSkinWindowContent)?.skin).uiScale
        XCTAssertEqual(window.frame.width, 110 * scale, "the whole canvas")
        // The deck's canvas, of which its window shows the part it draws.
        let crop = deckView.shownRect, deckScale = deckView.uiScale
        let deckCanvasRight = deck.frame.minX + (deckView.sizing.canvas.width - crop.minX) * deckScale
        XCTAssertEqual(window.frame.minX, deckCanvasRight - 50 * scale, "50 px over the deck's canvas: its drawing meets its edge")
        XCTAssertEqual(window.frame.maxY, deck.frame.maxY + crop.minY * deckScale - 11 * scale, "11 px below the deck canvas's top")
    }

    /// A form window the user cannot size is its whole canvas, as AIMP's is, and holds still whatever
    /// it draws (ad-repo/nullplayer#923: Sharp GF-777's 2132x148 antenna above its deck, cropped to its
    /// rods, was refitted at every frame as they folded, and grew down over the deck).
    func testAFixedFormsWindowIsItsWholeCanvas() throws {
        let (materializer, runtime) = try make(store(), antenna: .fixed)
        defer { materializer.teardown() }
        runtime.state.script["Rod"].visible = false
        try waitForContent(materializer, runtime)
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Antenna"))
        let view = try XCTUnwrap((window.contentView as? AIMPSkinWindowContent)?.skin)
        let frame = window.frame
        XCTAssertEqual(frame.height, 30 * view.uiScale, "the whole canvas, the rod's clear room too")
        XCTAssertEqual(frame.minY, deck.frame.maxY, "its foot, where the base is drawn, on the deck")

        let shown = view.shownRect
        runtime.state.script["Rod"].visible = true
        view.renderNow()
        try waitUntil { !view.contentDirty }
        XCTAssertEqual(view.shownRect, shown, "the whole canvas shown either way")
        XCTAssertEqual(window.frame, frame, "the rod shown inside a window that holds still")
    }

    /// At UI scale 2, beside a deck whose window shows its canvas from 20 px down: the panel's canvas
    /// stands 2 x (100 - 50) = 100 pt right of the deck canvas's left edge, 2 x 11 = 22 pt below its
    /// top, which is 2 x 20 = 40 pt above the deck window's.
    func testAFormBesideTheDeckOpensCanvasOnCanvasAtScaleAndCrop() throws {
        deckView.uiScale = 2
        let (materializer, runtime) = try make(store(), panel: true, band: true)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        try waitUntil { self.deckView.shownRect == CGRect(x: 0, y: 20, width: 100, height: 40) }
        AIMPSkinFormWindowMaterializer.fit(deck, to: deckView)
        XCTAssertEqual(deck.frame.height, 80, "the deck's window shows its drawn 40 px, at scale 2")
        runtime.state.script["Panel"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Panel"))
        XCTAssertEqual(window.frame.width, 220)
        XCTAssertEqual(window.frame.minX, deck.frame.minX + 100)
        XCTAssertEqual(window.frame.maxY, deck.frame.maxY + 40 - 22)
    }

    /// The user's place is kept in skin pixels, canvas from canvas: left at scale 2, it reopens at
    /// scale 1 as far from the deck in skin pixels, half as far on screen; and the deck's canvas
    /// moving under a form that stood still keeps its place again from where it stands.
    func testTheUsersPlaceIsKeptInSkinPixels() throws {
        let store = store()
        deckView.uiScale = 2
        var (materializer, runtime) = try make(store)
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        var window = try XCTUnwrap(materializer.window(for: "Speaker"))
        // Moved by the user, well clear of anything it would snap to.
        window.setFrameTopLeftPoint(NSPoint(x: deck.frame.minX - 300, y: deck.frame.maxY - 120))
        XCTAssertEqual(store.offset(window: "Speaker"), CGPoint(x: -150, y: -60))
        // The deck moves; the form stands still: kept again from where it stands.
        deck.setFrameOrigin(NSPoint(x: deck.frame.minX + 20, y: deck.frame.minY))
        materializer.recordPlaces()
        XCTAssertEqual(store.offset(window: "Speaker"), CGPoint(x: -160, y: -60))
        materializer.teardown()

        deckView.uiScale = 1
        (materializer, runtime) = try make(store)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        window = try XCTUnwrap(materializer.window(for: "Speaker"))
        XCTAssertEqual(NSPoint(x: window.frame.minX, y: window.frame.maxY), NSPoint(x: deck.frame.minX - 160, y: deck.frame.maxY - 60))
    }

    /// A form hidden through a UI scale change, which the change did not carry with the deck, keeps
    /// the place the user left it in skin pixels and reopens there at the new scale (kept again from
    /// where its hidden window stood, it reopened over the deck, half as far off).
    func testAFormHiddenThroughAScaleChangeReopensAtItsPlace() throws {
        let store = store()
        let (materializer, runtime) = try make(store)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Speaker"))
        window.setFrameTopLeftPoint(NSPoint(x: deck.frame.minX - 300, y: deck.frame.maxY - 120))
        runtime.state.script["Speaker"].visible = false
        update(materializer, runtime)
        XCTAssertFalse(window.isVisible)

        deckView.uiScale = 2
        materializer.apply(scale: 2)
        materializer.recordPlaces(scaleChanged: true)
        XCTAssertEqual(store.offset(window: "Speaker"), CGPoint(x: -300, y: -120), "the user's place, untouched")
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        XCTAssertEqual(NSPoint(x: window.frame.minX, y: window.frame.maxY), NSPoint(x: deck.frame.minX - 600, y: deck.frame.maxY - 240))
    }

    /// The deck's canvas moving under a hidden form (a stacked skin's unit shown or hidden, the deck
    /// holding its window's corner) keeps the form where it stands, as the shown ones stand: its
    /// place is kept again from there, and it reopens there (placed again from the place kept
    /// before, it reopened off by as much as the deck's canvas moved).
    func testAFormHiddenAsTheDecksCanvasMovesReopensWhereItStood() throws {
        let store = store()
        let (materializer, runtime) = try make(store)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Speaker"))
        window.setFrameTopLeftPoint(NSPoint(x: deck.frame.minX - 300, y: deck.frame.maxY - 120))
        let stood = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        runtime.state.script["Speaker"].visible = false
        update(materializer, runtime)

        deck.setFrameOrigin(NSPoint(x: deck.frame.minX + 20, y: deck.frame.minY))
        materializer.recordPlaces()
        XCTAssertEqual(store.offset(window: "Speaker"), CGPoint(x: -320, y: -120))
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        XCTAssertEqual(NSPoint(x: window.frame.minX, y: window.frame.maxY), stood)
    }

    /// A UI scale change holds each form's canvas where it stood: a window showing its canvas from
    /// 20 px down moves its corner with the scale, so the canvas does not (taken after the scale
    /// changed, the window's corner read back to a canvas 20 px off).
    func testAScaleChangeHoldsEachFormsCanvas() throws {
        let (materializer, runtime) = try make(store(), antenna: .sizable)
        defer { materializer.teardown() }
        runtime.state.script["Rod"].visible = false
        try waitForContent(materializer, runtime)
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Antenna"))
        let view = try XCTUnwrap((window.contentView as? AIMPSkinWindowContent)?.skin)
        XCTAssertEqual(view.shownRect.minY, 20, "the base alone shown")
        let canvas = NSPoint(x: window.frame.minX, y: window.frame.maxY + 20)
        materializer.apply(scale: 2)
        XCTAssertEqual(window.frame.height, 20)
        XCTAssertEqual(NSPoint(x: window.frame.minX, y: window.frame.maxY + 40), canvas)
    }

    /// `PreventExceedScreenEdges="0"`: the form opens where the skin puts it, past the screen's edge
    /// (AIMP 5.40 opens Sharp GF-777's 2132-px antenna flush on its deck, a 1920-px screen or not).
    func testAFormAllowedPastTheScreensEdgeOpensWhereTheSkinPutsIt() throws {
        // The real screen, not the fixed one: rescue (`WindowManager.rescuedOrigin`) reads the real screens, so a
        // fixed screen narrower than the machine's puts the antenna past them and rescue moves it.
        let screen = NSScreen.main?.visibleFrame ?? Self.screen
        deck.setFrameOrigin(NSPoint(x: screen.maxX - 70, y: screen.midY))
        let (materializer, runtime) = try make(store(), antenna: .fixed)
        materializer.visibleScreen = { _ in screen }
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Antenna"))
        XCTAssertEqual(window.frame.midX, deck.frame.midX, "centred on the deck")
        XCTAssertGreaterThan(window.frame.maxX, screen.maxX, "past the screen's edge")
        XCTAssertEqual(window.frame.minY, deck.frame.maxY)
    }

    /// A form hidden docked to the deck shows again docked to it, wherever the deck went meanwhile, as
    /// it would have gone with the deck shown: Sharp GF-777's antenna hides folded and rises on radio
    /// over the deck the user moved (it rose where the deck had stood, #939). One hidden apart shows
    /// where it stood (`testAFormHiddenAsTheDecksCanvasMovesReopensWhereItStood`).
    func testAFormHiddenDockedToTheDeckShowsAgainDockedWhereverTheDeckWent() throws {
        let store = store()
        let (materializer, runtime) = try make(store, antenna: .fixed)
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Antenna"))
        XCTAssertEqual(window.frame.minY, deck.frame.maxY, "flush on the deck")
        let fromDeck = window.frame.minX - deck.frame.minX
        materializer.recordPlaces()
        let kept = try XCTUnwrap(store.offset(window: "Antenna"))
        runtime.state.script["Antenna"].visible = false
        update(materializer, runtime)
        XCTAssertFalse(window.isVisible)

        deck.setFrameOrigin(NSPoint(x: deck.frame.minX - 150, y: deck.frame.minY + 60))
        materializer.recordPlaces()
        XCTAssertEqual(store.offset(window: "Antenna"), kept, "hidden docked: not kept from where its window was left")
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        XCTAssertEqual(window.frame.minY, deck.frame.maxY, "flush on the moved deck")
        XCTAssertEqual(window.frame.minX - deck.frame.minX, fromDeck)
        XCTAssertEqual(store.offset(window: "Antenna"), kept, "kept once shown, from the deck it stands on")

        // Once shown, it is placed afresh only by a hide docked: hidden again apart, it stays put.
        window.setFrameOrigin(NSPoint(x: window.frame.minX, y: window.frame.minY + 200))
        let stood = window.frame.origin
        runtime.state.script["Antenna"].visible = false
        update(materializer, runtime)
        deck.setFrameOrigin(NSPoint(x: deck.frame.minX + 40, y: deck.frame.minY))
        runtime.state.script["Antenna"].visible = true
        update(materializer, runtime)
        XCTAssertEqual(window.frame.origin, stood, "apart: where it stood")
    }

    func testTeardownLeavesTheDeck() throws {
        let (materializer, runtime) = try make(store())
        try waitForContent(materializer, runtime)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: "Speaker"))
        materializer.teardown()
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(window.delegate)
        XCTAssertTrue(materializer.materializedAuxiliaryWindows.isEmpty)
        XCTAssertTrue(deck.isVisible, "the deck is the controller's")
    }

    func testWhetherAFormWasShownIsKeptPerSkin() throws {
        let store = store()
        var (materializer, runtime) = try make(store)
        runtime.state.script["Speaker"].visible = true
        update(materializer, runtime)
        materializer.teardown()
        XCTAssertEqual(store.visibility, ["speaker": true])

        (materializer, runtime) = try make(store)
        defer { materializer.teardown() }
        var state = AIMPSkinState()
        materializer.restoreVisibility(of: runtime.skin, into: &state)
        XCTAssertEqual(state.script["Speaker"].visible, true, "seeded over the skin's InitialVisible")
        XCTAssertTrue(AIMPSkinStore(defaults: store.defaults).skin("Other").visibility.isEmpty, "another skin's are its own")
    }

    /// The Mini Player shows where the deck stood, its visible top-left corner on the deck's, each time
    /// it shows: moved by the user, it goes back to the deck's place next time (the maintainer's call,
    /// ad-repo/nullplayer#1163).
    func testTheMiniPlayerShowsWhereTheDeckStood() throws {
        let mini = AIMPFormRole.miniPlayerForm
        let store = store()
        let (materializer, runtime) = try make(store, below: [mini])
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        let manager = WindowManager.shared
        func topLeft(_ window: NSWindow) -> NSPoint {
            let frame = manager.dockingFrame(of: window)
            return NSPoint(x: frame.minX, y: frame.maxY)
        }
        runtime.state.script[mini].visible = true
        deck.orderOut(nil)
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: mini))
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(topLeft(window), topLeft(deck))

        window.setFrameOrigin(NSPoint(x: 100, y: 100))
        deck.orderInUnseen()
        update(materializer, runtime)
        XCTAssertFalse(window.isVisible, "the deck back: the Mini Player goes")
        deck.setFrameOrigin(NSPoint(x: 300, y: 500))
        deck.orderOut(nil)
        update(materializer, runtime)
        XCTAssertEqual(topLeft(window), topLeft(deck), "where the deck stands now, not where the user left it")
        XCTAssertNil(store.offset(window: mini), "the Mini Player keeps no stored offset")
    }

    /// A script placing only the Mini Player's `Left` keeps the `Top` the user moved it to, and the reverse.
    func testAScriptedMiniPlayerAxisKeepsTheOtherWhereItStands() throws {
        let mini = AIMPFormRole.miniPlayerForm
        let (materializer, runtime) = try make(store(), below: [mini])
        defer { materializer.teardown() }
        try waitForContent(materializer, runtime)
        runtime.state.script[mini].visible = true
        deck.orderOut(nil)
        update(materializer, runtime)
        let window = try XCTUnwrap(materializer.window(for: mini))
        window.setFrameOrigin(NSPoint(x: 100, y: 100))
        let top = window.frame.maxY
        // The window's canvas top-left, in skin pixels on the deck's screen: where the script placed it.
        let view = try XCTUnwrap((window.contentView as? AIMPSkinWindowContent)?.skin)
        let screen = Self.screen
        func canvasPlace() -> CGPoint {
            let canvas = view.canvasTopLeft(forWindowTopLeft: NSPoint(x: window.frame.minX, y: window.frame.maxY))
            return AIMPSkinMainView.skinPixels(of: canvas, on: screen, scale: view.uiScale)
        }

        materializer.place(mini, .left, 40, deck: deck)
        XCTAssertEqual(window.frame.maxY, top, accuracy: 0.5, "a Left-only place keeps the user's Top")
        XCTAssertEqual(canvasPlace().x, 40, accuracy: 0.5, "the scripted Left is where the window stands")
        let left = window.frame.minX
        materializer.place(mini, .top, 40, deck: deck)
        XCTAssertEqual(window.frame.minX, left, accuracy: 0.5, "a Top-only place keeps the Left it stands at")
        XCTAssertEqual(canvasPlace().y, 40, accuracy: 0.5, "the scripted Top is where the window stands")
    }

    // MARK: - Helpers

    /// What is kept of the test skin, installed as "Test".
    private func store() -> AIMPSkinStore.Skin {
        AIMPSkinStore(defaults: scopedDefaults()).skin("Test")
    }

    private enum Antenna { case none, fixed, sizable }

    private func make(_ store: AIMPSkinStore.Skin, docked: Bool = false, below: [String] = [], antenna: Antenna = .none, panel: Bool = false,
                      band: Bool = false) throws -> (AIMPSkinFormWindowMaterializer, AIMPSkinRuntime) {
        let skin = try Self.skin(docked: docked, below: below, antenna: antenna, panel: panel, band: band)
        let runtime = AIMPSkinRuntime(skin: skin, player: .probe, records: store)
        runtime.scripts.timing = .inline
        deckView.runtime = runtime
        let materializer = AIMPSkinFormWindowMaterializer()
        materializer.visibleScreen = { _ in Self.screen }
        forms = FormsDelegate(materializer)
        materializer.rebuild(runtime: runtime, scale: deckView.uiScale, delegate: forms)
        return (materializer, runtime)
    }

    /// The form windows follow the skin's state, each kept transparent as the deck is: ordered in
    /// within this turn of the run loop, before any is drawn on screen.
    private func update(_ materializer: AIMPSkinFormWindowMaterializer, _ runtime: AIMPSkinRuntime) {
        materializer.update(runtime.flow, deck: deck)
        materializer.materializedAuxiliaryWindows.forEach { $0.makeUnseen() }
    }

    /// Every form's view, and the deck's, has measured what it draws (off the main thread).
    private func waitForContent(_ materializer: AIMPSkinFormWindowMaterializer, _ runtime: AIMPSkinRuntime) throws {
        let measured = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated {
                materializer.menuItems(runtime.flow) { _, _ in }.count == runtime.skin.companions.count
                    && self.deckView.hasMeasured
            }
        }, object: nil)
        wait(for: [measured], timeout: 10)
    }

    /// `condition` holds once the views' frames, drawn and measured off the main thread, land.
    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) throws {
        let met = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in MainActor.assumeIsolated { condition() } }, object: nil)
        wait(for: [met], timeout: 10)
    }

    /// A deck and a 40x30 speaker form, closed at first, left of the deck; `docked` puts it in a
    /// dock site on the deck instead. `below` adds 120x60 forms of those names the skin opens below
    /// the deck. `antenna` adds a 60x30 form above the deck, allowed past the screen's edge, of a
    /// 10-px rod at its top and a 10-px base at its foot, clear between them: one the user cannot
    /// size, or can. `panel` adds a 110x30 form right of the deck, margins 50,11,50,0, that the user
    /// cannot size, drawn in its right 60 px: 50 clear px on the deck's side. `band` stands the deck
    /// on a 100x60 canvas, drawn in its lower 40 px: its window shows the canvas from 20 px down.
    private static func skin(docked: Bool, below: [String] = [], antenna: Antenna = .none, panel: Bool = false, band: Bool = false) throws -> AIMPSkin {
        let site = docked ? #"<item class="LayoutDockSite" name="SpeakerSite"><properties><property name="Alignment" value="laRight"/><property name="ControlName" value="Speaker"/><property name="SizeMinimal" value="40,30"/></properties></item>"# : ""
        let main = band ? """
        <layout><items><item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="100,60"/>
          <property name="AllowResizeByWidth" value="False"/><property name="AllowResizeByHeight" value="False"/></properties>
          <items><item name="Deck"><properties><property name="Alignment" value="laBottom"/><property name="Size" value="100,40"/><property name="Color" value="-1"/></properties></item></items>
        </item></items></layout>
        """ : """
        <layout><items>\(site)<item name="Deck"><properties><property name="Size" value="100,40"/>
          <property name="Color" value="-1"/></properties></item></items></layout>
        """
        let speaker = """
        <layout><items><item name="Cabinet"><properties><property name="Size" value="40,30"/>
          <property name="Color" value="-1"/></properties></item></items></layout>
        """
        let schema = """
        <schema><forms><form name="Speaker" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/>
          <property name="DisplayName" value="Speaker"/><property name="Placement" value="0" margins="0,0,0,0"/></properties></form>
          \(below.map { #"<form name="\#($0)" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/><property name="Placement" value="3" margins="0,0,0,0"/></properties></form>"# }.joined())
          \(antenna == .none ? "" : #"<form name="Antenna" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/><property name="Placement" value="1" margins="0,0,0,0" PreventExceedScreenEdges="0"/>\#(antenna == .sizable ? #"<property name="SizingHitTestAreaWidth" value="5"/>"# : "")</properties></form>"#)
          \(panel ? #"<form name="Panel" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/><property name="Placement" value="2" margins="50,11,50,0"/></properties></form>"# : "")
        </forms></schema>
        """
        let rods = """
        <layout><items><item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="60,30"/>
          \(antenna == .sizable ? #"<property name="SizeMaximal" value="200,200"/>"# : #"<property name="AllowResizeByWidth" value="False"/><property name="AllowResizeByHeight" value="False"/>"#)</properties>
          <items><item name="Rod"><properties><property name="Alignment" value="laTop"/><property name="Size" value="60,10"/><property name="Color" value="-1"/></properties></item>
          <item name="Base"><properties><property name="Alignment" value="laBottom"/><property name="Size" value="60,10"/><property name="Color" value="-1"/></properties></item></items>
        </item></items></layout>
        """
        let face = """
        <layout><items><item class="LayoutContainer" name="Body"><properties><property name="Alignment" value="laClient"/><property name="SizeMinimal" value="110,30"/>
          <property name="AllowResizeByWidth" value="False"/><property name="AllowResizeByHeight" value="False"/></properties>
          <items><item name="Face"><properties><property name="Alignment" value="laRight"/><property name="Size" value="60,30"/><property name="Color" value="-1"/></properties></item></items>
        </item></items></layout>
        """
        let unit = """
        <layout><items><item name="Unit"><properties><property name="Size" value="120,60"/>
          <property name="Color" value="-1"/></properties></item></items></layout>
        """
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("Speaker.xml", speaker)]
                                                     + below.map { ("\($0).xml", unit) } + (antenna == .none ? [] : [("Antenna.xml", rods)]) + (panel ? [("Panel.xml", face)] : [])))
    }

    /// Refits a form's window when its view's display size changes, as `AIMPSkinMainWindowController`
    /// does; asks nothing else.
    private final class FormsDelegate: SilentSkinViewDelegate {
        weak var materializer: AIMPSkinFormWindowMaterializer?
        init(_ materializer: AIMPSkinFormWindowMaterializer) { self.materializer = materializer }

        override func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView, fromDockingFrame oldDocking: NSRect?, shown oldShown: CGRect) {
            materializer?.fitWindow(of: view, showing: oldShown)
        }
    }

}
