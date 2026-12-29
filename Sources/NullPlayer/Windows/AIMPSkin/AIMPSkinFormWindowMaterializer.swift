import AppKit

/// One borderless window per skin form the skin has open beside its deck (speakers, an amplifier, the
/// skin's equalizer unit, its playlist or library), every one drawing from the skin's one runtime.
///
/// Modelled on `WMPViewWindowMaterializer`:
/// - **The deck is the controller's window.** It is never made, placed or ordered out here.
/// - **Views are made with the skin, windows when first wanted.** Each form's view attaches to the
///   runtime as the skin loads, so whether it draws anything (`hasContent`) is known before it is
///   asked for; its window is made the first time the form is visible, undocked and has content
///   while the deck shows. A form no one opens has no window, so nothing docks, minimizes, raises or
///   snaps to it.
/// - **Placed once:** where the user last left it (`AIMPSkinStore`), else where the skin declares
///   (`AIMPSkin.Companion.origin`, the `Schema.xml` `Placement` or the layout's side), then always
///   `WindowManager.rescuedOrigin`, so a window never opens out of reach. `AIMP_PLACE_TRACE=1` logs it.
/// - **Docking is `WindowManager`'s:** the windows are snap targets of its AIMP branch
///   (`materializedAuxiliaryWindows`), so a drag of the deck carries them and a drag of one snaps it.
/// - **A form in a dock site has no window:** the renderer draws it in its site, and its `Visible` key
///   shows or hides it there (`AIMPSkinDockSites`).
///
/// Per skin, the runtime's `AIMPSkinStore.Skin` keeps each window's place from the deck (its form
/// canvas's top-left) and whether each form other than the playlist and library was last shown. Those
/// two follow NullPlayer's playlist and library, whose state is `AppStateManager`'s (`SkinSurfaceRouter`).
@MainActor
final class AIMPSkinFormWindowMaterializer: NSObject, NSWindowDelegate {
    private struct FormWindow {
        let window: SkinnedBorderlessWindow
        var hasBeenPlaced = false
        /// Whether the form was wanted on screen at the last `update`: a window the user minimized
        /// while it stays wanted is left so, and restored only when the form is shown anew.
        var wasWanted = false
        /// Where its canvas stood from the deck window's top-left corner, in skin pixels, when it hid
        /// docked to the deck: it shows there again, wherever the deck went meanwhile, as it would
        /// have gone with the deck shown (Sharp GF-777's antenna hides folded and rises again on
        /// radio, #939). From the window's corner, not the deck's canvas: a refit holding that corner
        /// leaves it standing, as it leaves the shown forms (`recordPlaces`). Nil for one hidden
        /// apart, which shows where it stood.
        var dockedOffset: CGPoint?
    }

    /// Every form that opens a window of its own, by name, drawing whether shown or not.
    private var views: [String: AIMPSkinMainView] = [:]
    /// The windows made so far, by form name.
    private var windows: [String: FormWindow] = [:]
    private weak var runtime: AIMPSkinRuntime?
    /// What is kept of the skin running (its runtime's); nil while none is up, or for one that keeps nothing.
    private var records: AIMPSkinStore.Skin?
    /// Whether each recordable form was last shown, as stored for this skin.
    private var recorded: [String: Bool] = [:]
    /// On while a skin's forms are made (`rebuild`), off once they go (`teardown`), so a teardown's
    /// hides are never recorded. A skin's carry of the playlist and library is not either: those two
    /// forms are never recorded (`isRecordable`).
    private var recordsVisibility = false
    /// A form's window was ordered out (`update`): the library browser it may hold goes back to a view
    /// still on screen.
    var onFormHidden: ((AIMPSkinMainView) -> Void)?
    /// The visible frame of the screen a form is kept on: the deck's screen, else the main one. Tests set it.
    var visibleScreen: (NSWindow) -> NSRect? = { ($0.screen ?? NSScreen.main)?.visibleFrame }
    /// Whether a form's window is minimized to the Dock. Tests stub it; minimizing for real is not theirs to do.
    var isMinimized: (NSWindow) -> Bool = { $0.isMiniaturized }

    /// The form windows made so far, shown or not, for `WindowManager`'s AIMP branches.
    var materializedAuxiliaryWindows: [NSWindow] { windows.values.map(\.window) }

