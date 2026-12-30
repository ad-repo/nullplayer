import CoreGraphics
import Foundation

extension AIMPSkinLayout {
    /// What an item's `SizeMinimal`s add up to as AIMP docks them (`AIMPSkinAlignment.content`), each
    /// with its `AlignmentMargins`; a tabbed group's saved-shown pages are alternatives. An item that
    /// declares none and holds none counts its picture when it is a tabbed group's page and the
    /// picture a real one (`AIMPSkinPolicy.pictureSide`: RealPlayer 11's 210-px cover page): a page is
    /// sized by what it shows. It reads which items count from the skin as written and from where
    /// its forms dock, not from the frame's other state: a row's clients take at least this (LX-tix's
    /// cover beside its info panel), and a window opens no smaller. Tile strips docked at an item's
    /// edges count their room across their dock (`stripRoom`). Pictures and strips are read as the
    /// frame shows them (`picture(of:)`, `isStrip`), following any resource a script repointed.
    func leastSize(_ item: AIMPSkinItem, page: Bool = false) -> CGSize { measured(item, .least(page: page)) }

    /// `item`'s texture as the frame shows it, when it is a picture (`AIMPSkinPolicy.isPicture`).
    func picture(of item: AIMPSkinItem) -> AIMPSkinImage? {
        texture(of: item).flatMap { AIMPSkinPolicy.isPicture($0) ? $0 : nil }
    }

    /// Whether `item` is a tile strip: its texture, as the frame shows it, a tile too thin to size a
    /// window by (`AIMPSkinPolicy.isPicture`).
    func isStrip(_ item: AIMPSkinItem) -> Bool {
        texture(of: item).map { !AIMPSkinPolicy.isPicture($0) } ?? false
    }

    /// `item`'s texture as the frame shows it, when it has pixels; nil for a form's root.
    func texture(of item: AIMPSkinItem) -> AIMPSkinImage? {
        guard item.isItem, let image = flow.image(item.texture), image.hasPixels else { return nil }
        return image
    }

    /// The room a tile strip takes across its dock as the layout gives it, 0 the other way and for
    /// anything else: BLACK ONIX's 51-px `BaseLeft` and `BaseRight` beside its 899-px middle, which
    /// AIMP 5.40 opens at 1001 px. One that hides itself when its window is too small (`AutoHide`)
    /// takes none: the window may shrink past it; nor does one hidden by where a form docks
    /// (`hiddenByDocking`). Either still counts what it holds, as any item: leaving a playlist's
    /// undocked-only bars out whole, with what they hold, shrank 18 playlist windows.
    func stripRoom(_ item: AIMPSkinItem) -> CGSize {
        let laid = layout(of: item)
        guard isStrip(item), !laid.autoHide, !hiddenByDocking(item) else { return .zero }
        return laid.room.project(size(item))
    }

    /// `item`'s size as `measure` asks, measured once a frame.
    func measured(_ item: AIMPSkinItem, _ measure: Measure) -> CGSize {
        let key = Measured(item: ObjectIdentifier(item), measure: measure)
        if let size = measures.sizes[key] { return size }
        let entered = measures.enter(ObjectIdentifier(item))
        defer { if entered { measures.leave(ObjectIdentifier(item)) } }
        var size = self.measure(item, measure)
        // A scroll view asks for no height but its own `SizeMinimal`: it scrolls what it holds
        // (`scrolledHeight`). AIMP 5.40 opens a 45-px bar over one holding 400 px at 45, and at 105
        // with a 60-px minimum; M5's options, their pane's 394-px minimum around one, at 526.
        if item.isScrollView { size.height = layout(of: item).sizeMinimal?.height ?? 0 }
        measures.store(size, for: key)
        return size
    }

    /// The one sizing rule both measures follow, each with its own children and pictures: what the
    /// item holds docked (`AIMPSkinAlignment.content`: every child in its slot, as `layout` places it),
    /// no smaller than its `SizeMinimal`, as a script set it (`layout(of:)`): AIMP 5.40 sizes Soot's
    /// settings window to the least its script's row widths add up to.
    func measure(_ item: AIMPSkinItem, _ measure: Measure) -> CGSize {
        switch measure {
        case .least(let pageItem): return leastMeasure(item, page: pageItem)
        case .frame(let depth): return framedSize(item, depth: depth, opening: false)
        case .opening(let depth): return framedSize(item, depth: depth, opening: true)
        }
    }

