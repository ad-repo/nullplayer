import CoreGraphics

extension AIMPSkinLayout {
    /// AIMP 4's library tabs (`TabControl` over `prvMusicLibraryManager`): NullPlayer's library is one lit
    /// tab, as wide as NullPlayer's own caption needs, `AutoSize` or not.
    func libraryTab(_ tabs: AIMPSkinControl.Tabs, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        guard let row = tabs.row(in: rect) else { return (.tabs([], picture: nil, clip: nil), []) }
        let picture = controlTabPicture(tabs), clip = row.intersection(rect)
        let caption = tabs.listsSources ? "Local files" : "Music Library", font = resolved(tabs.font)
        let box = CGRect(origin: row.origin, size: controlTabSize(tabs, picture: picture, row: row) {
            max(tabWidth(tabs, caption: caption, font: font, offsets: tabs.offsets, picture: $0),
                AIMPSkinText.width(caption, font: font, shelf: skin.fontShelf) + 24)
        })
        return (.tabs([controlTab(tabs, at: box, caption: caption, font: font, lit: true, offsets: tabs.offsets, clip: clip)],
                      picture: picture, clip: clip), [])
    }

    /// AIMP 4's playlist tabs (`TabControl` over `prvPlaylistManager`). The lit playlist's caption is in
    /// `FontPlayingActive` while it plays (FUi's red "Default").
    func playlistTabControl(_ tabs: AIMPSkinControl.Tabs, control: AIMPSkinControl, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        guard let row = tabs.row(in: rect) else { return (.tabs([], picture: nil, clip: nil), []) }
        let picture = controlTabPicture(tabs), clip = row.intersection(rect)
        let litFont = resolved(isPlaying ? tabs.playingFont : tabs.font), idleFont = resolved(tabs.idleFont ?? tabs.font)
        let (shown, targets) = playlistTabs(tabs, control: control, row: row, in: rect) { playlist, origin in
            let font = playlist.lit ? litFont : idleFont, offsets = tabs.captionOffsets(lit: playlist.lit)
            // A row's tab is its picture's width, a longer name cut short, unless it is `AutoSize`: AIMP
            // 5.40 draws Glass AIMP's all 94 px, W10's up to 200.
            let size = controlTabSize(tabs, picture: picture, row: row) {
                tabs.autoSizes ? tabWidth(tabs, caption: playlist.name, font: font, offsets: offsets, picture: $0) : $0
            }
            return controlTab(tabs, at: CGRect(origin: origin, size: size), caption: playlist.name, font: font, lit: playlist.lit,
                              offsets: offsets, isLoading: playlist.isLoading, clip: clip)
        }
        return (.tabs(shown, picture: picture, clip: clip), targets)
    }

    /// The size of a `TabControl`'s playlist or library tab, `width` making a row's of its picture's. At its
    /// picture's height, the control cutting off what runs past it: AIMP Modern v3.63's 35-px library tab
    /// in a 25-px control set 9 px above its row, its caption centred on the whole tab, in the part that shows.
    private func controlTabSize(_ tabs: AIMPSkinControl.Tabs, picture: AIMPSkinImage?, row: CGRect, width: (CGFloat) -> CGFloat) -> CGSize {
        let picture = picture?.frameSize ?? CGSize(width: row.width, height: 20)
        return tabs.isVertical ? CGSize(width: row.width, height: min(row.height, picture.height))
            : CGSize(width: min(row.width, width(picture.width)), height: picture.height)
    }

