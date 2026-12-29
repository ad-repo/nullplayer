import Foundation

extension AIMPSkinDataflow {
    /// The page a group's `ActivePage` binding reads; nil with none, or one no `Int` holds. A turn
    /// holds until this changes (`AIMPSkinState.handBack`).
    func boundPage(_ group: String, depth: Int = 0) -> Int? {
        // A reading no `Int` holds (an expression's infinity) binds nothing.
        pageLink(group).flatMap { Int(exactly: value(of: $0, depth: depth + 1).rounded()) }
    }

    /// The `ActivePage` binding that turns `group`, if any. Two groups that each take the other's
    /// page keep each other in step; neither is the other's source, so each turns by its pages' own
    /// bindings: Kantaris-Teyp's left and right speakers (`GroupLSp`, `GroupRSp`), each page shown
    /// with its style's page of `QFI`, read as page 0 whatever the style.
    func pageLink(_ group: String) -> AIMPSkinLink? {
        skin.index.pageLinks[group].flatMap { link in
            if case .page(let other) = link.read, case .page(group)? = skin.index.pageLinks[other]?.read { return nil }
            return link
        }
    }

    /// The counter `group`'s `ActivePage` binding reads, where only a key or a script moves it
    /// (`keepsCounter`): Soot's `liAioContent` on `AIONowPlayingScreen`.
    func pageCounter(_ group: String) -> String? {
        guard let link = pageLink(group), link.pin == "Position", let counter = link.source, keepsCounter(counter) else { return nil }
        return counter
    }

    /// Whether the user turns `group`: nothing binds its page, or a counter of the user's does. One bound to
    /// anything else follows it: Soot's `MainTabbed` its window's width, `liAioPlaceholderTabbed` a transition.
    func isTurnedByUser(_ group: String) -> Bool { pageLink(group) == nil || pageCounter(group) != nil }

    /// The counter and the position of it that turn `group` to `page`; nil for a group no counter of
    /// the user's turns, or a page none of its positions reads as. A group no `ActivePage` binds has no
    /// counter of its own to bind: it is turned by the counter its page's gates read (`gateTurn`).
    func counterTurn(_ group: String, to page: Int) -> (counter: String, position: Int)? {
        if pageLink(group) == nil { return gateTurn(group, to: page) }
        guard let counter = pageCounter(group),
              let position = firstPosition(of: counter, in: self.state, accepts: { $0.boundPage(group) == page }) else { return nil }
        return (counter, position)
    }
    private static let mostPagePositions = 64

    /// The first position of `counter` at which `base`, with the counter there, passes `accepts`. The first
    /// positions only: a skin may declare any `Module`, and a group has few pages.
    private func firstPosition(of counter: String, in base: AIMPSkinState, accepts: (AIMPSkinDataflow) -> Bool) -> Int? {
        guard let positions = skin.index.counterModule(counter) else { return nil }
        var state = base
        return (0..<min(positions, Self.mostPagePositions)).first { position in
            state.script[counter].counter = position
            return accepts(AIMPSkinDataflow(skin: skin, host: host, state: state))
        }
    }

    /// `counterTurn` for a group no `ActivePage` turns, to a page its own `Visibility` bindings leave off:
    /// the counter one of them reads (Kubeba's `B_Menu_3`, on at `SwitchCoverVisualisation` 2). A page
    /// already on needs none: the group is turned to it.
    private func gateTurn(_ group: String, to page: Int) -> (counter: String, position: Int)? {
        guard !pageIsOn(group, page: page), let gates = skin.index.pageGates[group]?[page] else { return nil }
        var state = self.state
        // As the turn leaves it: the group's page is the one its bindings show.
        state.release(.page, of: group)
        for gate in gates where gate.pin == "Position" {
            guard let counter = gate.source, keepsCounter(counter),
                  let position = firstPosition(of: counter, in: state, accepts: { $0.pageIsOn(group, page: page) && $0.activePage(group) == page })
            else { continue }
            return (counter, position)
        }
        return nil
    }