    /// `item`'s least size (`leastSize`): what its shown parts add up to, a tabbed group's page alone.
    func leastMeasure(_ item: AIMPSkinItem, page pageItem: Bool) -> CGSize {
        let layout = self.layout(of: item)
        let holds = layout.sizesToContent(least: true)
        let tabbed = item.isTabbedGroup
        let shown = AIMPSkinAlignment.participants(item.items, of: item, pages: .everyElseFirst, index: skin.index) {
            holds && (($0.savedShown && !self.hiddenBySkinState($0)) || self.drawsAsShownPage($0)) && !self.hiddenWithPage($0)
                && self.siteHolds($0) && !self.yieldsWhenSmall($0)
        }
        // A tabbed group showing an empty page, an "off" page beside a panel, takes no room, as
        // AIMP sizes the window to what it shows: Kantaris-Teyp's track-info and wave-bar panels
        // are such pages (`ParcaBilgino`, `SeekBarno`); their 178-px panel opened the window that
        // much taller, a see-through gap over its transport bar. A group showing a page with
        // content is as big as its biggest page (Easiness 2's and BLACK ONIX's views), as is one
        // whose shown page is so only by state not yet run, or under `LeastPages.every`.
        let active = tabbed && leastPages != .every ? item.name.map { flow.activePage($0) } : nil
        let page = active.flatMap { active in shown.first { $0.name.flatMap { skin.index.tabOf[$0]?.index } == active } }
        // Once turned (by a key or a script), the page shown alone: Kantaris-Teyp's mini player
        // page gives back the cassette's height, its info panel takes its own.
        let turned = leastPages == .shown || (item.name.map { flow.state.script[$0].activePage != nil } ?? false)
        // An empty page is "off" only beside a page with content (Prolux Revolution's one page,
        // `G1`, holds nothing but its picture, which sizes it).
        let off = { (page: AIMPSkinItem) in page.items.isEmpty && page.controls.isEmpty && shown.count > 1 }
        let children = page.map { off($0) ? [] : turned ? [$0] : shown } ?? shown
        // Its strips take their room (`stripRoom`), unless it has a picture of its own: the picture
        // sizes it and holds them (Cloudy Dreams' 30- and 50-px bars in its 800×400 `MyMaster`,
        // which AIMP 5.40 opens at 800×400).
        let picture = self.picture(of: item)
        var size = layout.floored(AIMPSkinAlignment.content(item, children: children, gap: flow.splitterGap(item), layoutOf: self.layout(of:)) { child in
            let least = measured(child, .least(page: tabbed))
            guard picture == nil else { return least }
            let strip = stripRoom(child)
            return CGSize(width: max(least.width, strip.width), height: max(least.height, strip.height))
        })
        // One the user cannot size by height keeps the height its pictures give it: Arctur's top
        // bar (`Main`, its 61-px picture on the bar inside it) over its playlist site's 220-px
        // minimum, which AIMP 5.40 opens at 281; Protoss's whole 644-px face.
        if layout.fixedHeight, item.isItem {
            size.height = max(size.height, measured(item, .frame(depth: 0)).height)
        }
        if pageItem, layout.sizeMinimal == nil, size == .zero, let picture {
            return picture.frameSize
        }
        return size
    }

