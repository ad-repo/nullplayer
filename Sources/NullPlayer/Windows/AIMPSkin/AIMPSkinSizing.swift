import AppKit

/// A form's size in skin pixels and how the user sizes it: the natural size it is never drawn
/// below, the band along its right and bottom edges a drag sizes it from, a sizing drag under way,
/// and the size maximize goes back to. The view applies it (`AIMPSkinMainView+Sizing`).
struct AIMPSkinSizing {
    /// The form's size in skin pixels.
    var canvas: CGSize
    /// The form's natural size, the smallest it is drawn at.
    private(set) var minimum: CGSize
    /// How near the right and bottom edges a drag sizes the form, in skin pixels; nil for a form
    /// of fixed size.
    private(set) var edge: CGFloat?
    /// A drag sizing the window: where it started on screen, the size then, the edges it moves.
    var drag: (start: NSPoint, size: CGSize, right: Bool, bottom: Bool)?
    /// The size to go back to from maximized; nil while not maximized.
    private(set) var unmaximized: CGSize?
    /// Whether the form is maximized (`toggleMaximized`); the script's `WindowState` reads it.
    var isMaximized: Bool { unmaximized != nil }
    /// Where the window's top-left corner was before it maximized (screen points), to go back to.
    private var unmaximizedTopLeft: NSPoint?
    /// The width the view shown holds the window to (`AllowResizeByWidth` False: Bento's basic
    /// view): the user sizes only its height. Nil when the width is free.
    private(set) var fixedWidth: CGFloat?
    /// The width the pages shown drew at when last measured (`apply`).
    private var shownWidth: CGFloat?
    /// The natural width last measured: `minimum.width` once a turn has taken the shown width as the
    /// least, so a repeat measure is compared with this, not with it.
    private var naturalWidth: CGFloat
    /// Whether the window's own size picks a page of the form (`AIMPSkinIndex.pageFollowsWindowSize`): Soot's
    /// wide view. A turn then never sizes the window by its pages: the wide view's 752 px became the least width,
    /// and the deck could not be made narrow again.
    private var sizePicksPages = false
    /// The skin's own limits (`AIMPSkinIndex.Sizing`): the largest it lets the form grow, a side 0
    /// four times the natural one, and the sides it locks at the natural size.
    private var skinMaximum: CGSize?
    private var locksWidth = false
    private var locksHeight = false
    /// Whether the page shown decides whether the form is sized (`AIMPSkinIndex.Sizing.pagesLock`).
    private var pagesLock = false
    /// The height a form the user sizes is held to while nothing it shows takes more
    /// (`AIMPSkinRenderer.collapsedHeight`), and the height it had before, to go back to.
    private var collapsedHeight: CGFloat?
    private var heldHeight: CGFloat?
    /// Whether anything takes the form's height as it starts (`AIMPSkin.startStretching`): Groover's pages
    /// do. Where nothing does, a page turned moves the height by its own, as a docked form does (`turn`).
    private var takesHeight = true
    /// The names of the form's items, and whether each was shown when it was last measured: an item
    /// shown or hidden in another window, or by a script that blinks one elsewhere, is not measured
    /// here (each measure holds the window's frames until it is done).
    private var itemNames: [String] = []
    private var shownMeasured: [Bool?]?
    /// The room a maximized form fills, for a hold or a fixed width let go while it is maximized; nil
    /// while not maximized.
    private var maximizedSize: CGSize?
    /// The size a script gave a fixed form (`scripted`), which a refit grows from but never below,
    /// each side its natural size until a script sets it: Flo 4K's 24-px bar, widened to the screen.
    /// What the store keeps of a fixed form a script sized. A page turn takes it down to the pages'
    /// most (`pageLimits`): AIMP 5.40 turns Flo 4K's screen-wide bar to its 272-px Mode 2 page.
    private(set) var scriptedSize: CGSize?
    /// The least and most a fixed form takes on the pages it shows (`turned`): their natural size and
    /// their `SizeMaximal` (`AIMPSkinRenderer.mostSize`, a side `.infinity` unbounded), measured again
    /// at each refit once a page has turned. Nil until a page turns: the form keeps the sizes it opened at.
    private var pageLimits: (least: CGSize, most: CGSize)?
    /// The names of the form's items, and the page each showed when its last refit looked
    /// (`AIMPSkinState.Object.activePage`; nil until the first refit after a load): only a turn of one
    /// of its own takes a fixed form to the pages' limits. A tabbed group in another window, a dock site's form or a
    /// counter moving the layout (`refit`'s `pages` too) refits it as an item shown does, as before.
    private var pageNames: [String] = []
    private var pagesMeasured: [Int?]?
    /// The fixed form's canvas when a page last turned: what it keeps on the new pages (within their
    /// most), an item shown since growing it and hidden again giving that back.
    private var turnedAt: CGSize?

