import CoreGraphics
import Foundation

/// How big a form is drawn: the size its window opens at (`naturalSize`, measured as the skin loads),
/// grown to hold what it shows (`fittedSize`), the width the view it shows holds it to
/// (`fixedWidth`), and a window the user sizes' first size (`initialSize`). `frame` draws at
/// whatever size the window settles on.
extension AIMPSkinRenderer {
    /// The size a form is drawn at when nothing else decides it: the first texture down the item
    /// tree that is a picture rather than a tile (`AIMPSkinPolicy.pictureSide`), plus the margins of
    /// the items around it and the tile strips docked beside them (Gilly's `VIS` frame); else the
    /// largest `SizeMinimal` met on the way. A window whose every item
    /// starts hidden is measured by what it shows once they show (K-2's open glass lid, shown while
    /// the lid is up).
    /// `state` turns tabbed groups to other pages than their start ones (Bento's advanced view).
    static func naturalSize(_ skin: AIMPSkin, item rootName: String? = nil, form formName: String? = nil,
                            state: AIMPSkinState = .init()) -> CGSize? {
        guard let form = skin.index.form(formName) else { return nil }
        // An item the form does not have has no size, as `frame` draws none for it.
        if let rootName, form.item(named: rootName) == nil { return nil }
        let root = rootName.flatMap(form.item(named:)) ?? form
        let flow = AIMPSkinDataflow(skin: skin, host: .init(), state: state)
        let docking = AIMPSkinLayout(flow: flow, form: formName)
        let measure = NaturalSize(skin: skin, layout: docking)
        var search = measure.search(root, revealing: false)
        let revealed = search.measured == nil
        if revealed {
            let revealed = measure.search(root, revealing: true)
            search.meet(revealed)
            search.size = revealed.size
        }
        // A main form the user sizes with no picture to go by (its parts flat fills) opens at the
        // least its docked parts allow: Unsquareable's six cover sizes side by side are not its
        // width. One with a picture keeps it (Pulsar's 1040-px arm).
        if rootName == nil, formName == nil, !search.pictured, skin.index.mainFormSizing != nil {
            // By the pages it shows; where those measure too little before its scripts run
            // (IpplePlay's), by every page, as all its pages could show.
            let everyPage = AIMPSkinLayout(flow: docking.flow, leastPages: .every)
            for docked in [docking.leastWindowSize(root), everyPage.leastWindowSize(root)]
            where docked.width >= AIMPSkinPolicy.leastWindowSide && docked.height >= AIMPSkinPolicy.leastWindowSide { return docked }
        }
        // No picture and no minimum: the first bar the window is drawn on sizes it (AimpModern's
        // 596x25 Mini Player, which opened at the unskinned 360x96, its art stretched down it, #1157).
        if search.measured == nil {
            search = measure.search(root, revealing: false, takesBars: true)
            if search.measured == nil { search = measure.search(root, revealing: true, takesBars: true) }
        }
        guard var size = search.measured else { return nil }
        // The main form opens at what its parts add up to as docked (`AIMPSkinLayout.openingSize`):
        // AIMP 5.40 opens UrbanStyle at 628×665, its side panel beside its deck, where its 210-px
        // first picture opened it a strip. Parts adding up to less than a window (W8 Dark's flat
        // fills) leave it at its first picture.
        // Nor one whose pictures show only as hidden parts would (`revealing`): its parts as shown
        // add up to less than it opens at.
        if rootName == nil, formName == nil, !revealed {
            let opening = docking.openingSize(root)
            if opening.width >= AIMPSkinPolicy.leastWindowSide, opening.height >= AIMPSkinPolicy.leastWindowSide { size = opening }
        }
        // A window is no smaller than its docked bars' minimums allow (Kenwood KX-800's playlist
        // window: 488-px bars around a 172-px tab column; RealPlayer 11's all-in-one main form: a
        // 360-px playlist between its menu bar and its 88-px transport panel).
        guard rootName == nil else { return size }
        let docked = AIMPSkinLayout(flow: docking.flow, form: formName).leastWindowSize(root)
        let pictured = size.width
        size = CGSize(width: max(size.width, docked.width), height: max(size.height, docked.height))
        // A Mini Player is no bigger than the page it shows adds up to, whatever its other pages or its first
        // picture: AIMP 5.40 opens GrooveM2's 450 wide (its bar page is 512), Mareala4's 342 (picture 571), W10's
        // 302 (446) and Magmatic 2's 513 (741) (#1303).
        if docking.leastPages == .shown {
            let opening = docking.openingSize(root)
            size = CGSize(width: min(size.width, max(opening.width, docked.width)), height: min(size.height, max(opening.height, docked.height)))
        }
        // A main form the user sizes with no picture, too thin for its least to decide it above, opens
        // at what its parts add up to as docked: AIMP 5.40 opens Euphoria Lux Compact's 47-px bar 1096
        // wide, its running line at the width its controls take.
        if formName == nil, !search.pictured, skin.index.mainFormSizing != nil {
            let opening = docking.openingSize(root)
            size = CGSize(width: max(size.width, opening.width), height: max(size.height, opening.height))
        }
        // A start page the user cannot size across, as wide as the window's picture, holds the window
        // to that width, whatever its other pages need (Bento's 346-px basic view; its wider advanced
        // views come with their own size). One narrower is a part beside others (Akai GX-F90's deck).
        if formName == nil, let width = fixedWidth(of: root, holdsWindow: false, docking: docking), width >= pictured { size.width = width }
        let ceiling = max(AIMPSkinPolicy.listGrowthCeiling, size.height * AIMPSkinPolicy.listGrowthFactor)
        guard let formName else {
            return grown(size, form: nil, flow: docking.flow, ceiling: ceiling) { mainFormShortfall($0, skin: skin) }
        }
        // A playlist or library window leaves its list room for some rows (TASCAM CD-RW750's
        // playlist under its cover-art panel), its parts sized by their pictures alone: laid out
        // empty, it grows by what the list lacks. On the pages `state` shows, as it was measured.
        let lists = [AIMPSkinList.playlist.rawValue, AIMPSkinList.libraryTable.rawValue]
        var natural = grown(size, form: formName, flow: docking.flow, ceiling: ceiling) { listShortfall($0, names: lists) }
        // One the user cannot size has no other way to show the keys under its bottom edge: it opens taller
        // where the page takes the room, and so shows them.
        func keysCut(_ size: CGSize) -> CGFloat {
            guard Int(size.width) > 0, Int(size.height) > 0 else { return 0 }
            let measuring = AIMPSkinLayout(flow: docking.flow, form: formName)
            measuring.keysOutlive = true
            return measuring.tree(size: size, form: formName).map { keyShortfall($0.root) } ?? 0
        }
        if skin.index.sizing[formName] == nil {
            let cut = keysCut(natural)
            let taller = CGSize(width: natural.width, height: natural.height + cut)
            if taller != natural, taller.height <= ceiling, keysCut(taller) == 0 { natural = taller }
        }
        return placedSize(skin, form: formName, natural: natural, docking: docking)
    }