    /// `item`'s size as shown (`.frame`), or as a main window opens (`.opening`), `depth` levels down the measure.
    func framedSize(_ item: AIMPSkinItem, depth: Int, opening: Bool) -> CGSize {
        let layout = self.layout(of: item)
        // One that sizes to its content takes its picture's size before its `SizeMinimal`, which
        // is then only a floor: Aurorae's 238-px `MainClient` (minimum 230) holds its seek bar at
        // 224, and its `MainDock` (8 to 16) shows its 16-px frame, as AIMP 5.40 lays them out.
        // `AutoSize` `False` keeps the minimum as its size (Crysis 2 Nanosuite's `MainClient`).
        var size = layout.autoSize ? (layout.size ?? .zero) : layout.floored(layout.size ?? .zero)
        // A texture that is no picture (a nine-slice frame, a tile) around parts is only a floor: it
        // stretches around them, in every measure, `.frame` as well as `.opening`, for every AIMP skin
        // (a deliberate change, #1303: GrooveM2's 26-px frame around its Mini Player's 160-px cover and keys
        // was cut to a strip under `.frame`). Euphoria Lux Compact's 206-px shadow frame around its deck,
        // which AIMP 5.40 opens at what the deck's parts add up to.
        var stretchesAround = false
        if size.width == 0 || size.height == 0, let picture = flow.image(item.texture), picture.hasPixels {
            stretchesAround = !AIMPSkinPolicy.isPicture(picture) && !heldItems(item).isEmpty
            if size.width == 0 { size.width = picture.frameSize.width }
            if size.height == 0 { size.height = picture.frameSize.height }
        }
        if layout.autoSize { size = layout.floored(size) }
        // `SizeMinimal` is only a minimum: the item grows to hold its children, their margins included
        // (RealPlayer 11's 60-px `Conta` holds a 210-px cover 17 px down, above the equalizer).
        let grows = layout.size == nil && (layout.sizeMinimal != nil || stretchesAround)
        // `AutoSize` `False` keeps a size the item has; one with none at all still holds its children
        // (Unsquareable's cover column, 0 px wide, let its 192-px cover lie under the title). Eight
        // levels down the measure stops: a script may have moved an item into its own child.
        // Opening, one that keeps its minimum still holds its parts: AIMP 5.40 opens Dual C 846's
        // 1194-px `Main_Container` (`AutoSize` `False`, at most 1194) at the 1196 of its decks.
        guard size.width == 0 || size.height == 0 || grows, depth < AIMPSkinDataflow.DepthLimit.structure,
              layout.sizesToContent() || size == .zero || (opening && grows) else { return size }
        // Children as `layout` places them (FLAT DARK's 48-px top: a 24-px caption over a 24-px
        // menu); of a tabbed group, the page it shows (Bento's 155-px basic view, not its 161-px
        // advanced ones, whose height would stretch the basic one's picture).
        // A dock site holding no form takes no room, as `shownItems` lays it out (`siteHolds`):
        // Telos's hidden equalizer site left a 110-px gap over its playlist, which AIMP 5.40
        // draws straight under the top panel.
        let shown = AIMPSkinAlignment.participants(heldItems(item), of: item, pages: .active { self.flow.activePage($0) },
                                                   index: skin.index) { siteHolds($0) && flow.isShown($0) && !neverShows($0, in: item) }
        // Opening, a `laNone` tile and an `AutoHide` client take no room, margins and all; an
        // `AutoHide` bar none across its dock, its margins there given back (`slot` adds them).
        // A tabbed group's page is the group's whole room, whatever its own `Alignment`.
        let tabbed = item.isTabbedGroup
        let parts = opening && !tabbed
            ? shown.filter { child in !(child.layout.dock == AIMPSkinDock.floating || (child.layout.dock == .client && child.layout.autoHide)) }
            : shown
        let content = AIMPSkinAlignment.content(item, children: parts, gap: flow.splitterGap(item), layoutOf: self.layout(of:)) { child in
            guard opening else { return measured(child, .frame(depth: depth + 1)) }
            var size = measured(child, .opening(depth: depth + 1))
            guard !tabbed, child.layout.autoHide else { return size }
            let m = self.layout(of: child).margins
            switch child.layout.dock {
            case .left?, .right?: size.width = -CGFloat((m?.left ?? 0) + (m?.right ?? 0))
            default: size.height = -CGFloat((m?.top ?? 0) + (m?.bottom ?? 0))
            }
            return size
        }
        if size.width == 0 { size.width = content.width } else if grows { size.width = max(size.width, content.width) }
        if size.height == 0 { size.height = content.height } else if grows { size.height = max(size.height, content.height) }
        return size
    }

