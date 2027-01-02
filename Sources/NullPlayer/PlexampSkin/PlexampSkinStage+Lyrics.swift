import CoreGraphics
import Foundation

/// The lists of lyrics that follow the song: each keeps the line being sung at its `anchor`, and one the listener may scroll
/// (`browse`) goes where they leave it until four seconds after, while the music plays.
extension PlexampSkinStage {
    struct Browsing {
        /// The line, and how far on to the next, that is held at every list's anchor: they all scroll as one (measured in
        /// Plexamp 5.1.0-beta.6).
        var place: CGFloat
        var at: TimeInterval
        let lyrics: PlexampLyrics
    }
    static let browseRests: TimeInterval = 4

    /// Ends a scroll that is over, and tells the skin (`browsing`).
    func updateBrowsing() {
        if let b = browsing, b.lyrics != content.lyrics?.lyrics
            || machine.inputs["playing"].truth && ProcessInfo.processInfo.systemUptime - b.at >= Self.browseRests { browsing = nil }
        machine.inputs["browsing"] = .bool(browsing != nil)
    }

    /// Moves each list of `scene` to where its line is held.
    func holdLyrics(_ scene: PlexampScene) {
        guard let moment = content.lyrics else { return }
        for list in scene.lyricLists {
            guard let of = list.node.properties["of"] as? String, !list.children.isEmpty else { continue }
            let rows = PlexampLyricRows(list, machine: machine)
            let places = Set(PlexampScene.lyricPlaces(list.node, moment, machine: machine))
            let current = max(0, moment.list(of).current)
            let timing = PlexampMotionTiming.repeatMove(list.node), key = PlexampMotion.Key(node: ObjectIdentifier(list.node), entry: 0, property: "lyrics")
            // A list without the line being sung begins with its top row, the first drawn (measured in Plexamp 5.1.0-beta.6).
            let topPlace = (list.node.isReversed ? places.max() : places.min()) ?? 0
            let goal = browsing.map { rows.offset(of: $0.place) } ?? (places.contains(current) ? rows.offset(of: CGFloat(current)) : rows.top(of: topPlace))
            // A scroll is followed at once, and eased out of.
            let eased = renderer.motion.ease(key, to: .float(Double(goal)), seconds: browsing == nil ? timing?.seconds ?? 0 : 0, curve: timing?.curve ?? .inOut)
            let offset = CGFloat(eased.number)
            lyricRows[ObjectIdentifier(list.node)] = (rows, offset)
            list.children.removeAll { row in row.lyric.map { !places.contains($0.index) } ?? false }
            for row in list.children {
                row.move(by: -offset)
                row.setOutOfReach(!row.frame.intersects(list.frame))
            }
        }
    }

    /// Scrolls a `browse` list `delta` points, as a finger moves it; a lyrics list moves every other with it.
    func browse(_ list: PlexampSceneNode, by delta: CGFloat) {
        if list.node.browsesLibrary || list.node.shelf != nil { browseLibrary(list, by: delta); return }
        guard let lyrics = content.lyrics?.lyrics, let (rows, offset) = lyricRows[ObjectIdentifier(list.node)] else { return }
        // Deltas that come before the next paint add up: each goes on from where the last left the list.
        let from = browsing.map { rows.offset(of: $0.place) } ?? offset
        browsing = Browsing(place: rows.place(of: rows.bounded(from - delta)), at: ProcessInfo.processInfo.systemUptime, lyrics: lyrics)
    }
}

/// Every row of a held list, those `from` and `count` leave out too, as far down it as layout puts them.
struct PlexampLyricRows {
    /// Which way the entries go down the list: -1 in a `reversed` one, whose rows are kept by their entries' negatives, to count up too.
    private let sign: CGFloat
    /// Each row's entry and its middle.
    private let rows: [(index: CGFloat, top: CGFloat, middle: CGFloat)]
    /// Points from one line to the next, on average: how a place past the first or last line maps to an offset, where `ends` lets it go.
    private let pitch: CGFloat
    private let foot: CGFloat
    private let height: CGFloat
    private let anchor: CGFloat
    /// What to keep clear at either end; nil to hold the line at the anchor from first to last.
    private let ends: CGFloat?

    /// An entry or a line as the rows are kept: its negative in a `reversed` list. Its own inverse, so `place(of:)` maps back through it.
    private func key(_ entry: CGFloat) -> CGFloat { sign * entry }

    init(_ list: PlexampSceneNode, machine: PlexampMachine) {
        let top = list.frame.minY, sign: CGFloat = list.node.isReversed ? -1 : 1
        self.sign = sign
        rows = list.children.map { (sign * CGFloat($0.lyric?.index ?? 0), $0.frame.minY - top, $0.frame.midY - top) }
        // ponytail: the list's average pitch, not each line's own; past the first and last line the offset stays linear on it.
        pitch = rows.count > 1 ? max(0.001, (rows[rows.count - 1].middle - rows[0].middle) / (rows[rows.count - 1].index - rows[0].index)) : 1
        foot = (list.children.last?.frame.maxY ?? top) - top
        height = list.frame.height
        anchor = height * CGFloat(list.node.number("anchor", machine: machine) ?? 0.5)
        ends = (list.node.isOff("ends") ? nil : list.node.number("ends", machine: machine)).map { CGFloat($0) * list.frame.height }
    }

    func top(of place: Int) -> CGFloat { rows.first { $0.index >= key(CGFloat(place)) }?.top ?? 0 }

    func bounded(_ offset: CGFloat) -> CGFloat {
        guard let ends else { return min(max(offset, (rows.first?.middle ?? 0) - anchor), (rows.last?.middle ?? 0) - anchor) }
        return max(-ends, min(offset, foot - height + ends))
    }

    /// How far up the list goes for `line`, one and a share of the way to the next, to be at the anchor.
    func offset(of line: CGFloat) -> CGFloat {
        let place = key(line)
        if let first = rows.first, place < first.index { return bounded(first.middle + (place - first.index) * pitch - anchor) }
        if let last = rows.last, place > last.index { return bounded(last.middle + (place - last.index) * pitch - anchor) }
        let next = rows.firstIndex { $0.index >= place } ?? rows.count - 1, last = max(0, next - 1)
        let span = rows[next].index - rows[last].index
        let share = span > 0 ? min(1, max(0, (place - rows[last].index) / span)) : 1
        return bounded(rows[last].middle + (rows[next].middle - rows[last].middle) * share - anchor)
    }

    func place(of offset: CGFloat) -> CGFloat { key(slot(at: offset)) }

    private func slot(at offset: CGFloat) -> CGFloat {
        let y = offset + anchor
        if let first = rows.first, y < first.middle { return first.index + (y - first.middle) / pitch }
        if let last = rows.last, y > last.middle { return last.index + (y - last.middle) / pitch }
        guard let next = rows.firstIndex(where: { $0.middle >= y }), next > 0 else { return rows[0].index }
        let (a, b) = (rows[next - 1], rows[next])
        return a.index + (b.index - a.index) * (y - a.middle) / max(b.middle - a.middle, 0.001)
    }
}
