#if DEBUG
import AppKit

/// `LIBRARY_ROW_TRACE=1`: one `LIBRARY ROWS` line each time a library browser changes — its window,
/// source and tab, the selected row indices, where its tabs and Add / Source buttons are, and every
/// row wholly on screen as `index:title@x,y`. Every position is a centre in the top-left screen
/// points `winhelper` clicks in. Each browser prints its own lines (Classic, Original, a `.wal`
/// skin's embedded one), tagged with its window's title. Polled, so a change from any route (a
/// click, a key, a scroll, a reload) is caught. Silent while the browser is hidden; while Flow /
/// Tiles stands in for the list it prints `lens=art` and no rows. `local-library` § Testing.
@MainActor
final class LibraryBrowserRowTrace {
    static let isEnabled = ProcessInfo.processInfo.environment["LIBRARY_ROW_TRACE"] != nil

    private weak var view: NSView?
    private unowned let coordinator: LibraryBrowserCoordinator
    private unowned let list: LibraryBrowserList
    private var timer: Timer?
    private var last = ""

    /// Polls until its view is gone: the timer holds the trace weakly, and `poll` ends the timer once
    /// the view, or the trace itself, has been released.
    init?(view: NSView, coordinator: LibraryBrowserCoordinator, list: LibraryBrowserList) {
        guard Self.isEnabled else { return nil }
        self.view = view
        self.coordinator = coordinator
        self.list = list
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated { self.poll() }
        }
    }

    private func poll() {
        guard let view else {
            timer?.invalidate()
            return
        }
        guard let window = view.window, window.isVisible, !view.isHiddenOrHasHiddenAncestor else {
            last = ""
            return
        }
        /// `rect`'s centre on screen, or nil when any of it is clipped out of the view.
        func centre(_ rect: NSRect) -> String? {
            let inView = coordinator.rowTraceToView(rect)
            guard !rect.isEmpty, view.visibleRect.contains(inView) else { return nil }
            let onScreen = window.convertToScreen(view.convert(inView, to: nil))
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            return "@\(Int(onScreen.midX)),\(Int(top - onScreen.midY))"
        }
        let model = list.model
        let rects = coordinator.rects
        let tabs = zip(LibraryBrowseMode.tabs, rects.tabs).compactMap { mode, rect in
            centre(rect).map { (mode == model.browseMode ? "\(mode.title)*" : mode.title) + $0 }
        }
        let selected = model.selectedIndices.sorted().map(String.init).joined(separator: ",")
        var line = "window=\"\(window.title)\" source=\(model.currentSource) tabs=[\(tabs.joined(separator: "|"))]"
            + " add=\(centre(rects.add) ?? "-") sourceMenu=\(centre(rects.source) ?? "-") selected=[\(selected)]"
        if list.lens.isPresenting {
            line += " lens=art"
        } else {
            let layout = list.rowTraceLayout()
            let items = model.displayItems
            let first = min(items.count, max(0, Int(list.scrollOffset / layout.rowHeight)))
            let visible = first..<min(items.count, first + Int(layout.rows.height / layout.rowHeight) + 2)
            let rows = visible.compactMap { index -> String? in
                let rect = layout.rowRect(index, scrollOffset: list.scrollOffset)
                guard layout.rows.contains(rect) else { return nil }
                return centre(rect).map { "\(index):\(items[index].title)\($0)" }
            }
            line += " lens=list rows=[\(rows.joined(separator: "|"))]"
        }
        guard line != last else { return }
        last = line
        NSLog("LIBRARY ROWS %@", line)
    }
}
#endif