    /// How far a main form's docked parts fall short of what it needs: each dock site its `SizeMinimal`
    /// past what it shows (`site`), and the playlist's room for some rows where the main form holds the
    /// list itself, not one in a site (`listKeepsRoom`), the larger of the two.
    /// A main form gives each form docked in it at least its site's `SizeMinimal`, as AIMP holds
    /// the window to it: Trident 3's 299-px playlist site under its 242-px deck, which the deck
    /// and the site's minimum alone (260 px) left an 18-px strip of. A list the main form holds
    /// itself gets room for some rows, as a playlist window's does (Bento's all-in-one view).
    private static func mainFormShortfall(_ tree: AIMPSkinLayout.Tree, skin: AIMPSkin) -> CGFloat {
        let offers = tree.offers
        let sites = skin.index.sites.keys.compactMap { name -> CGFloat? in
            guard let rect = offers.namedRects[name], case .item(let site)? = skin.index.byName[name],
                  let minimal = site.layout.sizeMinimal else { return nil }
            return minimal.height - rect.height
        }.max() ?? 0
        // Only a list the main form holds itself: one in a form docked in a site gets the
        // site's `SizeMinimal` and no more, as AIMP opens it (Euphoria Lux's 100-px
        // playlist in its 216-px site, Kriterya's, W8 Vanilla's).
        // Not in every format (`AIMPSkinDialect.listKeepsRoom`).
        guard skin.index.dialect.listKeepsRoom else { return sites }
        let siteRects = skin.index.sites.keys.compactMap { offers.namedRects[$0] }
        let list = offers.targets.first { target in
            target.name == AIMPSkinList.playlist.rawValue && !siteRects.contains { $0.contains(target.rect) }
        }.map { AIMPSkinPolicy.listRoom - $0.rect.height } ?? 0
        return max(sites, list)
    }

    /// The room a playlist or library list (`names`) leaves for some rows: the list room less the
    /// height it is laid out at, nil-free (0 where no such list is shown).
    private static func listShortfall(_ tree: AIMPSkinLayout.Tree, names: [String]) -> CGFloat {
        tree.offers.targets.first { names.contains($0.name) }.map { AIMPSkinPolicy.listRoom - $0.rect.height } ?? 0
    }