    /// What a window of this form shows of its canvas (`size`), the part anything is drawn in being
    /// `drawn`: a form window the user cannot size shows its whole canvas, as AIMP's window is the
    /// canvas, and what it draws changes inside a window that holds still (Sharp GF-777's antenna,
    /// 2132x148 above the deck, its rods folding to a faint row at its foot). The deck and the forms
    /// the user sizes show the part drawn: a stacked skin hides units until asked for (Denon Classic
    /// Style shows its deck alone at the foot of a 1745-pixel frame), and AIMP's window fits it.
    func shownRect(drawn: CGRect?, size: CGSize, form: Bool) -> CGRect {
        let whole = CGRect(origin: .zero, size: size)
        return form && edge == nil ? whole : drawn ?? whole
    }

    /// A form `minimum` at its natural size, sizable from a band `edge` wide (nil: fixed); `load`
    /// sizes a skin's.
    init(minimum: CGSize = AIMPSkinMainView.unskinnedSize, edge: CGFloat? = nil) {
        self.minimum = minimum
        self.edge = edge
        canvas = minimum
        naturalWidth = minimum.width
    }

    /// Sizes the form `formName` (nil: the main form) of `skin`, or the unskinned panel: its natural
    /// size, else for a form the user may size the size they last gave it (`saved`), else the skin's own.
    mutating func load(_ skin: AIMPSkin?, form formName: String?, saved: CGSize? = nil) {
        minimum = skin?.naturalSize(form: formName) ?? AIMPSkinMainView.unskinnedSize
        naturalWidth = minimum.width
        let declared = skin?.index.sizing[formName ?? ""]
        edge = declared?.edge
        skinMaximum = declared?.maximum
        locksWidth = declared?.locksWidth ?? false
        locksHeight = declared?.locksHeight ?? false
        pagesLock = declared?.pagesLock ?? false
        takesHeight = skin?.startStretching[formName ?? ""] ?? true
        shownWidth = nil
        collapsedHeight = nil
        heldHeight = nil
        itemNames = edge == nil ? [] : skin.map { Self.names(of: formName, in: $0) } ?? []
        sizePicksPages = skin.map { skin in itemNames.contains(where: skin.index.pageFollowsWindowSize) } ?? false
        shownMeasured = nil
        maximizedSize = nil
        // The last skin's maximize and drag are not this one's: restoring from them gave it the
        // last skin's size, and kept it as its own.
        unmaximized = nil
        drag = nil
        fixedWidth = skin.flatMap { AIMPSkinRenderer.fixedWidth($0, form: formName, state: AIMPSkinState()) }
        if pagesLock { collapsedHeight = pagesHeight(fixed: fixedWidth) }
        // Read only where it opens: a fixed form, or a sized one with nothing saved. A form not yet open
        // has no live script state, so `AIMPSkinState()` is its state, as `fixedWidth`'s is above.
        let initial = edge == nil || saved == nil
            ? skin.flatMap { AIMPSkinRenderer.initialSize($0, form: formName, natural: minimum) } : nil
        // One the user cannot size opens there, and is measured from there (Soot's settings window).
        if edge == nil, let initial {
            minimum = initial
            naturalWidth = initial.width
        }
        // A fixed form keeps only what a script sized it to (the user cannot size it).
        scriptedSize = edge == nil ? saved.map { grown(minimum, to: $0) } : nil
        pageLimits = nil
        pageNames = edge == nil ? skin.map { Self.names(of: formName, in: $0) } ?? [] : itemNames
        pagesMeasured = nil
        turnedAt = nil
        canvas = edge == nil ? scriptedSize ?? minimum : saved.map { reclamped($0) } ?? initial.map(clamped) ?? minimum
    }

