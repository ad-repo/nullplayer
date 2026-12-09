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

    /// Whether page `page` of `group` is on by its own `Visibility` bindings: all on, or none.
    func pageIsOn(_ group: String, page: Int, depth: Int = 0) -> Bool {
        guard let pages = skin.index.pageGates[group], pages.indices.contains(page) else { return true }
        return pages[page].allSatisfy { value(of: $0, depth: depth + 1) != 0 }
    }

    /// The pages of `group` whose own `Visibility` bindings are all on, as bits (page n, bit n; a
    /// page with none is never on); nil for a group no page of which has any (`AIMPSkinIndex.pageGates`).
    func pagesShownByBindings(_ group: String, depth: Int = 0) -> Int? {
        guard let pages = skin.index.pageGates[group] else { return nil }
        return pages.prefix(Int.bitWidth - 1).enumerated().reduce(0) { bits, page in
            let (index, gates) = page
            return !gates.isEmpty && gates.allSatisfy({ value(of: $0, depth: depth + 1) != 0 }) ? bits | 1 << index : bits
        }
    }
}

extension AIMPSkinState.Held where Value == Int, Gate == Int {
    /// A tabbed group's page, turned over what turns it otherwise: its `ActivePage` binding
    /// (`boundPage`), handed back as that reads another page; else its pages' own `Visibility`
    /// bindings (`pagesShownByBindings`), handed back as one of them comes on, showing it. A page
    /// going off turns nothing: Sharp GF-777's seek group stays on `FF` as `Null` goes off when its
    /// APLD count is set, and goes back to `Null` as the count is back at 0 (#939).
    static var page: Self {
        .init(field: \.activePage, gate: \.pageGate, reading: { flow, group in
            flow.pageLink(group) != nil ? flow.boundPage(group) : flow.pagesShownByBindings(group)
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
}
