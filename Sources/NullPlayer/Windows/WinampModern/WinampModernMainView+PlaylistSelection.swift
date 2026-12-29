import AppKit

/// The modified clicks of the drawn playlist (#1290): Shift extends the selection from its anchor, ⌘
/// adds or takes out one row. The plain click, which may become a drag, is `PlaylistRowDrag`'s.
extension WinampModernMainView {
    /// The track row under `point`: nil off the list, on its scrollbar, and below the last track.
    func playlistRow(at point: CGPoint) -> Int? {
        guard let holder = renderer.componentHolder(at: point), holder.kind == .playlist else { return nil }
        let rowCount = componentHost?.playlistTrackCount ?? 0
        if let bar = renderer.playlistScrollbar(in: holder.frame, rowCount: rowCount, holder: holder.object),
           bar.track.contains(point) { return nil }
        return renderer.playlistRow(at: point, in: holder.frame, holder: holder.object)
            .flatMap { $0 < rowCount ? $0 : nil }
    }

    /// A ⌘-press on a playlist row: the window drag is only primed, so the release can toggle the row
    /// unless the press became a drag.
    func beginCommandPlaylistPress(row: Int, window: NSWindow, event: NSEvent) {
        commandPressedPlaylistRow = row
        primedDragWindow = window
        windowDragStartPoint = event.locationInWindow
    }

    func extendPlaylistSelection(to row: Int) {
        guard let componentHost, row < componentHost.playlistTrackCount else { return }
        let anchor = componentHost.playlistSnapshot().selectedIndex
        componentHost.playlistSetSelection(WinampModernPlaylistSelection.extended(from: anchor, to: row),
                                           anchor: anchor)
        needsDisplay = true
    }

    func togglePlaylistRow(_ row: Int) {
        guard let componentHost else { return }
        componentHost.playlistSetSelection(
            componentHost.playlistSnapshot().selectedRows.symmetricDifference([row]), anchor: row)
        needsDisplay = true
    }
}