    /// Whether a counter turn to `page` also opens the page's own gates: a counter that selects a page
    /// whose `Visibility` gate reads off shows nothing.
    func counterOpensPage(_ group: String, page: Int) -> Bool {
        guard let turn = counterTurn(group, to: page) else { return false }
        var state = self.state
        state.script[turn.counter].counter = turn.position
        return AIMPSkinDataflow(skin: skin, host: host, state: state).pageIsOn(group, page: page)
    }

    /// A counter kept across launches: one the skin declares, bound to nothing. A name a skin update
    /// dropped is not one; nor is a bound counter, which takes its binding's value as the skin loads
    /// (AIMP 5.40 sets Denon Classic Style's `Speakers_Counter` back to its commutator's), and held
    /// would no longer follow it.
    func keepsCounter(_ name: String) -> Bool {
        guard let provider = skin.index.providers[name], provider.kind.isCounter else { return false }
        return provider.bindings["Position"] == nil
    }

    /// Whether page `page` of `group` is on by its own `Visibility` bindings: all on, or none.
    func pageIsOn(_ group: String, page: Int, depth: Int = 0) -> Bool {
        guard let pages = skin.index.pageGates[group], pages.indices.contains(page) else { return true }
        let name = skin.index.groups[group].flatMap { $0.indices.contains(page) ? $0[page] : nil }
        return pages[page].allSatisfy { value(of: $0, gating: name, depth: depth + 1) != 0 }
    }

    /// Whether a script showing page `tab` turns its group to it (`AIMPSkinState.showPage`), the rest
    /// going: a group shows one page. AIMP 5.40 shows Sharp GF-777's `FF`, then `Null`, in its seek
    /// group (shown beside the page the group had, both seek timers ran and REW went down with FF,
    /// #939), steps Analogue's display graph a view at a time, and swaps Unfavourable's `Group_Full`
    /// page for the one its rail key's script shows (#1114).
    /// Not in a group no page binding turns, by a script a key or timer fires run as the skin loads
    /// (`keysScriptAtLoad`): NullPlayer runs those at load (`Engine.settle`), where AIMP does not
    /// (Unfavourable's two menu scripts would leave its rail 282 wide; AIMP opens it narrow). Turned
    /// then, G.O.A.T. opened on its compact caption and Unfavourable on its visualization page; AIMP
    /// 5.40 opens both on their first. A bound script AIMP runs at load turns as any: Analogue's
    /// `TG_NavigatorDualPlaylistTopResizeScript` shows its `_True` page, else stacked on `_False`
    /// over the playlist.
    /// Only a group with no `ActivePage` binding (that turns it, unmeasured in AIMP over one), to a
    /// page its bindings leave on (turned to one they hide, the group showed none).
    func showTurnsGroup(_ tab: (group: String, index: Int), keysScriptAtLoad: Bool) -> Bool {
        (!keysScriptAtLoad || skin.index.pageGates[tab.group] != nil)
            && pageLink(tab.group) == nil && pageIsOn(tab.group, page: tab.index)
    }

    /// Whether `group`'s page is kept across launches (`AIMPSkinStore.Skin.pages`): a group nothing
    /// but a key or a script turns, as Analogue's `Switches` groups. A group turned by its
    /// `ActivePage` binding (`pageLink`), or shown by its pages' own `Visibility` bindings, follows
    /// them as the skin loads, as AIMP 5.40 shows a bound group whatever page it saved for it
    /// (Analogue's `mnDisplayVar`, #1130).
    func keepsPage(_ group: String) -> Bool {
        skin.index.groups[group] != nil && pageLink(group) == nil && skin.index.pageGates[group] == nil
    }