    /// A script set one side of the form (`AIMPSkinCommand.place`), in skin pixels: at least its
    /// natural size, at most the skin's `SizeMaximal` where it gives one, else `screen` (a skin is
    /// untrusted, and a canvas is a bitmap); a fixed form within the limits of the pages it shows
    /// (`pageLimits`). A fixed form keeps it through refits; a form the user
    /// sizes takes it as a drag's. A fixed form keeps the side set even when it is the size shown
    /// already; the other side's floor is left as it was. False when the canvas did not change.
    mutating func scripted(_ side: AIMPSkinFormSide, _ value: CGFloat, screen: CGSize) -> Bool {
        var size = canvas
        func limited(_ least: CGFloat, _ skinMost: CGFloat?, _ screenMost: CGFloat) -> CGFloat {
            min(max(value.rounded(), least), skinMost.flatMap { $0 > 0 ? max($0, least) : nil } ?? max(screenMost, least))
        }
        switch side {
        case .width: size.width = fixedWidth ?? (locksWidth ? minimum.width : limited(minimum.width, skinMaximum?.width, screen.width))
        case .height: size.height = collapsedHeight ?? (locksHeight ? minimum.height : limited(minimum.height, skinMaximum?.height, screen.height))
        case .left, .top: return false
        }
        if edge == nil {
            size = withinPages(size)
            var floor = scriptedSize ?? minimum
            if side == .width { floor.width = size.width } else { floor.height = size.height }
            scriptedSize = floor
        }
        guard size != canvas else { return false }
        canvas = size
        return true
    }

    /// `size` grown to at least `least` on each side.
    private func grown(_ least: CGSize, to size: CGSize) -> CGSize {
        CGSize(width: max(least.width, size.width), height: max(least.height, size.height))
    }

    /// `size` within the limits of the pages a fixed form shows (`pageLimits`), the least winning
    /// where the two cross; as it is before any page turned.
    private func withinPages(_ size: CGSize) -> CGSize {
        guard let (least, most) = pageLimits else { return size }
        return CGSize(width: max(least.width, min(size.width, most.width)), height: max(least.height, min(size.height, most.height)))
    }

    // MARK: - Refitting to what the skin's state shows

    /// What a refit measures of the skin, taken on the main thread (`refit`) and measured on the AIMP
    /// queue (`measure`): the layouts, picture decodes and text setting a measure costs never run on
    /// the main thread. `apply` then sizes the form by what was measured.
    struct Refit: Sendable {
        let skin: AIMPSkin
        let form: String?
        let state: AIMPSkinState
        /// What is measured: a form the user sizes, after a page turned or an item was shown or
        /// hidden; a fixed one, after either too.
        let kind: Kind

        enum Kind: Sendable {
            /// `measuresStartWidth`: the width its start pages draw at is still to be measured
            /// (`shownWidth` nil: no turn yet). `turned`: a page of the form turned, which keeps the size
            /// the user gave the window, not a docked form shown or hidden or a layout counter moved,
            /// which takes or gives back its room (`turn`).
            case pages(measuresStartWidth: Bool, turned: Bool)
            /// A form the user sizes, after an item was shown or hidden: whether anything it shows
            /// still takes its height.
            case collapse
            /// Grown from its natural size, `natural`.
            case shown(natural: CGSize)
            /// A fixed form after a page turned: grown from `natural` as `shown`, and the pages' limits.
            case turned(natural: CGSize)
        }
    }

    /// The names whose showing can move what the form `formName` of `skin` shows, each once: its
    /// items, the items a visibility link of theirs reads, and those of a form docked in a site of
    /// its (Bliss Compact Dark's playlist in its main window).
    private static func names(of formName: String?, in skin: AIMPSkin) -> [String] {
        var seen = Set<String>(), names: [String] = [], forms = Set<String>()
        func add(_ name: String?) {
            if let name, !name.isEmpty, seen.insert(name).inserted { names.append(name) }
        }
        func walk(_ item: AIMPSkinItem) {
            for child in item.items {
                add(child.name)
                child.gates.forEach { add($0.source) }
                if let name = child.name, let docked = skin.index.sites[name]?.form, forms.insert(docked).inserted,
                   let form = skin.index.form(docked) {
                    add(docked)
                    walk(form)
                }
                walk(child)
            }
        }
        if let form = skin.index.form(formName) { walk(form) }
        return names
    }

