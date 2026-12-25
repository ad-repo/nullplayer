import CoreGraphics

extension AIMPSkinLayout {
    /// How big a control's playlist tabs are, and their fonts.
    private struct TabMeasure {
        /// A tab's size, by its caption and font and whether it is lit.
        let size: (String, AIMPSkinFont, Bool) -> CGSize
        let litFont: AIMPSkinFont
        let idleFont: AIMPSkinFont
    }

    /// AIMP 4's playlist tabs (`TabControl` over `prvPlaylistManager`), or its library's: NullPlayer's
    /// library is one lit tab. The lit playlist's caption is in `FontPlayingActive` while it plays
    /// (FUi's red "Default").
    func tabControl(_ tabs: AIMPSkinControl.Tabs, library: Bool, control: AIMPSkinControl, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        guard let row = tabs.row(in: rect) else { return (.pageTabs(tabs, []), []) }
        let picture = (flow.image(tabs.picture) ?? flow.image(tabs.optionsPicture))?.frameSize ?? CGSize(width: row.width, height: 20)
        // The tab at its picture's height, the control cutting off what runs past it: AIMP Modern
        // v3.63's 35-px library tab in a 25-px control set 9 px above its row, its caption centred on
        // the whole tab, in the part that shows.
        func size(width: CGFloat) -> CGSize {
            tabs.isVertical ? CGSize(width: row.width, height: min(row.height, picture.height)) : CGSize(width: min(row.width, width), height: picture.height)
        }
        if library {
            // As wide as NullPlayer's own caption needs, `AutoSize` or not.
            let caption = tabs.listsSources ? "Local files" : "Music Library", font = resolved(tabs.font)
            let tab = size(width: max(tabWidth(tabs, caption: caption, font: font, offsets: tabs.offsets, picture: picture.width),
                                      AIMPSkinText.width(caption, font: font, shelf: skin.fontShelf) + 24))
            return (.pageTabs(tabs, [AIMPSkinTab(rect: CGRect(origin: row.origin, size: tab), caption: caption, font: font,
                                                 lit: true, offsets: tabs.offsets)]), [])
        }
        // A row's tab is its picture's width, a longer name cut short, unless it is `AutoSize`: AIMP
        // 5.40 draws Glass AIMP's all 94 px, W10's up to 200.
        func measured(_ caption: String, _ font: AIMPSkinFont, lit: Bool) -> CGSize {
            size(width: tabs.autoSizes ? tabWidth(tabs, caption: caption, font: font, offsets: tabs.captionOffsets(lit: lit), picture: picture.width) : picture.width)
        }
        let (shown, targets) = playlistTabs(tabs, TabMeasure(size: measured(_:_:lit:), litFont: resolved(isPlaying ? tabs.playingFont : tabs.font),
                                                             idleFont: resolved(tabs.idleFont ?? tabs.font)),
                                            control: control, row: row, in: rect)
        return (.pageTabs(tabs, shown), targets)
    }

    /// `PlaylistTabs`: each tab its picture's size, a column's as wide as the column.
    func playlistTabs(_ tabs: AIMPSkinControl.Tabs, control: AIMPSkinControl, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        guard let row = tabs.row(in: rect) else { return (.playlistTabs(tabs, []), []) }
        let picture = flow.image(tabs.optionsPicture)?.frameSize ?? CGSize(width: min(row.width, 100), height: min(row.height, 20))
        let size = CGSize(width: tabs.isVertical ? row.width : picture.width, height: picture.height)
        let (shown, targets) = playlistTabs(tabs, TabMeasure(size: { _, _, _ in size }, litFont: resolved(isPlaying ? tabs.playingFont : tabs.activeFont),
                                                             idleFont: resolved(tabs.idleFont ?? tabs.activeFont)),
                                            control: control, row: row, in: rect)
        return (.playlistTabs(tabs, shown), targets)
    }

    private var isPlaying: Bool { flow.host.player.playState == .playing }
    private func resolved(_ font: AIMPSkinFont) -> AIMPSkinFont { font.resolved(in: skin.resources, links: flow.state.script.resourceLinks) }

