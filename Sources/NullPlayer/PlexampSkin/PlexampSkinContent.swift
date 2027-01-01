import CoreGraphics
import Foundation

/// What a skin shows, as the host hands it over: the playing track's words and pictures, and the
/// queue round it. The engine never reaches into the player; the window fills this each frame.
struct PlexampSkinContent {
    struct Entry {
        var title = ""
        var artist = ""
        var album = ""
        var duration: Double = 0
        var rating = -1
        var albumID: Double = 0
        var artistID: Double = 0
        var cover: CGImage?
        var plays = PlexampPlays()
    }

    /// `{title}`, `{artist}`, `{album}`, `{time}`, `{end}`… by name, already in words.
    var fields: [String: String] = [:]
    /// Whether `{playingFrom.title}` has a page to open.
    var playingFromOpens = false
    /// The playing track's artists, where its source lists them.
    var credits: [String] = []
    var cover: CGImage?
    /// The playing artist's picture, where there is one (`artistPicture`).
    var artistCover: CGImage?
    /// What `"image": "artist"` shows: the cover for an artist without a picture.
    var artistPicture: CGImage? { artistCover ?? cover }
    /// The queue's loaded entries, the ones round the playing one (skins.md: about 30 either side), and where in the
    /// whole queue the first of them is. Everything else names an entry by its position in the whole queue.
    var queue: [Entry] = []
    var queueStart = 0
    /// The playing entry's position in the queue; nil with nothing playing.
    var current: Int?
    /// The track's timed lyrics at this moment; nil with none.
    var lyrics: PlexampLyricsMoment?
    /// The lists of the library the skin asks for, and whether there is a library to fill them from.
    var lists: [String: PlexampLibraryList] = [:]
    var hasLibrary = false
    /// How many songs each row of `relatedTracks` has.
    var relatedRows: [Int] = []
    /// How many picks deep the listener is, and of the entry gone into last its kind, 0 once left, and its cover.
    var picked: (depth: Int, kind: Int, cover: CGImage?) = (0, 0, nil)
    var screens: [String: PlexampScreen] = [:]
    /// The positions loaded.
    var positions: Range<Int> { queueStart..<queueStart + queue.count }

    /// The picture of the entry a row stands for.
    func cover(of row: PlexampRowSource?) -> CGImage? {
        guard case .album(let list, let index, _)? = row else {
            if case .queue(let position)? = row { return entry(at: position)?.cover }
            return entry(at: 0)?.cover
        }
        guard let entries = lists[list]?.entries, entries.indices.contains(index) else { return nil }
        return entries[index].cover
    }

    /// The picture of a row's artist, its cover where none is known: only the Related tab's songs say theirs.
    func artistPicture(of row: PlexampRowSource?) -> CGImage? {
        guard case .album(let list, let index, _)? = row, let entries = lists[list]?.entries, entries.indices.contains(index) else { return cover(of: row) }
        return entries[index].artistCover ?? entries[index].cover
    }

    /// The entry at a position in the whole queue; nil outside the loaded ones.
    func entry(at position: Int) -> Entry? { positions.contains(position) ? queue[position - queueStart] : nil }

    /// A row being swiped out of the queue: its position, how far it's pulled in points (0 and below)
    /// and its width (skins.md § *A play queue*: `item.swipe`, `item.swipeX`, `item.swipeArmed`).
    var swipe: (index: Int, x: Double, width: Double)?
    /// A row held and being dragged to a new place: its position and how far it's moved in points.
    var held: (index: Int, y: Double)?
    /// The share of its width past which letting a swiped row go takes it out.
    static let swipeArms = 0.4

    /// The entry at a position as the language reads it (`queue[i]` and a repeat's `item`).
    /// `plays`: whether the skin reads the rows' plays (`PlexampSkin.readsPlays`), which cost a calendar each row.
    func record(_ index: Int, drawnAt drawn: Int = 0, count: Int = 0, plays: Bool = false) -> PlexampValue {
        guard let e = entry(at: index) else {
            return .record(["albumId": .float(0), "artistId": .float(0), "rating": .float(-1), "title": .string(""),
                            "artist": .string(""), "album": .string(""), "addedBy": .string("")].merging(PlexampPlays().fields()) { $1 })
        }
        let rel = index - (current ?? 0)
        let swiped = swipe.flatMap { $0.index == index ? (x: $0.x, share: $0.x / max($0.width, 1)) : nil } ?? (x: 0, share: 0)
        let playing = current.flatMap(entry(at:))
        return .record([
            "title": .string(e.title), "artist": .string(e.artist), "album": .string(e.album), "addedBy": .string(""),
            "dj": .string(""), "duration": .string(PlexampTemplate.format(.float(e.duration), "time")),
            "albumId": .float(e.albumID), "artistId": .float(e.artistID), "rating": .int(e.rating),
            "index": .int(drawn), "rel": .int(rel), "count": .int(count), "at": .float(Double(rel)),
            "current": .bool(rel == 0), "played": .bool(rel < 0),
            "sameAlbum": .bool(playing.map { $0.album == e.album && !e.album.isEmpty } ?? false),
            "sameArtist": .bool(playing.map { $0.artist == e.artist && !e.artist.isEmpty } ?? false),
            "similarity": .float(-1), "addedByMe": .bool(false), "byDj": .bool(false), "added": .bool(false),
            "poolIndex": .int(-1), "ready": .bool(true), "appear": .float(1), "hovered": .bool(false),
            "swipe": .float(swiped.share), "swipeX": .float(swiped.x), "swipeArmed": .bool(swiped.share <= -Self.swipeArms),
            "held": .bool(held?.index == index),
            "queueIndex": .int(index),
        ].merging(plays ? e.plays.fields() : [:]) { $1 })
    }
}
