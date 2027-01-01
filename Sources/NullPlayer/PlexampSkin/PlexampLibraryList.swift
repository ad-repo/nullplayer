import CoreGraphics
import Foundation

/// A list of the listener's library that a skin asks for at the top of its file (`lists`, language.md § *The library*).
struct PlexampListRequest: Equatable {
    /// What is in it, the first kind with anything; who or what of it is only for (`artist`, `album`); what it sounds like.
    let of: [String], by: [String], similar: String?, sort: String?
    /// When to load it, where the usual rule doesn't suit.
    let when: String?

    init?(_ json: Any?) {
        guard let json = json as? [String: Any] else { return nil }
        func words(_ key: String) -> [String] { (json[key] as? [String]) ?? (json[key] as? String).map { [$0] } ?? [] }
        of = words("of"); by = words("by")
        similar = json["similar"] as? String
        sort = json["sort"] as? String
        when = json["when"] as? String
    }
}

/// One of those lists as it stands: the window fills it, the scene draws it.
struct PlexampLibraryList {
    enum State: Int { case unasked = -1, loading, ready, empty, unavailable }

    struct Entry {
        /// The album's id in its source: a row the listener presses is for this album, whatever the list holds by then.
        var id = "", title = "", artist = ""
        var year: Int?
        /// 0 when the source doesn't say.
        var tracks = 0
        /// 0 to 10, -1 unrated.
        var rating = -1
        var plays = PlexampPlays()
        var cover: CGImage?
    }

    var state = State.unasked
    var entries: [Entry] = []
    /// Where the one playing is; -1 when it isn't in the list.
    var current = -1

    /// The entry as `item` reads it.
    func record(_ index: Int, drawnAt drawn: Int, count: Int, plays: Bool = false) -> PlexampValue {
        let e = entries[index], rel = index - max(0, current)
        return .record([
            "title": .string(e.title), "artist": .string(e.artist), "album": .string(e.title),
            "year": e.year.map { .int($0) } ?? .string(""), "tracks": e.tracks > 0 ? .int(e.tracks) : .string(""), "rating": .int(e.rating),
            "albumId": .float(PlexampBuiltins.stableHash(e.title)), "artistId": .float(PlexampBuiltins.stableHash(e.artist)),
            "kind": .int(2), "index": .int(drawn), "rel": .int(rel), "at": .float(Double(rel)), "count": .int(count),
            "current": .bool(index == current), "ready": .bool(true), "hovered": .bool(false), "appear": .float(1),
        ].merging(plays ? e.plays.fields() : [:]) { $1 })
    }

    /// What `lists.<name>` reads, `view` being how far it is scrolled.
    func input(_ view: PlexampListView?) -> PlexampValue {
        .record([
            "state": .int(state.rawValue), "progress": .float(state == .ready || state == .empty ? 1 : 0),
            "loaded": .int(entries.count), "length": .int(entries.count), "current": .int(current), "picked": .int(-1),
            "at": .float(Double(view?.at ?? 0)), "moving": .bool(view?.isMoving ?? false),
            "scroll": .float(Double(view?.share ?? 0)), "page": .float(Double(view?.page ?? 1)),
        ])
    }
}

/// How far the listener has scrolled a `browse` list, and the size of its rows, which are all alike: only those in view
/// are laid out, so a list of thousands costs a frame no more than a short one.
struct PlexampListView {
    private(set) var offset: CGFloat = 0
    /// From one row to the next, known once a frame has laid some out.
    private(set) var pitch: CGFloat = 0
    private(set) var height: CGFloat = 0
    private(set) var count = 0
    private var movedAt: TimeInterval = 0
    /// Before its first frame: enough to fill any window.
    private static let firstRows = 24

    private var furthest: CGFloat { max(0, CGFloat(count) * pitch - height) }
    var at: CGFloat { pitch > 0 ? offset / pitch : 0 }
    var share: CGFloat { furthest > 0 ? offset / furthest : 0 }
    var page: CGFloat { count > 0 && pitch > 0 ? min(1, height / (CGFloat(count) * pitch)) : 1 }
    var isMoving: Bool { ProcessInfo.processInfo.systemUptime - movedAt < 0.15 }

    /// The rows in view of a list of `count`, and one either side.
    func rows(of count: Int) -> Range<Int> {
        guard pitch > 0 else { return 0..<min(count, Self.firstRows) }
        let first = min(max(0, Int(offset / pitch) - 1), count)
        return first..<min(count, max(first, Int((offset + height) / pitch) + 2))
    }

    /// Takes the size of a list as laid out.
    mutating func measure(pitch: CGFloat, height: CGFloat, count: Int) {
        (self.pitch, self.height) = (pitch, height)
        hold(count: count)
    }

    /// Takes the length of a list; one that got shorter is held to its end. Before its rows are chosen, as a list with none laid out is never measured.
    mutating func hold(count: Int) {
        self.count = count
        offset = min(offset, furthest)
    }

    mutating func scroll(by delta: CGFloat) {
        offset = min(max(0, offset - delta), furthest)
        movedAt = ProcessInfo.processInfo.systemUptime
    }
}

extension PlexampNode {
    /// The name of the library list a repeat draws (`"of": "lists.shelf"`).
    var libraryList: String? {
        guard type == "repeat", let of = properties["of"] as? String, of.hasPrefix("lists.") else { return nil }
        return String(of.dropFirst(6))
    }
    /// Whether the listener scrolls it.
    var browsesLibrary: Bool { libraryList != nil && properties["browse"] as? Bool == true }
    /// Whether its rows are laid out at their own height, past its box, and the stage moves them.
    var holdsRows: Bool { holdsLyrics || browsesLibrary }
}

extension PlexampSkin {
    /// The lists in `text`, of those the skin asks for.
    func listsRead(in text: String) -> Set<String> {
        guard !lists.isEmpty, text.contains("lists.") else { return [] }
        return Set(text.components(separatedBy: "lists.").dropFirst().map { String($0.prefix { $0.isLetter || $0.isNumber || $0 == "_" }) })
            .intersection(lists.keys)
    }
}
