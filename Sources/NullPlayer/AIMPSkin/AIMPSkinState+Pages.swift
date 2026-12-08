import Foundation

extension AIMPSkinDataflow {
    /// The page a group's `ActivePage` binding reads; nil with none, or one no `Int` holds. A turn
    /// holds until this changes (`AIMPSkinState.turn`).
    func pageGate(_ group: String, depth: Int = 0) -> Int? {
        // Two groups that each take the other's page keep each other in step; neither is the
        // other's source, so each turns by its pages' own bindings: Kantaris-Teyp's left and right
        // speakers (`GroupLSp`, `GroupRSp`), each page shown with its style's page of `QFI`, read
        // as page 0 whatever the style.
        let link = skin.index.pageLinks[group].flatMap { link -> AIMPSkinLink? in
            if case .page(let other) = link.read, case .page(group)? = skin.index.pageLinks[other]?.read { return nil }
            return link
        }
        // A reading no `Int` holds (an expression's infinity) binds nothing.
        return link.flatMap { Int(exactly: value(of: $0, depth: depth + 1).rounded()) }
    }
}

extension AIMPSkinState {
    /// Turns tabbed group `group` to `page` over its `ActivePage` binding, as a script's
    /// `Set('ActivePage', …)` does: the binding sets the page as its source changes, and a turn
    /// holds until it next does (`override(_:of:to:gate:reading:)`). Sharp GF-777's function switch
    /// turns `Function`, whose page follows `FunctionStateCounter`; `FunctionScript`, bound to the
    /// page, raises or folds the antenna and moves the counter after it (ad-repo/nullplayer#939).
    mutating func turn(_ group: String, to page: Int, gateFrom flow: AIMPSkinDataflow) {
        override(\.activePage, of: group, to: page, gate: \.pageGate, reading: flow.pageGate(group))
    }

    /// `turn`, and a mirrored page's group with it (`AIMPSkinIndex.mirrors`), as a click or a
    /// script's `ExecuteAction` turns it.
    mutating func turn(_ group: String, to page: Int, withMirrorIn index: AIMPSkinIndex, gateFrom flow: AIMPSkinDataflow) {
        turn(group, to: page, gateFrom: flow)
        if let pages = index.groups[group], pages.indices.contains(page), let mirror = index.mirrors[pages[page]],
           let other = index.tabOf[mirror] {
            turn(other.group, to: other.index, gateFrom: flow)
        }
    }
}