    /// Whether `item` shows only with a tabbed group's page that group is not on: Bento's tab
    /// strips, one per view (`La`, `La2`, `La3`), side by side in one row, each the room of its own.
    func hiddenWithPage(_ item: AIMPSkinItem) -> Bool {
        item.gates.contains { gate in
            guard gate.pin == "Visibility", let page = gate.source, skin.index.tabOf[page] != nil else { return false }
            return !flow.isOnActivePage(page)
        }
    }

    /// Whether `item` is hidden by the skin's own state at its start: a `Visibility` binding that reads
    /// 0 from what only the skin moves (`isSkinState`). Lux & Nox's player (`master`, shown at
    /// position 2 of the counter `skinWelcomeScreenProvider`) sits under its 550-px welcome screen,
    /// shown at 0 and 1: AIMP 5.40 opens the 870×550 welcome screen alone, and counting both opened
    /// an 870×1100 window, its bottom half empty. Messa's dock area (`mwDockSites`) shows while its
    /// playlist site does, through a commutator; AIMP opens the 562×247 player alone. Bindings to the
    /// player (its state, the track) are not read here: they change as it plays, and the window is
    /// sized for them. Nor are any in a skin whose format sizes without them (`AIMPSkinDialect`).
    func hiddenBySkinState(_ item: AIMPSkinItem) -> Bool {
        guard skin.index.dialect.sizesBySkinState else { return false }
        return item.gates.contains { gate in
            guard let source = gate.source, isSkinState(source, pin: gate.pin) else { return false }
            // One that `AutoHide` hides at the window's least size reads hidden (`leastWindowSize`).
            if case .item(let other)? = skin.index.byName[source], hiddenAtLeastWindow(other) { return gate.shaped(0) == 0 }
            return flow.value(of: gate, gating: item.name) == 0
        }
    }

    /// Whether `item` is the page its group shows, which a Mini Player measures though its skin-state gate is closed
    /// or it was saved hidden (`LeastPages.shown`): the page is drawn then, as `flow.isShownPage` reads it.
    func drawsAsShownPage(_ item: AIMPSkinItem) -> Bool {
        leastPages == .shown && flow.isShownPage(item.name)
    }

    /// Whether `item` is hidden by where a form docks: a `Visibility` binding to a form's `Docked` pin
    /// that reads 0, as `siteHolds` reads the dock sites. Retrix's 5-px `Basic_downpanel` shows only
    /// while its playlist is undocked; AIMP 5.40 opens Retrix, its playlist docked, at 629×480. Only a
    /// strip's own room reads it (`stripRoom`): items count as written, as they did, so a playlist's
    /// undocked-only bars still size its own window (Glass AIMP's, Trident 4's).
    func hiddenByDocking(_ item: AIMPSkinItem) -> Bool {
        item.gates.contains { gate in
            guard case .docked = gate.read else { return false }
            return flow.value(of: gate) == 0
        }
    }

    /// Whether `source`'s `pin` moves only with the skin's own state: a counter, scripted or not (both
    /// start at their default position in AIMP: M5's scripted panels open its 752×511 window, which
    /// counting them shown opened at 1001×772), an item's or control's `Visibility`, or a commutator
    /// over such values.
    func isSkinState(_ source: String, pin: String?, depth: Int = 0) -> Bool {
        guard depth < AIMPSkinDataflow.DepthLimit.structure else { return false }
        if skin.index.byName[source] != nil { return pin == "Visibility" }
        guard let provider = skin.index.providers[source] else { return false }
        switch provider.kind {
        case .counter: return true
        case .commutator, .multiplexer:
            let links = provider.bindings.links
            return !links.isEmpty && links.allSatisfy { link in
                link.source.map { isSkinState($0, pin: link.pin, depth: depth + 1) } ?? false
            }
        default: return false
        }
    }

