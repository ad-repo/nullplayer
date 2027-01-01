import CoreGraphics
import Foundation

extension PlexampSkinStage {
    /// Tells the program how its lists stand (`lists.<name>.state` and the rest).
    func setListInputs() {
        if !skin.screens.isEmpty {
            machine.inputs["screens"] = .record(skin.screens.mapValues { _ in .record(["up": .int(0), "shown": .float(0)]) }
                .merging(content.screens.mapValues { .record(["up": .int($0.isUp ? 1 : 0), "shown": .float($0.shown)]) }) { $1 })
        }
        if skin.readsRecommendations {
            for name in PlexampNode.recommendations { machine.inputs[name] = recommendationInput(name) }
        }
        guard !skin.lists.isEmpty else { return }
        var fields: [String: PlexampValue] = ["available": .int(content.hasLibrary ? 1 : 0)]
        for name in listViews.keys { listViews[name]?.advance() }
        for name in skin.lists.keys { fields[name] = (content.lists[name] ?? PlexampLibraryList()).input(listViews[name]) }
        machine.inputs["lists"] = .record(fields)
        machine.inputs["picked"] = .record(["depth": .int(content.picked.depth), "kind": .int(content.picked.kind)])
        let content = content, plays = skin.readsPlays
        machine.listEntry = { content.lists[$0]?.record(at: $1, plays: plays) ?? PlexampLibraryList.none }
        // Before the rows are chosen: a list that got shorter shows its end, and one with no rows laid out is never measured.
        for name in skin.lists.keys { listViews[name]?.hold(count: content.lists[name]?.entries.count ?? 0) }
    }

    /// A Related tab list as a program reads it: its `length`, and each row's by its number (`relatedTracks.1.length`).
    private func recommendationInput(_ of: String) -> PlexampValue {
        var fields: [String: PlexampValue] = ["length": .int(content.lists[PlexampNode.recommendation(of)]?.entries.count ?? 0)]
        var row = 0
        while let list = content.lists[PlexampNode.recommendation(of, group: row)] {
            fields[String(row)] = .record(["length": .int(list.entries.count)])
            row += 1
        }
        return .record(fields)
    }

    /// The lists to have loaded: those a showing node reads, and those the program does or whose own `when` says so.
    func noteLists(_ scenes: [PlexampScene?]) {
        var asked = scenes.reduce(into: Set<String>()) { $0.formUnion($1?.listsRead ?? []) }
        for (name, request) in skin.lists {
            if let when = request.when {
                if skin.holds(when) { asked.insert(name) } else { asked.remove(name) }
            } else if skin.listsReadByProgram.contains(name) { asked.insert(name) }
        }
        askedLists = asked
        // A list no scene shows as a shelf any more is a plain list again, so its shelf is read as the list's (`placeLibraryRows`).
        let shown = Set(scenes.compactMap { $0 }.flatMap(\.shelves).compactMap(\.node.shelf))
        for name in listViews.keys where !shown.contains(name) { listViews[name]?.dropShelf() }
        libraryRows = [:]
        for scene in scenes.compactMap({ $0 }) {
            libraryRows.merge(scene.libraryRows) { min($0.lowerBound, $1.lowerBound)..<max($0.upperBound, $1.upperBound) }
            // Known to be browsed before its first entries come, as it is then loaded whole.
            for name in scene.libraryLists.compactMap(\.node.libraryList) + scene.shelves.compactMap(\.node.shelf) where listViews[name] == nil { listViews[name] = PlexampListView() }
            // Where a shelf starts is in the tree, so it is known before the list's entries come and a screen opens on them.
            for n in scene.shelves where n.node.properties["start"] as? String == "current" {
                if let name = n.node.shelf { listViews[name]?.startsAtCurrent = true }
            }
        }
    }

    /// Places what a scene's lists show: its `browse` rows, its shelves and the thumbs of its scroll bars.
    func placeLists(_ scene: PlexampScene) {
        placeLibraryRows(scene)
        placeShelves(scene)
        placeThumbs(scene)
    }