    /// The pages of `group` whose own `Visibility` bindings are all on, as bits (page n, bit n; a
    /// page with none is never on); nil for a group no page of which has any (`AIMPSkinIndex.pageGates`).
    func pagesShownByBindings(_ group: String, depth: Int = 0) -> Int? {
        guard let pages = skin.index.pageGates[group] else { return nil }
        return pages.prefix(Int.bitWidth - 1).enumerated().reduce(0) { bits, page in
            let (index, gates) = page
            let name = skin.index.groups[group].flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return !gates.isEmpty && gates.allSatisfy({ value(of: $0, gating: name, depth: depth + 1) != 0 }) ? bits | 1 << index : bits
        }
    }
}

extension AIMPSkinState.Held where Value == Int, Gate == Int {
    /// A tabbed group's page, turned over what turns it otherwise: its `ActivePage` binding
    /// (`boundPage`), handed back as that reads another page. A turn a script's shown page made
    /// (`showPage(_:flow:)`) is handed back as one of the group's pages comes on by its own
    /// `Visibility` bindings (`pagesShownByBindings`); the group then shows the first page they
    /// leave on (`shownPage`). A page going off turns nothing: Sharp GF-777's seek group stays on
    /// `FF` as `Null` goes off when its APLD count is set, and goes back to `Null` as the count is
    /// back at 0 (#939). Any other turn of a group with no `ActivePage` binding records no reading
    /// and holds, as before: its pages' reading is read only once a shown page recorded one.
    static var page: Self {
        .init(field: \.activePage, gate: \.pageGate, reading: { flow, group in
            if flow.pageLink(group) != nil { return flow.boundPage(group) }
            return flow.state.script[group].pageGate != nil ? flow.pagesShownByBindings(group) : nil
        }, handsBack: { flow, group, last, now in
            flow.pageLink(group) != nil ? last != now : now & ~last != 0
        })
    }
}

extension AIMPSkinState {
    /// Turns tabbed group `group` to `page` over its `ActivePage` binding (`Held.page`). `mirroring`,
    /// a mirrored page's group turns with it (`AIMPSkinIndex.mirrors`), as on a click or a script's
    /// `ExecuteAction`; a script's `Set('ActivePage', …)` has never turned the mirror, unmeasured in AIMP.
    /// Each turn holds from the reading it finds: a second click before the first was handed back
    /// (its page's script already moved the binding's source) is not lost to the first's reading.
    mutating func turn(_ group: String, to page: Int, mirroring: Bool, flow: AIMPSkinDataflow) {
        release(.page, of: group)
        override(.page, of: group, to: page, flow: flow)
        let index = flow.skin.index
        guard mirroring, let pages = index.groups[group], pages.indices.contains(page), let mirror = index.mirrors[pages[page]],
              let other = index.tabOf[mirror] else { return }
        release(.page, of: other.group)
        override(.page, of: other.group, to: other.index, flow: flow)
    }

    /// Turns `tab`'s group to the page a script showed, handed back as one of its pages comes on by
    /// its bindings (`Held.page`); the pages a script showed before go with the rest: one page shows.
    /// A script's hide of the page itself goes too, or the group would show none; another page's holds.
    mutating func showPage(_ tab: (group: String, index: Int), flow: AIMPSkinDataflow) {
        for (index, page) in (flow.skin.index.groups[tab.group] ?? []).enumerated()
        where script[page].visible == true || index == tab.index { release(.visible, of: page) }
        turn(tab.group, to: tab.index, mirroring: false, flow: flow)
        script[tab.group].pageGate = flow.pagesShownByBindings(tab.group)
    }

    /// A script's `Visible` on `name`: a page shown turns its group to it, the rest going
    /// (`showTurnsGroup`, `showPage`); otherwise the value holds until its `Visibility` bindings next
    /// change from where they stand now (`override`).
    mutating func setVisible(_ name: String, to visible: Bool, keysScriptAtLoad: Bool, flow: AIMPSkinDataflow) {
        if visible, let tab = flow.skin.index.tabOf[name], flow.showTurnsGroup(tab, keysScriptAtLoad: keysScriptAtLoad) {
            showPage(tab, flow: flow)
        } else {
            override(.visible, of: name, to: visible, flow: flow)
        }
    }
}
