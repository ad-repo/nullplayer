import CoreGraphics
import Foundation

/// A line or word of the lyrics as a repeat's item stands for it.
struct PlexampLyricEntry {
    let index: Int
    let isWord: Bool
    let line: PlexampLyrics.Line
    /// The list is scrolled by the listener, and a tap on an entry goes to it (`browse`).
    let isBrowsed: Bool
    /// The track the line was found for.
    let track: UUID?
    /// Below -1, which is no entry, and apart from the queue's.
    var key: Int { -2 - index * 2 - (isWord ? 1 : 0) }

    /// What a row's parts carry: the line they show, but not the row's tap, so only the row itself is a control.
    var inside: PlexampLyricEntry { PlexampLyricEntry(index: index, isWord: isWord, line: line, isBrowsed: false, track: track) }

    /// Where a tap on the line seeks to, while the track it was found for is playing; nil once another is.
    func seekTime(playing current: UUID?) -> Double? { track == current ? line.start : nil }
}

extension PlexampNode {
    private var of: String? { type == "repeat" ? properties["of"] as? String : nil }
    var listsLyrics: Bool { of == "lyrics" || of == "words" }
    /// `anchor`, `browse` or `ends`: the list keeps the line being sung in its place.
    var holdsLyrics: Bool { listsLyrics && (properties["anchor"] != nil || browsesLyrics || (properties["ends"] != nil && !isOff("ends"))) }
    /// Written `false`, which a 0 isn't.
    func isOff(_ key: String) -> Bool { (properties[key] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && !$0.boolValue } ?? false }
    /// `order`: the last entry first.
    var isReversed: Bool { properties["order"] as? String == "reversed" }
    var browsesLyrics: Bool { listsLyrics && properties["browse"] as? Bool == true }
}

extension PlexampScene {
    /// The entries a repeat `of` `lyrics` or `words` draws. A list that holds its line lays out every one, to know how tall those
    /// before it are, and draws those of `places` (`PlexampSkinStage.holdLyrics`).
    func lyricEntries(_ node: PlexampNode, content: PlexampSkinContent) -> [(PlexampValue, PlexampLyricEntry)] {
        guard let moment = content.lyrics, let of = node.properties["of"] as? String else { return [] }
        let (entries, _) = moment.list(of)
        let drawn = Self.lyricPlaces(node, moment, machine: skin.machine)
        // A list that holds its line lays out every entry, to know how tall those before it are; its records count those drawn.
        let laid = node.holdsLyrics ? Self.inOrder(node, entries.indices) : drawn
        return laid.map { i in
            (moment.record(i, of: of, drawnAt: drawn.firstIndex(of: i) ?? i, count: drawn.count),
             PlexampLyricEntry(index: i, isWord: of == "words", line: entries[i], isBrowsed: node.browsesLyrics, track: moment.track))
        }
    }

    private static func inOrder(_ node: PlexampNode, _ all: Range<Int>) -> [Int] { node.isReversed ? all.reversed() : Array(all) }

    /// The lines or words a list shows: as a queue's (`places`), and all of them while the listener scrolls it.
    static func lyricPlaces(_ node: PlexampNode, _ moment: PlexampLyricsMoment, machine: PlexampMachine) -> [Int] {
        let (entries, current) = moment.list(node.properties["of"] as? String ?? "lyrics")
        if node.browsesLyrics, machine.inputs["browsing"].truth { return inOrder(node, entries.indices) }
        return places(node, current: current, within: entries.indices, machine: machine)
    }

    /// The words of a text as they are sung: an entry's own, or the line being sung in a text showing `{line}`.
    func sung(_ n: PlexampSceneNode, content: PlexampSkinContent) -> [PlexampLyricsMoment.Sung]? {
        let p = n.node.properties
        guard let moment = content.lyrics, p["sung"] != nil || p["eachWord"] != nil || p["glyphs"] != nil else { return nil }
        if let lyric = n.lyric { return moment.sung(lyric.line, in: n.shownText) }
        guard (p["text"] as? String)?.range(of: #"\{\s*line\s*\}"#, options: .regularExpression) != nil, moment.lyrics.lines.indices.contains(moment.line) else { return nil }
        return moment.sung(moment.lyrics.lines[moment.line], in: n.shownText)
    }
}

extension PlexampSceneNode {
    /// Its words as they are set, in its `case`.
    var shownText: String { PlexampText.shown(textWords, textStyle) }

    /// Moves it and everything in it.
    func move(by dy: CGFloat, across dx: CGFloat = 0) {
        frame.origin.x += dx
        frame.origin.y += dy
        children.forEach { $0.move(by: dy, across: dx) }
    }

    /// Marks it and everything in it as outside the list it is held in, or not.
    func setOutOfReach(_ outside: Bool) {
        outOfList = outside
        children.forEach { $0.setOutOfReach(outside) }
    }
}
