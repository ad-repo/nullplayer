import CoreGraphics
import Foundation

extension PlexampSkinStage {
    /// Tells the program how its lists stand (`lists.<name>.state` and the rest).
    func setListInputs() {
        if !skin.screens.isEmpty {
            machine.inputs["screens"] = .record(skin.screens.mapValues { _ in .record(["up": .int(0), "shown": .float(0)]) }
                .merging(content.screens.mapValues { .record(["up": .int($0.isUp ? 1 : 0), "shown": .float($0.shown)]) }) { $1 })
        }
        guard !skin.lists.isEmpty else { return }
        var fields: [String: PlexampValue] = ["available": .int(content.hasLibrary ? 1 : 0)]
        for name in skin.lists.keys { fields[name] = (content.lists[name] ?? PlexampLibraryList()).input(listViews[name]) }
        machine.inputs["lists"] = .record(fields)
        machine.inputs["picked"] = .record(["depth": .int(content.picked.depth), "kind": .int(content.picked.kind)])
        let content = content, plays = skin.readsPlays
        machine.listEntry = { content.lists[$0]?.record(at: $1, plays: plays) ?? PlexampLibraryList.none }
        // Before the rows are chosen: a list that got shorter shows its end, and one with no rows laid out is never measured.
        for name in skin.lists.keys { listViews[name]?.hold(count: content.lists[name]?.entries.count ?? 0) }
    }

    /// The lists to have loaded: those a showing node reads, and those the program does or whose own `when` says so.
    func noteLists(_ scenes: [PlexampScene?]) {
        guard !skin.lists.isEmpty else { return }
        var asked = scenes.reduce(into: Set<String>()) { $0.formUnion($1?.listsRead ?? []) }
        for (name, request) in skin.lists {
            if let when = request.when {
                if skin.holds(when) { asked.insert(name) } else { asked.remove(name) }
            } else if skin.listsReadByProgram.contains(name) { asked.insert(name) }
        }
        askedLists = asked
        libraryRows = [:]
        for scene in scenes.compactMap({ $0 }) {
            libraryRows.merge(scene.libraryRows) { min($0.lowerBound, $1.lowerBound)..<max($0.upperBound, $1.upperBound) }
            // Known to be browsed before its first entries come, as it is then loaded whole.
            for name in scene.libraryLists.compactMap(\.node.libraryList) where listViews[name] == nil { listViews[name] = PlexampListView() }
        }
    }

    /// Moves the rows of each `browse` list of `scene` to where the listener has scrolled them.
    func placeLibraryRows(_ scene: PlexampScene) {
        for list in scene.libraryLists {
            guard let name = list.node.libraryList, let first = list.children.first, case .album(_, let index, _)? = first.source else { continue }
            let pitch = list.children.count > 1 ? list.children[1].frame.minY - first.frame.minY : first.frame.height
            guard pitch > 0 else { continue }
            var view = listViews[name] ?? PlexampListView()
            view.measure(pitch: pitch, height: list.frame.height, count: content.lists[name]?.entries.count ?? 0)
            listViews[name] = view
            for row in list.children { row.move(by: CGFloat(index) * pitch - view.offset) }
        }
    }

    /// Scrolls a `browse` list `delta` points, as a finger moves it.
    func browseLibrary(_ list: PlexampSceneNode, by delta: CGFloat) {
        guard let name = list.node.libraryList else { return }
        listViews[name]?.scroll(by: delta)
    }
}