    /// The queue's tab and a tab for each of the source's playlists, as AIMP 5.40 draws several
    /// playlists: from the start of the row or the top of the column, only those that fit whole,
    /// scrolled to the lit one, which lies over its neighbours where they overlap. The queue's alone
    /// takes no clicks: a press on it moves the window.
    private func playlistTabs(_ tabs: AIMPSkinControl.Tabs, _ measure: TabMeasure, control: AIMPSkinControl, row: CGRect,
                              in rect: CGRect) -> ([AIMPSkinTab], [AIMPSkinTarget]) {
        let playlists = flow.host.player.playlistTabs, vertical = tabs.isVertical
        func font(_ playlist: AIMPSkinPlayerSnapshot.PlaylistTab) -> AIMPSkinFont { playlist.lit ? measure.litFont : measure.idleFont }
        func size(_ playlist: AIMPSkinPlayerSnapshot.PlaylistTab) -> CGSize { measure.size(playlist.name, font(playlist), playlist.lit) }
        let scroll = AIMPSkinTabScroll(count: playlists.count, spacing: tabs.spacing, room: vertical ? row.height : row.width,
                                       top: flow.state.lists.playlistTabsTop, lit: playlists.firstIndex(where: \.lit) ?? 0) {
            let size = size(playlists[$0])
            return vertical ? size.height : size.width
        }
        if let name = control.name { tabScrolls[name] = scroll }
        var along: CGFloat = 0
        var shown: [(tab: AIMPSkinTab, id: String?)] = []
        for playlist in playlists[scroll.shown] {
            let origin = vertical ? CGPoint(x: row.minX, y: row.minY + along) : CGPoint(x: row.minX + along, y: row.minY)
            let box = CGRect(origin: origin, size: size(playlist))
            along += (vertical ? box.height : box.width) + tabs.spacing
            shown.append((AIMPSkinTab(rect: box, caption: playlist.name, font: font(playlist), lit: playlist.lit,
                                      offsets: tabs.captionOffsets(lit: playlist.lit), isLoading: playlist.isLoading), playlist.id))
        }
        shown = shown.filter { !$0.tab.lit } + shown.filter(\.tab.lit)
        guard playlists.count > 1 else { return (shown.map(\.tab), []) }
        // The bare row beside the tabs, a window's own in AIMP: the wheel scrolls them over it, and the
        // control's right-click (`PopupMenu`) is over all of it (`Offers`).
        return (shown.map(\.tab), Self.offer(control, control.name ?? "", .face, rect: rect) + shown.flatMap {
            Self.tabTarget(control, .playlistTab(id: $0.id, scroll: scroll), tab: $0.tab.rect, row: row, in: rect)
        })
    }

    /// A tab's click target: only what the painter shows, clipped to the row and to the control
    /// (`inTabRow`); none where nothing shows.
    static func tabTarget(_ control: AIMPSkinControl, _ kind: AIMPSkinTarget.Kind, tab: CGRect, row: CGRect, in rect: CGRect) -> [AIMPSkinTarget] {
        var hit = tab.intersection(row).intersection(rect)
        guard !hit.isEmpty else { return [] }
        // The painter mirrors the control about its rect (`mirrored`), so a tab lies where its reflection does.
        if control.flipX { hit.origin.x = rect.minX + rect.maxX - hit.maxX }
        if control.flipY { hit.origin.y = rect.minY + rect.maxY - hit.maxY }
        return offer(control, control.name ?? "", kind, rect: hit)
    }
}

/// Which of a row's playlist tabs are in view.
struct AIMPSkinTabScroll: Equatable, Sendable {
    /// The tabs drawn, whole, the first always; and the last that can be first.
    let shown: Range<Int>
    let maxTop: Int

    /// `count` tabs, `spacing` apart, in a row with `room` for them, from tab `top` on; with no `top`,
    /// from the first that leaves tab `lit` in view. `length` gives a tab's, asked only of those near
    /// what shows: a server may have hundreds of playlists, their names measured each frame.
    init(count: Int, spacing: CGFloat = 0, room: CGFloat, top: Int?, lit: Int, length: (Int) -> CGFloat) {
        /// The first tab from which every one through `last` fits.
        func first(through last: Int) -> Int {
            var first = last, taken = length(last)
            while first > 0 {
                taken += spacing + length(first - 1)
                guard taken <= room else { break }
                first -= 1
            }
            return first
        }
        maxTop = first(through: count - 1)
        let top = min(max(0, top ?? first(through: lit)), maxTop)
        var end = top + 1, taken = length(top)
        while end < count {
            taken += spacing + length(end)
            guard taken <= room else { break }
            end += 1
        }
        shown = top..<end
    }

    /// The first tab in view after a scroll of `tabs` (negative: back) from `top`, where a scroll since
    /// this was drawn left it, else from the first drawn.
    func top(movedBy tabs: Int, from top: Int?) -> Int { min(max(0, min(top ?? shown.lowerBound, maxTop) + tabs), maxTop) }
}