    /// `PlaylistTabs`: each tab its picture's size, a column's as wide as the column, its caption 4 px past
    /// its offsets unless centred. With no `TabsOffset` the control does not clip its tabs, whose picture
    /// may be wider than it.
    func playlistTabs(_ tabs: AIMPSkinControl.Tabs, control: AIMPSkinControl, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        guard let row = tabs.row(in: rect) else { return (.tabs([], picture: nil, clip: nil), []) }
        let picture = flow.image(tabs.optionsPicture), clip = tabs.rowOffsets.map { _ in row.intersection(rect) }
        let frame = picture?.frameSize ?? CGSize(width: min(row.width, 100), height: min(row.height, 20))
        let size = CGSize(width: tabs.isVertical ? row.width : frame.width, height: frame.height)
        let litFont = resolved(isPlaying ? tabs.playingFont : tabs.activeFont), idleFont = resolved(tabs.idleFont ?? tabs.activeFont)
        let centred = tabs.alignment == .center
        let (shown, targets) = playlistTabs(tabs, control: control, row: row, in: rect) { playlist, origin in
            let box = CGRect(origin: origin, size: size), inner = tabs.captionOffsets(lit: playlist.lit)?.inset(box) ?? box
            let past = CGRect(x: inner.minX + 4, y: inner.minY, width: max(0, inner.width - 4), height: inner.height)
            return AIMPSkinTab(rect: box, caption: playlist.name, font: playlist.lit ? litFont : idleFont, lit: playlist.lit, isLoading: playlist.isLoading,
                               captionBox: centred ? inner : past, captionClip: clip.map(inner.intersection) ?? inner, alignment: centred ? .center : .left)
        }
        return (.tabs(shown, picture: picture, clip: clip), targets)
    }

    private var isPlaying: Bool { flow.host.player.playState == .playing }
    private func resolved(_ font: AIMPSkinFont) -> AIMPSkinFont { font.resolved(in: skin.resources, links: flow.state.script.resourceLinks) }

    /// The queue's tab and a tab for each of the source's playlists, as AIMP 5.40 draws several
    /// playlists: from the start of the row or the top of the column, only those that fit whole,
    /// scrolled to the lit one, which lies over its neighbours where they overlap. `make` gives one at
    /// its origin. The queue's alone takes no clicks: a press on it moves the window.
    private func playlistTabs(_ tabs: AIMPSkinControl.Tabs, control: AIMPSkinControl, row: CGRect, in rect: CGRect,
                              make: (AIMPSkinPlayerSnapshot.PlaylistTab, CGPoint) -> AIMPSkinTab) -> ([AIMPSkinTab], [AIMPSkinTarget]) {
        let playlists = flow.host.player.playlistTabs, vertical = tabs.isVertical
        func length(_ tab: AIMPSkinTab) -> CGFloat { vertical ? tab.rect.height : tab.rect.width }
        let scroll = AIMPSkinTabScroll(count: playlists.count, spacing: tabs.spacing, room: vertical ? row.height : row.width,
                                       top: flow.state.lists.playlistTabs?.top(in: playlists), lit: playlists.firstIndex(where: \.lit) ?? 0) {
            length(make(playlists[$0], .zero))
        }
        if let name = control.name { tabScrolls[name] = scroll }
        var along: CGFloat = 0
        var shown: [(tab: AIMPSkinTab, id: String?)] = []
        for playlist in playlists[scroll.shown] {
            let tab = make(playlist, vertical ? CGPoint(x: row.minX, y: row.minY + along) : CGPoint(x: row.minX + along, y: row.minY))
            along += length(tab) + tabs.spacing
            shown.append((tab, playlist.id))
        }
        shown = shown.filter { !$0.tab.lit } + shown.filter(\.tab.lit)
        guard playlists.count > 1 else { return (shown.map(\.tab), []) }
        // The bare row beside the tabs, a window's own in AIMP: the wheel scrolls them over it. The control's
        // right-click (`PopupMenu`) is over all of it.
        var targets = Self.offer(control, control.name ?? "", .playlistTab(id: nil, scroll: scroll), rect: rect) + shown.flatMap {
            Self.tabTarget(control, .playlistTab(id: $0.id, scroll: scroll), tab: $0.tab.rect, row: row, in: rect)
        }
        for i in targets.indices { targets[i].rightClick = control.rightClick }
        return (shown.map(\.tab), targets)
    }

    /// A tab's click target: only what the painter shows, clipped to the row and to the control
    /// (`AIMPSkinTab`); none where nothing shows.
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
