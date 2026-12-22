import CoreGraphics

extension AIMPSkinLayout {
    /// As AIMP 5.40 draws Bliss_AIO's: a tab per page from the row's start, each its caption's width
    /// plus `TextOffsetsActive` either side (at least its picture's, at most `AutoSizeMaxWidth`), at its
    /// picture's height, the shown page's lit; a click on one shows its page.
    func pageTabs(_ tabs: AIMPSkinControl.Tabs, group: String, control: AIMPSkinControl, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        let pages = skin.index.groups[group] ?? []
        guard let row = tabs.row(in: rect), !pages.isEmpty else { return (.pageTabs(tabs, []), []) }
        let picture = flow.image(tabs.picture) ?? flow.image(tabs.optionsPicture)
        let size = picture?.frameSize ?? CGSize(width: 0, height: row.height)
        let shown = flow.activePage(group)
        let links = flow.state.script.resourceLinks
        var x = row.minX, y = row.minY
        var pageTabs: [AIMPSkinPageTab] = []
        for (i, page) in pages.enumerated() {
            let caption = skin.index.pageCaptions[page] ?? page
            let font = ((i == shown ? tabs.activeFont : tabs.idleFont) ?? tabs.activeFont).resolved(in: skin.resources, links: links)
            let box: CGRect
            if tabs.isVertical {
                box = CGRect(x: row.minX, y: y, width: row.width, height: size.height)
                y += size.height
            } else {
                let text = AIMPSkinText.width(caption, font: font, shelf: skin.fontShelf) + (tabs.offsets.map { CGFloat($0.left + $0.right) } ?? 12)
                let width = min(tabs.maxWidth ?? .greatestFiniteMagnitude, max(size.width, text.rounded(.up)))
                box = CGRect(x: x, y: row.minY, width: width, height: size.height)
                x += width
            }
            pageTabs.append(AIMPSkinPageTab(rect: box, caption: caption, font: font, lit: i == shown))
        }
        let cells = pageTabs.enumerated().compactMap { i, tab -> AIMPSkinTarget? in
            // Only what the painter shows: clipped to the row and to the control (`inTabRow`).
            var hit = tab.rect.intersection(row).intersection(rect)
            guard !hit.isEmpty else { return nil }
            // The painter mirrors the control about its rect (`mirrored`), so a tab lies where its reflection does.
            if control.flipX { hit.origin.x = rect.minX + rect.maxX - hit.maxX }
            if control.flipY { hit.origin.y = rect.minY + rect.maxY - hit.maxY }
            return AIMPSkinTarget(control: control.id, name: control.name ?? "", kind: .page(group: group, step: AIMPSkinStep(String(i))), rect: hit)
        }
        return (.pageTabs(tabs, pageTabs), cells)
    }
}

/// One tab of a `TabControl` over a tabbed group's pages: where it lies, its page's caption in the
/// font it is drawn in, and whether its page is the one shown.
struct AIMPSkinPageTab: Sendable {
    let rect: CGRect
    let caption: String
    let font: AIMPSkinFont
    let lit: Bool
}