    /// Whether `item` takes the height its parent gives it beyond its own, as `layout` places what it
    /// shows: one holding nothing shown fills its rect; else a shown client or side panel that does
    /// (a tabbed group's page with no size of its own fills the group, as `layout` places it). An item
    /// down from the top, or a top or bottom bar, keeps its own height. RealPlayer 10's form with its
    /// `LCon` client hidden has only its caption and its 90-px transport bar left: nothing takes more.
    /// `excludes`: the children that take none of the height, none by default. A window beside the
    /// deck (`AIMPSkinRenderer.placedSize`) excludes `AllowResizeByHeight` False and a `SizeMaximal`
    /// height: AIMP 5.40 opens Smoke_And_Flame's equalizer, a locked client, at its 131 px beside a
    /// 534-px deck, Sambakati's (a client capped at 377) at its 231 beside 420, and a synthetic client
    /// capped at 400 at its 169 beside 281, where one capped only across stretches. Whether a deck held to what is left
    /// (`collapsedHeight`) reads them so is unmeasured.
    func stretchesDown(_ item: AIMPSkinItem, excludes: (AIMPSkinItem.Layout) -> Bool = { _ in false }, depth: Int = 0) -> Bool {
        guard !holdsStretchedList(item) else { return true }
        let shown = shownItems(of: item)
        guard !shown.isEmpty, depth < AIMPSkinDataflow.DepthLimit.structure else { return true }
        return shown.contains { child in
            guard !excludes(child.layout) else { return false }
            let fills = child.layout.room == .shares || child.layout.room == .across
                || (item.isTabbedGroup && shown.count == 1 && !hasOwnSize(child))
            return fills && stretchesDown(child, excludes: excludes, depth: depth + 1)
        }
    }

    /// Whether `item` holds a playlist or library list anchored to its top and bottom: the list takes
    /// what height the item gets, so the item does too.
    func holdsStretchedList(_ item: AIMPSkinItem) -> Bool {
        heldControls(item, own: item.controls).contains { control in
            switch control.kind {
            case .playlist, .libraryTree, .libraryTable:
                return control.placement.flatMap { AIMPPlacement.anchoring($0.anchors)?.y } == .stretch
            default: return false
            }
        }
    }

    /// Whether an item shows nothing in a row (a column when not `horizontal`): no size along it,
    /// picture or colour of its own, no control shown, and only items like it inside. M5's fallback
    /// title panel (`LayoutContainer13`: 100 px tall at least, its one panel shown only while the full
    /// title is not) takes no room beside the full title in AIMP 5.40.
    func isHollow(_ item: AIMPSkinItem, horizontal: Bool) -> Bool {
        let key = Hollow(item: ObjectIdentifier(item), horizontal: horizontal)
        if let known = measures.hollow[key] { return known }
        // Taken as hollow while it is asked, so an item that holds itself (`MeasureCache.laying`) is asked once.
        measures.setHollow(true, for: key)
        let isHollow = !hasOwnSize(item, along: horizontal) && !item.declaresColor
            && !heldControls(item, own: item.controls).contains(where: flow.isShown)
            && heldItems(item).allSatisfy { self.isHollow($0, horizontal: horizontal) }
        measures.setHollow(isHollow, for: key)
        return isHollow
    }

    /// The most room along a row (down it when not `horizontal`) that what `item` holds can fill, nil
    /// where nothing bounds it: a tabbed group's page docked along it (Groover's sidebar), or parts that
    /// all stop at a `SizeMaximal`, their own or one inside them (Red Bias's cover and track info), added
    /// up as they are docked. An item that shows a picture, colour or control of its own fills any. Not
    /// the most a window takes (`AIMPSkinRenderer.mostSize`): there a docked key or the narrowest bar bounds it.
    func usableRoom(_ item: AIMPSkinItem, horizontal: Bool) -> CGFloat? {
        // Entered as it is measured, so an item that holds itself (`MeasureCache.laying`) is asked once.
        let entered = measures.enter(ObjectIdentifier(item))
        defer { if entered { measures.leave(ObjectIdentifier(item)) } }
        guard !item.declaresColor, flow.image(item.texture)?.hasPixels != true,
              !heldControls(item, own: item.controls).contains(where: flow.isShown) else { return nil }
        let shown = shownItems(of: item).filter { !isHollow($0, horizontal: horizontal) }
        guard !shown.isEmpty else { return nil }
        func along(_ size: CGSize) -> CGFloat { horizontal ? size.width : size.height }
        // A page with no size of its own fills its group, however it docks (`layout`). One sized by its `Size`
        // or picture, which the least leaves out, takes the slot it is laid in.
        if item.isTabbedGroup, let page = shown.first, hasOwnSize(page), layout(of: page).room == (horizontal ? .across : .down) {
            return max(along(leastSize(item)), along(AIMPSkinAlignment.content(item, children: [page], gap: 0, layoutOf: layout(of:)) { size($0) }))
        }
        let room = along(AIMPSkinAlignment.content(item, children: shown, gap: flow.splitterGap(item), layoutOf: layout(of:)) { part in
            // A client takes its `Size` before its `SizeMaximal`, as `share` lays it.
            let laid = layout(of: part)
            let most = (laid.room == .shares ? AIMPSkinItem.Layout.extent(laid.size, vertical: !horizontal) : nil)
                ?? AIMPSkinItem.Layout.extent(laid.sizeMaximal, vertical: !horizontal)
                ?? usableRoom(part, horizontal: horizontal) ?? .infinity
            // One docked along the row is laid at its own size, however little the parts in it take.
            let taken = laid.room == (horizontal ? .across : .down) ? max(most, along(size(part))) : most
            return CGSize(width: horizontal ? taken : 0, height: horizontal ? 0 : taken)
        })
        return room.isFinite ? room : nil
    }

