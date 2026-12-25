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
        var pageTabs: [AIMPSkinTab] = []
        for (i, page) in pages.enumerated() {
            let caption = skin.index.pageCaptions[page] ?? page
            let font = ((i == shown ? tabs.activeFont : tabs.idleFont) ?? tabs.activeFont).resolved(in: skin.resources, links: links)
            let box: CGRect
            if tabs.isVertical {
                box = CGRect(x: row.minX, y: y, width: row.width, height: size.height)
                y += size.height
            } else {
                let width = tabWidth(tabs, caption: caption, font: font, offsets: tabs.offsets, picture: size.width)
                box = CGRect(x: x, y: row.minY, width: width, height: size.height)
                x += width
            }
            pageTabs.append(AIMPSkinTab(rect: box, caption: caption, font: font, lit: i == shown, offsets: tabs.offsets))
        }
        let cells = pageTabs.enumerated().flatMap { i, tab in
            Self.tabTarget(control, .page(group: group, step: AIMPSkinStep(String(i))), tab: tab.rect, row: row, in: rect)
        }
        return (.pageTabs(tabs, pageTabs), cells)
    }

    /// A tab in a row that grows for its caption: the caption's width and its `offsets` either side, at
    /// least the `picture`'s, at most `AutoSizeMaxWidth`.
    func tabWidth(_ tabs: AIMPSkinControl.Tabs, caption: String, font: AIMPSkinFont, offsets: AIMPSkinImage.Margins?, picture: CGFloat) -> CGFloat {
        let text = AIMPSkinText.width(caption, font: font, shelf: skin.fontShelf) + (offsets.map { CGFloat($0.left + $0.right) } ?? 12)
        return min(tabs.maxWidth ?? .greatestFiniteMagnitude, max(picture, text.rounded(.up)))
    }
}

/// One tab of a `TabControl` or `PlaylistTabs`: where it lies, its page's or playlist's caption in the
/// font it is drawn in, and whether that is the one shown.
struct AIMPSkinTab: Sendable {
    let rect: CGRect
    let caption: String
    let font: AIMPSkinFont
    let lit: Bool
    /// How far its caption is set in from its edges, as it was measured: an idle page's by
    /// `TextOffsetsActive` too, an idle playlist's by `TextOffsets` (`Tabs.captionOffsets`).
    let offsets: AIMPSkinImage.Margins?
    /// Its playlist's tracks are on their way: a spinner stands for the caption, the tab its size.
    var isLoading = false
}