    /// How far the lowest key of `placed` and the items in it reaches under its item's bottom edge, with the room
    /// the skin saved under it: a key hung from the top of a page saved taller than the window opens. AIMP 5.40
    /// opens GrooveM2's settings window 224 px tall, without the three check boxes at the foot of its 300-px page,
    /// and lets the user drag it taller; NullPlayer's window keeps its size, so it opens with them (#1303).
    private static func keyShortfall(_ placed: AIMPSkinLayout.Item) -> CGFloat {
        // A scroll view's keys scroll with its content, so only the items it holds can reach under it.
        guard placed.visible == nil else { return placed.items.map(keyShortfall).max() ?? 0 }
        let own = placed.controls.compactMap { control -> CGFloat? in
            guard !control.targets.isEmpty, let info = control.control.placement, info.margins.count == 4, info.margins[3] >= 0,
                  AIMPPlacement.anchoring(info.anchors)?.y == .low, control.rect.maxY > placed.rect.maxY else { return nil }
            return control.rect.maxY + CGFloat(info.margins[3]) - placed.rect.maxY
        }
        return (own + placed.items.map(keyShortfall)).max() ?? 0
    }

    /// The size form `formName`, when `Schema.xml` opens its window beside the deck (`Placement` left
    /// or right), opens at: `natural`, as tall as the deck's natural size, on the same pages, less the
    /// placement's top and bottom margins, where its layout takes the height
    /// (`AIMPSkinLayout.stretchesDown`). AIMP 5.40 opens MMD3 Rainbow's colour themes at 215x194
    /// beside its 216-px deck (margins 14,22,14,0), a 169-px picture over an empty client; synthetic
    /// forms beside Arctur's 281-px deck open 270 tall at a top margin of 11 and 241 at 40, whatever
    /// the client holds. One whose items keep their height keeps it: EuphoriaLux2's 174-px equalizer
    /// beside its 406-px deck. So does an AIMP 3.0 skin's (`AIMPSkinDialect.placedFormsTakeDeckHeight`).
    /// A form above or below takes the deck's width the same way (a synthetic form below Arctur's
    /// 874-px deck, 846 wide): not done, no corpus skin seen to need it (`tasks/AIMP_TASKS.md` row 121).
    private static func placedSize(_ skin: AIMPSkin, form formName: String, natural: CGSize, docking: AIMPSkinLayout) -> CGSize {
        guard let companion = skin.companions.first(where: { $0.name == formName }), companion.opensBesideDeck,
              let placement = companion.declaredPlacement,
              skin.index.dialect.placedFormsTakeDeckHeight,
              let form = skin.index.form(formName),
              docking.stretchesDown(form, excludes: { $0.fixedHeight || ($0.sizeMaximal?.height ?? 0) > 0 }),
              let deck = naturalSize(skin, state: docking.flow.state) else { return natural }
        let margins = CGFloat((placement.margins?.top ?? 0) + (placement.margins?.bottom ?? 0))
        return CGSize(width: natural.width, height: max(natural.height, deck.height - margins))
    }