    /// Whether an item declares a size (or a script gave it a minimum) or shows a picture with one.
    func hasOwnSize(_ item: AIMPSkinItem) -> Bool { hasOwnSize(item, along: true) || hasOwnSize(item, along: false) }

    /// Whether an item declares a size across a row (down a column when not `horizontal`), or a
    /// script gave it a minimum there, or it shows a picture with one.
    func hasOwnSize(_ item: AIMPSkinItem, along horizontal: Bool) -> Bool {
        let layout = self.layout(of: item)
        let declared = [layout.size, layout.sizeMinimal].compactMap { $0 }
        return declared.contains { horizontal ? $0.width > 0 : $0.height > 0 } || flow.image(item.texture)?.hasPixels == true
    }

    /// `item`'s layout as a script set its `SizeMinimal`, `SizeMaximal` and `AlignmentMargins`
    /// (`AIMPSkinItem.Layout.scripted`), else as the skin wrote it. A frame lays it out so, and is laid
    /// out again when a script sets one (`AIMPSkinState.layoutMoved`); both measures read it, and a
    /// fixed window takes the least it then adds up to (`AIMPSkinRenderer.scriptedNatural`).
    func layout(of item: AIMPSkinItem) -> AIMPSkinItem.Layout {
        guard let name = item.name, case let set = flow.state.script[name].properties, !set.isEmpty else { return item.layout }
        return item.layout.scripted(set)
    }

    /// Whether `AutoHide` hides `item` in a parent `rect`: the parent is smaller than its
    /// `AutoHideParentSizeThreshold` along the item's axis (across for a side panel, or for a client
    /// of a `row`; down for a bar), or, with none given, too small for the item itself. A client
    /// whose own `Visibility` binding decides it (`decidesOwnVisibility`) is not hidden by its
    /// threshold: AIMP 5.40 shows A4 Negative's compact player (`liPlaybackControl`, threshold 800,
    /// shown while the full one is not) at 460, 751 and 830 px, dragged down across 800 too;
    /// NullPlayer left the deck's player blank below 800. Clients with a threshold and no binding
    /// (Soot's triggers) and bound side panels (Soot's pills dock left and right) keep it.
    /// The least-size tests (`yieldsWhenSmall`, `hiddenAtLeastWindow`) read the same threshold for a window's
    /// least size, a different question: they are not unified with this rule, which decides a frame's room.
    func autoHides(_ item: AIMPSkinItem, in rect: CGRect, row: Bool) -> Bool {
        let laid = layout(of: item)
        guard laid.autoHide else { return false }
        let across = Self.lies(across: laid.room, row: row)
        let room = across ? rect.width : rect.height
        // At the threshold a script set (Soot's all-in-one tab column, 500 px), else the skin's.
        if let threshold = laid.autoHideThreshold {
            return !decidesOwnVisibility(item) && Double(room) < threshold
        }
        let size = size(item)
        return (across ? size.width : size.height) > room
    }
}
