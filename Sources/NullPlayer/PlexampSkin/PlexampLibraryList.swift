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

/// A screen of its own that a skin asks for (`screens`, language.md § *Screens*).
struct PlexampScreenRequest: Equatable {
    let seconds: Double
    /// The list it opens on an entry of, and when.
    let opens: String?, opensWhen: String?

    init?(_ json: Any?) {
        guard let json = json as? [String: Any] else { return nil }
        seconds = (json["seconds"] as? NSNumber)?.doubleValue ?? 0
        opens = (json["opens"] as? String).map { $0.hasPrefix("lists.") ? String($0.dropFirst(6)) : $0 }
        opensWhen = json["opensWhen"] as? String
    }
}

/// How a screen stands: asked for or not, and how far it has come.
struct PlexampScreen: Equatable {
    var isUp = false
    private(set) var shown = 0.0

    /// Comes or leaves evenly, `over` so many seconds.
    mutating func move(_ dt: Double, over seconds: Double) {
        let step = seconds > 0 ? dt / seconds : 1
        shown = isUp ? min(1, shown + step) : max(0, shown - step)
    }
}

/// One of those lists as it stands: the window fills it, the scene draws it.
struct PlexampLibraryList {
    enum State: Int { case unasked = -1, loading, ready, empty, unavailable }

    struct Entry {
        /// As `item.kind`: 1 an artist, 2 an album, 3 a song, 4 a style, genre or mood.
        var kind = 2
        /// Its id in its source: a row the listener presses is for this entry, whatever the list holds by then.
        var id = "", title = "", artist = "", album = ""
        var year: Int?
        /// 0 when the source doesn't say.
        var tracks = 0
        /// 0 to 10, -1 unrated.
        var rating = -1
        var plays = PlexampPlays()
        var cover: CGImage?
        /// The row's artist's picture, where the skin shows one (`PlexampSkinLibrary.readsArtistPicture`).
        var artistCover: CGImage?
        /// A song's, in seconds; 0 when it isn't said.
        var duration = 0.0
        /// How alike a recommendation sounds to the song playing, 0 to 100; -1 for any other entry.
        var similarity = -1
        /// Whether the listener has queued this recommendation, and whether it is of the playing song's album and artist.
        var added = false, sameAlbum = false, sameArtist = false
    }

    var state = State.unasked
    var entries: [Entry] = []
    /// How many there are in all, where only the first are held.
    var length: Int?
    /// Where the one playing is; -1 when it isn't in the list.
    var current = -1
    /// Where the one gone into is; -1 when it isn't in the list.
    var picked = -1

    /// The entry as `item` reads it; `at` is how far it is from where a shelf has got to, for an entry on one.
    func record(_ index: Int, drawnAt drawn: Int, count: Int, plays: Bool = false, at: Double? = nil) -> PlexampValue {
        let e = entries[index], rel = index - max(0, current)
        func id(_ name: String) -> Double { name.isEmpty ? 0 : PlexampBuiltins.stableHash(name) }
        return .record([
            "title": .string(e.title), "artist": .string(e.artist), "album": .string(e.album),
            "year": .int(e.year ?? 0), "tracks": .int(e.tracks), "rating": .int(e.rating),
            // A template's word for one that isn't known is none.
            "year.words": .string(e.year.map(String.init) ?? ""), "tracks.words": .string(e.tracks > 0 ? String(e.tracks) : ""),
            "albumId": .float(id(e.album)), "artistId": .float(id(e.artist)),
            "kind": .int(e.kind), "index": .int(drawn), "rel": .int(rel), "at": .float(at ?? Double(rel)), "count": .int(count),
            "current": .bool(index == current), "ready": .bool(true), "hovered": .bool(false), "appear": .float(1),
            "duration": .string(e.duration > 0 ? PlexampTemplate.format(.float(e.duration), "time") : ""), "similarity": .int(e.similarity),
            "added": .bool(e.added), "sameAlbum": .bool(e.sameAlbum), "sameArtist": .bool(e.sameArtist),
        ].merging(plays ? e.plays.fields() : [:]) { $1 })
    }

    /// The entry at `index` as a program reads it (`lists.shelf[i]`); nothing's for one that isn't there.
    func record(at index: Int, plays: Bool) -> PlexampValue {
        entries.indices.contains(index) ? record(index, drawnAt: index, count: entries.count, plays: plays) : Self.none
    }
    static let none = PlexampLibraryList(entries: [Entry(kind: 0)]).record(0, drawnAt: 0, count: 0)

    /// What `lists.<name>` reads, `view` being how far it is scrolled.
    func input(_ view: PlexampListView?) -> PlexampValue {
        .record([
            "state": .int(state.rawValue), "progress": .float(state == .ready || state == .empty ? Double(entries.count) / Double(max(1, length ?? entries.count)) : 0),
            "loaded": .int(entries.count), "length": .int(length ?? entries.count), "current": .int(current), "picked": .int(picked),
            "at": .float(Double(view?.at ?? 0)), "moving": .bool(view?.isMoving ?? false),
            "scroll": .float(Double(view?.share ?? 0)), "page": .float(Double(view?.page ?? 1)),
        ])
    }
}

extension PlexampNode {
    /// The name of the library list a repeat draws (`"of": "lists.shelf"`), or of the recommendations (`recommendation`).
    var libraryList: String? {
        guard type == "repeat", let of = properties["of"] as? String else { return nil }
        if Self.recommendations.contains(of) { return Self.recommendation(of, group: (properties["group"] as? NSNumber)?.intValue) }
        return of.hasPrefix("lists.") ? String(of.dropFirst(6)) : nil
    }
    /// Whether the listener scrolls it.
    var browsesLibrary: Bool { properties["browse"] as? Bool == true && (properties["of"] as? String)?.hasPrefix("lists.") == true && type == "repeat" }

    /// What the Related tab finds, as a repeat's `of` names it.
    static let recommendations = ["similarTracks", "relatedTracks", "discoverTracks"]
    /// The name one of them, or one of its rows, goes by among the lists: none a skin can give its own.
    static func recommendation(_ of: String, group: Int? = nil) -> String { "." + of + (group.map { ".\($0)" } ?? "") }
    /// Whether a list name is one `recommendation` made.
    static func isRecommendation(_ list: String) -> Bool { list.hasPrefix(".") }
    /// The list a node of its own scrolls (`"browse": "lists.shelf"`), whose entries the skin places by `item.at`.
    var shelf: String? { type == "repeat" ? nil : listNamed("browse") }
    /// The list a node is the scroll bar's track of.
    var scrollBarList: String? { listNamed("dragScroll") }
    private func listNamed(_ key: String) -> String? {
        guard let of = properties[key] as? String, of.hasPrefix("lists.") else { return nil }
        return String(of.dropFirst(6))
    }
    /// Whether the list it scrolls goes across.
    var browsesAcross: Bool {
        shelf != nil ? properties["axis"] as? String != "y" : browsesLibrary && (style["flexDirection"] as? String)?.hasPrefix("row") == true
    }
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
