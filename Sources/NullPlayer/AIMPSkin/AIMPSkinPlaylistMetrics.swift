import CoreGraphics

/// The playlist's vertical measures, which its layout (`AIMPSkinLayout.Rows`) and its painter both
/// read: AIMP's row is 4 px, the title's line, 2 px, the details' line and 2 px; a group's header band
/// is its font and 13 px.
struct AIMPSkinPlaylistMetrics: Equatable {
    static let above: CGFloat = 4
    static let between: CGFloat = 2
    static let below: CGFloat = 2
    static let headerPadding: CGFloat = 13

    /// A track's row and a header's band, at the list's normal fonts.
    let item: CGFloat
    let header: CGFloat
    /// Whether they are for rows with their second line (`AIMPSkinPlayerSnapshot.playlistShowsDetails`).
    let details: Bool

    init(item: CGFloat, header: CGFloat, details: Bool = true) { (self.item, self.header, self.details) = (item, header, details) }

    /// `headerPicture`: the height of the header's own picture, which the band is at least (Soot's
    /// 41-px `texPlaylistHeaderBackground`, its rule 40 px down in AIMP 5.40).
    init(_ style: AIMPSkinControl.Playlist, headerPicture: CGFloat = 0, details: Bool) {
        let (above, below) = Self.padding(style)
        let item: CGFloat
        if details {
            let line = CGFloat(style.look(.normal, .inactive).font?.height ?? 13)
            item = above + line + Self.between + CGFloat(style.look(.normal, .inactive).detailFont?.height ?? 11) + below
        } else {
            // One line clips at the row's bottom, so it holds the tallest title font any row state uses (a selected
            // or playing row's may be taller than the normal one's).
            let tallest = AIMPSkinControl.Playlist.Row.allCases.flatMap { row in
                AIMPSkinControl.Playlist.Focus.allCases.map { CGFloat(style.look(row, $0).font?.height ?? 13) }
            }.max() ?? 13
            item = above + tallest + below
        }
        self.init(item: item,
                  header: max(CGFloat(style.headerFont.height) + Self.headerPadding, headerPicture),
                  details: details)
    }

    /// Above and below a row's lines: the skin's `ItemIndents` top and bottom where it gives them
    /// (Soot's 10 and 10, 50-px rows in AIMP 5.40), else AIMP's 4 and 2.
    static func padding(_ style: AIMPSkinControl.Playlist) -> (above: CGFloat, below: CGFloat) {
        style.itemIndents.map { (CGFloat($0.top), CGFloat($0.bottom)) } ?? (above, below)
    }

    /// A row's band: its header's when its group opens there, and its track's.
    func band(opensGroup: Bool) -> CGFloat { (opensGroup ? header : 0) + item }

    /// Whether the row at `position` opens a group (its header band lies over it). `group` names each row's group.
    static func opensGroup(_ group: (Int) -> String, at position: Int) -> Bool {
        !group(position).isEmpty && (position == 0 || group(position - 1) != group(position))
    }

    /// The middle of a row's title line, the row at `top`, its title font `line` tall.
    static func titleMiddle(top: CGFloat, line: CGFloat, above: CGFloat = AIMPSkinPlaylistMetrics.above) -> CGFloat { top + above + line / 2 }

    /// The middle of its details line, under the title.
    static func detailsMiddle(top: CGFloat, line: CGFloat, detail: CGFloat, above: CGFloat = AIMPSkinPlaylistMetrics.above) -> CGFloat {
        top + above + line + between + detail / 2
    }
}

/// The playlist as its last frame drew it: how many rows showed, the room they had and their measures.
/// A follow to a playing row needs the last two to place it among the headers (`AIMPSkinRuntime`).
struct AIMPSkinPlaylistViewport: Equatable {
    let rows: Int
    let room: CGFloat
    let metrics: AIMPSkinPlaylistMetrics
}
