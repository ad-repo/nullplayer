import AppKit

/// The colours NullPlayer's own windows wear beside an AIMP skin (EQ, Lyrics, the analyzers, and the
/// playlist or library a skin does not draw), read from the skin's own lists, as Sonique's come from
/// its playlist colours (`SoniqueSkinPalette`): the playlist's ground, its rows' text, the playing
/// row's text, and the selected row's fill and text.
///
/// The ground is the commonest colour the skin drew over its playlist (`drawn`, the frame on screen;
/// `SkinnedSurfaceStyle.dominantColor`, as an Audion face's ground is found from the drawn face):
/// what a list shows through a clear colour or an empty picture, Glass_AIMP's blue panel. Without a
/// frame, or a playlist in it, the playlist's colour, else the library lists' fill. What the lists
/// leave out comes from `neutral`.
///
/// Everything is read through `flow`, as the skin draws it now: the theme's aliases, so Soot's and
/// M5's script-switched themes give their current colours and pictures; clear is none.
/// `SkinnedSurfaceStyle` runs every foreground through `legible`.
enum AIMPSkinPalette {
    /// AIMP's dark grey with its orange accent: no skin, or one whose lists name no colours.
    static let neutral: SkinnedSurfaceStyle = {
        let ground = NSColor(calibratedWhite: 0.14, alpha: 1)
        let text = NSColor(calibratedWhite: 0.8, alpha: 1)
        let selection = SkinnedSurfaceStyle.blend(ground, toward: NSColor(calibratedRed: 0.94, green: 0.49, blue: 0.09, alpha: 1), by: 0.45)
        return SkinnedSurfaceStyle(roles: SkinnedSurfaceRoles(
            background: ground, text: text, currentText: .white, selectionBackground: selection, selectionText: .white,
            treeText: text, treeSelection: selection))
    }()

    /// On a metal deck (`metalFinish`) the same colours sit on that metal.
    static func surfaceStyle(for flow: AIMPSkinDataflow, drawn: AIMPSkinFrame? = nil) -> SkinnedSurfaceStyle {
        let style = listStyle(for: flow, drawn: drawn)
        return drawn.flatMap(metalFinish).map(style.wearing) ?? style
    }

    /// The metal of a stereo component's face. Its deck shows no playlist (that is a window of its
    /// own), which tells it from the glossy grey player skins whose shading reads the same.
    static func metalFinish(of drawn: AIMPSkinFrame) -> MetalFinish? {
        let showsPlaylist = drawn.targets.contains { if case .playlist = $0.kind { true } else { false } }
        return showsPlaylist ? nil : MetalFinish.match(face: drawn.image, evidence: .component)
    }

    private static func listStyle(for flow: AIMPSkinDataflow, drawn: AIMPSkinFrame?) -> SkinnedSurfaceStyle {
        var playlist: AIMPSkinControl.Playlist?, library: AIMPSkinControl.Library?
        for control in flow.skin.index.controls {
            switch control.kind {
            case .playlist(let found): playlist = playlist ?? found
            case .libraryTree(let found), .libraryTable(let found): library = library ?? found
            default: continue
            }
        }
        if playlist == nil, library == nil { return neutral }
        let lists = library?.resolved(flow.visibleColor)
        let rows = playlist.map { $0.looks.focused }
        func own(_ argb: UInt32?) -> NSColor? { AIMPSkinColor.visible(argb: argb).flatMap { NSColor(cgColor: AIMPSkinText.color($0)) } }
        // As drawn: a font's colour is its `ColorID`'s or its resource's under the theme's links.
        func fontColor(_ font: AIMPSkinFont?) -> UInt32? {
            font.map { $0.resolved(in: flow.skin.resources, links: flow.state.script.resourceLinks).color }
        }
        let shown = drawn.flatMap { frame in
            frame.targets.first { if case .playlist = $0.kind { true } else { false } }
                .flatMap { SkinnedSurfaceStyle.dominantColor(of: frame.image, in: frame.imageRect($0.rect)) }
        }
        let background = shown ?? own(flow.visibleColor(playlist?.background)) ?? own(lists?.fill) ?? neutral.background
        let text = own(fontColor(rows?.normal.font)) ?? own(lists?.rowText) ?? neutral.text
        let selection = own(flow.visibleColor(rows?.selected.fill)) ?? own(lists?.selected) ?? neutral.selectionBackground
        return SkinnedSurfaceStyle(roles: SkinnedSurfaceRoles(
            background: background, text: text, currentText: own(fontColor(rows?.playing.font)) ?? text,
            selectionBackground: selection,
            selectionText: own(fontColor(rows?.selected.font)) ?? own(lists?.selectedText) ?? neutral.selectionText,
            treeText: text, treeSelection: selection))
    }
}