    /// A fixed form's `natural` size once scripts set its items' sizes or margins (`AIMPSkinState.Script.layouts`):
    /// its least size as they lay it out (`AIMPSkinLayout.leastWindowSize`), a side the form opened at its
    /// least taking the new least either way, any other side growing to it. AIMP 5.40 shows Soot's
    /// settings window 727 px wide once `SetCustomLabelsDelayed` has sized its two rows of settings
    /// to their captions (a window it opens at the least of its panes: 746 px as written); Flo 4K's
    /// slip (a 3816-px panel beside a 24-px bar, in the 3840-px window its script sized) fits it as
    /// it is. `natural` as it is when no item of the form was set.
    static func scriptedNatural(_ skin: AIMPSkin, form formName: String? = nil, natural: CGSize, state: AIMPSkinState) -> CGSize {
        guard let form = skin.index.form(formName),
              state.script.layouts.keys.contains(where: { form.item(named: $0) != nil }) else { return natural }
        let opened = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()), form: formName).leastWindowSize(form)
        let least = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state), form: formName).leastWindowSize(form)
        func side(_ natural: CGFloat, opened: CGFloat, least: CGFloat) -> CGFloat {
            natural == opened ? max(least, 1) : max(natural, least)
        }
        return CGSize(width: side(natural.width, opened: opened.width, least: least.width),
                      height: side(natural.height, opened: opened.height, least: least.height))
    }

    /// The most a form's window takes on the pages `state` shows (a side `.infinity`: unbounded):
    /// each shown item's `Size`, else its `SizeMaximal` (as a script set it), a side 0 unbounded, and
    /// no more than what it holds lets it take (`AIMPSkinAlignment.most`), its `AlignmentMargins`
    /// around. AIMP 5.40 turns Flo 4K's 3840-px bar to its Mode 2 page, `Main2` (`SizeMaximal`
    /// 272,100), at 272x100, its top-left kept; back on the bar's page (`Main1`, at most 22 tall
    /// beside an empty panel), 22 tall (`AIMPSkinSizing.apply`).
    static func mostSize(_ skin: AIMPSkin, form formName: String? = nil, state: AIMPSkinState) -> CGSize {
        let unbounded = CGSize(width: CGFloat.infinity, height: .infinity)
        guard let form = skin.index.form(formName) else { return unbounded }
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state), form: formName)
        func most(_ item: AIMPSkinItem, depth: Int) -> CGSize {
            let written = layout.layout(of: item)
            func side(_ size: CGFloat?, _ maximal: CGFloat?) -> CGFloat {
                [size, maximal].lazy.compactMap { $0 }.first { $0 > 0 } ?? .infinity
            }
            let own = CGSize(width: side(written.size?.width, written.sizeMaximal?.width),
                             height: side(written.size?.height, written.sizeMaximal?.height))
            // A scroll view, whatever its content could grow to, as tall as what it scrolls (or its minimum),
            // empty or not.
            if item.isScrollView {
                return CGSize(width: own.width, height: min(own.height, max(layout.scrolledHeight(item), written.sizeMinimal?.height ?? 0)))
            }
            // Eight levels down the measure stops, as `AIMPSkinLayout`'s does: a script may have moved
            // an item into its own child.
            let children = depth < 8 ? layout.shownItems(of: item) : []
            guard !children.isEmpty else { return own }
            let held = AIMPSkinAlignment.most(children.map { child in
                let laid = layout.layout(of: child)
                var size = most(child, depth: depth + 1)
                guard !item.isTabbedGroup else { return (.client, laid.slot(size)) }
                // A docked bar or panel takes the room it has across its dock and no more; one with
                // none there is left to fill the item (`AIMPSkinLayout.layout`).
                let docked = layout.size(child)
                switch laid.room {
                case .down where docked.height > 0: size.height = min(size.height, docked.height)
                case .across where docked.width > 0: size.width = min(size.width, docked.width)
                default: break
                }
                return (laid.dock, laid.slot(size))
            }, row: item.layout.isRow)
            return CGSize(width: min(own.width, held.width), height: min(own.height, held.height))
        }
        return most(form, depth: 0)
    }

    /// The width the view `state` shows holds the window to: a page that says `AllowResizeByWidth`
    /// False and is the window's whole width (Bento's basic view); nil when the user may size it.
    static func fixedWidth(_ skin: AIMPSkin, form formName: String? = nil, state: AIMPSkinState) -> CGFloat? {
        guard let form = skin.index.form(formName) else { return nil }
        // In a format whose windows keep their width, all of it (`AIMPSkinDialect.windowWidthFixed`).
        if skin.index.dialect.windowWidthFixed { return skin.naturalSize(form: formName)?.width }
        let docking = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state), form: formName)
        return fixedWidth(of: form, holdsWindow: true, docking: docking)
    }

    /// The height a form the user sizes is held to while what `state` shows leaves nothing to take
    /// more (`AIMPSkinLayout.stretchesDown`): the height of what it shows. AIMP 5.40 sizes RealPlayer
    /// 10's window (700x480 there, or one the user made 630 tall) to 700x118 when its playlist key hides
    /// `LCon`, its caption over its transport bar, and takes no height drag until it shows again.
    /// Nil while something takes the height, and for a form with nothing to take it as it starts,
    /// which AIMP is not seen to hold. What `AutoHide` hid, and what its bindings hide with it, still
    /// takes the height: it hides for want of the room the window's size gives it, and held to what
    /// is left the window would keep it hidden. AIMP 5.40 relaunches Arc and G.O.A.T. on their saved
    /// equalizer page at full height (790x480, 630x496), where `Eq3`'s `AutoHide` hides the client
    /// bound to it, `Eq2` (#1130); held, both stood 75 px tall. What it shows (a client bound to
    /// `NOT` its `Visibility`) takes the height too: held only when neither takes it.
    static func collapsedHeight(_ skin: AIMPSkin, form formName: String? = nil, state: AIMPSkinState) -> CGFloat? {
        guard let form = skin.index.form(formName) else { return nil }
        let now = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state), form: formName)
        var unhidden = state
        unhidden.script.autoHidden = []
        guard !now.stretchesDown(form),
              !AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: unhidden), form: formName).stretchesDown(form),
              skin.startStretching[formName ?? ""]
                ?? AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()), form: formName).stretchesDown(form) else { return nil }
        let height = now.size(form).height.rounded(.up)
        return height >= AIMPSkinPolicy.leastWindowSide ? height : nil
    }

    /// The width `item`'s shown content holds the window to, with the side `AlignmentMargins` of
    /// each level it passes through; nil when none holds it. `holdsWindow`: `item` is the window's
    /// whole layout, the form or an item that only wraps it (AIMP 3.0's form, whose `Main` deck sits
    /// under one).
    private static func fixedWidth(of item: AIMPSkinItem, holdsWindow: Bool, docking: AIMPSkinLayout) -> CGFloat? {
        let index = docking.flow.skin.index
        func measured(_ item: AIMPSkinItem) -> CGFloat? {
            let width = docking.size(item).width
            return width > 0 ? docking.layout(of: item).slotWidth(width) : nil
        }
        // A page that says `AllowResizeByWidth` False (Bento's basic view).
        if item.layout.fixedWidth, let name = item.name, index.tabOf[name] != nil { return measured(item) }
        // Not into what is hidden, which takes no room in the window.
        let children = (item.isTabbedGroup
            ? item.items.filter { $0.name.flatMap { index.tabOf[$0]?.index } == docking.flow.activePage(item.name ?? "") }
            : item.items).filter { docking.flow.isShown($0) }
        // Side panels shown: any, a script's showing one saved hidden too.
        let besidePanels = children.contains { docking.layout(of: $0).room == .across }
        // A top item that spans the window and says `AllowResizeByWidth` False holds it to its width:
        // AIMP 5.40 keeps Euphoria Lux's deck (`Main`) at 380 px however its edge is dragged, and
        // Aurorae's 396-px deck under AIMP 3.0's wrapper, where NullPlayer stretched them. In a row
        // a client shares the width; a top or bottom item still spans it, as does one with no
        // `Alignment`, which runs down from the top whatever the direction (Dark v1.7's `Main` deck
        // over its `laClient` playlist site). Bars dock before side panels and span them, so a
        // fixed bar holds the window beside them too: AIMP 5.40 keeps Olimp 004's playlist at its
        // 398-px top deck, over its side bars, however its edge is dragged (Электроника МП-204's
        // at 487); a client between the panels is only the middle.
        if holdsWindow, !item.isTabbedGroup, let deck = children.first(where: {
            $0.layout.fixedWidth && (docking.layout(of: $0).room == .down || (!besidePanels && !item.layout.isRow))
        }), let width = measured(deck) {
            return docking.layout(of: item).slotWidth(width)
        }
        // Beside side panels the page is the middle of the window, not its width (Web Player's face
        // between its volume and menu panels).
        if besidePanels { return nil }
        // Down an item that only wraps the rest, the window still; a tabbed group's page is one view.
        func wraps(_ child: AIMPSkinItem) -> Bool {
            holdsWindow && !item.isTabbedGroup && children.count == 1 && child.texture == nil
                && (docking.layout(of: child).dock == nil || docking.layout(of: child).dock == .client)
        }
        return children.lazy.compactMap { fixedWidth(of: $0, holdsWindow: wraps($0), docking: docking) }.first
            .map(docking.layout(of: item).slotWidth)
    }

    /// A fixed form's size once items that start hidden have been shown: `natural`, grown to the
    /// height its top items take when laid out with them. AIMP fits such a window to what it holds,
    /// so Cassette-3D's VU meter panel (206 px, overlapping by 36) stacks over the 440-px cassette
    /// in a 610-px window instead of pushing the cassette out of a 440-px one. A form the user sizes
    /// keeps `natural`, as does one with nothing hidden shown or with room already (Denon Classic
    /// Style's units, measured into its frame). A fixed main form first gives back or takes its dock
    /// sites' width (`docked`).
    static func fittedSize(_ skin: AIMPSkin, form formName: String? = nil, natural: CGSize, state: AIMPSkinState) -> CGSize {
        guard skin.index.sizing[formName ?? ""] == nil, let form = skin.index.form(formName) else { return natural }
        let natural = formName == nil ? docked(natural, skin: skin, form: form, state: state) : natural
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        // An item it gives up its room for, hidden: the window loses its height, as AIMP 5.40 shrinks
        // Crysis 2 Nanosuite's deck to 415x288 when its playlist key hides its docked playlist.
        // The height given back is the item's shown height as the skin starts (`.init()`, where the
        // window's `natural` size was measured too), not as `state` shows it: kept as measured, since a
        // change here moves the window's height.
        if let hidden = skin.index.collapsibleItems.first(where: { form.item(named: $0) != nil && flow.value($0, "Visibility") == 0 }),
           let shown = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: .init()), form: formName)
               .tree(size: natural, form: formName)?.offers.namedRects[hidden] {
            return CGSize(width: natural.width, height: max(1, natural.height - shown.height))
        }
        guard skin.index.hiddenItems.contains(where: { form.item(named: $0) != nil && flow.value($0, "Visibility") != 0 }),
              let tree = AIMPSkinLayout(flow: flow, form: formName).tree(size: natural, form: formName) else { return natural }
        let rects = tree.offers.namedRects
        let bottom = form.items.compactMap { $0.name.flatMap { rects[$0] }?.maxY }.max() ?? 0
        return CGSize(width: natural.width, height: min(max(natural.height, bottom.rounded(.up)), natural.height * 4))
    }

    /// A fixed main form's `natural` width, giving back or taking the room its dock sites take as
    /// `state` shows, hides, docks or undocks their forms (by a script, a key's binding or a menu):
    /// what the form lays out at (`AIMPSkinLayout.size`, where a site holding no form takes none),
    /// less what it lays out at with only those sites as they started. AIMP 5.40 opens Himera at
    /// 1261x700 with its playlist docked beside the deck and narrows it to 907x700 when its playlist
    /// key hides it. Only the width: a site above or below the deck keeps its height until AIMP is
    /// seen to give it back; AIMP 3.0's playlist site gives its height back by `collapsibleItems`.
    /// Measured only while a site's form is not as it started.
    private static func docked(_ natural: CGSize, skin: AIMPSkin, form: AIMPSkinItem, state: AIMPSkinState) -> CGSize {
        let start = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        let now = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
        let changed = skin.index.siteOf.filter { form, site in
            !skin.index.collapsibleItems.contains(site)
                && (now.isVisible(form) != start.isVisible(form) || now.isDocked(form) != start.isDocked(form))
        }.keys
        guard !changed.isEmpty else { return natural }
        var before = state
        for name in changed {
            before.script[name].visible = start.isVisible(name)
            before.script[name].docked = start.isDocked(name)
        }
        let width = AIMPSkinLayout(flow: now).size(form).width
            - AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: before)).size(form).width
        return CGSize(width: max(1, natural.width + width), height: natural.height)
    }

    /// `size` grown down, in a few steps (as panels may take the first growth) and no taller than
    /// `ceiling`, by what `shortfall` finds the form laid out at it lacks; a pixel short is left, a
    /// rounded share.
    private static func grown(_ size: CGSize, form formName: String?, flow: AIMPSkinDataflow, ceiling: CGFloat,
                              shortfall: (AIMPSkinLayout.Tree) -> CGFloat) -> CGSize {
        var size = size
        for _ in 0..<AIMPSkinPolicy.listGrowthSteps {
            guard Int(size.width) > 0, Int(size.height) > 0,
                  let tree = AIMPSkinLayout(flow: flow, form: formName).tree(size: size, form: formName) else { break }
            let lack = shortfall(tree)
            guard lack > 1 else { break }
            size.height = min(ceiling, size.height + lack)
        }
        return size
    }

    /// The search `naturalSize` makes down a form's item tree, as it was saved: before anything has
    /// run, each tabbed group on its start page (`AIMPSkinIndex.initialPages`).
    private struct NaturalSize {
        let skin: AIMPSkin
        /// The form laid out as it was saved: the page each tabbed group shows, and how big the strips
        /// docked around a picture are.
        let layout: AIMPSkinLayout
        /// Each search made, by item and what it inherits: a tree of side-by-side parts under items
        /// with minimums is searched once per item, not again at every level that passes a floor.
        private let searches = Searches()

        private final class Searches {
            struct Key: Hashable {
                let item: ObjectIdentifier
                let revealing: Bool
                let takesBars: Bool
                let top: Bool
                let inset: [CGFloat]
                let floor: [CGFloat]
            }

            var found: [Key: Found] = [:]
        }

        init(skin: AIMPSkin, layout: AIMPSkinLayout) {
            (self.skin, self.layout) = (skin, layout)
        }

        /// What a search found: the size, when it met a picture (or a row of parts beside each
        /// other); the largest `SizeMinimal` (with the margins around it) met on the way, the first
        /// of an area winning; and whether it met a picture.
        struct Found {
            var size: CGSize?
            var largest = CGSize.zero
            var pictured = false

            /// The size found, else the largest minimum, when it has room.
            var measured: CGSize? { size ?? (largest.width > 0 && largest.height > 0 ? largest : nil) }

            /// Another search's minimums and pictures, made after this one's.
            mutating func meet(_ other: Found) {
                if other.largest.width * other.largest.height > largest.width * largest.height { largest = other.largest }
                pictured = pictured || other.pictured
            }
        }

        /// `item`'s size: its picture's, grown to its ancestors' minimums (`floor`), the margins
        /// around it (`inset`) included. `revealing`: items that start hidden count too.
        /// `top`: `item` is the window's whole layout, its form or the one item that only wraps it.
        func search(_ item: AIMPSkinItem, revealing: Bool, takesBars: Bool = false, top: Bool = false, inset: CGSize = .zero, floor: CGSize = .zero) -> Found {
            let key = Searches.Key(item: ObjectIdentifier(item), revealing: revealing, takesBars: takesBars, top: top || !item.isItem,
                                   inset: [inset.width, inset.height], floor: [floor.width, floor.height])
            if let known = searches.found[key] { return known }
            let found = searched(item, revealing: revealing, takesBars: takesBars, top: top || !item.isItem, inset: inset, floor: floor)
            searches.found[key] = found
            return found
        }

        private func searched(_ item: AIMPSkinItem, revealing: Bool, takesBars: Bool, top: Bool, inset: CGSize, floor: CGSize) -> Found {
            var found = Found()
            let written = layout.layout(of: item)
            let inset = written.slot(inset)
            var floor = floor
            if let minimum = written.sizeMinimal {
                let own = CGSize(width: minimum.width + inset.width, height: minimum.height + inset.height)
                floor = CGSize(width: max(floor.width, own.width), height: max(floor.height, own.height))
                found.meet(Found(largest: own))
            }
            func grown(_ size: CGSize) -> CGSize {
                CGSize(width: max(size.width + inset.width, floor.width), height: max(size.height + inset.height, floor.height))
            }
            if item.isItem, let image = skin.image(item.texture), AIMPSkinPolicy.isPicture(image) || (takesBars && AIMPSkinPolicy.isBar(image)) {
                found.size = grown(image.frameSize)
                found.pictured = true
                return found
            }
            // A dock site whose form starts hidden or in a window of its own takes no room (Himera
            // with its playlist closed: 907 px, not 1261).
            let children = AIMPSkinAlignment.participants(item.items, of: item, pages: .active { layout.flow.activePage($0) },
                                                     index: skin.index) {
                (revealing || AIMPSkinAlignment.startsShown($0, in: skin.index)) && layout.siteHolds($0)
            }
            // Items docked side by side are as wide as all of them (Sony ES-Style Silver 2's panels
            // and display; GX-77's playlist window: a button bar left of the list).
            // Only at the top, or where a part has no picture and only its minimum: elsewhere docked
            // pictures stack (Denon's pages, the speakers' cabinets and cones).
            // Each child's search there, with no inset or floor: reused below where none is inherited,
            // so a tree of side-by-side parts is not searched twice at every level.
            // An item that only wraps the rest of the window, one client with no picture of its own,
            // is still its top: Web Player's `liMain` holds its 304-px volume panel, 1017-px face and
            // 310-px menu panel side by side, which AIMP 5.40 opens at 1631 (NullPlayer: the face
            // alone, grown to the panels' minimums, 1321, the menu panel over the face).
            let wraps = { (child: AIMPSkinItem) in
                top && !item.isTabbedGroup && children.count == 1 && child.items.count > 0
                    && (layout.layout(of: child).dock == nil || layout.layout(of: child).dock == .client)
                // (One with a picture of its own is sized by it, above, whatever `top` says.)
            }
            var sideBySide: [Found] = []
            if children.count > 1, children.allSatisfy({ layout.layout(of: $0).room == .across || layout.layout(of: $0).room == .shares }) {
                var bare = false
                var sizes: [CGSize] = []
                for child in children {
                    let part = search(child, revealing: revealing, takesBars: takesBars)
                    sideBySide.append(part)
                    found.meet(part)
                    if let size = part.size {
                        sizes.append(size)
                        continue
                    }
                    // In its slot, as a part with a picture is (`search`'s inset): Soot's settings
                    // dialog layer, 736 px pulled back by its −736 margin, takes no room beside its
                    // panes (AIMP 5.40: 727 px with its script's sizes; NullPlayer opened it at 1482).
                    if let minimum = layout.layout(of: child).sizeMinimal {
                        bare = true
                        sizes.append(layout.layout(of: child).slot(minimum))
                    } else if layout.layout(of: child).room == .across, let strip = strip(child) {
                        // A strip beside them, only as wide as its tile: the row's height is the
                        // others' (Himera's 22-px right edge beside its 885-px deck and 354-px
                        // playlist site, 1261 px in AIMP 5.40). A strip alone does not make pictures
                        // in an item sit side by side.
                        sizes.append(CGSize(width: strip.width, height: 0))
                    }
                }
                // Below the form itself, a wrapper's row is its panels around one face: two
                // clients in an item still stack, as before.
                let panelsAroundOne = !item.isItem || children.filter { layout.layout(of: $0).room == .shares }.count <= 1
                if sizes.count == children.count, bare || (top && panelsAroundOne) {
                    // Clients share along the item's direction, as the layout lays them (`ldVertical`: stacked).
                    found.size = grown(AIMPSkinAlignment.aggregate(zip(children, sizes).map { (layout.layout(of: $0).dock, $1) },
                                                                   clients: .share(row: item.layout.isRow,
                                                                                   gap: layout.flow.splitterGap(item))))
                    return found
                }
            }
            // A picture in the room the docked strips leave (`laClient`) is that much smaller than
            // the item: each strip beside it, a tile too thin to size a window by and holding no
            // picture, takes the room the layout gives it (`strip`, its
            // `AlignmentMargins` included). Gilly Matt&Glossy's `VIS` opens at 206×185 in AIMP 5.40:
            // a 176×121 screen between 15-px sides, under a 15-px top (no `Alignment`) and over a
            // 49-px bottom. Parts with no texture are left out, so a `SizeMinimal`-only panel beside
            // the picture is not counted (`tasks/AIMP_TASKS.md`): counting them too opened Tunes'
            // library 34 px too wide and W8 Dark 80 px too tall (both of its alternate title bars).
            // A `laNone` item lies over the room; a tabbed group's pages are alternatives.
            let strips = item.isTabbedGroup || !children.contains { layout.layout(of: $0).room == .shares } ? .zero
                : children.reduce(CGSize.zero) { sum, child in
                    guard let strip = strip(child), search(child, revealing: revealing, takesBars: takesBars).size == nil else { return sum }
                    let room = layout.layout(of: child).room.project(strip)
                    return CGSize(width: sum.width + room.width, height: sum.height + room.height)
                }
            for (i, child) in children.enumerated() {
                let beside = layout.layout(of: child).room == .shares ? strips : .zero
                let within = CGSize(width: inset.width + beside.width, height: inset.height + beside.height)
                let part = i < sideBySide.count && within == .zero && floor == .zero ? sideBySide[i]
                    : search(child, revealing: revealing, takesBars: takesBars, top: wraps(child), inset: within, floor: floor)
                found.meet(part)
                if let size = part.size {
                    found.size = size
                    return found
                }
            }
            return found
        }

        /// The room a tile strip (`AIMPSkinLayout.isStrip`) takes as the layout docks it, its
        /// `AlignmentMargins` included; nil for anything else. Unlike `leastSize`'s strips, every one
        /// counts, `AutoHide` and dock-hidden ones too, as this search has always counted them: it
        /// gives the size a window opens at, not a floor the user cannot size it under.
        private func strip(_ item: AIMPSkinItem) -> CGSize? { layout.isStrip(item) ? layout.layout(of: item).slot(layout.size(item)) : nil }
    }

    /// The size a window opens at before any is saved: its `InitialSize` (`AIMPSkinIndex.initialSizes`),
    /// each side no larger than what it holds lets it take (`mostSize`) and no smaller than `natural`.
    /// AIMP 5.40 opens Soot's settings, `InitialSize` 0,710, 648 tall: all its scroll view holds. A
    /// synthetic window of a 45-px bar over 400 px of scrolled rows opens 445 tall with 710, 250 with
    /// 250, and 45 with none. Nil for none given, unless the deck needs room for its playlist
    /// (`playlistRoom`). A window the user sizes holds it, as any size, within four times the natural
    /// one (`AIMPSkinSizing.clamped`).
    static func initialSize(_ skin: AIMPSkin, form formName: String? = nil, natural: CGSize) -> CGSize? {
        guard let initial = skin.index.initialSizes[formName ?? ""]
            ?? (formName == nil ? playlistRoom(skin, natural: natural) : nil) else { return nil }
        let most = mostSize(skin, form: formName, state: AIMPSkinState())
        let size = CGSize(width: max(natural.width, min(initial.width, most.width)),
                          height: max(natural.height, min(initial.height, most.height)))
        // A size the renderer will not draw (`AIMPSkinPolicy.isDrawable`) is no opening size: the natural one opens instead.
        return AIMPSkinPolicy.isDrawable(size) ? size : nil
    }

    /// The size a deck the user can make taller opens at when its natural one has no room for one row of
    /// the playlist it holds: tall enough for 10. Deliberately not AIMP's, whose 5.40 opens iTunes10 as a strip with
    /// no playlist in sight (#1377, the maintainer's decision). Nil for any other deck.
    private static func playlistRoom(_ skin: AIMPSkin, natural: CGSize) -> CGSize? {
        let openingRows: CGFloat = 10
        guard let sizing = skin.index.sizing[""], !sizing.locksHeight else { return nil }
        let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()))
        func list(_ height: CGFloat) -> (height: CGFloat, row: CGFloat)? {
            layout.tree(size: CGSize(width: natural.width, height: height))?.offers.targets.lazy.compactMap { target in
                guard case .playlist(let rows) = target.kind else { return nil }
                return ((target.visibleRect ?? target.rect).height, rows.metrics.item)
            }.first
        }
        let shown = list(natural.height)?.height ?? 0
        guard let tall = list(natural.height * 4), tall.height > shown, shown < tall.row else { return nil }
        // An `AutoHide` playlist shows none below its threshold, so it is measured again a row taller until it shows
        // them; one that never does within what the window may take opens at the first height.
        let rows = openingRows * tall.row, first = (natural.height + rows - shown).rounded(.up)
        // The window's maximum is tested too: a step may stop short of it.
        let top = natural.height * 4
        let height = (stride(from: first, through: top, by: tall.row) + [top]).first { (list($0)?.height ?? 0) >= rows } ?? first
        return CGSize(width: natural.width, height: height)
    }
}
