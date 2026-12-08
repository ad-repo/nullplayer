import Foundation

extension AIMPSkinDataflow {
    /// The page a group's `ActivePage` binding reads; nil with none, or one no `Int` holds. A turn
    /// holds until this changes (`AIMPSkinState.handBack`).
    func boundPage(_ group: String, depth: Int = 0) -> Int? {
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

extension AIMPSkinState.Held where Value == Int, Gate == Int {
    /// A tabbed group's page, turned over its `ActivePage` binding (`boundPage`).
    static var page: Self { .init(field: \.activePage, gate: \.pageGate) { $0.boundPage($1) } }
}

extension AIMPSkinState {
    /// Turns tabbed group `group` to `page` over its `ActivePage` binding (`Held.page`). `mirroring`,
    /// a mirrored page's group turns with it (`AIMPSkinIndex.mirrors`), as on a click or a script's
    /// `ExecuteAction`; a script's `Set('ActivePage', …)` has never turned the mirror, unmeasured in AIMP.
    mutating func turn(_ group: String, to page: Int, mirroring: Bool, flow: AIMPSkinDataflow) {
        override(.page, of: group, to: page, flow: flow)
        let index = flow.skin.index
        guard mirroring, let pages = index.groups[group], pages.indices.contains(page), let mirror = index.mirrors[pages[page]],
              let other = index.tabOf[mirror] else { return }
        override(.page, of: other.group, to: other.index, flow: flow)
    }
}