    /// What `measure` found.
    enum Measure: Sendable {
        /// A form the user sizes: its natural size on the pages `state` shows (nil: none), the width
        /// those pages draw at side by side, the width its start pages draw at (when asked), the
        /// width the view shown holds it to (nil: free), the height it is held to (`collapse`), the
        /// most those pages take (a `pagesLock` form takes it as its maximum), and whether a page turned
        /// (`Refit.Kind.pages`).
        case pages(natural: CGSize?, shownWidth: CGFloat, startWidth: CGFloat?, fixedWidth: CGFloat?, collapsed: CGFloat?, most: CGSize? = nil,
                   turned: Bool = false)
        /// A form the user sizes: the height it is held to while nothing it shows takes more (nil:
        /// none, the user's height).
        case collapse(CGFloat?)
        /// A fixed form: its size grown for the items shown (`AIMPSkinRenderer.fittedSize`).
        case shown(fitted: CGSize)
        /// A fixed form after a page turned: `shown`'s size, and the least and most the pages it shows
        /// take (`pageLimits`; no least for a form the skin does not measure).
        case turned(fitted: CGSize, least: CGSize?, most: CGSize)
        /// Nothing to size by: a form the skin does not have.
        case none
    }

    /// What to measure for the form `formName` of `skin` once `state` turned a page (`pages`) or
    /// showed or hid an item (`shown`): a form the user sizes takes a page turn (Bento's basic and
    /// advanced views) and an item of its own shown or hidden, which may leave nothing to take its
    /// height (RealPlayer 10's playlist key, `itemNames`); a fixed one takes an item shown anywhere
    /// (Cassette-3D's VU meter panel) and a page of its own turned (Flo 4K's Mode 2 page). Nil when
    /// neither applies.
    mutating func refit(_ skin: AIMPSkin?, form formName: String?, state: AIMPSkinState, pages: Bool, shown: Bool) -> Refit? {
        guard let skin else { return nil }
        let pagesNow = pageNames.map { state.script[$0].activePage }
        // The first measure finds a page turned only as the skin's kept pages left it (`AIMPSkinStore`,
        // restored before the window attaches, its load scripts after): measured as a turn from the
        // pages it opens on, as a live turn is: Flo 4K relaunched on its Mode 2 page opens at its
        // 272x100, not clipped to its bar's 24x22 (#1130).
        let turned = pagesMeasured.map { $0 != pagesNow } ?? pagesNow.contains { $0 != nil }
        if edge != nil {
            guard pages || shown else { return nil }
            let shownNow = itemNames.map { state.script[$0].visible }
            let firstLook = shownMeasured == nil
            defer { shownMeasured = shownNow }
            // An item a script moved in (`Parent :=`) may come from anywhere: every show is measured.
            guard pages || shownNow != shownMeasured || !state.script.parents.isEmpty else { return nil }
            // A pages-locked form's first look measures the page the runtime restored, not the default one
            // `load` read: a `.collapse` alone would be discarded for it (`apply`).
            let measuresPages = pages || (pagesLock && firstLook)
            // A turn an item shown is the first to see is left to the refit asked for the turn, which
            // measures it (a script's sizes, set as a measure lands, refit before what was asked meanwhile).
            if measuresPages || firstLook { pagesMeasured = pagesNow }
            return Refit(skin: skin, form: formName, state: state,
                         kind: measuresPages ? .pages(measuresStartWidth: shownWidth == nil, turned: turned) : .collapse)
        }
        // Looked at on every refit, whatever it was asked for: one asked for an item shown may be the
        // first to see a turn, which the refit asked for the turn would then find already measured.
        pagesMeasured = pagesNow
        guard turned || shown else { return nil }
        if turned { turnedAt = canvas }
        // Once turned, what shows next is measured within the limits of the pages then shown, not
        // those the turn measured (a docked playlist shown since).
        let limited = turned || pageLimits != nil
        return Refit(skin: skin, form: formName, state: state, kind: limited ? .turned(natural: minimum) : .shown(natural: minimum))
    }