    /// The window showing `form`, if it has one yet.
    func window(for form: String) -> NSWindow? { windows[form]?.window }

    /// Whether `form` draws anything (`AIMPSkinMainView.hasContent`), window or not.
    func hasContent(_ form: String) -> Bool { views[form]?.hasContent == true }

    // MARK: - The skin's forms

    /// Makes a view for each of the forms of `runtime`'s skin that opens a window (none for nil),
    /// drawing from `runtime` at `scale`, answering to `delegate` as the deck's view does (its menus:
    /// Teac Audio System's PRESETS key is on its equalizer window). The outgoing skin's are put away
    /// first (`teardown`). What is kept of the skin is the runtime's (`AIMPSkinRuntime.records`).
    func rebuild(runtime: AIMPSkinRuntime?, scale: CGFloat, delegate: AIMPSkinMainViewDelegate?) {
        precondition(views.isEmpty && windows.isEmpty, "rebuild after teardown")
        self.runtime = runtime
        records = runtime?.records
        recorded = records?.visibility ?? [:]
        for companion in runtime?.skin.companions ?? [] where companion.ownWindow {
            let view = AIMPSkinMainView()
            view.formName = companion.name
            // Until it has a window it draws only to measure what it shows.
            view.drawsWithoutWindow = false
            view.delegate = delegate
            view.runtime = runtime
            view.uiScale = scale
            views[companion.name] = view
        }
        recordsVisibility = runtime != nil
    }

    /// Seeds `state` with whether each form other than the playlist and library was last shown with
    /// this skin. A form never recorded keeps the skin's own `InitialVisible`. Run before the skin's
    /// load scripts, which may still change it.
    func restoreVisibility(of skin: AIMPSkin, into state: inout AIMPSkinState) {
        for companion in skin.companions where Self.isRecordable(companion, of: skin) {
            if let visible = recorded[companion.name.lowercased()] { state.script[companion.name].visible = visible }
        }
    }

    /// Orders out and forgets the skin's windows and views. The deck's window is the controller's and
    /// is left alone.
    func teardown() {
        recordsVisibility = false
        for form in windows.values {
            form.window.orderOut(nil)
            form.window.delegate = nil
            form.window.contentView = nil
        }
        for view in views.values { view.runtime = nil }
        windows = [:]
        views = [:]
        runtime = nil
        records = nil
        recorded = [:]
    }