    /// Moves the rows of each `browse` list of `scene` to where the listener has scrolled them.
    func placeLibraryRows(_ scene: PlexampScene) {
        for list in scene.libraryLists {
            guard let name = list.node.libraryList, let first = list.children.first, case .album(_, let index, _)? = first.source else { continue }
            let isAcross = list.node.browsesAcross
            func start(_ r: CGRect) -> CGFloat { isAcross ? r.minX : r.minY }
            func length(_ r: CGRect) -> CGFloat { isAcross ? r.width : r.height }
            let pitch = list.children.count > 1 ? start(list.children[1].frame) - start(first.frame) : length(first.frame)
            guard pitch > 0 else { continue }
            var view = listViews[name] ?? PlexampListView()
            if listViews[name]?.shelf != nil {
                view.measureRows(pitch: pitch, extent: length(list.frame))
            } else {
                view.measure(pitch: pitch, extent: length(list.frame), count: content.lists[name]?.entries.count ?? 0)
            }
            listViews[name] = view
            view = view.asRows
            list.scrolled = view.page < 1 ? (view.share, view.page) : nil
            let by = CGFloat(index) * pitch - view.offset
            for row in list.children { row.move(by: isAcross ? 0 : by, across: isAcross ? by : 0) }
        }
    }

    /// Takes the size of each shelf of `scene`. One that has just come up is at the picked entry, or at the one playing if it
    /// says so; one that `picks` slides to an entry picked since.
    func placeShelves(_ scene: PlexampScene) {
        for n in scene.shelves {
            guard let name = n.node.shelf, let list = content.lists[name], !list.entries.isEmpty, measure(n, as: name) else { continue }
            let id = ObjectIdentifier(n.node), picks = listViews[name]?.shelf?.picks == true
            shelvesThisFrame.insert(id)
            let isNew = !shelvesUp.contains(id)
            if picks, list.picked >= 0, isNew || listViews[name]?.pickedSeen != list.picked {
                listViews[name]?.go(to: list.picked, slides: !isNew)
            } else if isNew, !picks, listViews[name]?.startsAtCurrent == true, list.current >= 0 {
                listViews[name]?.go(to: list.current, slides: false)
            }
            if picks { listViews[name]?.pickedSeen = list.picked }
        }
    }

    /// Gives a list's view the shelf `n` is; false for one with no `step`.
    private func measure(_ n: PlexampSceneNode, as name: String) -> Bool {
        renderer.bind(n)
        func number(_ key: String) -> CGFloat? { n.node.number(key, machine: machine).map { CGFloat($0) } }
        guard let step = number("step"), step > 0 else { return false }
        var view = listViews[name] ?? PlexampListView()
        view.startsAtCurrent = view.startsAtCurrent || n.node.properties["start"] as? String == "current"
        view.measure(pitch: step, extent: n.node.browsesAcross ? n.frame.width : n.frame.height, count: content.lists[name]?.entries.count ?? 0,
                     shelf: .init(inset: max(0, number("inset") ?? 0), snaps: !n.node.isOff("snap"), picks: n.node.properties["picks"] as? Bool == true))
        listViews[name] = view
        return true
    }

    /// Puts each scroll bar's thumb where its list has got to.
    func placeThumbs(_ scene: PlexampScene) {
        for track in scene.scrollBars {
            guard let name = track.node.scrollBarList, let thumb = track.thumb else { continue }
            let share = listViews[name]?.share ?? 0, t = track.frame, f = thumb.frame
            if t.width > t.height {
                thumb.move(by: 0, across: t.minX + share * (t.width - f.width) - f.minX)
            } else {
                thumb.move(by: t.minY + share * (t.height - f.height) - f.minY)
            }
        }
    }

    /// Puts the list of the scroll bar `track` a share of the way along.
    func browse(track: PlexampSceneNode, toShare share: CGFloat) {
        guard let name = track.node.scrollBarList else { return }
        listViews[name]?.scroll(toShare: share)
    }

    /// Scrolls a `browse` list `delta` points, as a finger moves it.
    func browseLibrary(_ list: PlexampSceneNode, by delta: CGFloat) {
        if let name = list.node.shelf {
            // By the step of the one under the pointer, where a list has two.
            if measure(list, as: name) { listViews[name]?.scroll(by: delta) }
        } else if let name = list.node.libraryList { listViews[name]?.scrollRows(by: delta) }
    }
}