    /// Measures `refit`, on whatever thread calls it: the AIMP queue's (`AIMPSkinFrameScheduler.measure`).
    nonisolated static func measure(_ refit: Refit) -> Measure {
        let skin = refit.skin
        switch refit.kind {
        // From its natural size as its scripts' item sizes lay it out (Soot's settings window).
        case .shown(let natural):
            let natural = AIMPSkinRenderer.scriptedNatural(skin, form: refit.form, natural: natural, state: refit.state)
            return .shown(fitted: AIMPSkinRenderer.fittedSize(skin, form: refit.form, natural: natural, state: refit.state))
        case .turned(let natural):
            // The least is the pages' own natural size, measured on them (Flo 4K's 272x100 `Main2`),
            // not the start pages' the form opened at.
            let natural = AIMPSkinRenderer.scriptedNatural(skin, form: refit.form, natural: natural, state: refit.state)
            return .turned(fitted: AIMPSkinRenderer.fittedSize(skin, form: refit.form, natural: natural, state: refit.state),
                           least: AIMPSkinRenderer.naturalSize(skin, form: refit.form, state: refit.state),
                           most: AIMPSkinRenderer.mostSize(skin, form: refit.form, state: refit.state))
        case .collapse:
            return .collapse(AIMPSkinRenderer.collapsedHeight(skin, form: refit.form, state: refit.state))
        case .pages(let measuresStartWidth, let turned):
            guard let form = skin.index.form(refit.form) else { return .none }
            // As wide as what the pages now shown measure, side by side (Bento's 359-px track info
            // page beside its 342-px deck, which declares no minimum of its own): not the least any
            // page of theirs might need (ClassicPro's 346-px view, though its bottom bar's 503-px page
            // is not shown).
            let shown = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: refit.state), form: refit.form).size(form).width
            let start = measuresStartWidth
                ? AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()), form: refit.form).size(form).width : nil
            return .pages(natural: AIMPSkinRenderer.naturalSize(skin, form: refit.form, state: refit.state), shownWidth: shown,
                          startWidth: start, fixedWidth: AIMPSkinRenderer.fixedWidth(skin, form: refit.form, state: refit.state),
                          collapsed: AIMPSkinRenderer.collapsedHeight(skin, form: refit.form, state: refit.state),
                          most: AIMPSkinRenderer.mostSize(skin, form: refit.form, state: refit.state), turned: turned)
        }
    }

    /// Sizes the form by `measure`. A fixed form takes the size grown for what is shown, and back (a
    /// form the user sizes is left); once a page has turned, it keeps the size it had then, within the
    /// limits of the pages it shows, a script's size taken down to their most: AIMP 5.40 turns Flo
    /// 4K's 3840-px bar to its Mode 2 page at 272x100, and back on the bar's page keeps 272x22 until
    /// its hover script widens it again. A form the user sizes, after a page turn: it keeps the size it
    /// has, grown to the new pages' least or held to a width they fix (`turn`); after a docked form or a
    /// layout counter moved its pages' width, it takes the new natural width, and its height follows the
    /// natural one, as it does on a page turn where nothing takes the height (`takesHeight`); after anything
    /// shown or hidden, it is held to the height measured while nothing it shows takes more (`collapse`).
    /// False when nothing changed.
    mutating func apply(_ measure: Measure) -> Bool {
        switch measure {
        case .none: return false
        case .shown(let measured):
            guard edge == nil else { return false }
            return fit(measured)
        case .turned(let measured, let least, let most):
            guard edge == nil else { return false }
            func atMost(_ size: CGSize) -> CGSize { CGSize(width: min(size.width, most.width), height: min(size.height, most.height)) }
            pageLimits = (least ?? .zero, most)
            scriptedSize = scriptedSize.map(atMost)
            return fit(measured, keeping: turnedAt.map(atMost))
        case .collapse(let collapsed):
            guard edge != nil, !pagesLock else { return false }
            return collapse(to: collapsed, from: canvas.height)
        case .pages(let natural, let shown, let start, let fixed, let collapsed, let most, let pageTurned):
            guard edge != nil else { return false }
            if pagesLock {
                // A page that locks the form takes it to its natural size, which it keeps when a page that
                // does not is shown again, as AIMP 5.40 does ZiX v3.6's equalizer window.
                skinMaximum = most.map { CGSize(width: $0.width.isFinite ? $0.width : 0, height: $0.height.isFinite ? $0.height : 0) }
                let turned = turn(natural: natural, shown: shown, start: start, fixed: fixed, pageTurned: pageTurned)
                let held = pagesHeight(fixed: fixed)
                let heldChanged = held != collapsedHeight
                collapsedHeight = held
                if heldChanged { canvas = held == nil ? maximizedSize ?? canvas : minimum }
                // Clamped once the new hold and maximum are both in place: `turn` clamped against the old ones,
                // and a changed maximum or a released hold can leave the canvas outside them.
                let fitted = reclamped(canvas)
                guard turned || heldChanged || fitted != canvas else { return false }
                canvas = fitted
                return true
            }
            let least = minimum.height
            let turned = turn(natural: natural, shown: shown, start: start, fixed: fixed, pageTurned: pageTurned)
            // The height to go back to moves with the turn's least height, as the window would
            // without the hold: a panel shown down it (Kantaris-Teyp's) adds its height, a docked
            // form closed (Bliss Compact Dark's playlist) gives back its site's.
            let moved = pageTurned && takesHeight ? 0 : minimum.height - least
            if let held = heldHeight { heldHeight = max(held + moved, minimum.height) }
            let collapsedNow = collapse(to: collapsed, from: canvas.height)
            return turned || collapsedNow
        }
    }

    /// The height a `pagesLock` form is held to: its natural height, while its width is held to `fixed` (a
    /// fixed width, the form a fixed-width view); nil while the width is free.
    private func pagesHeight(fixed: CGFloat?) -> CGFloat? { fixed == nil ? nil : minimum.height }

    /// A fixed form at `measured` (`AIMPSkinRenderer.fittedSize`), grown to a script's size and to
    /// the size `kept` through a page turn, within its pages' limits. True when the canvas changed.
    private mutating func fit(_ measured: CGSize, keeping kept: CGSize? = nil) -> Bool {
        let floor = [scriptedSize, kept].compactMap { $0 }.reduce(measured, grown)
        let fitted = withinPages(floor)
        guard fitted != canvas else { return false }
        canvas = fitted
        return true
    }

    /// The height letting go of a hold returns to: while maximized, the screen's; else the hold's own, if any.
    private var restoredHeight: CGFloat? { maximizedSize?.height ?? heldHeight }

    /// Holds the form at `height` while nothing it shows takes more, from a height `before`; nil
    /// gives back the height it had before it was held (AIMP 5.40 gives RealPlayer 10 back the 630 px
    /// the user sized it to). True when the hold changed.
    private mutating func collapse(to height: CGFloat?, from before: CGFloat) -> Bool {
        guard height != collapsedHeight else { return false }
        // Let go while maximized, it fills the screen again; else it goes back to the height before.
        let restore = height == nil ? restoredHeight : nil
        if height != nil, heldHeight == nil { heldHeight = before }
        if height == nil { heldHeight = nil }
        collapsedHeight = height
        // The new hold handed in, not read back from `collapsedHeight`: with the read, the installed
        // (-O) build left RealPlayer 10 at 452 px under its hidden playlist, every time, until a log
        // line was added here. The cause was not found; the tests, -O included, pass either way.
        let size = CGSize(width: canvas.width, height: height ?? restore ?? canvas.height)
        canvas = reclamped(size, held: height)
        return true
    }

    /// The pages' part of `apply`: true when it changed the size. A page turned (`pageTurned`) keeps the
    /// size the window has, as AIMP 5.40 does: Groover sized to 1200x900, 1300x700 or 1800x900 stays so on
    /// every page, at 1172 wide it grows to its equalizer page's 1182 and stays there on the next, and
    /// maximized it stays maximized and restores to the size it had. Bento goes to the 346 px its basic
    /// view fixes and grows from there to its other views' least, 483 and 701. A docked form or a panel
    /// shown or hidden sizes the window by its room; so does a page of a form with nothing to take the
    /// height (`takesHeight`): Kantaris-Teyp 2.1's track-info bar takes its window from 383 to 561, and back.
    private mutating func turn(natural: CGSize?, shown: CGFloat, start: CGFloat?, fixed: CGFloat?, pageTurned: Bool) -> Bool {
        guard var natural else { return false }
        // A turn that leaves the width drawn as it was (a visualization's mode, a panel's page of
        // the same size) leaves the window as the user sized it.
        let before = shownWidth ?? start ?? shown
        shownWidth = shown
        // A panel shown or hidden down the window moves its least height: the window grows by it, or
        // gives it back.
        let grown = natural.height - minimum.height
        let widthMoved = (shown != before && !sizePicksPages) || fixed != fixedWidth
        // A turn that moves only the natural width (A4's third layout to its fourth, 775 to 928 px)
        // takes it too.
        let widthChanged = natural.width != naturalWidth
        guard widthMoved || grown != 0 || widthChanged else { return false }
        naturalWidth = natural.width
        // Only a turn that moves the pages' width takes it as the least width. Otherwise the natural
        // width stands: A4's pages measure 69 px side by side, and taking that held its deck to 276
        // px (four times it) once its playlist key hid the playlist, too narrow to show the key again.
        if widthMoved, shown > 0 { natural.width = shown }
        let freed = fixedWidth != nil && fixed == nil
        // A page that fixes its width takes the form out of maximized, at the size it had before.
        if fixed != nil, fixed != fixedWidth, let restored = endMaximized() { canvas = restored }
        minimum = natural
        fixedWidth = fixed
        // The size the user gave it: maximized, the one it restores to. A change that moves only the
        // least height keeps its width.
        let had = unmaximized ?? canvas
        let size = CGSize(width: widthMoved && !pageTurned ? natural.width : had.width,
                          height: max(had.height + (pageTurned && takesHeight ? 0 : grown), natural.height))
        guard let maximizedSize else {
            canvas = reclamped(size)
            return true
        }
        // It still fills the screen, and does so again once a page lets go of its width.
        unmaximized = reclamped(size, held: nil)
        canvas = reclamped(CGSize(width: freed ? maximizedSize.width : canvas.width, height: canvas.height))
        return true
    }

    /// Leaves maximized: the size it had before, nil when it was not. Held since, it lets go to the
    /// height it had before it was maximized, not the screen's.
    private mutating func endMaximized() -> CGSize? {
        guard let restored = unmaximized else { return nil }
        unmaximized = nil
        maximizedSize = nil
        unmaximizedTopLeft = nil
        if heldHeight != nil { heldHeight = restored.height }
        return restored
    }

    /// A sizing drag's step: the window takes the size the user gives it, and is not maximized any more. A page
    /// turned after it keeps that size, and maximizing fills the screen again.
    mutating func resized(to size: CGSize) {
        _ = endMaximized()
        canvas = size
    }

    /// The largest the form grows: the skin's `SizeMaximal` where it gives one (Gilly's `VIS`,
    /// 600×500), else four times the natural size; a side it locks, the natural one; a height it is
    /// held to (`collapse`), that. Never less than the natural size, but for a held height.
    var maximum: CGSize { maximum(held: collapsedHeight) }

    /// `maximum` with the held height given, the four times no less than `reached`.
    private func maximum(held: CGFloat?, reached: CGSize = .zero) -> CGSize {
        func side(_ least: CGFloat, _ skin: CGFloat?, _ reached: CGFloat, locked: Bool) -> CGFloat {
            locked ? least : skin.flatMap { $0 > 0 ? max($0, least) : nil } ?? max(least * 4, reached)
        }
        return CGSize(width: side(minimum.width, skinMaximum?.width, reached.width, locked: locksWidth),
                      height: held ?? side(minimum.height, skinMaximum?.height, reached.height, locked: locksHeight))
    }

    /// At least the natural size, at most `maximum`; a held height (`collapse`), that.
    func clamped(_ size: CGSize) -> CGSize { clamped(size, held: collapsedHeight, reached: .zero) }

    /// `clamped` for a size the window already has or had: the four times its natural size is ours, not the
    /// skin's, and moves with the page shown, so it takes no such size down.
    private func reclamped(_ size: CGSize) -> CGSize { reclamped(size, held: collapsedHeight) }

    /// `reclamped` with the held height given.
    private func reclamped(_ size: CGSize, held: CGFloat?) -> CGSize { clamped(size, held: held, reached: size) }

    private func clamped(_ size: CGSize, held: CGFloat?, reached: CGSize) -> CGSize {
        let most = maximum(held: held, reached: reached)
        return CGSize(width: fixedWidth ?? min(max(size.width, minimum.width), most.width).rounded(),
                      height: held ?? min(max(size.height, minimum.height), most.height).rounded())
    }

    /// Whether a drag sizes the form's height: a form the user sizes, whose skin does not lock its
    /// height and that is not held to one (`collapse`).
    var sizesHeight: Bool { edge != nil && !locksHeight && collapsedHeight == nil }

    /// `size` as the next load starts the form at: a held height (`collapse`) is not the user's, the
    /// height it had before is.
    func kept(_ size: CGSize) -> CGSize {
        heldHeight.map { CGSize(width: size.width, height: $0) } ?? size
    }

    /// The edges a press at `point` sizes, for a form the user may size. `visible` is the skin's visible
    /// area in view points; the band runs `edge` deep inside its right and bottom edges and as far out
    /// over the skin's soft shadow, so a press on the shadow sizes too. `scale` view points per skin pixel.
    func edges(at point: NSPoint, visible: NSRect, scale: CGFloat) -> (right: Bool, bottom: Bool)? {
        guard let edge = edge.map({ $0 * scale }), visible.insetBy(dx: -edge, dy: -edge).contains(point) else { return nil }
        let right = fixedWidth == nil && !locksWidth && point.x >= visible.maxX - edge
        let bottom = sizesHeight && point.y >= visible.maxY - edge
        return right || bottom ? (right, bottom) : nil
    }

    /// The canvas the sizing drag asks for with the pointer at `pointer` (screen points): grown
    /// from the top-left corner, clamped; nil while no drag is under way or it asks for no change.
    /// An edge the drag does not move keeps its size, and one it moves may stay as large as it
    /// started (a maximized form, past `maximum`).
    func dragged(to pointer: NSPoint, scale: CGFloat) -> CGSize? {
        guard let drag else { return nil }
        func limited(_ value: CGFloat, least: CGFloat, most: CGFloat, from start: CGFloat) -> CGFloat {
            min(max(value, least), max(most, start)).rounded()
        }
        let most = maximum
        var size = drag.size
        if drag.right {
            size.width = limited(size.width + (pointer.x - drag.start.x) / scale, least: minimum.width, most: most.width, from: drag.size.width)
        }
        if drag.bottom {
            size.height = limited(size.height - (pointer.y - drag.start.y) / scale, least: minimum.height, most: most.height, from: drag.size.height)
        }
        if let fixedWidth { size.width = fixedWidth }
        // A drag that does not move the bottom edge keeps the height the form has now: a hold that
        // lands or is let go mid-drag (a script's timer hides or shows the client) is kept.
        if !drag.bottom { size.height = canvas.height }
        if let collapsedHeight { size.height = collapsedHeight }
        return size == canvas ? nil : size
    }

    /// Fills `screen` (a visible frame, points) at `scale` from its top-left corner, or goes back to
    /// the size and place before, as a window maximized and restored does. `topLeft` is where the
    /// window's top-left corner is now; returns where it goes.
    mutating func toggleMaximized(screen: CGRect, scale: CGFloat, from topLeft: NSPoint) -> NSPoint {
        let before = unmaximizedTopLeft ?? topLeft
        if let restored = endMaximized() {
            canvas = reclamped(restored)
            return before
        }
        // Held as it is maximized: restored, the user's height, which the hold keeps until let go.
        unmaximized = CGSize(width: canvas.width, height: heldHeight ?? canvas.height)
        unmaximizedTopLeft = topLeft
        // A side the skin locks keeps its natural size, as `maximum` gives it, whatever the screen is.
        let filled = locksHeight ? minimum.height : max(minimum.height, (screen.height / scale).rounded(.down))
        let width = locksWidth ? minimum.width : max(minimum.width, (screen.width / scale).rounded(.down))
        maximizedSize = CGSize(width: width, height: filled)
        canvas = CGSize(width: fixedWidth ?? width, height: collapsedHeight ?? filled)
        // A form the skin bounds fills the screen only as far as the skin lets it grow.
        if skinMaximum != nil { canvas = clamped(canvas) }
        return NSPoint(x: screen.minX, y: screen.maxY)
    }
}