    /// Shows the forms `flow` has visible, undocked and drawing something while the deck shows, making
    /// each form's window the first time; hides the rest. The Mini Player shows only while the deck
    /// does not: it stands in its place. Its children show beside it while `miniPlayerChildren` says
    /// (the pointer over it, or pinned: AIMP 5.40 on Red House's floating bar). Records which forms are
    /// shown while the skin's forms are up (`recordsVisibility`).
    func update(_ flow: AIMPSkinDataflow, deck: NSWindow, miniPlayerChildren: Bool = false) {
        deckWindow = deck
        // Not before the deck has measured what it shows: a form is placed from the deck's canvas,
        // which its window's corner gives only then.
        let deckReady = Self.skinView(of: deck)?.hasMeasured ?? true
        // The forms docked to the deck, found once, before any hides here: one docked through another
        // hidden first is docked still. One docked only through a form hidden at an earlier update
        // is not: it shows where it stood.
        var docked: Set<ObjectIdentifier>?
        let mini = AIMPFormRole.miniPlayerForm
        let miniShown = !deck.isVisible && flow.isVisible(mini) && views[mini]?.hasContent == true
        let companions = Dictionary(flow.skin.companions.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        // The Mini Player first: its children are placed beside its window.
        for name in [mini] + views.keys.filter({ $0 != mini }) {
            guard let view = views[name] else { continue }
            let visible = flow.isVisible(name)
            if recordsVisibility { record(visible, form: name, skin: flow.skin) }
            let form = companions[name]
            let wanted = Self.isWanted(name, deckShown: deck.isVisible, miniShown: miniShown, miniPlayerChildren: miniPlayerChildren,
                                       skin: flow.skin) && deckReady && visible && !flow.isDocked(name) && view.hasContent
            let wasWanted = windows[name]?.wasWanted ?? false
            windows[name]?.wasWanted = wanted
            // Minimized by the user, it reads as not visible: a state change (a timer, an animator)
            // must not bring it back while nothing asked for it again.
            if wanted, wasWanted, let window = windows[name]?.window, isMinimized(window) { continue }
            // One no longer wanted goes, minimized or not: out of the Dock too.
            let shown = windows[name].map { $0.window.isVisible || (isMinimized($0.window) && wasWanted) } ?? false
            guard wanted != shown else { continue }
            guard wanted else {
                if docked == nil { docked = dockedToDeck(deck) }
                let isDocked = windows[name].map { docked?.contains(ObjectIdentifier($0.window)) == true } ?? false
                let offset = isDocked ? offsetFromDeck(of: name, deck: deck) : nil
                windows[name]?.dockedOffset = offset
                windows[name]?.window.orderOut(nil)
                onFormHidden?(view)
                continue
            }
            // Off screen it was not drawn (`AIMPSkinRuntime.tick`): it shows a frame of now.
            view.renderNow()
            let window = windows[name]?.window ?? materialize(name, view: view, flow: flow)
            windows[name]?.wasWanted = true
            fitForm(name, to: view)
            let offset = windows[name]?.dockedOffset
            if let form, flow.skin.isMiniPlayerChild(name), let master = windows[mini]?.window {
                windows[name]?.hasBeenPlaced = true
                place(window, as: form, besideMiniPlayer: master, scale: view.uiScale)
            } else if name == mini {
                windows[name]?.hasBeenPlaced = true
                placeMiniPlayer(window, inPlaceOf: deck)
            } else if let offset {
                windows[name]?.dockedOffset = nil
                windows[name]?.hasBeenPlaced = true
                move(window, showing: view, to: offset, beside: deck)
            } else if windows[name]?.hasBeenPlaced == false, let form {
                windows[name]?.hasBeenPlaced = true
                place(window, as: form, beside: deck, scale: view.uiScale)
            }
            if window.isMiniaturized { window.deminiaturize(nil) } else { window.orderFront(nil) }
            // Moved while hidden, which `windowDidMove` does not keep: kept now it shows.
            if offset != nil { recordPlace(of: name) }
            // Its lists were reported before its window showed, which the library browser refuses
            // while the deck holds it (`AIMPSkinLibraryHost.libraryArea`); on screen, it may take it.
            view.reportLibraryArea()
        }
    }

    /// The form's window, made once, showing its view.
    private func materialize(_ name: String, view: AIMPSkinMainView, flow: AIMPSkinDataflow) -> SkinnedBorderlessWindow {
        let window = SkinnedBorderlessWindow(contentRect: NSRect(origin: .zero, size: view.displaySize),
                                             styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: true)
        window.backgroundColor = .clear
        window.isOpaque = false
        // In the space its frames are drawn in, as the main window (`AIMPSkinMainWindowController`).
        window.colorSpace = .sRGB
        // The view casts the skin's own shadow, from what it draws (`SkinWindowShadow`).
        window.hasShadow = false
        // Above the others under Always On Top, as `WindowManager.applyAlwaysOnTop` sets the windows
        // that exist when it changes (the Mini Player is made long after, on its first show).
        window.level = WindowManager.shared.isAlwaysOnTop ? .floating : .normal
        window.isReleasedWhenClosed = false
        window.title = flow.skin.companions.first { $0.name == name }?.title ?? name
        window.setAccessibilityIdentifier("AIMPSkinForm_\(name)")
        window.delegate = self
        window.contentView = AIMPSkinWindowContent(skin: view)
        windows[name] = FormWindow(window: window)
        return window
    }

    /// Whether `name`'s window is wanted while the deck shows or the Mini Player does: the Mini Player
    /// only while the deck does not, its children only while it shows and asks, the deck's forms while
    /// the deck shows.
    private static func isWanted(_ name: String, deckShown: Bool, miniShown: Bool, miniPlayerChildren: Bool, skin: AIMPSkin) -> Bool {
        if name == AIMPFormRole.miniPlayerForm { return !deckShown }
        if skin.isMiniPlayerChild(name) { return miniShown && miniPlayerChildren }
        return deckShown
    }

    /// Whether `form`'s shown or hidden is kept per skin: the playlist and library follow NullPlayer's,
    /// a form docked in the deck starts as AIMP starts it (FLAT DARK's equalizer page, recorded
    /// hidden, opened on its "Restore" placeholder), and the Mini Player is never kept: a launch
    /// opens the deck.
    private static func isRecordable(_ form: AIMPSkin.Companion, of skin: AIMPSkin) -> Bool {
        form.ownWindow && form.role == .other && form.master == AIMPFormRole.mainForm && !skin.index.startsDocked(form.name)
    }

    private func record(_ visible: Bool, form name: String, skin: AIMPSkin) {
        guard let records, recorded[name.lowercased()] != visible,
              let form = skin.companions.first(where: { $0.name == name }), Self.isRecordable(form, of: skin) else { return }
        recorded[name.lowercased()] = visible
        records.setVisibility(visible, window: name)
    }

    // MARK: - Size and place

    /// Every form's view reports its library area again (`AIMPSkinMainView.reportLibraryArea`).
    func reportLibraryAreas() {
        for view in views.values { view.reportLibraryArea() }
    }

    /// Every form's effects surfaces take the spectrum (`AIMPSkinMainView+Effects`).
    func updateEffectsSpectrum(_ levels: [Float]) {
        for view in views.values { view.updateEffectsSpectrum(levels) }
    }

    /// What `view` shows changed (it showed `oldShown`): its form's window, once it has one, refits.
    func fitWindow(of view: AIMPSkinMainView, showing oldShown: CGRect) {
        guard let name = view.formName, views[name] === view else { return }
        fitForm(name, to: view, showing: oldShown)
    }

    /// Fits the form's window to what its view shows, its canvas standing where it stood when the
    /// window showed `oldShown` (by default what it shows now): a crop that moves inside the canvas
    /// moves the window with it, so what the form draws stays put, as in AIMP, whose window is the
    /// canvas. A programmatic move: `windowDidMove` would otherwise snap it, moving what it draws
    /// and keeping the snapped place as the user's.
    private func fitForm(_ name: String, to view: AIMPSkinMainView, showing oldShown: CGRect? = nil) {
        guard let window = windows[name]?.window else { return }
        let canvas = view.canvasTopLeft(forWindowTopLeft: NSPoint(x: window.frame.minX, y: window.frame.maxY), showing: oldShown)
        WindowManager.shared.withProgrammaticWindowFrameChange {
            Self.fit(window, to: view, topLeft: view.windowTopLeft(forCanvasTopLeft: canvas))
        }
    }

    /// Where `window`'s skin canvas has its top-left corner on screen (y up); the window's own
    /// corner for a window showing no skin.
    private static func canvasTopLeft(of window: NSWindow) -> NSPoint {
        let corner = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        return skinView(of: window)?.canvasTopLeft(forWindowTopLeft: corner) ?? corner
    }

    /// The skin view `window` shows (the deck's, or a form's), as `WindowManager.dockingInsets` finds it.
    private static func skinView(of window: NSWindow) -> AIMPSkinMainView? {
        (window.contentView as? AIMPSkinWindowContent)?.skin
    }

    /// A script placed the form (`AIMPSkinCommand.place`), in skin pixels on the deck's screen: sized by
    /// its view; moved as its place from the deck's canvas, kept as the user's is, so a form not shown
    /// yet opens there (Pioneer RT-707 sets its playlist over its deck as it loads) and a shown one
    /// moves now. An axis the script leaves keeps the form's place, or the deck's line with none.
    func place(_ name: String, _ side: AIMPSkinFormSide, _ value: Double, deck: NSWindow) {
        guard let view = views[name] else { return }
        guard side == .left || side == .top else { return view.place(side, value) }
        guard let screen = visibleScreen(deck) else { return }
        let placed = windows[name]?.hasBeenPlaced == true
        let deckCanvas = Self.canvasTopLeft(of: deck)
        let deckPlace = AIMPSkinMainView.skinPixels(of: deckCanvas, on: screen, scale: view.uiScale)
        // The axis the script leaves stays where a placed Mini Player stands now (read live: it keeps no offset);
        // any other form keeps its kept place, as it always has.
        var offset = (placed && name == AIMPFormRole.miniPlayerForm ? placeOffset(of: name, from: deck) : nil) ?? records?.offset(window: name) ?? .zero
        if side == .left { offset.x = value - deckPlace.x } else { offset.y = deckPlace.y - value }
        if name != AIMPFormRole.miniPlayerForm { records?.setOffset(offset, window: name) }
        // A form hidden while docked shows where it was docked (`update`), unless a script moved it.
        windows[name]?.dockedOffset = nil
        guard placed, let window = windows[name]?.window else { return }
        WindowManager.shared.withProgrammaticWindowFrameChange {
            window.setFrameOrigin(Self.origin(of: window, showing: view, at: offset, from: deckCanvas))
        }
    }

    /// Keeps where the form's window stands as the user's place: its canvas from the deck's canvas,
    /// in skin pixels, so it reopens there at any UI scale.
    private func recordPlace(of name: String) {
        guard name != AIMPFormRole.miniPlayerForm, let deck = deckWindow, let offset = placeOffset(of: name, from: deck) else { return }
        records?.setOffset(offset, window: name)
    }

    /// Where `name`'s window stands now, in skin pixels from the deck's canvas; nil with no window or scale.
    private func placeOffset(of name: String, from deck: NSWindow) -> CGPoint? {
        guard let window = windows[name]?.window, let scale = views[name]?.uiScale, scale > 0 else { return nil }
        let canvas = Self.canvasTopLeft(of: window), deckCanvas = Self.canvasTopLeft(of: deck)
        return CGPoint(x: (canvas.x - deckCanvas.x) / scale, y: (canvas.y - deckCanvas.y) / scale)
    }

    /// The deck's canvas moved under the forms, which stood still: the deck refitted holding its
    /// window's corner as the part it shows moved (a stacked skin's unit shown or hidden), or the UI
    /// scale changed. Each placed form's place is kept again from where it stands, or it would reopen
    /// off by as much. After a scale change, one hidden (not minimized), which the change did not
    /// move with the deck (`placesFromDeck`), is placed again from its kept place when it next shows.
    /// One hidden docked is left: it shows by its `dockedOffset`, and is kept then.
    func recordPlaces(scaleChanged: Bool = false) {
        for (name, form) in windows where form.hasBeenPlaced && form.dockedOffset == nil {
            if !scaleChanged || form.window.isVisible || form.window.isMiniaturized {
                recordPlace(of: name)
            } else {
                windows[name]?.hasBeenPlaced = false
            }
        }
    }

    /// The visible frame of `size` whose top-left corner stood `place` from the deck's, the place
    /// grown `ratio` times, beside the deck's visible frame `deck` now.
    static func kept(_ place: CGPoint, by ratio: CGFloat, beside deck: NSRect, size: NSSize) -> NSRect {
        NSRect(x: deck.minX + place.x * ratio, y: deck.maxY + place.y * ratio - size.height, width: size.width, height: size.height)
    }

    /// Where each shown (or minimized) form window stands from `deck`: its visible top-left corner from the deck's
    /// (`WindowManager.dockingFrame(of:)`), taken before the UI scale changes.
    func placesFromDeck(_ deck: NSWindow) -> [String: CGPoint] {
        let manager = WindowManager.shared
        let deckFrame = manager.dockingFrame(of: deck)
        var places: [String: CGPoint] = [:]
        for (name, form) in windows where form.window.isVisible || form.window.isMiniaturized {
            let frame = manager.dockingFrame(of: form.window)
            places[name] = CGPoint(x: frame.minX - deckFrame.minX, y: frame.maxY - deckFrame.maxY)
        }
        return places
    }

    /// The UI scale changed: every form draws and fits at it. Given `places` (`placesFromDeck`, at the
    /// old scale) and the `deck` refitted, each form keeps its place from the deck, grown or shrunk
    /// `ratio` times as the windows are: a form docked to the deck's edge stays docked to it, one
    /// apart keeps its gap in proportion (Kantaris's speakers either side of its deck, at 50 % and
    /// 100 %).
    func apply(scale: CGFloat, keeping places: [String: CGPoint] = [:], by ratio: CGFloat = 1, beside deck: NSWindow? = nil) {
        // Each canvas where it stands at the old scale: its window's corner is the shown part's.
        let canvases = windows.mapValues { Self.canvasTopLeft(of: $0.window) }
        for view in views.values { view.uiScale = scale }
        let manager = WindowManager.shared
        let deckFrame = deck.map(manager.dockingFrame(of:))
        for (name, form) in windows {
            guard let view = views[name], let canvas = canvases[name] else { continue }
            manager.withProgrammaticWindowFrameChange {
                Self.fit(form.window, to: view, topLeft: view.windowTopLeft(forCanvasTopLeft: canvas))
            }
            guard let deckFrame, let place = places[name], ratio.isFinite, ratio > 0 else { continue }
            let frame = Self.kept(place, by: ratio, beside: deckFrame, size: manager.dockingFrame(of: form.window).size)
            // A programmatic move: `windowDidMove` would otherwise snap the kept place to a screen edge.
            manager.withProgrammaticWindowFrameChange {
                form.window.setFrameOrigin(DockingGeometry.windowFrame(forDockingFrame: frame, insets: manager.dockingInsets(of: form.window)).origin)
            }
        }
    }

    /// Sizes `window` to what `view` shows at its scale, its top-left corner at `topLeft` (by default
    /// where it is): the deck's and every form window's fit.
    static func fit(_ window: NSWindow, to view: AIMPSkinMainView, topLeft: NSPoint? = nil) {
        let topLeft = topLeft ?? NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setContentSize(NSSize(width: view.displaySize.width * view.uiScale, height: view.displaySize.height * view.uiScale))
        window.setFrameTopLeftPoint(topLeft)
        window.invalidateSkinShadowShape("fit")
    }

    /// The deck the forms stand beside, as `update` last gave it: where a moved form's place is kept from.
    private weak var deckWindow: NSWindow?

    /// The window's one placement: where the user last left it beside the deck; else where the skin opens it beside
    /// the deck (`clearOf` keeps it wholly on the deck's screen and off the skin's other windows,
    /// unless the skin lets it past the screen's edge). Last, a window out of reach is moved onto
    /// a screen. The user's places and a skin's margins are canvas on canvas, as AIMP's windows are
    /// canvases (`AIMPSkinMainView.canvasTopLeft`); the skin's other places are by the windows'
    /// visible edges (`WindowManager.dockingFrame(of:)`), as they dock: beside the deck is touching it.
    private func place(_ window: NSWindow, as form: AIMPSkin.Companion, beside deck: NSWindow, scale: CGFloat) {
        guard let view = views[form.name] else { return }
        let manager = WindowManager.shared
        let deckCanvas = Self.canvasTopLeft(of: deck)
        var origin: NSPoint
        if let offset = records?.offset(window: form.name) {
            origin = Self.origin(of: window, showing: view, at: offset, from: deckCanvas)
        } else {
            let deckFrame = manager.dockingFrame(of: deck)
            var frame = manager.dockingFrame(of: window)
            if let deckView = Self.skinView(of: deck),
               let canvas = form.canvasTopLeft(besideCanvasAt: deckCanvas, deckWidth: deckView.sizing.canvas.width * deckView.uiScale,
                                               width: view.sizing.canvas.width * scale, scale: scale) {
                // Canvas on canvas, as AIMP places it; then by its visible edges, for `clearOf`.
                let corner = view.windowTopLeft(forCanvasTopLeft: canvas), insets = manager.dockingInsets(of: window)
                frame.origin = NSPoint(x: corner.x + insets.left, y: corner.y - window.frame.height + insets.bottom)
            } else {
                frame.origin = form.origin(size: frame.size, beside: deckFrame, scale: scale)
            }
            if form.declaredPlacement?.keepsOnScreen != false, let screen = visibleScreen(deck) {
                let others = windows.values.map(\.window).filter { $0 !== window && $0.isVisible }.map(manager.dockingFrame(of:))
                frame = Self.clearOf(others, frame, on: screen, deck: deckFrame)
            }
            origin = DockingGeometry.windowFrame(forDockingFrame: frame, insets: manager.dockingInsets(of: window)).origin
        }
        // A programmatic move: `windowDidMove` would otherwise snap the place just worked out (the
        // antenna Sharp GF-777 stands flush on its deck, pulled aside to line up with another edge).
        setOrigin(window, origin)
        let trace = PlayerUIControllerFamily.aimp.placeTrace
        if trace.isOn { NSLog("[%@/place] %@ %@", trace.tag, form.name, NSStringFromRect(window.frame)) }
    }

    /// The Mini Player opens where the deck stood, its visible top-left corner on the deck's, each time
    /// it shows; the user moves it from there, and its place is not kept (the maintainer's call, #1163:
    /// AIMP 5.40 opens Red House's in the screen's bottom-right corner, by the tray).
    private func placeMiniPlayer(_ window: NSWindow, inPlaceOf deck: NSWindow) {
        let manager = WindowManager.shared
        let deckFrame = manager.dockingFrame(of: deck)
        var frame = manager.dockingFrame(of: window)
        frame.origin = NSPoint(x: deckFrame.minX, y: deckFrame.maxY - frame.height)
        setOrigin(window, DockingGeometry.windowFrame(forDockingFrame: frame, insets: manager.dockingInsets(of: window)).origin)
    }

    /// Moves `window` to `origin` as a programmatic change, then onto a screen if it is out of reach.
    private func setOrigin(_ window: NSWindow, _ origin: NSPoint) {
        let manager = WindowManager.shared
        manager.withProgrammaticWindowFrameChange {
            window.setFrameOrigin(origin)
            if let rescued = manager.rescuedOrigin(for: window) { window.setFrameOrigin(rescued) }
        }
    }

    /// A child of the Mini Player opens beside it as `Schema.xml` declares (Red House's floating bar on
    /// its top edge) each time it shows: it goes with the Mini Player, never kept apart.
    private func place(_ window: NSWindow, as form: AIMPSkin.Companion, besideMiniPlayer mini: NSWindow, scale: CGFloat) {
        let manager = WindowManager.shared
        var frame = manager.dockingFrame(of: window)
        frame.origin = form.origin(size: frame.size, beside: manager.dockingFrame(of: mini), scale: scale)
        let origin = DockingGeometry.windowFrame(forDockingFrame: frame, insets: manager.dockingInsets(of: window)).origin
        manager.withProgrammaticWindowFrameChange {
            window.setFrameOrigin(origin)
            if let rescued = manager.rescuedOrigin(for: window) { window.setFrameOrigin(rescued) }
        }
    }

    /// Where `window`'s origin goes for the canvas `view` shows in it to stand `offset` (skin pixels)
    /// from `point` on screen.
    private static func origin(of window: NSWindow, showing view: AIMPSkinMainView, at offset: CGPoint, from point: NSPoint) -> NSPoint {
        let corner = view.windowTopLeft(forCanvasTopLeft: NSPoint(x: point.x + offset.x * view.uiScale, y: point.y + offset.y * view.uiScale))
        return NSPoint(x: corner.x, y: corner.y - window.frame.height)
    }

    /// The shown form windows docked to the deck (`WindowManager.findDockedWindows`, among the deck and
    /// the skin's shown windows: the group a drag of the deck carries); none while the deck is hidden.
    private func dockedToDeck(_ deck: NSWindow) -> Set<ObjectIdentifier> {
        guard deck.isVisible else { return [] }
        let shown = [deck] + windows.values.map(\.window).filter(\.isVisible)
        return Set(WindowManager.shared.findDockedWindows(to: deck, among: shown).map(ObjectIdentifier.init))
    }

    /// The form's canvas from the deck window's top-left corner, in skin pixels (`FormWindow.dockedOffset`).
    private func offsetFromDeck(of name: String, deck: NSWindow) -> CGPoint? {
        guard let window = windows[name]?.window, let scale = views[name]?.uiScale, scale > 0 else { return nil }
        let canvas = Self.canvasTopLeft(of: window)
        return CGPoint(x: (canvas.x - deck.frame.minX) / scale, y: (canvas.y - deck.frame.maxY) / scale)
    }

    /// Puts `window` with the canvas `view` shows `offset` from the deck window's corner: a
    /// programmatic move, as `place`'s.
    private func move(_ window: NSWindow, showing view: AIMPSkinMainView, to offset: CGPoint, beside deck: NSWindow) {
        let origin = Self.origin(of: window, showing: view, at: offset, from: NSPoint(x: deck.frame.minX, y: deck.frame.maxY))
        WindowManager.shared.withProgrammaticWindowFrameChange {
            window.setFrameOrigin(origin)
            if let rescued = WindowManager.shared.rescuedOrigin(for: window) { window.setFrameOrigin(rescued) }
        }
    }

    /// `frame` where the skin puts it, kept wholly on `screen` (Red Bias 2.0's skin settings under its
    /// 1,030-px deck; Tascam Fireone's playlist and library under a deck near the screen's foot). Where
    /// that covers one of `others`, the skin's windows already open (two forms it opens below the
    /// deck at the same place), or, once moved onto the screen, the `deck` it was meant to stand
    /// beside, it goes beside that window instead, right then left, at the first place on the screen
    /// clear of them all. With no such place, clear of `others` alone; with none, where the skin put it.
    static func clearOf(_ others: [NSRect], _ frame: NSRect, on screen: NSRect, deck: NSRect) -> NSRect {
        let wanted = WindowPlacement.rescued(frame, into: screen)
        // Where the skin's own spot overlaps the deck it is the skin's (a lid standing on it).
        if wanted != frame, let clear = firstClear(of: others + [deck], from: wanted, on: screen) { return clear }
        return firstClear(of: others, from: wanted, on: screen) ?? wanted
    }

    /// The first place on `screen` clear of `occupied`, from `start`, stepping beside whatever is in
    /// the way, right then left; nil when there is none.
    private static func firstClear(of occupied: [NSRect], from start: NSRect, on screen: NSRect) -> NSRect? {
        var tried = Set<String>()
        var queue = [start]
        while !queue.isEmpty, tried.count < 64 {
            let candidate = queue.removeFirst()
            guard tried.insert(NSStringFromRect(candidate)).inserted, screen.contains(candidate) else { continue }
            let blocking = occupied.filter { $0.intersects(candidate) }
            if blocking.isEmpty { return candidate }
            for other in blocking {
                queue.append(NSRect(x: other.maxX, y: candidate.minY, width: candidate.width, height: candidate.height))
                queue.append(NSRect(x: other.minX - candidate.width, y: candidate.minY, width: candidate.width, height: candidate.height))
            }
        }
        return nil
    }

    // MARK: - The context menu

    /// The forms that draw anything, checked while shown, for the context menu (AIMP lists them in
    /// its own), whether or not their window was ever made; choosing one shows or hides it.
    func menuItems(_ flow: AIMPSkinDataflow, toggle: @escaping (String, Bool) -> Void) -> [NSMenuItem] {
        // The Mini Player's children show with it, not by the menu; a Mini Player docked in the deck
        // shows with the deck, which it would hide (`syncDeckWithMiniPlayer`, row 163).
        flow.skin.companions.compactMap { form in
            let miniPlayer = form.name == AIMPFormRole.miniPlayerForm && flow.miniPlayerIsWindowed
            guard miniPlayer || form.master == AIMPFormRole.mainForm, views[form.name]?.hasContent == true else { return nil }
            let visible = flow.isVisible(form.name)
            let item = ClosureMenuItem(title: form.title) { toggle(form.name, !visible) }
            item.state = visible ? .on : .off
            return item
        }
    }

    // MARK: - NSWindowDelegate, form windows only

    /// The deck keeps `AIMPSkinMainWindowController` as its delegate, so every callback here is a
    /// form window's.
    private func form(of window: NSWindow) -> String? {
        windows.first { $0.value.window === window }?.key
    }

    /// The close command hides the form, as its own close key does.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let name = form(of: sender) else { return true }
        runtime?.setVisible(name, false)
        return false
    }

    func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let name = form(of: window),
              windows[name]?.hasBeenPlaced == true, window.isVisible else { return }
        // **Not while the user drags it:** `WindowManager` has put the drag through `windowWillMove`
        // and set the origin itself, and running it again from here would move its docked group a
        // second time (`WMPViewWindowMaterializer` carries the same guard).
        if !WindowManager.shared.isWindowDragInProgress {
            WindowManager.shared.applySnappedPosition(window, to: WindowManager.shared.windowWillMove(window, to: window.frame.origin))
        }
        WindowManager.shared.postWindowLayoutDidChange()
        recordPlace(of: name)
        views[name]?.refreshSizingCursor()
    }

    /// A form window brought forward brings the deck and the rest with it, a turn later, once a
    /// click-activation has finished (W273).
    func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, form(of: window) != nil else { return }
        DispatchQueue.main.async { [weak window] in
            guard let window, window.isKeyWindow else { return }
            WindowManager.shared.bringAllWindowsToFront(keepingWindowOnTop: window)
        }
    }

    /// Covered or uncovered: the skin's clock runs only while one of its windows is seen.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        runtime?.updateClock()
    }
}
